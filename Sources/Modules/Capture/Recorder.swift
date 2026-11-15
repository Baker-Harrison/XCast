import AVFoundation
import ScreenCaptureKit
import ImageIO
import UniformTypeIdentifiers

/// Records an SCStream to an MP4 using AVAssetWriter. Supports pause/resume, system audio and microphone.
final class ScreenRecorder: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let q = DispatchQueue(label: "xcast.capture.recorder")
    private var stream: SCStream?
    private var writer: AVAssetWriter?
    private var vIn: AVAssetWriterInput?
    private var aIn: AVAssetWriterInput?
    private var mIn: AVAssetWriterInput?
    private var started = false
    private var paused = false
    private var offset = CMTime.zero
    private var pauseStart = CMTime.invalid
    private var resumeAt = CMTime.zero
    private var lastAdjustedPTS = CMTime.zero
    private var lastSeenPTS = CMTime.zero
    private var frameDuration = CMTime(value: 1, timescale: 60)
    private(set) var url: URL?
    var onError: ((Error) -> Void)?

    struct Options {
        var width: Int
        var height: Int
        var sourceRect: CGRect?
        var fps: Int
        var showsCursor: Bool
        var systemAudio: Bool
        var microphone: Bool
        var quality: Int
    }

    func start(filter: SCContentFilter, options o: Options, url: URL) async throws {
        self.url = url
        frameDuration = CMTime(value: 1, timescale: CMTimeScale(o.fps))
        let w = o.width & ~1, h = o.height & ~1
        let cfg = SCStreamConfiguration()
        cfg.width = w
        cfg.height = h
        if let r = o.sourceRect { cfg.sourceRect = r }
        cfg.minimumFrameInterval = frameDuration
        cfg.showsCursor = o.showsCursor
        // Native 4:2:0 YUV: what the H.264/HEVC encoder consumes, so no per-frame BGRA→YUV conversion
        // and ~60% less memory per queued frame.
        cfg.queueDepth = 5
        cfg.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        cfg.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        cfg.colorSpaceName = CGColorSpace.sRGB
        cfg.capturesAudio = o.systemAudio
        cfg.excludesCurrentProcessAudio = true
        cfg.sampleRate = 48000
        cfg.channelCount = 2
        cfg.captureMicrophone = o.microphone

        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let useHEVC = w > 4096 || h > 2304
        let bppf: Double = [0.06, 0.12, 0.25][max(0, min(2, o.quality))]
        let bitrate = Int(Double(w * h) * Double(min(o.fps, 60)) * bppf)
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: max(bitrate, 2_000_000),
            AVVideoExpectedSourceFrameRateKey: o.fps,
            AVVideoMaxKeyFrameIntervalKey: o.fps * 2,
        ]
        if !useHEVC { compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        let vSettings: [String: Any] = [
            AVVideoCodecKey: useHEVC ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: w,
            AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: compression,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ]
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: vSettings)
        v.expectsMediaDataInRealTime = true
        writer.add(v)
        vIn = v
        if o.systemAudio {
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000,
            ])
            a.expectsMediaDataInRealTime = true
            writer.add(a)
            aIn = a
        }
        if o.microphone {
            let m = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96_000,
            ])
            m.expectsMediaDataInRealTime = true
            writer.add(m)
            mIn = m
        }
        guard writer.startWriting() else { throw writer.error ?? CaptureError.failed("Could not start writer") }
        self.writer = writer

        let s = SCStream(filter: filter, configuration: cfg, delegate: self)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: q)
        if o.systemAudio { try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: q) }
        if o.microphone { try s.addStreamOutput(self, type: .microphone, sampleHandlerQueue: q) }
        stream = s
        try await s.startCapture()
    }

    private var hostNow: CMTime { CMClockGetTime(CMClockGetHostTimeClock()) }

    func pause() {
        q.async {
            guard !self.paused else { return }
            self.paused = true
            self.pauseStart = self.hostNow
        }
    }

    func resume() {
        q.async {
            guard self.paused else { return }
            let now = self.hostNow
            if self.started, self.pauseStart.isValid { self.offset = self.offset + (now - self.pauseStart) }
            self.resumeAt = now
            self.paused = false
        }
    }

    func stop() async throws -> URL {
        if let s = stream { try? await s.stopCapture() }
        stream = nil
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            q.async {
                self.vIn?.markAsFinished()
                self.aIn?.markAsFinished()
                self.mIn?.markAsFinished()
                c.resume()
            }
        }
        guard let writer, let url else { throw CaptureError.failed("Recorder not running") }
        if started && writer.status == .writing {
            writer.endSession(atSourceTime: CMTimeMaximum(lastAdjustedPTS + frameDuration, lastSeenPTS))
            await writer.finishWriting()
            if writer.status == .failed { throw writer.error ?? CaptureError.failed("Recording failed") }
            return url
        } else {
            writer.cancelWriting()
            throw writer.error ?? CaptureError.failed("No frames were recorded")
        }
    }

    func cancel() async {
        if let s = stream { try? await s.stopCapture() }
        stream = nil
        writer?.cancelWriting()
        if let url { try? FileManager.default.removeItem(at: url) }
    }

    // MARK: SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let writer, writer.status == .writing, sb.isValid else { return }
        switch type {
        case .screen:
            let pts = sb.presentationTimeStamp
            guard !paused, pts >= resumeAt else { return }
            if started { lastSeenPTS = CMTimeMaximum(lastSeenPTS, pts - offset) }
            guard isComplete(sb) else { return }
            if !started {
                writer.startSession(atSourceTime: pts)
                started = true
            }
            guard let v = vIn, v.isReadyForMoreMediaData, let adj = retimed(sb) else { return }
            lastAdjustedPTS = adj.presentationTimeStamp
            lastSeenPTS = CMTimeMaximum(lastSeenPTS, lastAdjustedPTS)
            v.append(adj)
        case .audio, .microphone:
            guard started, !paused, sb.presentationTimeStamp >= resumeAt else { return }
            guard let input = type == .audio ? aIn : mIn, input.isReadyForMoreMediaData, let adj = retimed(sb) else { return }
            input.append(adj)
        @unknown default:
            break
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { self.onError?(error) }
    }

    private func isComplete(_ sb: CMSampleBuffer) -> Bool {
        guard let arr = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = arr.first?[.status] as? Int, let status = SCFrameStatus(rawValue: raw) else { return false }
        return status == .complete
    }

    private func retimed(_ sb: CMSampleBuffer) -> CMSampleBuffer? {
        if offset == .zero { return sb }
        var count: CMItemCount = 0
        CMSampleBufferGetSampleTimingInfoArray(sb, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count)
        guard count > 0 else { return sb }
        var infos = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: count)
        CMSampleBufferGetSampleTimingInfoArray(sb, entryCount: count, arrayToFill: &infos, entriesNeededOut: &count)
        for i in infos.indices {
            infos[i].presentationTimeStamp = infos[i].presentationTimeStamp - offset
            if infos[i].decodeTimeStamp.isValid { infos[i].decodeTimeStamp = infos[i].decodeTimeStamp - offset }
        }
        var out: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: sb, sampleTimingEntryCount: count, sampleTimingArray: &infos, sampleBufferOut: &out)
        return out
    }
}

enum GIFMaker {
    /// The standalone app ran this in a child process of itself; inside XCast it runs in-process,
    /// on a background task so the main thread stays free.
    static func convertIsolated(video: URL, to out: URL, fps: Int, maxWidth: Int, range: CMTimeRange? = nil) async throws {
        try await Task.detached(priority: .userInitiated) {
            try await convert(video: video, to: out, fps: fps, maxWidth: maxWidth, range: range)
        }.value
        guard FileManager.default.fileExists(atPath: out.path) else { throw CaptureError.failed("Could not create GIF") }
    }

    /// Sequentially decodes the movie (no per-frame seeking) and writes a GIF on a fixed `fps` grid.
    /// Runs of identical grid slots (static screen) collapse into a single frame with a longer delay.
    static func convert(video: URL, to out: URL, fps: Int, maxWidth: Int, range: CMTimeRange? = nil) async throws {
        let asset = AVURLAsset(url: video)
        let duration = try await asset.load(.duration)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CaptureError.failed("No video track") }
        let natural = try await track.load(.naturalSize)
        let r = range ?? CMTimeRange(start: .zero, duration: duration)
        let scale = min(1, CGFloat(maxWidth) / max(1, natural.width))
        let outW = max(1, Int((natural.width * scale).rounded())), outH = max(1, Int((natural.height * scale).rounded()))

        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = r
        // Let the (hardware) decoder scale down, so we never touch full-size frames.
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: outW,
            kCVPixelBufferHeightKey as String: outH,
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CaptureError.failed("Could not read video") }

        let totalSlots = max(1, Int((r.duration.seconds * Double(fps)).rounded()))
        guard let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.gif.identifier as CFString, totalSlots, nil) else {
            throw CaptureError.failed("Could not create GIF")
        }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)

        var pending: (image: CGImage, slot: Int)?
        var emitted = 0
        func emit(_ img: CGImage, slots: Int) {
            let delay = Double(max(1, slots)) / Double(fps)
            CGImageDestinationAddImage(dest, img, [kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: delay, kCGImagePropertyGIFUnclampedDelayTime: delay,
            ]] as CFDictionary)
            emitted += 1
        }
        while let sb = output.copyNextSampleBuffer() {
            try autoreleasepool {
                guard let pb = CMSampleBufferGetImageBuffer(sb) else { return }
                let t = (CMSampleBufferGetPresentationTimeStamp(sb) - r.start).seconds
                let slot = min(totalSlots - 1, max(0, Int((t * Double(fps)).rounded())))
                if let p = pending, slot <= p.slot { return } // several source frames in one GIF slot: keep the first
                if let p = pending { emit(p.image, slots: slot - p.slot) }
                guard let img = scaledImage(pb, width: outW, height: outH) else { throw CaptureError.failed("Frame conversion failed") }
                pending = (img, slot)
            }
        }
        if reader.status == .failed { throw reader.error ?? CaptureError.failed("Could not read video") }
        if let p = pending { emit(p.image, slots: totalSlots - p.slot) }
        guard emitted > 0, CGImageDestinationFinalize(dest) else { throw CaptureError.failed("Could not write GIF") }
    }

    private static func scaledImage(_ pb: CVPixelBuffer, width: Int, height: Int) -> CGImage? {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb),
              let src = CGContext(data: base, width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb), bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: sRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
              let full = src.makeImage() else { return nil }
        guard width != full.width || height != full.height else { return full }
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(full, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }
}

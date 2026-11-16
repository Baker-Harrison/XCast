import AVFoundation
import ScreenCaptureKit
import ImageIO
import UniformTypeIdentifiers
import Synchronization

@MainActor
final class ScreenRecorder {
    struct Options: Sendable {
        var width: Int
        var height: Int
        var sourceRect: CGRect?
        var fps: Int
        var showsCursor: Bool
        var systemAudio: Bool
        var microphone: Bool
        var quality: Int
    }

    private var stream: SCStream?
    private var sink: RecordingSink?
    private let queue = DispatchQueue(label: "xcast.capture.recorder")
    private(set) var url: URL?
    var onError: (@MainActor @Sendable (Error) -> Void)?

    func start(filter: SCContentFilter, options o: Options, url: URL) async throws {
        self.url = url
        let frameDuration = CMTime(value: 1, timescale: CMTimeScale(o.fps))
        let w = o.width & ~1, h = o.height & ~1
        let cfg = SCStreamConfiguration()
        cfg.width = w
        cfg.height = h
        if let r = o.sourceRect { cfg.sourceRect = r }
        cfg.minimumFrameInterval = frameDuration
        cfg.showsCursor = o.showsCursor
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
        let sink = try RecordingSink(url: url, width: w, height: h, options: o, frameDuration: frameDuration) { [weak self] error in
            Task { @MainActor in self?.onError?(error) }
        }
        let s = SCStream(filter: filter, configuration: cfg, delegate: sink)
        try s.addStreamOutput(sink, type: .screen, sampleHandlerQueue: queue)
        if o.systemAudio { try s.addStreamOutput(sink, type: .audio, sampleHandlerQueue: queue) }
        if o.microphone { try s.addStreamOutput(sink, type: .microphone, sampleHandlerQueue: queue) }
        self.sink = sink
        stream = s
        try await s.startCapture()
    }

    func pause() { sink?.pause() }
    func resume() { sink?.resume() }

    func stop() async throws -> URL {
        if let s = stream { try? await s.stopCapture() }
        stream = nil
        guard let sink, let url else { throw CaptureError.failed("Recorder not running") }
        self.sink = nil
        try await sink.finish()
        return url
    }

    func cancel() async {
        if let s = stream { try? await s.stopCapture() }
        stream = nil
        sink?.cancel()
        sink = nil
        if let url { try? FileManager.default.removeItem(at: url) }
    }
}

final class RecordingSink: NSObject, SCStreamOutput, SCStreamDelegate, Sendable {
    private struct State {
        let writer: AVAssetWriter
        let video: AVAssetWriterInput
        let audio: AVAssetWriterInput?
        let microphone: AVAssetWriterInput?
        var started = false
        var paused = false
        var offset = CMTime.zero
        var pauseStart = CMTime.invalid
        var resumeAt = CMTime.zero
        var lastAdjustedPTS = CMTime.zero
        var lastSeenPTS = CMTime.zero
    }

    private let state: Mutex<State>
    private let frameDuration: CMTime
    private let onError: @Sendable (Error) -> Void

    init(url: URL, width w: Int, height h: Int, options o: ScreenRecorder.Options, frameDuration: CMTime,
         onError: @escaping @Sendable (Error) -> Void) throws {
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
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: useHEVC ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: w,
            AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: compression,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ])
        video.expectsMediaDataInRealTime = true
        writer.add(video)
        var audio: AVAssetWriterInput?
        if o.systemAudio {
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000,
            ])
            a.expectsMediaDataInRealTime = true
            writer.add(a)
            audio = a
        }
        var microphone: AVAssetWriterInput?
        if o.microphone {
            let m = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96_000,
            ])
            m.expectsMediaDataInRealTime = true
            writer.add(m)
            microphone = m
        }
        guard writer.startWriting() else { throw writer.error ?? CaptureError.failed("Could not start writer") }
        state = Mutex(State(writer: writer, video: video, audio: audio, microphone: microphone))
        self.frameDuration = frameDuration
        self.onError = onError
    }

    private static var hostNow: CMTime { CMClockGetTime(CMClockGetHostTimeClock()) }

    func pause() {
        state.withLock { s in
            guard !s.paused else { return }
            s.paused = true
            s.pauseStart = Self.hostNow
        }
    }

    func resume() {
        state.withLock { s in
            guard s.paused else { return }
            let now = Self.hostNow
            if s.started, s.pauseStart.isValid { s.offset = s.offset + (now - s.pauseStart) }
            s.resumeAt = now
            s.paused = false
        }
    }

    func finish() async throws {
        let frame = frameDuration
        let ready = state.withLock { s -> Bool in
            s.video.markAsFinished()
            s.audio?.markAsFinished()
            s.microphone?.markAsFinished()
            guard s.started && s.writer.status == .writing else {
                s.writer.cancelWriting()
                return false
            }
            s.writer.endSession(atSourceTime: CMTimeMaximum(s.lastAdjustedPTS + frame, s.lastSeenPTS))
            return true
        }
        guard ready else { throw state.withLock { $0.writer.error } ?? CaptureError.failed("No frames were recorded") }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            state.withLock { $0.writer.finishWriting { done.resume() } }
        }
        let failure = state.withLock { s -> String? in
            guard s.writer.status == .failed else { return nil }
            return s.writer.error?.localizedDescription ?? "Recording failed"
        }
        if let failure { throw CaptureError.failed(failure) }
    }

    func cancel() {
        state.withLock { $0.writer.cancelWriting() }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sb.isValid else { return }
        let complete = type == .screen ? Self.isComplete(sb) : true
        state.withLock { s in
            guard s.writer.status == .writing else { return }
            switch type {
            case .screen:
                let pts = sb.presentationTimeStamp
                guard !s.paused, pts >= s.resumeAt else { return }
                if s.started { s.lastSeenPTS = CMTimeMaximum(s.lastSeenPTS, pts - s.offset) }
                guard complete else { return }
                if !s.started {
                    s.writer.startSession(atSourceTime: pts)
                    s.started = true
                }
                guard s.video.isReadyForMoreMediaData, let adj = Self.retimed(sb, offset: s.offset) else { return }
                s.lastAdjustedPTS = adj.presentationTimeStamp
                s.lastSeenPTS = CMTimeMaximum(s.lastSeenPTS, s.lastAdjustedPTS)
                s.video.append(adj)
            case .audio, .microphone:
                guard s.started, !s.paused, sb.presentationTimeStamp >= s.resumeAt else { return }
                guard let input = type == .audio ? s.audio : s.microphone, input.isReadyForMoreMediaData,
                      let adj = Self.retimed(sb, offset: s.offset) else { return }
                input.append(adj)
            @unknown default:
                break
            }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onError(error)
    }

    private static func isComplete(_ sb: CMSampleBuffer) -> Bool {
        guard let arr = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = arr.first?[.status] as? Int, let status = SCFrameStatus(rawValue: raw) else { return false }
        return status == .complete
    }

    private static func retimed(_ sb: CMSampleBuffer, offset: CMTime) -> CMSampleBuffer? {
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

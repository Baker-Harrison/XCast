import AVFoundation
import ImageIO
import ScreenCaptureKit
import Synchronization
import UniformTypeIdentifiers

final class ScreenRecorder: NSObject, SCStreamOutput, SCStreamDelegate, Sendable {
    struct Options: Sendable { var width: Int, height: Int, sourceRect: CGRect?, fps: Int, showsCursor: Bool, systemAudio: Bool, microphone: Bool, quality: Int }
    private struct State {
        let writer: AVAssetWriter, video: AVAssetWriterInput, audio: AVAssetWriterInput?, microphone: AVAssetWriterInput?
        var started = false, paused = false, offset = CMTime.zero, pauseStart = CMTime.invalid, resumeAt = CMTime.zero, lastAdjustedPTS = CMTime.zero, lastSeenPTS = CMTime.zero
    }
    let url: URL
    @MainActor private var stream: SCStream?
    private let state: Mutex<State>, frameDuration: CMTime, onError: @Sendable (Error) -> Void, queue = DispatchQueue(label: "xcast.capture.recorder")

    private init(url: URL, width w: Int, height h: Int, options o: Options, frameDuration: CMTime, onError: @escaping @Sendable (Error) -> Void) throws {
        self.url = url; self.frameDuration = frameDuration; self.onError = onError
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4), useHEVC = w > 4096 || h > 2304, bppf = [0.06, 0.12, 0.25][max(0, min(2, o.quality))]
        var comp: [String: Any] = [AVVideoAverageBitRateKey: max(Int(Double(w * h) * Double(min(o.fps, 60)) * bppf), 2_000_000), AVVideoExpectedSourceFrameRateKey: o.fps, AVVideoMaxKeyFrameIntervalKey: o.fps * 2]
        if !useHEVC { comp[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: useHEVC ? AVVideoCodecType.hevc : AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h, AVVideoCompressionPropertiesKey: comp,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        ])
        video.expectsMediaDataInRealTime = true; writer.add(video)
        func addAudio(_ ch: Int, _ rate: Int) -> AVAssetWriterInput {
            let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: ch, AVEncoderBitRateKey: rate])
            i.expectsMediaDataInRealTime = true; writer.add(i); return i
        }
        let audio = o.systemAudio ? addAudio(2, 192_000) : nil, mic = o.microphone ? addAudio(1, 96_000) : nil
        guard writer.startWriting() else { throw writer.error ?? CaptureError.failed("Could not start writer") }
        state = Mutex(State(writer: writer, video: video, audio: audio, microphone: mic))
    }

    @MainActor
    static func start(filter: SCContentFilter, options o: Options, url: URL, onError: @escaping @Sendable (Error) -> Void) async throws -> ScreenRecorder {
        let frameDuration = CMTime(value: 1, timescale: CMTimeScale(o.fps)), w = o.width & ~1, h = o.height & ~1, cfg = SCStreamConfiguration()
        cfg.width = w; cfg.height = h; if let r = o.sourceRect { cfg.sourceRect = r }
        cfg.minimumFrameInterval = frameDuration; cfg.showsCursor = o.showsCursor; cfg.queueDepth = 5; cfg.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        cfg.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2; cfg.colorSpaceName = CGColorSpace.sRGB
        cfg.capturesAudio = o.systemAudio; cfg.excludesCurrentProcessAudio = true; cfg.sampleRate = 48000; cfg.channelCount = 2; cfg.captureMicrophone = o.microphone
        try? FileManager.default.removeItem(at: url)
        let rec = try ScreenRecorder(url: url, width: w, height: h, options: o, frameDuration: frameDuration, onError: onError)
        let s = SCStream(filter: filter, configuration: cfg, delegate: rec)
        try s.addStreamOutput(rec, type: .screen, sampleHandlerQueue: rec.queue)
        if o.systemAudio { try s.addStreamOutput(rec, type: .audio, sampleHandlerQueue: rec.queue) }
        if o.microphone { try s.addStreamOutput(rec, type: .microphone, sampleHandlerQueue: rec.queue) }
        rec.stream = s; try await s.startCapture(); return rec
    }

    private static var hostNow: CMTime { CMClockGetTime(CMClockGetHostTimeClock()) }
    func pause() { state.withLock { if !$0.paused { $0.paused = true; $0.pauseStart = Self.hostNow } } }
    func resume() { state.withLock { guard $0.paused else { return }; let now = Self.hostNow; if $0.started, $0.pauseStart.isValid { $0.offset = $0.offset + (now - $0.pauseStart) }; $0.resumeAt = now; $0.paused = false } }

    @MainActor func stop() async throws -> URL { if let s = stream { stream = nil; try? await s.stopCapture() }; try await finishWriter(); return url }
    @MainActor func cancel() async { if let s = stream { stream = nil; try? await s.stopCapture() }; cancelWriter(); try? FileManager.default.removeItem(at: url) }
    private func cancelWriter() { state.withLock { $0.writer.cancelWriting() } }

    private func finishWriter() async throws {
        let frame = frameDuration
        let ready = state.withLock { s -> Bool in
            s.video.markAsFinished(); s.audio?.markAsFinished(); s.microphone?.markAsFinished()
            guard s.started && s.writer.status == .writing else { s.writer.cancelWriting(); return false }
            s.writer.endSession(atSourceTime: CMTimeMaximum(s.lastAdjustedPTS + frame, s.lastSeenPTS)); return true
        }
        guard ready else { throw state.withLock { $0.writer.error } ?? CaptureError.failed("No frames were recorded") }
        await withCheckedContinuation { done in state.withLock { $0.writer.finishWriting { done.resume() } } }
        if let err = state.withLock({ $0.writer.status == .failed ? ($0.writer.error?.localizedDescription ?? "Recording failed") : nil }) { throw CaptureError.failed(err) }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sb.isValid else { return }
        let complete = type != .screen || ((CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first?[.status] as? Int).flatMap(SCFrameStatus.init) == .complete
        state.withLock { s in
            guard s.writer.status == .writing, !s.paused, sb.presentationTimeStamp >= s.resumeAt else { return }
            switch type {
            case .screen:
                let pts = sb.presentationTimeStamp; if s.started { s.lastSeenPTS = CMTimeMaximum(s.lastSeenPTS, pts - s.offset) }
                guard complete else { return }
                if !s.started { s.writer.startSession(atSourceTime: pts); s.started = true }
                guard s.video.isReadyForMoreMediaData, let adj = Self.retimed(sb, offset: s.offset) else { return }
                s.lastAdjustedPTS = adj.presentationTimeStamp; s.lastSeenPTS = CMTimeMaximum(s.lastSeenPTS, s.lastAdjustedPTS); s.video.append(adj)
            case .audio, .microphone:
                guard s.started, let input = type == .audio ? s.audio : s.microphone, input.isReadyForMoreMediaData, let adj = Self.retimed(sb, offset: s.offset) else { return }
                input.append(adj)
            @unknown default: break
            }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) { onError(error) }

    private static func retimed(_ sb: CMSampleBuffer, offset: CMTime) -> CMSampleBuffer? {
        if offset == .zero { return sb }
        var count: CMItemCount = 0; CMSampleBufferGetSampleTimingInfoArray(sb, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count)
        guard count > 0 else { return sb }
        var infos = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: count)
        CMSampleBufferGetSampleTimingInfoArray(sb, entryCount: count, arrayToFill: &infos, entriesNeededOut: &count)
        for i in infos.indices { infos[i].presentationTimeStamp = infos[i].presentationTimeStamp - offset; if infos[i].decodeTimeStamp.isValid { infos[i].decodeTimeStamp = infos[i].decodeTimeStamp - offset } }
        var out: CMSampleBuffer?; CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: sb, sampleTimingEntryCount: count, sampleTimingArray: &infos, sampleBufferOut: &out); return out
    }
}

enum GIFMaker {
    static func convert(video: URL, to out: URL, fps: Int, maxWidth: Int, range: CMTimeRange? = nil) async throws {
        try await Task.detached(priority: .userInitiated) {
            let asset = AVURLAsset(url: video), duration = try await asset.load(.duration)
            guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CaptureError.failed("No video track") }
            let natural = try await track.load(.naturalSize), r = range ?? CMTimeRange(start: .zero, duration: duration)
            let scale = min(1, CGFloat(maxWidth) / max(1, natural.width)), outW = max(1, Int((natural.width * scale).rounded())), outH = max(1, Int((natural.height * scale).rounded()))
            let reader = try AVAssetReader(asset: asset); reader.timeRange = r
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: outW, kCVPixelBufferHeightKey as String: outH])
            output.alwaysCopiesSampleData = false; reader.add(output)
            guard reader.startReading() else { throw reader.error ?? CaptureError.failed("Could not read video") }
            let totalSlots = max(1, Int((r.duration.seconds * Double(fps)).rounded()))
            guard let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.gif.identifier as CFString, totalSlots, nil) else { throw CaptureError.failed("Could not create GIF") }
            CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
            var pending: (image: CGImage, slot: Int)?, emitted = 0
            func emit(_ img: CGImage, slots: Int) {
                let d = Double(max(1, slots)) / Double(fps)
                CGImageDestinationAddImage(dest, img, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: d, kCGImagePropertyGIFUnclampedDelayTime: d]] as CFDictionary); emitted += 1
            }
            while let sb = output.copyNextSampleBuffer() {
                try autoreleasepool {
                    guard let pb = CMSampleBufferGetImageBuffer(sb) else { return }
                    let slot = min(totalSlots - 1, max(0, Int(((CMSampleBufferGetPresentationTimeStamp(sb) - r.start).seconds * Double(fps)).rounded())))
                    if let p = pending, slot <= p.slot { return }
                    if let p = pending { emit(p.image, slots: slot - p.slot) }
                    CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
                    guard let base = CVPixelBufferGetBaseAddress(pb),
                          let src = CGContext(data: base, width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb), bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: sRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                          let img = src.makeImage() else { throw CaptureError.failed("Frame conversion failed") }
                    pending = (img, slot)
                }
            }
            if reader.status == .failed { throw reader.error ?? CaptureError.failed("Could not read video") }
            if let p = pending { emit(p.image, slots: totalSlots - p.slot) }
            guard emitted > 0, CGImageDestinationFinalize(dest), FileManager.default.fileExists(atPath: out.path) else { throw CaptureError.failed("Could not write GIF") }
        }.value
    }
}

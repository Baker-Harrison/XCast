import Foundation
import Vision
import CoreGraphics

enum OCR {
    static func recognize(_ img: CGImage) async -> String {
        let keepBreaks = UserDefaults.standard.bool(forKey: K.ocrKeepLineBreaks)
        let detectQR = UserDefaults.standard.bool(forKey: K.ocrDetectQR)
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                var source = img
                // Upscale small captures for better recognition accuracy
                if img.width < 800, let up = img.resized(to: CGSize(width: img.width * 2, height: img.height * 2)) { source = up }
                let handler = VNImageRequestHandler(cgImage: source, options: [:])
                let text = VNRecognizeTextRequest()
                text.recognitionLevel = .accurate
                text.usesLanguageCorrection = true
                text.automaticallyDetectsLanguage = true
                var requests: [VNRequest] = [text]
                let codes = VNDetectBarcodesRequest()
                if detectQR { requests.append(codes) }
                try? handler.perform(requests)

                let obs = (text.results ?? []).sorted { a, b in
                    let ay = a.boundingBox.midY, by = b.boundingBox.midY
                    if abs(ay - by) > min(a.boundingBox.height, b.boundingBox.height) * 0.5 { return ay > by }
                    return a.boundingBox.minX < b.boundingBox.minX
                }
                // Group into lines by vertical position
                var lines: [[VNRecognizedTextObservation]] = []
                for o in obs {
                    if let last = lines.last?.last, abs(last.boundingBox.midY - o.boundingBox.midY) < o.boundingBox.height * 0.5 {
                        lines[lines.count - 1].append(o)
                    } else {
                        lines.append([o])
                    }
                }
                let strings = lines.map { $0.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ") }
                var result = strings.joined(separator: keepBreaks ? "\n" : " ")
                let payloads = (codes.results ?? []).compactMap { $0.payloadStringValue }
                if !payloads.isEmpty {
                    result = payloads.joined(separator: "\n") + (result.isEmpty ? "" : "\n\n" + result)
                }
                cont.resume(returning: result.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
    }
}

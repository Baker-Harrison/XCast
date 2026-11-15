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

                // Top to bottom (a strict order: a tolerance inside a sort comparator isn't one, and
                // gave lines in a scrambled order), then grouped into lines, each read left to right.
                let obs = (text.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
                var lines: [[VNRecognizedTextObservation]] = []
                for o in obs {
                    if let first = lines.last?.first,
                       abs(first.boundingBox.midY - o.boundingBox.midY) < min(first.boundingBox.height, o.boundingBox.height) * 0.5 {
                        lines[lines.count - 1].append(o)
                    } else {
                        lines.append([o])
                    }
                }
                lines = lines.map { $0.sorted { $0.boundingBox.minX < $1.boundingBox.minX } }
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

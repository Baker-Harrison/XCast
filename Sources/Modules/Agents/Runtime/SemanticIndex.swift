import Foundation
import NaturalLanguage

@MainActor
final class SemanticIndex {
    private lazy var embedding: NLEmbedding? = NLEmbedding.sentenceEmbedding(for: .english)
    private var vectors: [String: (text: String, vector: [Double])] = [:]

    func update(threadID: String, text: String) {
        guard vectors[threadID]?.text != text else { return }
        guard let vector = embedding?.vector(for: text) else {
            vectors[threadID] = nil
            return
        }
        vectors[threadID] = (text, vector)
    }

    func remove(_ threadID: String) {
        vectors[threadID] = nil
    }

    func similarities(to query: String) -> [String: Double] {
        guard query.split(separator: " ").count >= 2, let target = embedding?.vector(for: query) else { return [:] }
        return vectors.mapValues { Self.cosine($0.vector, target) }
    }

    static func cosine(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot = 0.0, left = 0.0, right = 0.0
        for index in a.indices {
            dot += a[index] * b[index]
            left += a[index] * a[index]
            right += b[index] * b[index]
        }
        let denominator = left.squareRoot() * right.squareRoot()
        return denominator == 0 ? 0 : dot / denominator
    }
}

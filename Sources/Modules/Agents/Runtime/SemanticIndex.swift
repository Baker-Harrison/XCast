import Foundation
import NaturalLanguage

@MainActor
final class SemanticIndex {
    private var embedding: NLEmbedding?
    private var attemptedLoad = false
    private var texts: [String: String] = [:]
    private var vectors: [String: [Double]] = [:]

    var isLoaded: Bool { embedding != nil }

    func update(threadID: String, text: String) {
        guard texts[threadID] != text else { return }
        texts[threadID] = text
        vectors[threadID] = nil
    }

    func remove(_ threadID: String) {
        texts[threadID] = nil
        vectors[threadID] = nil
    }

    func releaseMemory() {
        embedding = nil
        attemptedLoad = false
        texts.removeAll()
        vectors.removeAll()
    }

    private func loadedEmbedding() -> NLEmbedding? {
        if !attemptedLoad {
            attemptedLoad = true
            embedding = NLEmbedding.sentenceEmbedding(for: .english)
        }
        return embedding
    }

    func similarities(to query: String) -> [String: Double] {
        guard !texts.isEmpty, query.split(separator: " ").count >= 2,
              let model = loadedEmbedding(),
              let target = model.vector(for: query) else { return [:] }
        var scores: [String: Double] = [:]
        scores.reserveCapacity(texts.count)
        for (id, text) in texts {
            let vector: [Double]
            if let cached = vectors[id] {
                vector = cached
            } else if let computed = model.vector(for: text) {
                vectors[id] = computed
                vector = computed
            } else {
                continue
            }
            scores[id] = Self.cosine(vector, target)
        }
        return scores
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

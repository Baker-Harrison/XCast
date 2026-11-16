import Foundation

struct History: Equatable, Sendable {
    private(set) var values: [Double] = []
    let capacity: Int

    init(capacity: Int = 90) { self.capacity = capacity }

    mutating func append(_ v: Double) {
        values.append(v.isFinite ? v : 0)
        if values.count > capacity { values.removeFirst(values.count - capacity) }
    }

    var last: Double { values.last ?? 0 }
    var peak: Double { values.max() ?? 0 }
    func average(last n: Int) -> Double {
        let s = values.suffix(n)
        return s.isEmpty ? 0 : s.reduce(0, +) / Double(s.count)
    }
}

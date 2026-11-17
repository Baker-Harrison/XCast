import Foundation

enum PercentagePhrase {
    private static let pattern = try? NSRegularExpression(
        pattern: #"^\s*(.+?)\s*%\s*(of|off|on)\s+(.+?)\s*$"#,
        options: [.caseInsensitive]
    )

    static func evaluate(_ input: String) -> Double? {
        guard let pattern,
              let match = pattern.firstMatch(in: input, range: NSRange(input.startIndex..., in: input)),
              let rate = Range(match.range(at: 1), in: input),
              let keyword = Range(match.range(at: 2), in: input),
              let base = Range(match.range(at: 3), in: input),
              let percent = try? Calculator.evaluateExpression(String(input[rate])),
              let amount = try? Calculator.evaluateExpression(String(input[base])) else { return nil }
        let portion = amount * percent / 100
        switch input[keyword].lowercased() {
        case "of": return portion
        case "off": return amount - portion
        default: return amount + portion
        }
    }
}

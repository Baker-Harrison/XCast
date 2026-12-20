import Foundation

public struct Calculation: Equatable {
    public enum Kind: Equatable { case arithmetic, conversion(from: String, to: String) }
    public let input: String, value: Double, kind: Kind
    public var plainValue: String { Calculator.format(value) }
    public var formatted: String { if case .conversion(_, let to) = kind { return "\(plainValue) \(to)" }; return plainValue }
}

public enum CalculatorError: Error, Equatable {
    case empty, unexpectedCharacter(Character), unexpectedToken, unknownIdentifier(String), wrongArgumentCount(String), notAnExpression, notFinite
}

public enum Calculator {
    public static func evaluate(_ input: String) -> Calculation? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.count < 500 else { return nil }
        if let p = percentPhrase(s) { return Calculation(input: s, value: p, kind: .arithmetic) }
        if let c = UnitConverter.convert(s) { return c }
        return (try? evaluateExpression(s, requireOperation: true)).map { Calculation(input: s, value: $0, kind: .arithmetic) }
    }

    public static func evaluateExpression(_ text: String, requireOperation: Bool = false) throws -> Double {
        let tokens = try Lexer.tokenize(text)
        guard !tokens.isEmpty else { throw CalculatorError.empty }
        let parser = Parser(tokens: tokens), value = try parser.parse()
        if requireOperation && !parser.sawOperation { throw CalculatorError.notAnExpression }
        guard value.isFinite else { throw CalculatorError.notFinite }
        return value
    }

    public static func format(_ value: Double) -> String {
        if value == 0 { return "0" }
        let mag = abs(value)
        if mag >= 1e15 || mag < 1e-9 { return String(format: "%.6g", value) }
        var s = String(format: "%.10f", value)
        if s.contains(".") { while s.hasSuffix("0") { s.removeLast() }; if s.hasSuffix(".") { s.removeLast() } }
        return s == "-0" ? "0" : s
    }

    private static func percentPhrase(_ s: String) -> Double? {
        guard let pct = s.firstIndex(of: "%") else { return nil }
        let lhs = s[..<pct].trimmingCharacters(in: .whitespaces), rhs = s[s.index(after: pct)...].trimmingCharacters(in: .whitespaces)
        guard let sp = rhs.firstIndex(where: \.isWhitespace) else { return nil }
        let kw = rhs[..<sp].lowercased(), base = rhs[sp...].trimmingCharacters(in: .whitespaces)
        guard ["of", "off", "on"].contains(kw), let p = try? evaluateExpression(lhs), let a = try? evaluateExpression(base) else { return nil }
        let part = a * p / 100
        return kw == "of" ? part : kw == "off" ? a - part : a + part
    }
}

enum Token: Equatable { case number(Double), ident(String), op(Character), lparen, rparen, comma }

enum Lexer {
    private static let single: [Character: Token] = [
        "+": .op("+"), "-": .op("-"), "−": .op("-"), "–": .op("-"), "×": .op("*"), "·": .op("*"),
        "/": .op("/"), "÷": .op("/"), "^": .op("^"), "%": .op("%"), "!": .op("!"),
        "(": .lparen, "[": .lparen, ")": .rparen, "]": .rparen, ",": .comma
    ]

    static func tokenize(_ text: String) throws -> [Token] {
        var out: [Token] = [], i = 0
        let cs = Array(text), n = cs.count
        while i < n {
            let ch = cs[i]
            if ch.isWhitespace { i += 1; continue }
            if ch.isNumber || (ch == "." && i + 1 < n && cs[i + 1].isNumber) {
                var j = i, lit = "", dot = false
                while j < n, cs[j].isNumber || (cs[j] == "." && !dot) || cs[j] == "_" {
                    if cs[j] == "." { dot = true }; if cs[j] != "_" { lit.append(cs[j]) }; j += 1
                }
                if j < n, cs[j] == "e" || cs[j] == "E" {
                    var k = j + 1, exp = "e", d = ""
                    if k < n, cs[k] == "+" || cs[k] == "-" { exp.append(cs[k]); k += 1 }
                    while k < n, cs[k].isNumber { d.append(cs[k]); k += 1 }
                    if !d.isEmpty { lit += exp + d; j = k }
                }
                guard let v = Double(lit) else { throw CalculatorError.unexpectedCharacter(ch) }
                out.append(.number(v)); i = j
            } else if ch.isLetter || "πτφ".contains(ch) {
                var j = i; while j < n, cs[j].isLetter || cs[j].isNumber || cs[j] == "π" { j += 1 }
                out.append(.ident(String(cs[i..<j]).lowercased())); i = j
            } else if ch == "*" {
                let p = i + 1 < n && cs[i + 1] == "*"; out.append(.op(p ? "^" : "*")); i += p ? 2 : 1
            } else if let tok = single[ch] { out.append(tok); i += 1 }
            else { throw CalculatorError.unexpectedCharacter(ch) }
        }
        return out
    }
}

final class Parser {
    private let tokens: [Token]
    private var pos = 0
    private(set) var sawOperation = false
    init(tokens: [Token]) { self.tokens = tokens }
    private var cur: Token? { pos < tokens.count ? tokens[pos] : nil }
    private func bump() { pos += 1 }

    func parse() throws -> Double {
        let v = try expr(); guard pos == tokens.count else { throw CalculatorError.unexpectedToken }; return v
    }

    private func expr() throws -> Double {
        var v = try term()
        while case .op(let c) = cur, c == "+" || c == "-" {
            bump(); sawOperation = true; let s = pos; var r = try term()
            if pos - s == 2, case .number = tokens[s], tokens[s + 1] == .op("%") { r = v * r }
            v = c == "+" ? v + r : v - r
        }
        return v
    }

    private func term() throws -> Double {
        var v = try unary()
        while let t = cur {
            switch t {
            case .op("*"), .ident("of"): bump(); sawOperation = true; v *= try unary()
            case .op("/"): bump(); sawOperation = true; v /= try unary()
            case .ident("mod"): bump(); sawOperation = true; v = fmod(v, try unary())
            case .lparen, .ident: sawOperation = true; v *= try unary()
            default: return v
            }
        }
        return v
    }

    private func unary() throws -> Double {
        if case .op(let c) = cur, c == "-" || c == "+" { bump(); let v = try unary(); return c == "-" ? -v : v }
        var v = try primary()
        while cur == .op("%") || cur == .op("!") {
            let isPct = cur == .op("%"); bump(); sawOperation = true
            if isPct { v /= 100 } else {
                guard v >= 0, v <= 170, v == v.rounded() else { throw CalculatorError.notFinite }
                v = v < 2 ? 1 : (2...Int(v)).reduce(1.0) { $0 * Double($1) }
            }
        }
        guard cur == .op("^") else { return v }
        bump(); sawOperation = true; return pow(v, try unary())
    }

    private func primary() throws -> Double {
        guard let t = cur else { throw CalculatorError.unexpectedToken }
        switch t {
        case .number(let v): bump(); return v
        case .lparen: bump(); let v = try expr(); guard cur == .rparen else { throw CalculatorError.unexpectedToken }; bump(); return v
        case .ident(let name):
            bump()
            if cur == .lparen {
                bump(); var args: [Double] = []
                if cur != .rparen { args.append(try expr()); while cur == .comma { bump(); args.append(try expr()) } }
                guard cur == .rparen else { throw CalculatorError.unexpectedToken }; bump(); sawOperation = true
                return try call(name, args)
            }
            if let c = Self.constants[name] { return c }
            throw CalculatorError.unknownIdentifier(name)
        default: throw CalculatorError.unexpectedToken
        }
    }

    private static let constants: [String: Double] = ["pi": .pi, "π": .pi, "tau": 2 * .pi, "τ": 2 * .pi, "e": M_E, "phi": (1 + 5.0.squareRoot()) / 2, "φ": (1 + 5.0.squareRoot()) / 2]
    private static let unaryFns: [String: @Sendable (Double) -> Double] = {
        let d = Double.pi / 180
        return ["sqrt": { $0.squareRoot() }, "cbrt": cbrt, "abs": abs, "ln": log, "log2": log2, "exp": exp, "floor": floor, "ceil": ceil,
                "sin": { sin($0 * d) }, "cos": { cos($0 * d) }, "tan": { tan($0 * d) }, "asin": { asin($0) / d }, "acos": { acos($0) / d }, "atan": { atan($0) / d }]
    }()

    private func call(_ name: String, _ a: [Double]) throws -> Double {
        if let fn = Self.unaryFns[name] { guard a.count == 1 else { throw CalculatorError.wrongArgumentCount(name) }; return fn(a[0]) }
        switch (name, a.count) {
        case ("log", 1): return log10(a[0]); case ("log", 2): return log(a[0]) / log(a[1])
        case ("round", 1): return a[0].rounded(); case ("round", 2): let f = pow(10, a[1].rounded()); return (a[0] * f).rounded() / f
        case ("pow", 2): return pow(a[0], a[1]); case ("min", 1...): return a.min() ?? 0; case ("max", 1...): return a.max() ?? 0
        case ("log", _), ("round", _), ("pow", _), ("min", _), ("max", _): throw CalculatorError.wrongArgumentCount(name)
        default: throw CalculatorError.unknownIdentifier(name)
        }
    }
}

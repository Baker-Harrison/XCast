import Foundation

public struct Calculation: Equatable {
    public enum Kind: Equatable {
        case arithmetic
        case conversion(from: String, to: String)
    }

    public let input: String
    public let value: Double
    public let kind: Kind

    public var formatted: String {
        if case .conversion(_, let to) = kind { return "\(plainValue) \(to)" }
        return plainValue
    }

    public var plainValue: String { Calculator.format(value) }
}

public enum Calculator {

    public static func evaluate(_ input: String) -> Calculation? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count < 500 else { return nil }
        if let percentage = PercentagePhrase.evaluate(trimmed) {
            return Calculation(input: trimmed, value: percentage, kind: .arithmetic)
        }
        if let conversion = UnitConverter.convert(trimmed) { return conversion }
        guard let value = try? evaluateExpression(trimmed, requireOperation: true) else { return nil }
        return Calculation(input: trimmed, value: value, kind: .arithmetic)
    }

    public static func evaluateExpression(_ text: String, requireOperation: Bool = false) throws -> Double {
        let tokens = try Lexer.tokenize(text)
        guard !tokens.isEmpty else { throw CalculatorError.empty }
        let parser = Parser(tokens: tokens)
        let value = try parser.parse()
        if requireOperation && !parser.sawOperation { throw CalculatorError.notAnExpression }
        guard value.isFinite else { throw CalculatorError.notFinite }
        return value
    }

    public static func format(_ value: Double) -> String {
        if value == 0 { return "0" }
        let mag = abs(value)
        if mag >= 1e15 || mag < 1e-9 { return String(format: "%.6g", value) }
        var s = String(format: "%.10f", value)
        if s.contains(".") {
            while s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
        }
        return s == "-0" ? "0" : s
    }
}

public enum CalculatorError: Error, Equatable {
    case empty, unexpectedCharacter(Character), unexpectedToken
    case unknownIdentifier(String), wrongArgumentCount(String), notAnExpression, notFinite
}

enum Token: Equatable {
    case number(Double), ident(String), op(Character), lparen, rparen, comma
}

enum Lexer {
    private static let singleTokens: [Character: Token] = [
        "+": .op("+"), "-": .op("-"), "−": .op("-"), "–": .op("-"),
        "×": .op("*"), "·": .op("*"), "/": .op("/"), "÷": .op("/"),
        "^": .op("^"), "%": .op("%"), "!": .op("!"),
        "(": .lparen, "[": .lparen, ")": .rparen, "]": .rparen, ",": .comma
    ]

    static func tokenize(_ text: String) throws -> [Token] {
        var tokens: [Token] = []
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch.isWhitespace { i += 1; continue }

            if ch.isNumber || (ch == "." && i + 1 < chars.count && chars[i + 1].isNumber) {
                var j = i, literal = "", seenDot = false
                while j < chars.count {
                    let cj = chars[j]
                    if cj.isNumber { literal.append(cj) }
                    else if cj == "." && !seenDot { seenDot = true; literal.append(cj) }
                    else if cj != "_" { break }
                    j += 1
                }
                if j < chars.count, chars[j] == "e" || chars[j] == "E" {
                    var k = j + 1, exp = "e"
                    if k < chars.count, chars[k] == "+" || chars[k] == "-" { exp.append(chars[k]); k += 1 }
                    var digits = ""
                    while k < chars.count, chars[k].isNumber { digits.append(chars[k]); k += 1 }
                    if !digits.isEmpty { literal += exp + digits; j = k }
                }
                guard let value = Double(literal) else { throw CalculatorError.unexpectedCharacter(ch) }
                tokens.append(.number(value)); i = j; continue
            }

            if ch.isLetter || ch == "π" || ch == "τ" || ch == "φ" {
                var j = i, name = ""
                while j < chars.count, chars[j].isLetter || chars[j].isNumber || chars[j] == "π" {
                    name.append(chars[j]); j += 1
                }
                tokens.append(.ident(name.lowercased())); i = j; continue
            }

            if ch == "*" {
                if i + 1 < chars.count, chars[i + 1] == "*" { tokens.append(.op("^")); i += 2 }
                else { tokens.append(.op("*")); i += 1 }
            } else if let tok = singleTokens[ch] {
                tokens.append(tok); i += 1
            } else {
                throw CalculatorError.unexpectedCharacter(ch)
            }
        }
        return tokens
    }
}

final class Parser {
    private let tokens: [Token]
    private var pos = 0
    private(set) var sawOperation = false

    init(tokens: [Token]) { self.tokens = tokens }

    func parse() throws -> Double {
        let value = try parseExpression()
        guard pos == tokens.count else { throw CalculatorError.unexpectedToken }
        return value
    }

    private func peek() -> Token? { pos < tokens.count ? tokens[pos] : nil }
    private func advance() { pos += 1 }

    private func parseExpression() throws -> Double {
        var value = try parseTerm()
        while let token = peek(), case .op(let c) = token, c == "+" || c == "-" {
            advance(); sawOperation = true
            let start = pos
            var rhs = try parseTerm()
            if pos - start == 2, case .number = tokens[start], tokens[start + 1] == .op("%") { rhs = value * rhs }
            value = c == "+" ? value + rhs : value - rhs
        }
        return value
    }

    private func parseTerm() throws -> Double {
        var value = try parseUnary()
        while let token = peek() {
            switch token {
            case .op("*"), .ident("of"): advance(); sawOperation = true; value *= try parseUnary()
            case .op("/"): advance(); sawOperation = true; value /= try parseUnary()
            case .ident("mod"): advance(); sawOperation = true; value = fmod(value, try parseUnary())
            case .lparen, .ident: sawOperation = true; value *= try parseUnary()
            default: return value
            }
        }
        return value
    }

    private func parseUnary() throws -> Double {
        if case .op(let c) = peek(), c == "-" || c == "+" {
            advance()
            let v = try parseUnary()
            return c == "-" ? -v : v
        }
        return try parsePower()
    }

    private func parsePower() throws -> Double {
        let base = try parsePostfix()
        guard peek() == .op("^") else { return base }
        advance(); sawOperation = true
        return pow(base, try parseUnary())
    }

    private func parsePostfix() throws -> Double {
        var value = try parsePrimary()
        while let token = peek() {
            if token == .op("%") { advance(); sawOperation = true; value /= 100 }
            else if token == .op("!") { advance(); sawOperation = true; value = try factorial(value) }
            else { break }
        }
        return value
    }

    private func parsePrimary() throws -> Double {
        guard let token = peek() else { throw CalculatorError.unexpectedToken }
        switch token {
        case .number(let v): advance(); return v
        case .lparen:
            advance()
            let v = try parseExpression()
            guard peek() == .rparen else { throw CalculatorError.unexpectedToken }
            advance(); return v
        case .ident(let name):
            advance()
            if peek() == .lparen {
                advance()
                var args: [Double] = []
                if peek() != .rparen {
                    args.append(try parseExpression())
                    while peek() == .comma { advance(); args.append(try parseExpression()) }
                }
                guard peek() == .rparen else { throw CalculatorError.unexpectedToken }
                advance(); sawOperation = true
                return try callFunction(name, args)
            }
            if let constant = Self.constants[name] { return constant }
            throw CalculatorError.unknownIdentifier(name)
        default: throw CalculatorError.unexpectedToken
        }
    }

    static let constants: [String: Double] = [
        "pi": .pi, "π": .pi, "tau": 2 * .pi, "τ": 2 * .pi,
        "e": M_E, "phi": (1 + 5.0.squareRoot()) / 2, "φ": (1 + 5.0.squareRoot()) / 2
    ]

    private static let unaryFunctions: [String: @Sendable (Double) -> Double] = {
        let deg = Double.pi / 180
        return [
            "sqrt": { $0.squareRoot() }, "cbrt": cbrt, "abs": abs,
            "sin": { sin($0 * deg) }, "cos": { cos($0 * deg) }, "tan": { tan($0 * deg) },
            "asin": { asin($0) / deg }, "acos": { acos($0) / deg }, "atan": { atan($0) / deg },
            "ln": log, "log2": log2, "exp": exp, "floor": floor, "ceil": ceil
        ]
    }()

    private func callFunction(_ name: String, _ args: [Double]) throws -> Double {
        if let fn = Self.unaryFunctions[name] {
            guard args.count == 1 else { throw CalculatorError.wrongArgumentCount(name) }
            return fn(args[0])
        }
        switch (name, args.count) {
        case ("log", 1): return log10(args[0])
        case ("log", 2): return log(args[0]) / log(args[1])
        case ("round", 1): return args[0].rounded()
        case ("round", 2): let f = pow(10, args[1].rounded()); return (args[0] * f).rounded() / f
        case ("pow", 2): return pow(args[0], args[1])
        case ("min", 1...): return args.min() ?? 0
        case ("max", 1...): return args.max() ?? 0
        case ("log", _), ("round", _), ("pow", _), ("min", _), ("max", _): throw CalculatorError.wrongArgumentCount(name)
        default: throw CalculatorError.unknownIdentifier(name)
        }
    }

    private func factorial(_ value: Double) throws -> Double {
        guard value >= 0, value <= 170, value == value.rounded() else { throw CalculatorError.notFinite }
        return value < 2 ? 1 : (2...Int(value)).reduce(1.0) { $0 * Double($1) }
    }
}

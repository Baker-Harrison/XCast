import Foundation

/// The result of evaluating something the user typed in the search bar.
public struct Calculation: Equatable {
    public enum Kind: Equatable {
        case arithmetic
        case conversion(from: String, to: String)
    }

    public let input: String
    public let value: Double
    public let kind: Kind

    /// The answer formatted for display, e.g. `"42"`, `"3.2808 ft"`.
    public var formatted: String {
        switch kind {
        case .arithmetic:
            return Calculator.format(value)
        case .conversion(_, let to):
            return "\(Calculator.format(value)) \(to)"
        }
    }

    /// The bare number, suitable for copying.
    public var plainValue: String { Calculator.format(value) }
}

/// Inline calculator: arithmetic expressions, functions, constants, percentages
/// and unit conversions ("10 km to mi", "72 f in c").
public enum Calculator {

    public static func evaluate(_ input: String) -> Calculation? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count < 500 else { return nil }

        if let conversion = UnitConverter.convert(trimmed) {
            return conversion
        }
        guard let value = try? evaluateExpression(trimmed, requireOperation: true) else { return nil }
        return Calculation(input: trimmed, value: value, kind: .arithmetic)
    }

    /// Evaluates an arithmetic expression. When `requireOperation` is true a bare
    /// literal like `42` or `pi` is rejected so the calculator doesn't hijack
    /// normal searches.
    public static func evaluateExpression(_ text: String, requireOperation: Bool = false) throws -> Double {
        let tokens = try Lexer.tokenize(text)
        guard !tokens.isEmpty else { throw CalculatorError.empty }
        let parser = Parser(tokens: tokens)
        let value = try parser.parse()
        if requireOperation && !parser.sawOperation { throw CalculatorError.notAnExpression }
        guard value.isFinite else { throw CalculatorError.notFinite }
        return value
    }

    /// Formats a number with up to 10 decimal places, trimming trailing zeros.
    public static func format(_ value: Double) -> String {
        if value == 0 { return "0" }
        let magnitude = abs(value)
        if magnitude >= 1e15 || magnitude < 1e-9 {
            return String(format: "%.6g", value)
        }
        var s = String(format: "%.10f", value)
        if s.contains(".") {
            while s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
        }
        if s == "-0" { s = "0" }
        return s
    }
}

public enum CalculatorError: Error, Equatable {
    case empty
    case unexpectedCharacter(Character)
    case unexpectedToken
    case unknownIdentifier(String)
    case wrongArgumentCount(String)
    case notAnExpression
    case notFinite
}

// MARK: - Lexer

enum Token: Equatable {
    case number(Double)
    case ident(String)
    case op(Character)
    case lparen
    case rparen
    case comma
}

enum Lexer {
    static func tokenize(_ text: String) throws -> [Token] {
        var tokens: [Token] = []
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch.isWhitespace { i += 1; continue }

            if ch.isNumber || (ch == "." && i + 1 < chars.count && chars[i + 1].isNumber) {
                var j = i
                var literal = ""
                var seenDot = false
                while j < chars.count {
                    let cj = chars[j]
                    if cj.isNumber {
                        literal.append(cj)
                    } else if cj == "." && !seenDot {
                        seenDot = true
                        literal.append(cj)
                    } else if cj == "_" {
                        // allow 1_000_000
                    } else {
                        break
                    }
                    j += 1
                }
                // Scientific notation: 1e5, 2.5E-3
                if j < chars.count, chars[j] == "e" || chars[j] == "E" {
                    var k = j + 1
                    var exponent = "e"
                    if k < chars.count, chars[k] == "+" || chars[k] == "-" {
                        exponent.append(chars[k]); k += 1
                    }
                    var digits = ""
                    while k < chars.count, chars[k].isNumber { digits.append(chars[k]); k += 1 }
                    if !digits.isEmpty {
                        literal += exponent + digits
                        j = k
                    }
                }
                guard let value = Double(literal) else { throw CalculatorError.unexpectedCharacter(ch) }
                tokens.append(.number(value))
                i = j
                continue
            }

            if ch.isLetter || ch == "π" || ch == "τ" || ch == "φ" {
                var j = i
                var name = ""
                while j < chars.count, chars[j].isLetter || chars[j].isNumber || chars[j] == "π" {
                    name.append(chars[j]); j += 1
                }
                tokens.append(.ident(name.lowercased()))
                i = j
                continue
            }

            switch ch {
            case "+": tokens.append(.op("+"))
            case "-", "−", "–": tokens.append(.op("-"))
            case "*", "×", "·":
                if ch == "*", i + 1 < chars.count, chars[i + 1] == "*" {
                    tokens.append(.op("^")); i += 1
                } else {
                    tokens.append(.op("*"))
                }
            case "/", "÷": tokens.append(.op("/"))
            case "^": tokens.append(.op("^"))
            case "%": tokens.append(.op("%"))
            case "!": tokens.append(.op("!"))
            case "(", "[": tokens.append(.lparen)
            case ")", "]": tokens.append(.rparen)
            case ",": tokens.append(.comma)
            default: throw CalculatorError.unexpectedCharacter(ch)
            }
            i += 1
        }
        return tokens
    }
}

// MARK: - Parser

/// Recursive-descent parser.
///
///     expression := term (('+' | '-') term)*
///     term       := unary (('*' | '/' | 'mod' | 'of' | implicit) unary)*
///     unary      := ('-' | '+') unary | power
///     power      := postfix ('^' unary)?
///     postfix    := primary ('%' | '!')*
///     primary    := number | constant | function '(' args ')' | '(' expression ')'
final class Parser {
    private let tokens: [Token]
    private var pos = 0
    private(set) var sawOperation = false

    init(tokens: [Token]) {
        self.tokens = tokens
    }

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
            advance()
            sawOperation = true
            let start = pos
            var rhs = try parseTerm()
            // "100 + 10%" means "100 + 10% of 100".
            if pos - start == 2, case .number = tokens[start], tokens[start + 1] == .op("%") {
                rhs = value * rhs
            }
            value = c == "+" ? value + rhs : value - rhs
        }
        return value
    }

    private func parseTerm() throws -> Double {
        var value = try parseUnary()
        while let token = peek() {
            switch token {
            case .op("*"):
                advance(); sawOperation = true
                let rhs = try parseUnary()
                value *= rhs
            case .op("/"):
                advance(); sawOperation = true
                let rhs = try parseUnary()
                value /= rhs
            case .ident("mod"):
                advance(); sawOperation = true
                let rhs = try parseUnary()
                value = fmod(value, rhs)
            case .ident("of"):
                advance(); sawOperation = true
                let rhs = try parseUnary()
                value *= rhs
            case .lparen, .ident:
                // Implicit multiplication: 2pi, 3(4+1), 2 sqrt(9)
                sawOperation = true
                let rhs = try parseUnary()
                value *= rhs
            default:
                return value
            }
        }
        return value
    }

    private func parseUnary() throws -> Double {
        if let token = peek(), case .op(let c) = token {
            if c == "-" {
                advance()
                let v = try parseUnary()
                return -v
            }
            if c == "+" {
                advance()
                return try parseUnary()
            }
        }
        return try parsePower()
    }

    private func parsePower() throws -> Double {
        let base = try parsePostfix()
        if let token = peek(), token == .op("^") {
            advance()
            sawOperation = true
            let exponent = try parseUnary()
            return pow(base, exponent)
        }
        return base
    }

    private func parsePostfix() throws -> Double {
        var value = try parsePrimary()
        while let token = peek() {
            if token == .op("%") {
                advance(); sawOperation = true
                value /= 100
            } else if token == .op("!") {
                advance(); sawOperation = true
                value = try factorial(value)
            } else {
                break
            }
        }
        return value
    }

    private func parsePrimary() throws -> Double {
        guard let token = peek() else { throw CalculatorError.unexpectedToken }
        switch token {
        case .number(let v):
            advance()
            return v
        case .lparen:
            advance()
            let v = try parseExpression()
            guard peek() == .rparen else { throw CalculatorError.unexpectedToken }
            advance()
            return v
        case .ident(let name):
            advance()
            if peek() == .lparen {
                advance()
                var args: [Double] = []
                if peek() != .rparen {
                    args.append(try parseExpression())
                    while peek() == .comma {
                        advance()
                        args.append(try parseExpression())
                    }
                }
                guard peek() == .rparen else { throw CalculatorError.unexpectedToken }
                advance()
                sawOperation = true
                return try callFunction(name, args)
            }
            if let constant = Parser.constants[name] { return constant }
            throw CalculatorError.unknownIdentifier(name)
        default:
            throw CalculatorError.unexpectedToken
        }
    }

    static let constants: [String: Double] = [
        "pi": Double.pi, "π": Double.pi,
        "tau": 2 * Double.pi, "τ": 2 * Double.pi,
        "e": M_E,
        "phi": (1 + 5.0.squareRoot()) / 2, "φ": (1 + 5.0.squareRoot()) / 2
    ]

    private func callFunction(_ name: String, _ args: [Double]) throws -> Double {
        func one() throws -> Double {
            guard args.count == 1 else { throw CalculatorError.wrongArgumentCount(name) }
            return args[0]
        }
        let deg = Double.pi / 180
        switch name {
        case "sqrt": return try one().squareRoot()
        case "cbrt": return cbrt(try one())
        case "abs": return abs(try one())
        // Trigonometry works in degrees, which is what people usually mean in a launcher.
        case "sin": return sin(try one() * deg)
        case "cos": return cos(try one() * deg)
        case "tan": return tan(try one() * deg)
        case "asin": return asin(try one()) / deg
        case "acos": return acos(try one()) / deg
        case "atan": return atan(try one()) / deg
        case "ln": return log(try one())
        case "log":
            if args.count == 2 { return log(args[0]) / log(args[1]) }
            return log10(try one())
        case "log2": return log2(try one())
        case "exp": return exp(try one())
        case "floor": return floor(try one())
        case "ceil": return ceil(try one())
        case "round":
            if args.count == 2 {
                let factor = pow(10, args[1].rounded())
                return (args[0] * factor).rounded() / factor
            }
            return (try one()).rounded()
        case "min":
            guard let m = args.min() else { throw CalculatorError.wrongArgumentCount(name) }
            return m
        case "max":
            guard let m = args.max() else { throw CalculatorError.wrongArgumentCount(name) }
            return m
        case "pow":
            guard args.count == 2 else { throw CalculatorError.wrongArgumentCount(name) }
            return pow(args[0], args[1])
        default:
            throw CalculatorError.unknownIdentifier(name)
        }
    }

    private func factorial(_ value: Double) throws -> Double {
        guard value >= 0, value <= 170, value == value.rounded() else { throw CalculatorError.notFinite }
        var result = 1.0
        var i = 2.0
        while i <= value { result *= i; i += 1 }
        return result
    }
}

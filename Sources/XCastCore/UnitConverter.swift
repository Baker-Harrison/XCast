import Foundation

public enum UnitConverter {

    public enum Category: String, CaseIterable, Sendable {
        case length, mass, volume, time, data, speed, area, temperature
    }

    struct UnitDefinition: Sendable {
        let symbol: String
        let category: Category
        let factor: Double
    }

    public static func convert(_ input: String) -> Calculation? {
        let text = input.lowercased().trimmingCharacters(in: .whitespaces)
        guard let (lhs, rhs) = split(text),
              let (amount, fromName) = parseQuantity(lhs),
              let from = unit(named: fromName),
              let to = unit(named: rhs.trimmingCharacters(in: .whitespaces)),
              from.category == to.category else { return nil }
        let value = from.category == .temperature
            ? convertTemperature(amount, from: from.symbol, to: to.symbol)
            : amount * from.factor / to.factor
        guard value.isFinite else { return nil }
        return Calculation(input: input, value: value, kind: .conversion(from: from.symbol, to: to.symbol))
    }

    static func split(_ text: String) -> (String, String)? {
        for sep in [" to ", " -> ", " => ", " = ", " as ", " in "] {
            guard let range = text.range(of: sep, options: .backwards) else { continue }
            let lhs = text[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            let rhs = text[range.upperBound...].trimmingCharacters(in: .whitespaces)
            if !lhs.isEmpty && !rhs.isEmpty { return (lhs, rhs) }
        }
        return nil
    }

    static func parseQuantity(_ text: String) -> (Double, String)? {
        var numberPart = ""
        var index = text.startIndex
        while index < text.endIndex {
            let ch = text[index]
            guard ch.isNumber || ch == "." || ch == "," || ((ch == "-" || ch == "+") && numberPart.isEmpty) else { break }
            numberPart.append(ch)
            index = text.index(after: index)
        }
        let unitPart = text[index...].trimmingCharacters(in: .whitespaces)
        guard let amount = Double(numberPart.replacingOccurrences(of: ",", with: "")), !unitPart.isEmpty else { return nil }
        return (amount, unitPart)
    }

    static func unit(named name: String) -> UnitDefinition? {
        table[name.lowercased().replacingOccurrences(of: "²", with: "2").replacingOccurrences(of: "³", with: "3").trimmingCharacters(in: .whitespaces)]
    }

    static func convertTemperature(_ value: Double, from: String, to: String) -> Double {
        let c = from == "°F" ? (value - 32) * 5 / 9 : (from == "K" ? value - 273.15 : value)
        return to == "°F" ? c * 9 / 5 + 32 : (to == "K" ? c + 273.15 : c)
    }

    private static let table: [String: UnitDefinition] = {
        let entries: [(Category, Double, String, [String], [String])] = [
            (.length, 1e-9, "nm", ["nanometer"], []),
            (.length, 1e-6, "µm", ["micrometer", "micron"], ["um"]),
            (.length, 0.001, "mm", ["millimeter"], []),
            (.length, 0.01, "cm", ["centimeter"], []),
            (.length, 1, "m", ["meter"], []),
            (.length, 1000, "km", ["kilometer"], []),
            (.length, 0.0254, "in", [], ["inch", "inches", "\""]),
            (.length, 0.3048, "ft", [], ["foot", "feet", "'"]),
            (.length, 0.9144, "yd", ["yard"], []),
            (.length, 1609.344, "mi", ["mile"], []),
            (.length, 1852, "nmi", ["nautical mile"], []),
            (.mass, 1e-6, "mg", ["milligram"], []),
            (.mass, 0.001, "g", ["gram"], ["gr"]),
            (.mass, 1, "kg", ["kilogram", "kilo"], ["kgs"]),
            (.mass, 1000, "t", ["tonne", "metric ton"], []),
            (.mass, 0.028349523125, "oz", ["ounce"], []),
            (.mass, 0.45359237, "lb", ["pound"], ["lbs"]),
            (.mass, 6.35029318, "st", ["stone"], []),
            (.volume, 0.001, "ml", ["milliliter"], []),
            (.volume, 0.01, "cl", ["centiliter"], []),
            (.volume, 0.1, "dl", ["deciliter"], []),
            (.volume, 1, "l", ["liter"], []),
            (.volume, 1000, "m3", ["cubic meter"], []),
            (.volume, 0.00492892159375, "tsp", ["teaspoon"], []),
            (.volume, 0.01478676478125, "tbsp", ["tablespoon"], []),
            (.volume, 0.0295735295625, "fl oz", ["fluid ounce"], ["floz"]),
            (.volume, 0.2365882365, "cup", ["cup"], []),
            (.volume, 0.473176473, "pt", ["pint"], []),
            (.volume, 0.946352946, "qt", ["quart"], []),
            (.volume, 3.785411784, "gal", ["gallon"], []),
            (.time, 0.001, "ms", ["millisecond"], []),
            (.time, 1, "s", ["second"], ["sec", "secs"]),
            (.time, 60, "min", ["minute"], ["mins"]),
            (.time, 3600, "h", ["hour"], ["hr", "hrs"]),
            (.time, 86400, "d", ["day"], []),
            (.time, 604800, "wk", ["week"], []),
            (.time, 2629800, "mo", ["month"], []),
            (.time, 31557600, "yr", ["year"], ["y"]),
            (.data, 0.125, "bit", ["bit"], []),
            (.data, 1, "B", ["byte"], []),
            (.data, 1e3, "KB", ["kilobyte"], []),
            (.data, 1e6, "MB", ["megabyte"], []),
            (.data, 1e9, "GB", ["gigabyte"], []),
            (.data, 1e12, "TB", ["terabyte"], []),
            (.data, 1e15, "PB", ["petabyte"], []),
            (.data, 1024, "KiB", ["kibibyte"], []),
            (.data, 1_048_576, "MiB", ["mebibyte"], []),
            (.data, 1_073_741_824, "GiB", ["gibibyte"], []),
            (.data, 1_099_511_627_776, "TiB", ["tebibyte"], []),
            (.speed, 1, "m/s", [], ["mps", "meters per second", "metres per second"]),
            (.speed, 1000.0 / 3600.0, "km/h", [], ["kmh", "kph", "kmph", "kilometers per hour", "kilometres per hour"]),
            (.speed, 0.44704, "mph", [], ["miles per hour"]),
            (.speed, 1852.0 / 3600.0, "kn", ["knot"], ["kt"]),
            (.speed, 0.3048, "ft/s", [], ["fps", "feet per second"]),
            (.area, 1e-6, "mm2", ["square millimeter"], ["sq mm"]),
            (.area, 1e-4, "cm2", ["square centimeter"], ["sq cm"]),
            (.area, 1, "m2", ["square meter"], ["sqm", "sq m"]),
            (.area, 1e6, "km2", ["square kilometer"], ["sq km"]),
            (.area, 0.00064516, "in2", [], ["sq in", "square inch", "square inches"]),
            (.area, 0.09290304, "ft2", [], ["sqft", "sq ft", "square foot", "square feet"]),
            (.area, 0.83612736, "yd2", ["square yard"], ["sq yd"]),
            (.area, 2_589_988.110336, "mi2", ["square mile"], ["sq mi"]),
            (.area, 4046.8564224, "ac", ["acre"], []),
            (.area, 10000, "ha", ["hectare"], []),
            (.temperature, 1, "°C", [], ["c", "celsius", "degc", "deg c", "centigrade"]),
            (.temperature, 1, "°F", [], ["f", "fahrenheit", "degf", "deg f"]),
            (.temperature, 1, "K", ["kelvin"], []),
        ]
        var t: [String: UnitDefinition] = [:]
        for (cat, factor, sym, bases, extra) in entries {
            let def = UnitDefinition(symbol: sym, category: cat, factor: factor)
            t[sym.lowercased()] = def
            for b in bases {
                t[b] = def; t[b + "s"] = def
                if b.hasSuffix("meter") || b.hasSuffix("liter") {
                    let uk = String(b.dropLast(2)) + "re"
                    t[uk] = def; t[uk + "s"] = def
                }
            }
            for e in extra { t[e] = def }
        }
        return t
    }()
}

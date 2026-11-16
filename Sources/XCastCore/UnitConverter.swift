import Foundation

/// Converts between common units: "10 km to mi", "5'10\" in cm" is not supported,
/// but "180 cm in ft", "72 f to c", "3 cups in ml", "1.5 gb to mib" are.
public enum UnitConverter {

    public enum Category: String, CaseIterable, Sendable {
        case length, mass, volume, time, data, speed, area, temperature
    }

    struct UnitDefinition: Sendable {
        let symbol: String
        let category: Category
        /// Multiplier to the category's base unit (unused for temperature).
        let factor: Double
    }

    /// Converts phrases of the form `<number> <unit> (to|in|as|=|->) <unit>`.
    public static func convert(_ input: String) -> Calculation? {
        let text = input.lowercased().trimmingCharacters(in: .whitespaces)
        guard let (lhs, rhs) = split(text) else { return nil }
        guard let (amount, fromName) = parseQuantity(lhs) else { return nil }
        let toName = rhs.trimmingCharacters(in: .whitespaces)
        guard let from = unit(named: fromName), let to = unit(named: toName),
              from.category == to.category else { return nil }

        let value: Double
        if from.category == .temperature {
            value = convertTemperature(amount, from: from.symbol, to: to.symbol)
        } else {
            value = amount * from.factor / to.factor
        }
        guard value.isFinite else { return nil }
        return Calculation(input: input, value: value, kind: .conversion(from: from.symbol, to: to.symbol))
    }

    static func split(_ text: String) -> (String, String)? {
        for separator in [" to ", " -> ", " => ", " = ", " as ", " in "] {
            if let range = text.range(of: separator, options: .backwards) {
                let lhs = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let rhs = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !lhs.isEmpty && !rhs.isEmpty { return (lhs, rhs) }
            }
        }
        return nil
    }

    static func parseQuantity(_ text: String) -> (Double, String)? {
        var numberPart = ""
        var index = text.startIndex
        while index < text.endIndex {
            let ch = text[index]
            if ch.isNumber || ch == "." || ch == "," || ((ch == "-" || ch == "+") && numberPart.isEmpty) {
                numberPart.append(ch)
                index = text.index(after: index)
            } else {
                break
            }
        }
        let unitPart = text[index...].trimmingCharacters(in: .whitespaces)
        let cleaned = numberPart.replacingOccurrences(of: ",", with: "")
        guard let amount = Double(cleaned), !unitPart.isEmpty else { return nil }
        return (amount, unitPart)
    }

    static func unit(named name: String) -> UnitDefinition? {
        let key = name.lowercased()
            .replacingOccurrences(of: "²", with: "2")
            .replacingOccurrences(of: "³", with: "3")
            .trimmingCharacters(in: .whitespaces)
        return table[key]
    }

    static func convertTemperature(_ value: Double, from: String, to: String) -> Double {
        let celsius: Double
        switch from {
        case "°F": celsius = (value - 32) * 5 / 9
        case "K": celsius = value - 273.15
        default: celsius = value
        }
        switch to {
        case "°F": return celsius * 9 / 5 + 32
        case "K": return celsius + 273.15
        default: return celsius
        }
    }

    /// All units the converter knows, for documentation and tests.
    public static var knownUnitNames: [String] { Array(table.keys).sorted() }

    private static let table: [String: UnitDefinition] = {
        var t: [String: UnitDefinition] = [:]
        func add(_ category: Category, _ factor: Double, _ symbol: String, _ aliases: [String]) {
            let def = UnitDefinition(symbol: symbol, category: category, factor: factor)
            t[symbol.lowercased()] = def
            for alias in aliases { t[alias] = def }
        }

        // Length (base: metre)
        add(.length, 1e-9, "nm", ["nanometer", "nanometers", "nanometre", "nanometres"])
        add(.length, 1e-6, "µm", ["um", "micrometer", "micrometers", "micron", "microns"])
        add(.length, 0.001, "mm", ["millimeter", "millimeters", "millimetre", "millimetres"])
        add(.length, 0.01, "cm", ["centimeter", "centimeters", "centimetre", "centimetres"])
        add(.length, 1, "m", ["meter", "meters", "metre", "metres"])
        add(.length, 1000, "km", ["kilometer", "kilometers", "kilometre", "kilometres"])
        add(.length, 0.0254, "in", ["inch", "inches", "\""])
        add(.length, 0.3048, "ft", ["foot", "feet", "'"])
        add(.length, 0.9144, "yd", ["yard", "yards"])
        add(.length, 1609.344, "mi", ["mile", "miles"])
        add(.length, 1852, "nmi", ["nautical mile", "nautical miles"])

        // Mass (base: kilogram)
        add(.mass, 1e-6, "mg", ["milligram", "milligrams"])
        add(.mass, 0.001, "g", ["gram", "grams", "gr"])
        add(.mass, 1, "kg", ["kilogram", "kilograms", "kilo", "kilos", "kgs"])
        add(.mass, 1000, "t", ["tonne", "tonnes", "metric ton", "metric tons"])
        add(.mass, 0.028349523125, "oz", ["ounce", "ounces"])
        add(.mass, 0.45359237, "lb", ["lbs", "pound", "pounds"])
        add(.mass, 6.35029318, "st", ["stone", "stones"])

        // Volume (base: litre)
        add(.volume, 0.001, "ml", ["milliliter", "milliliters", "millilitre", "millilitres"])
        add(.volume, 0.01, "cl", ["centiliter", "centiliters", "centilitre", "centilitres"])
        add(.volume, 0.1, "dl", ["deciliter", "deciliters", "decilitre", "decilitres"])
        add(.volume, 1, "l", ["liter", "liters", "litre", "litres"])
        add(.volume, 1000, "m3", ["cubic meter", "cubic meters", "cubic metre", "cubic metres"])
        add(.volume, 0.00492892159375, "tsp", ["teaspoon", "teaspoons"])
        add(.volume, 0.01478676478125, "tbsp", ["tablespoon", "tablespoons"])
        add(.volume, 0.0295735295625, "fl oz", ["floz", "fluid ounce", "fluid ounces"])
        add(.volume, 0.2365882365, "cup", ["cups"])
        add(.volume, 0.473176473, "pt", ["pint", "pints"])
        add(.volume, 0.946352946, "qt", ["quart", "quarts"])
        add(.volume, 3.785411784, "gal", ["gallon", "gallons"])

        // Time (base: second)
        add(.time, 0.001, "ms", ["millisecond", "milliseconds"])
        add(.time, 1, "s", ["sec", "secs", "second", "seconds"])
        add(.time, 60, "min", ["mins", "minute", "minutes"])
        add(.time, 3600, "h", ["hr", "hrs", "hour", "hours"])
        add(.time, 86400, "d", ["day", "days"])
        add(.time, 604800, "wk", ["week", "weeks"])
        add(.time, 2629800, "mo", ["month", "months"])
        add(.time, 31557600, "yr", ["y", "year", "years"])

        // Digital storage (base: byte)
        add(.data, 0.125, "bit", ["bits"])
        add(.data, 1, "B", ["byte", "bytes"])
        add(.data, 1e3, "KB", ["kilobyte", "kilobytes"])
        add(.data, 1e6, "MB", ["megabyte", "megabytes"])
        add(.data, 1e9, "GB", ["gigabyte", "gigabytes"])
        add(.data, 1e12, "TB", ["terabyte", "terabytes"])
        add(.data, 1e15, "PB", ["petabyte", "petabytes"])
        add(.data, 1024, "KiB", ["kibibyte", "kibibytes"])
        add(.data, 1_048_576, "MiB", ["mebibyte", "mebibytes"])
        add(.data, 1_073_741_824, "GiB", ["gibibyte", "gibibytes"])
        add(.data, 1_099_511_627_776, "TiB", ["tebibyte", "tebibytes"])

        // Speed (base: metres per second)
        add(.speed, 1, "m/s", ["mps", "meters per second", "metres per second"])
        add(.speed, 1000.0 / 3600.0, "km/h", ["kmh", "kph", "kmph", "kilometers per hour", "kilometres per hour"])
        add(.speed, 0.44704, "mph", ["miles per hour"])
        add(.speed, 1852.0 / 3600.0, "kn", ["knot", "knots", "kt"])
        add(.speed, 0.3048, "ft/s", ["fps", "feet per second"])

        // Area (base: square metre)
        add(.area, 1e-6, "mm2", ["square millimeter", "square millimeters", "sq mm"])
        add(.area, 1e-4, "cm2", ["square centimeter", "square centimeters", "sq cm"])
        add(.area, 1, "m2", ["sqm", "sq m", "square meter", "square meters", "square metre", "square metres"])
        add(.area, 1e6, "km2", ["sq km", "square kilometer", "square kilometers"])
        add(.area, 0.00064516, "in2", ["sq in", "square inch", "square inches"])
        add(.area, 0.09290304, "ft2", ["sqft", "sq ft", "square foot", "square feet"])
        add(.area, 0.83612736, "yd2", ["sq yd", "square yard", "square yards"])
        add(.area, 2_589_988.110336, "mi2", ["sq mi", "square mile", "square miles"])
        add(.area, 4046.8564224, "ac", ["acre", "acres"])
        add(.area, 10000, "ha", ["hectare", "hectares"])

        // Temperature (handled specially)
        add(.temperature, 1, "°C", ["c", "celsius", "degc", "deg c", "centigrade"])
        add(.temperature, 1, "°F", ["f", "fahrenheit", "degf", "deg f"])
        add(.temperature, 1, "K", ["kelvin", "kelvins"])
        return t
    }()
}

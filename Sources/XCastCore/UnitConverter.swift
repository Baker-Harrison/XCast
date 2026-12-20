import Foundation

public enum UnitConverter {
    public enum Category: String, CaseIterable, Sendable { case length, mass, volume, time, data, speed, area, temperature }
    private struct UnitDef: Sendable { let symbol: String, category: Category, factor: Double }

    public static func convert(_ input: String) -> Calculation? {
        let text = input.lowercased().trimmingCharacters(in: .whitespaces)
        var splitPair: (String, String)?
        for sep in [" to ", " -> ", " => ", " = ", " as ", " in "] {
            guard let r = text.range(of: sep, options: .backwards) else { continue }
            let l = text[..<r.lowerBound].trimmingCharacters(in: .whitespaces), rv = text[r.upperBound...].trimmingCharacters(in: .whitespaces)
            if !l.isEmpty && !rv.isEmpty { splitPair = (l, rv); break }
        }
        guard let (lhs, rhs) = splitPair else { return nil }
        var num = "", i = lhs.startIndex
        while i < lhs.endIndex {
            let ch = lhs[i]
            guard ch.isNumber || ch == "." || ch == "," || ((ch == "-" || ch == "+") && num.isEmpty) else { break }
            num.append(ch); i = lhs.index(after: i)
        }
        let fromName = lhs[i...].trimmingCharacters(in: .whitespaces)
        func lookup(_ name: String) -> UnitDef? {
            table[name.lowercased().replacingOccurrences(of: "²", with: "2").replacingOccurrences(of: "³", with: "3").trimmingCharacters(in: .whitespaces)]
        }
        guard let amount = Double(num.replacingOccurrences(of: ",", with: "")), !fromName.isEmpty,
              let from = lookup(fromName), let to = lookup(rhs), from.category == to.category else { return nil }
        let value: Double
        if from.category == .temperature {
            let c = from.symbol == "°F" ? (amount - 32) * 5 / 9 : (from.symbol == "K" ? amount - 273.15 : amount)
            value = to.symbol == "°F" ? c * 9 / 5 + 32 : (to.symbol == "K" ? c + 273.15 : c)
        } else { value = amount * from.factor / to.factor }
        guard value.isFinite else { return nil }
        return Calculation(input: input, value: value, kind: .conversion(from: from.symbol, to: to.symbol))
    }

    private static let table: [String: UnitDef] = {
        let specs: [(Category, String)] = [
            (.length, "1e-9:nm|nanometer;1e-6:µm|micrometer,micron|um;0.001:mm|millimeter;0.01:cm|centimeter;1:m|meter;1000:km|kilometer;0.0254:in||inch,inches,\";0.3048:ft||foot,feet,';0.9144:yd|yard;1609.344:mi|mile;1852:nmi|nautical mile"),
            (.mass, "1e-6:mg|milligram;0.001:g|gram|gr;1:kg|kilogram,kilo|kgs;1000:t|tonne,metric ton;0.028349523125:oz|ounce;0.45359237:lb|pound|lbs;6.35029318:st|stone"),
            (.volume, "0.001:ml|milliliter;0.01:cl|centiliter;0.1:dl|deciliter;1:l|liter;1000:m3|cubic meter;0.00492892159375:tsp|teaspoon;0.01478676478125:tbsp|tablespoon;0.0295735295625:fl oz|fluid ounce|floz;0.2365882365:cup|cup;0.473176473:pt|pint;0.946352946:qt|quart;3.785411784:gal|gallon"),
            (.time, "0.001:ms|millisecond;1:s|second|sec,secs;60:min|minute|mins;3600:h|hour|hr,hrs;86400:d|day;604800:wk|week;2629800:mo|month;31557600:yr|year|y"),
            (.data, "0.125:bit|bit;1:B|byte;1e3:KB|kilobyte;1e6:MB|megabyte;1e9:GB|gigabyte;1e12:TB|terabyte;1e15:PB|petabyte;1024:KiB|kibibyte;1048576:MiB|mebibyte;1073741824:GiB|gibibyte;1099511627776:TiB|tebibyte"),
            (.speed, "1:m/s||mps,meters per second,metres per second;1000/3600:km/h||kmh,kph,kmph,kilometers per hour,kilometres per hour;0.44704:mph||miles per hour;1852/3600:kn|knot|kt;0.3048:ft/s||fps,feet per second"),
            (.area, "1e-6:mm2|square millimeter|sq mm;1e-4:cm2|square centimeter|sq cm;1:m2|square meter|sqm,sq m;1e6:km2|square kilometer|sq km;0.00064516:in2||sq in,square inch,square inches;0.09290304:ft2||sqft,sq ft,square foot,square feet;0.83612736:yd2|square yard|sq yd;2589988.110336:mi2|square mile|sq mi;4046.8564224:ac|acre;10000:ha|hectare"),
            (.temperature, "1:°C||c,celsius,degc,deg c,centigrade;1:°F||f,fahrenheit,degf,deg f;1:K|kelvin"),
        ]
        var t: [String: UnitDef] = [:]
        for (cat, spec) in specs {
            for entry in spec.split(separator: ";") {
                guard let colon = entry.firstIndex(of: ":") else { continue }
                let nums = entry[..<colon].split(separator: "/").compactMap { Double($0) }
                guard let first = nums.first else { continue }
                let parts = entry[entry.index(after: colon)...].split(separator: "|", omittingEmptySubsequences: false)
                let sym = String(parts[0]), def = UnitDef(symbol: sym, category: cat, factor: nums.count == 2 ? first / nums[1] : first)
                t[sym.lowercased()] = def
                if parts.count > 1 {
                    for b in parts[1].split(separator: ",").map(String.init) {
                        t[b] = def; t[b + "s"] = def
                        if b.hasSuffix("meter") || b.hasSuffix("liter") { let uk = String(b.dropLast(2)) + "re"; t[uk] = def; t[uk + "s"] = def }
                    }
                }
                if parts.count > 2 { for e in parts[2].split(separator: ",") { t[String(e)] = def } }
            }
        }
        return t
    }()
}

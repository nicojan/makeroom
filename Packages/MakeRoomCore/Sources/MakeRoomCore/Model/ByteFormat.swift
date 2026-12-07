import Foundation

public enum ByteFormat {
    /// Joins number and unit (a no-break space), so a large text size never puts "MB" on a line of its own.
    public static let space = "\u{00A0}"

    /// Decimal units (1 GB = 1e9 bytes). Below 1 MB shows whole KB; above, one decimal.
    /// The unit is chosen from the rounded value, so "1000 KB" and "1000.0 MB" never appear.
    public static func string(_ bytes: Int64, locale: Locale = .current) -> String {
        let bytes = max(bytes, 0)
        let kb = roundedQuotient(bytes, 1_000)
        if kb < 1_000 {
            return "\(number(Double(kb), digits: 0, locale: locale))\(space)KB"
        }
        let units: [(unit: String, size: Int64)] = [("MB", 1_000_000), ("GB", 1_000_000_000), ("TB", 1_000_000_000_000)]
        for (index, tier) in units.enumerated() {
            let tenths = roundedQuotient(bytes, tier.size / 10)
            if tenths < 10_000 || index == units.count - 1 {
                return "\(number(Double(tenths) / 10, digits: 1, locale: locale))\(space)\(tier.unit)"
            }
        }
        return ""  // unreachable: the last tier always returns
    }

    /// Integer division rounding half up, without overflow for any Int64 input.
    private static func roundedQuotient(_ value: Int64, _ divisor: Int64) -> Int64 {
        (value / divisor) + ((value % divisor) * 2 >= divisor ? 1 : 0)
    }

    private static func number(_ v: Double, digits: Int, locale: Locale) -> String {
        v.formatted(.number.precision(.fractionLength(digits)).grouping(.never).locale(locale))
    }
}

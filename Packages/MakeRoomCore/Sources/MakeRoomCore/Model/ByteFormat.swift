import Foundation

public enum ByteFormat {
    private static let megabyte: Int64 = 1_000_000

    /// Decimal units (1 GB = 1e9 bytes). Below 1 MB shows whole KB; above, one decimal.
    public static func string(_ bytes: Int64, locale: Locale = .current) -> String {
        let value = Double(max(bytes, 0))
        if bytes < megabyte {
            return "\(number(value / 1e3, digits: 0, locale: locale)) KB"
        }
        let units: [(unit: String, size: Double)] = [("TB", 1e12), ("GB", 1e9), ("MB", 1e6)]
        let match = units.first { value >= $0.size } ?? units[units.count - 1]
        return "\(number(value / match.size, digits: 1, locale: locale)) \(match.unit)"
    }

    private static func number(_ v: Double, digits: Int, locale: Locale) -> String {
        v.formatted(.number.precision(.fractionLength(digits)).grouping(.never).locale(locale))
    }
}

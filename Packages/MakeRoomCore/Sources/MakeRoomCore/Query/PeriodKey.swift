import Foundation

/// A calendar year, or a month within one. Orders oldest first; a year sorts before its months.
public struct PeriodKey: Codable, Hashable, Comparable, Sendable {
    public let year: Int
    public let month: Int?

    public init(year: Int, month: Int?) {
        self.year = year
        self.month = month
    }

    public static func < (lhs: PeriodKey, rhs: PeriodKey) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        return (lhs.month ?? 0) < (rhs.month ?? 0)
    }
}

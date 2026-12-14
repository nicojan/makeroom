import Foundation

/// Size milestones for the delete list: 100 MB to 900 MB in 100 MB steps, then every whole GB (decimal units).
public enum DeleteMilestone {
    private static let step: Int64 = 100_000_000
    private static let gigabyte: Int64 = 1_000_000_000

    /// The highest milestone `m` with `old < m <= new`, or nil when the list did not grow across one.
    public static func crossed(from old: Int64, to new: Int64) -> Int64? {
        guard new > old, new >= step else { return nil }
        let highest = new >= gigabyte ? new / gigabyte * gigabyte : new / step * step
        return highest > old ? highest : nil
    }
}

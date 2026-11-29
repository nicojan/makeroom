import Foundation

public struct ItemSection: Hashable, Sendable {
    public let period: PeriodKey?
    public let items: [LibraryItem]
    public let tally: Tally

    public init(period: PeriodKey?, items: [LibraryItem]) {
        self.period = period
        self.items = items
        self.tally = items.reduce(Tally.zero) { $0.adding($1) }
    }
}

public struct QueryResult: Sendable {
    public let sections: [ItemSection]
    public let total: Tally
    /// All items in display order.
    public let items: [LibraryItem]
    /// `prefix[i]` is the tally of the first `i + 1` items.
    private let prefix: [Tally]

    public init(sections: [ItemSection]) {
        let flat = sections.flatMap(\.items)
        var running = Tally.zero
        var sums: [Tally] = []
        sums.reserveCapacity(flat.count)
        for item in flat {
            running = running.adding(item)
            sums.append(running)
        }
        self.sections = sections
        self.items = flat
        self.prefix = sums
        self.total = running
    }

    /// Tally of items `0...index`. Below zero is empty; past the end is the whole result.
    public func runningTotal(through index: Int) -> Tally {
        guard index >= 0, !prefix.isEmpty else { return .zero }
        return prefix[min(index, prefix.count - 1)]
    }
}

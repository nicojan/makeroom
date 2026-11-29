import Foundation

public enum WinKind: Hashable, Sendable {
    case largest(count: Int), videosOver(bytes: Int64), longVideos(minutes: Int)
    case screenRecordings, heaviestMonth(PeriodKey), shortcut(SavedShortcut)
}

public enum WinAction: Hashable, Sendable { case show(ItemQuery), oneByOne(DeckKind) }

public struct WinRow: Hashable, Identifiable, Sendable {
    public let kind: WinKind
    public let tally: Tally
    public let action: WinAction
    public var id: WinKind { kind }

    public init(kind: WinKind, tally: Tally, action: WinAction) {
        self.kind = kind
        self.tally = tally
        self.action = action
    }
}

public enum BiggestWins {
    static let largestCount = 100
    static let minimumLibrarySize = 10
    static let byteThresholds: [Int64] = [1_000_000_000, 500_000_000, 200_000_000, 100_000_000]
    static let minimumVideos = 5
    static let longVideoMinutes = [10, 5, 1]
    static let minimumLongVideos = 3

    /// Every query-backed row's tally comes from the query its action carries, applied over the items the
    /// person's storage counts. Home therefore always matches the list it opens, on-list items included.
    private struct Context {
        let eligible: [LibraryItem]
        let decisions: DecisionStore
        let role: SharedRole?
        let now: Date
        let calendar: Calendar

        /// A participant's storage holds only their own library, so every query is limited to it.
        /// A query that asks for the shared library alone has nothing to show.
        func scoped(_ query: ItemQuery) -> ItemQuery? {
            guard role == .participant else { return query }
            guard query.library != .shared else { return nil }
            var copy = query
            copy.library = .personal
            return copy
        }

        func tally(_ query: ItemQuery) -> Tally {
            query.apply(eligible, decisions: decisions, now: now, calendar: calendar).total
        }

        func row(_ kind: WinKind, _ query: ItemQuery) -> WinRow? {
            scoped(query).map { WinRow(kind: kind, tally: tally($0), action: .show($0)) }
        }

        /// Visible, sized, not-kept items: what the default "biggest" list contains.
        var biggest: [LibraryItem] {
            eligible.filter { item in
                if item.isHidden || !item.sizeKnown { return false }
                if case .kept? = decisions.decision(for: item.id) { return false }
                return true
            }
        }
    }

    public static func rows(
        items: [LibraryItem], decisions: DecisionStore, role: SharedRole?, shortcuts: [SavedShortcut],
        now: Date, calendar: Calendar
    ) -> [WinRow] {
        let context = Context(
            eligible: items.filter { Counting.counts($0.scope, role: role) },
            decisions: decisions, role: role, now: now, calendar: calendar
        )
        let rows = [
            largest(context), videosOver(context), longVideos(context), screenRecordings(context),
            heaviestMonth(context.biggest, calendar: calendar),
        ].compactMap { $0 }
        let shortcutRows = shortcuts.compactMap { context.row(.shortcut($0), $0.query) }
        return (rows + shortcutRows).filter { $0.tally.count > 0 }
    }

    // MARK: Rows

    private static func largest(_ context: Context) -> WinRow? {
        let pool = context.biggest
        let count = min(largestCount, pool.count)
        var base = ItemQuery()
        base.sort = .sizeDesc
        base.limit = count
        guard pool.count >= minimumLibrarySize, let query = context.scoped(base) else { return nil }
        let top = pool
            .sorted { $0.primaryBytes != $1.primaryBytes ? $0.primaryBytes > $1.primaryBytes : $0.id < $1.id }
            .prefix(count)
        let tally = top.reduce(Tally.zero) { $0.adding($1) }
        return WinRow(kind: .largest(count: count), tally: tally, action: .show(query))
    }

    private static func videosOver(_ context: Context) -> WinRow? {
        for threshold in byteThresholds {
            var query = ItemQuery()
            query.show = .videos
            query.minBytes = threshold
            if let row = context.row(.videosOver(bytes: threshold), query), row.tally.count >= minimumVideos { return row }
        }
        return nil
    }

    private static func longVideos(_ context: Context) -> WinRow? {
        for minutes in longVideoMinutes {
            var query = ItemQuery()
            query.show = .videos
            query.minDuration = TimeInterval(minutes * 60)
            query.sort = .lengthDesc
            if let row = context.row(.longVideos(minutes: minutes), query), row.tally.count >= minimumLongVideos { return row }
        }
        return nil
    }

    private static func screenRecordings(_ context: Context) -> WinRow? {
        var query = ItemQuery()
        query.show = .screenRecordings
        return context.row(.screenRecordings, query)
    }

    private static func heaviestMonth(_ pool: [LibraryItem], calendar: Calendar) -> WinRow? {
        var months: [PeriodKey: Tally] = [:]
        for item in pool {
            guard let created = item.created else { continue }
            let parts = calendar.dateComponents([.year, .month], from: created)
            guard let year = parts.year, let month = parts.month else { continue }
            let key = PeriodKey(year: year, month: month)
            months[key] = (months[key] ?? .zero).adding(item)
        }
        guard let best = months.max(by: { $0.value.bytes != $1.value.bytes ? $0.value.bytes < $1.value.bytes : $0.key < $1.key })
        else { return nil }
        return WinRow(kind: .heaviestMonth(best.key), tally: best.value, action: .oneByOne(.period(best.key)))
    }
}

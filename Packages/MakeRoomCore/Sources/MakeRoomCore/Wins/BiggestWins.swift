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
}

public enum BiggestWins {
    static let largestCount = 100
    static let minimumLibrarySize = 10
    static let byteThresholds: [Int64] = [1_000_000_000, 500_000_000, 200_000_000, 100_000_000]
    static let minimumVideos = 5
    static let longVideoMinutes = [10, 5, 1]
    static let minimumLongVideos = 3

    /// Every row's tally comes from the same query its action carries, so Home always matches the list it opens.
    private struct Context {
        let pool: [LibraryItem]
        let decisions: DecisionStore
        let now: Date
        let calendar: Calendar

        func tally(_ query: ItemQuery) -> Tally {
            query.apply(pool, decisions: decisions, now: now, calendar: calendar).total
        }

        func row(_ kind: WinKind, _ query: ItemQuery) -> WinRow {
            WinRow(kind: kind, tally: tally(query), action: .show(query))
        }
    }

    public static func rows(
        items: [LibraryItem], decisions: DecisionStore, role: SharedRole?, shortcuts: [SavedShortcut],
        now: Date, calendar: Calendar
    ) -> [WinRow] {
        let pool = items.filter { item in
            !item.isHidden && item.sizeKnown && Counting.counts(item.scope, role: role)
                && decisions.decision(for: item.id) == nil
        }
        let context = Context(pool: pool, decisions: decisions, now: now, calendar: calendar)
        let rows = [
            largest(context), videosOver(context), longVideos(context), screenRecordings(context),
            heaviestMonth(pool, calendar: calendar),
        ].compactMap { $0 }
        let shortcutRows = shortcuts.map { context.row(.shortcut($0), $0.query) }
        return (rows + shortcutRows).filter { $0.tally.count > 0 }
    }

    // MARK: Rows

    private static func largest(_ context: Context) -> WinRow? {
        guard context.pool.count >= minimumLibrarySize else { return nil }
        let top = context.pool
            .sorted { $0.primaryBytes != $1.primaryBytes ? $0.primaryBytes > $1.primaryBytes : $0.id < $1.id }
            .prefix(largestCount)
        let tally = top.reduce(Tally.zero) { $0.adding($1) }
        return WinRow(kind: .largest(count: largestCount), tally: tally, action: .show(ItemQuery()))
    }

    private static func videosOver(_ context: Context) -> WinRow? {
        for threshold in byteThresholds {
            var query = ItemQuery()
            query.show = .videos
            query.minBytes = threshold
            if context.tally(query).count >= minimumVideos { return context.row(.videosOver(bytes: threshold), query) }
        }
        return nil
    }

    private static func longVideos(_ context: Context) -> WinRow? {
        for minutes in longVideoMinutes {
            var query = ItemQuery()
            query.show = .videos
            query.minDuration = TimeInterval(minutes * 60)
            query.sort = .lengthDesc
            if context.tally(query).count >= minimumLongVideos { return context.row(.longVideos(minutes: minutes), query) }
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

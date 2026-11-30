import Foundation

public struct MovedEntry: Codable, Hashable, Sendable {
    public let id: String
    public let bytes: Int64
    public let scope: LibraryScope
    public let movedAt: Date

    public init(id: String, bytes: Int64, scope: LibraryScope, movedAt: Date) {
        self.id = id
        self.bytes = bytes
        self.scope = scope
        self.movedAt = movedAt
    }
}

/// Items sent to Recently Deleted, remembered until iOS purges them (30 days) or they come back.
public struct DeletionLog: Codable, Equatable, Sendable {
    public static let empty = DeletionLog(entries: [])
    static let retention: TimeInterval = 30 * 86_400

    public let entries: [MovedEntry]

    private init(entries: [MovedEntry]) { self.entries = entries }

    public func recording(_ items: [LibraryItem], at date: Date) -> DeletionLog {
        let newIDs = Set(items.map(\.id))
        let added = items.map { MovedEntry(id: $0.id, bytes: $0.primaryBytes, scope: $0.scope, movedAt: date) }
        return DeletionLog(entries: entries.filter { !newIDs.contains($0.id) } + added)
    }

    /// Drops entries 30 days old or more, and ids that are back in the library.
    public func current(now: Date, existingIDs: Set<String>) -> DeletionLog {
        DeletionLog(entries: entries.filter {
            now.timeIntervalSince($0.movedAt) < Self.retention && !existingIDs.contains($0.id)
        })
    }

    /// Drops entries 30 days old or more, by time alone (no library lookup). For showing what is still waiting.
    public func unexpired(now: Date) -> DeletionLog {
        DeletionLog(entries: entries.filter { now.timeIntervalSince($0.movedAt) < Self.retention })
    }

    /// Like `unexpired(now:)`, minus entries whose item is present in the library right now, so an item that was
    /// just moved (or has come back) is never counted both as in the library and as waiting in Recently Deleted.
    public func unexpired(now: Date, excludingPresent presentIDs: Set<String>) -> DeletionLog {
        DeletionLog(entries: entries.filter {
            now.timeIntervalSince($0.movedAt) < Self.retention && !presentIDs.contains($0.id)
        })
    }

    /// The person said the items are gone from their Recently Deleted: what was moved up to `date` stops counting.
    /// Items someone else added wait in that person's Recently Deleted, which this person cannot empty, so they
    /// stay until they expire. Items moved later are still waiting too.
    public func emptied(through date: Date) -> DeletionLog {
        DeletionLog(entries: entries.filter { $0.movedAt > date || !Self.inOwnRecentlyDeleted($0.scope) })
    }

    /// Puts back entries an `emptied` call dropped (Undo). Entries already in the log are left as they are.
    public func restoring(_ dropped: [MovedEntry]) -> DeletionLog {
        let present = Set(entries.map(\.id))
        return DeletionLog(entries: entries + dropped.filter { !present.contains($0.id) })
    }

    /// What still waits and counts against this person's storage, split by whose Recently Deleted holds it: `own`
    /// is what they can clear by emptying theirs, `others` waits in the Recently Deleted of whoever added it.
    public func waiting(now: Date, excludingPresent presentIDs: Set<String>, role: SharedRole?) -> (own: Int, others: Int) {
        let counted = unexpired(now: now, excludingPresent: presentIDs).entries.filter { Counting.counts($0.scope, role: role) }
        let own = counted.filter { Self.inOwnRecentlyDeleted($0.scope) }.count
        return (own, counted.count - own)
    }

    private static func inOwnRecentlyDeleted(_ scope: LibraryScope) -> Bool { scope != .sharedOthers }

    /// Only entries that count against this person's storage.
    public func tally(role: SharedRole?) -> Tally {
        entries.filter { Counting.counts($0.scope, role: role) }
            .reduce(Tally.zero) { Tally(count: $0.count + 1, bytes: $0.bytes + $1.bytes) }
    }
}

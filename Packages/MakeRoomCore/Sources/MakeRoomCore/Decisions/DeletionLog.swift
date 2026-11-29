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

    /// Only entries that count against this person's storage.
    public func tally(role: SharedRole?) -> Tally {
        entries.filter { Counting.counts($0.scope, role: role) }
            .reduce(Tally.zero) { Tally(count: $0.count + 1, bytes: $0.bytes + $1.bytes) }
    }
}

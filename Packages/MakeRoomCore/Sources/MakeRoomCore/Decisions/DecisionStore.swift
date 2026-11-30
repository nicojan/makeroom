import Foundation

public enum Decision: Codable, Hashable, Sendable {
    case onList(since: Date)
    case kept(since: Date)
}

public struct DecisionStore: Codable, Equatable, Sendable {
    public static let empty = DecisionStore(entries: [:])

    private let entries: [String: Decision]

    private init(entries: [String: Decision]) { self.entries = entries }

    public func decision(for id: String) -> Decision? { entries[id] }

    public func settingOnList(_ ids: [String], at date: Date) -> DecisionStore {
        setting(ids, to: .onList(since: date))
    }

    public func settingKept(_ ids: [String], at date: Date) -> DecisionStore {
        setting(ids, to: .kept(since: date))
    }

    public func clearing(_ ids: [String]) -> DecisionStore {
        let drop = Set(ids)
        return DecisionStore(entries: entries.filter { !drop.contains($0.key) })
    }

    /// Puts back a previous decision (nil removes it); used by undo.
    public func restoring(_ id: String, to decision: Decision?) -> DecisionStore {
        var copy = entries
        copy[id] = decision
        return DecisionStore(entries: copy)
    }

    public func pruned(existing: Set<String>) -> DecisionStore {
        DecisionStore(entries: entries.filter { existing.contains($0.key) })
    }

    public var onListIDs: Set<String> {
        Set(entries.compactMap { if case .onList = $0.value { $0.key } else { nil } })
    }

    public var keptIDsNewestFirst: [String] {
        entries.compactMap { id, decision -> (String, Date)? in
            if case .kept(let since) = decision { (id, since) } else { nil }
        }
        .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
        .map(\.0)
    }

    private func setting(_ ids: [String], to decision: Decision) -> DecisionStore {
        var copy = entries
        for id in ids { copy[id] = decision }
        return DecisionStore(entries: copy)
    }
}

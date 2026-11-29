import Foundation
import MakeRoomCore

/// One active choice shown as a removable chip. `kind` says what removing it resets.
struct FilterChip: Identifiable, Equatable {
    enum Kind: CaseIterable { case limit, show, date, minBytes, minDuration, addedBy, favourites, stored, status }

    let kind: Kind
    let label: String
    var id: Kind { kind }
}

enum FilterChips {
    /// A chip for every choice that differs from its default, plus the "Biggest 100" limit Home can send.
    static func make(_ query: ItemQuery) -> [FilterChip] {
        var chips: [FilterChip] = []
        if let limit = query.limit { chips.append(FilterChip(kind: .limit, label: String(localized: "Biggest \(limit)"))) }
        if query.show != .everything { chips.append(FilterChip(kind: .show, label: ShowChoice.label(query.show))) }
        if query.date != .anyTime { chips.append(FilterChip(kind: .date, label: DateChoice.label(query.date))) }
        if query.minBytes > 0 { chips.append(FilterChip(kind: .minBytes, label: SizeChoice.label(query.minBytes))) }
        if query.minDuration > 0 { chips.append(FilterChip(kind: .minDuration, label: LengthChoice.label(query.minDuration))) }
        if let label = addedByLabel(query.addedBy) { chips.append(FilterChip(kind: .addedBy, label: label)) }
        if let label = favouriteLabel(query.favourites) { chips.append(FilterChip(kind: .favourites, label: label)) }
        if query.stored != .anywhere { chips.append(FilterChip(kind: .stored, label: StoredChoice.label(query.stored))) }
        if let label = statusLabel(query.status) { chips.append(FilterChip(kind: .status, label: label)) }
        return chips
    }

    /// The query with one choice put back to its default. Library, order and grouping are never touched.
    static func removing(_ kind: FilterChip.Kind, from query: ItemQuery) -> ItemQuery {
        var copy = query
        let fresh = ItemQuery()
        switch kind {
        case .limit: copy.limit = nil
        case .show: copy.show = fresh.show
        case .date: copy.date = fresh.date
        case .minBytes: copy.minBytes = fresh.minBytes
        case .minDuration: copy.minDuration = fresh.minDuration
        case .addedBy: copy.addedBy = fresh.addedBy
        case .favourites: copy.favourites = fresh.favourites
        case .stored: copy.stored = fresh.stored
        case .status: copy.status = fresh.status
        }
        return copy
    }

    /// Reset in More options: every filter, the order and the grouping go back to normal. The library stays.
    static func resettingChoices(_ query: ItemQuery) -> ItemQuery {
        var copy = clearingAll(query)
        copy.sort = ItemQuery().sort
        copy.grouping = ItemQuery().grouping
        return copy
    }

    static func clearingAll(_ query: ItemQuery) -> ItemQuery {
        FilterChip.Kind.allCases.reduce(query) { removing($1, from: $0) }
    }

    private static func addedByLabel(_ value: AddedBy) -> String? {
        switch value {
        case .anyone: nil
        case .me: String(localized: "Added by me")
        case .others: String(localized: "Added by other people")
        }
    }

    private static func favouriteLabel(_ value: FavouriteFilter) -> String? {
        switch value {
        case .include: nil
        case .exclude: String(localized: "No favourites")
        case .only: String(localized: "Only favourites")
        }
    }

    private static func statusLabel(_ value: StatusFilter) -> String? {
        switch value {
        case .hideKept: nil
        case .showKept: String(localized: "Including ones I kept")
        case .keptOnly: String(localized: "Only ones I kept")
        case .onListOnly: String(localized: "Only my delete list")
        }
    }
}

enum ShortcutNaming {
    /// A name for Save to Home built from the choices made, so most people can just tap Save.
    static func suggestedName(for query: ItemQuery) -> String {
        var parts = FilterChips.make(query).filter { $0.kind != .limit }.map(\.label)
        if query.library != .all { parts.append(LibraryChoice.label(query.library)) }
        if query.sort != .sizeDesc { parts.append(SortChoice.label(query.sort)) }
        guard !parts.isEmpty else { return String(localized: "My biggest items") }
        return ListFormatter.localizedString(byJoining: parts)
    }

    /// Nothing to save when the choices are the plain default list.
    static func canSave(_ query: ItemQuery) -> Bool {
        var plain = query
        plain.library = .all
        return plain != ItemQuery()
    }
}

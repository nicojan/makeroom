import Foundation
import MakeRoomCore
import SwiftUI
import struct MakeRoomCore.LibraryItem

/// A plain sentence above the delete list about something the person may not expect. Tapping it shows just those items.
enum CalloutKind: CaseIterable, Hashable {
    case favourites, inAlbums, addedByOthers, addedBeforeToday

    var identifier: String {
        switch self {
        case .favourites: AXID.calloutFavourites
        case .inAlbums: AXID.calloutAlbums
        case .addedByOthers: AXID.calloutOthers
        case .addedBeforeToday: AXID.calloutOlder
        }
    }

    var symbol: String {
        switch self {
        case .favourites: "heart.fill"
        case .inAlbums: "rectangle.stack"
        case .addedByOthers: "person.2"
        case .addedBeforeToday: "clock"
        }
    }

    /// `contributorsKnown` false means the app cannot tell who added a Shared Library item (Ruling 22), so the
    /// "others" sentence says only what is true: the item is shared, and if someone else added it, where it goes.
    func text(_ count: Int, contributorsKnown: Bool = true) -> String {
        switch self {
        case .favourites: String(localized: "\(count) favourites are on this list.")
        case .inAlbums: String(localized: "\(count) are in albums. They will disappear from those albums.")
        case .addedByOthers where contributorsKnown:
            String(localized: "\(count) were added by others. They stay in their Recently Deleted.")
        case .addedByOthers:
            String(localized: "\(count) are in the Shared Library. If someone else added them, they stay in their Recently Deleted.")
        case .addedBeforeToday: String(localized: "\(count) were added to this list before today.")
        }
    }
}

struct Callout: Equatable, Identifiable {
    let kind: CalloutKind
    let count: Int
    var id: CalloutKind { kind }
}

/// Which listed items each callout is about. The counts agree with `DeletePlanner.summary` by construction of the
/// same rules, and a unit test pins that.
struct CalloutFilter {
    let albumCounts: [String: Int]
    let decisions: DecisionStore
    let now: Date
    let calendar: Calendar

    func matches(_ kind: CalloutKind, _ item: LibraryItem) -> Bool {
        switch kind {
        case .favourites:
            return item.isFavorite
        case .inAlbums:
            return (albumCounts[item.id] ?? 0) > 0
        case .addedByOthers:
            return item.scope == .sharedOthers
        case .addedBeforeToday:
            if case .onList(let since)? = decisions.decision(for: item.id) { return since < calendar.startOfDay(for: now) }
            return false
        }
    }

    /// Only the callouts with something to say, always in the same order.
    func callouts(for listed: [LibraryItem]) -> [Callout] {
        CalloutKind.allCases.compactMap { kind in
            let count = listed.filter { matches(kind, $0) }.count
            return count > 0 ? Callout(kind: kind, count: count) : nil
        }
    }

    /// Everything when `kind` is nil.
    func items(_ listed: [LibraryItem], matching kind: CalloutKind?) -> [LibraryItem] {
        guard let kind else { return listed }
        return listed.filter { matches(kind, $0) }
    }
}

/// One callout as a labelled button (at least 44 pt tall). Selected while its filter is on.
struct CalloutButton: View {
    let callout: Callout
    var contributorsKnown = true
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: callout.kind.symbol).accessibilityHidden(true).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: callout.kind.text(callout.count, contributorsKnown: contributorsKnown)).font(.body).multilineTextAlignment(.leading)
                    Text(isOn ? "Showing these" : "Show these").font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isOn { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(Color.orange.opacity(isOn ? 0.28 : 0.14), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(isOn ? Color.orange : .clear, lineWidth: 2))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: callout.kind.text(callout.count, contributorsKnown: contributorsKnown)))
        .accessibilityHint(Text(isOn ? "Tap to show the whole list again" : "Tap to show just these"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(callout.kind.identifier)
    }
}

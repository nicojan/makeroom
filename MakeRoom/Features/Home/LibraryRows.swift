import MakeRoomCore
import SwiftUI

/// Your own photos and the Shared Library, when there is one, and the Hidden and unknown-size lines. Without any of
/// them there is no card: "Your own photos and videos" would only repeat the big number above it.
struct LibraryRows: View {
    let summary: LibrarySummary
    let role: SharedRole?
    let contributorsKnown: Bool
    let askRole: Bool
    let onRole: (SharedRole) -> Void
    let onNotSure: () -> Void

    static func hasSomethingToSay(_ summary: LibrarySummary) -> Bool {
        summary.hasSharedLibrary || summary.hidden.count > 0 || summary.unknownSizeCount > 0
    }

    var body: some View {
        if Self.hasSomethingToSay(summary) { card }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 16) {
            if summary.hasSharedLibrary {
                row("Your own photos and videos", summary.own, id: AXID.homeRowOwn)
                shared
            }
            if summary.hidden.count > 0 {
                Text("Hidden: \(ByteFormat.string(summary.hidden.bytes)) · See them in Photos")
                    .font(.body)
                    .accessibilityIdentifier(AXID.homeHidden)
            }
            if summary.unknownSizeCount > 0 {
                Text("Size unknown for \(summary.unknownSizeCount) items").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    private var shared: some View {
        VStack(alignment: .leading, spacing: 8) {
            row("Shared Library", summary.shared, id: AXID.homeRowShared)
            if let note = SharedNote(role: role).text { Text(note).font(.subheadline).foregroundStyle(.secondary) }
            if contributorsKnown {
                Text("Added by you \(ByteFormat.string(summary.sharedMine.bytes)) · by others \(ByteFormat.string(summary.sharedOthers.bytes))")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if askRole { RoleQuestion(onAnswer: onRole, onNotSure: onNotSure).padding(.top, 8) }
        }
    }

    private func row(_ title: LocalizedStringKey, _ tally: Tally, id: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            Text(ByteFormat.string(tally.bytes)).font(.title3.bold())
            Text("\(tally.count) items").font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }
}

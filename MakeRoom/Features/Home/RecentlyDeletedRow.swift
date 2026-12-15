import MakeRoomCore
import SwiftUI

/// What Make Room itself moved to Recently Deleted. It still uses space until the person empties it.
struct RecentlyDeletedRow: View {
    let tally: Tally
    /// How many waiting items are in the person's own Recently Deleted, and how many in someone else's.
    let waiting: (own: Int, others: Int)
    /// The person says the items are gone from Recently Deleted (Make Room cannot check).
    let emptied: () async -> Void
    @State private var showingSteps = false
    @State private var askingEmptied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Moved to Recently Deleted with Make Room").font(.headline)
                Text(ByteFormat.string(tally.bytes)).font(.title2.bold())
                if waiting.own > 0 {
                    Text("If you haven't emptied Recently Deleted yet, this still uses space.").font(.body)
                } else {
                    Text("If someone else added any of the Shared Library items, those stay in their Recently Deleted until they empty it, or for 30 days.").font(.body)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(AXID.homeRecentlyDeleted)
            if waiting.own > 0 {
                Button { showingSteps = true } label: {
                    Text("How to empty").font(.body.weight(.semibold)).frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .cancelsWhenScrolled()
                .accessibilityIdentifier(AXID.homeHowToEmpty)
                Button { askingEmptied = true } label: {
                    Text("I deleted them").font(.body.weight(.semibold)).frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .cancelsWhenScrolled()
                .accessibilityIdentifier(AXID.homeEmptiedIt)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
        .sheet(isPresented: $showingSteps) { GetSpaceBackSheet() }
        .alert("Are these items gone from Recently Deleted?", isPresented: $askingEmptied) {
            Button("Yes, they're gone") { Task { await emptied() } }
                .accessibilityIdentifier(AXID.homeEmptiedYes)
            Button("Not yet", role: .cancel) {}
                .accessibilityIdentifier(AXID.homeEmptiedNotYet)
        } message: {
            if waiting.others > 0 {
                Text("Make Room can't see what's in Recently Deleted. If you deleted these items there, or emptied it, Make Room will stop counting them. Items someone else added stay in their Recently Deleted, so they still count.")
            } else {
                Text("Make Room can't see what's in Recently Deleted. If you deleted these items there, or emptied it, Make Room will stop counting them.")
            }
        }
    }
}

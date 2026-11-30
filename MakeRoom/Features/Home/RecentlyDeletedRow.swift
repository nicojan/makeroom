import MakeRoomCore
import SwiftUI

/// What Make Room itself moved to Recently Deleted. It still uses space until the person empties it.
struct RecentlyDeletedRow: View {
    let tally: Tally
    @State private var showingSteps = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Moved to Recently Deleted with Make Room").font(.headline)
                Text(ByteFormat.string(tally.bytes)).font(.title2.bold())
                Text("If you haven't emptied Recently Deleted yet, this still uses space.").font(.body)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(AXID.homeRecentlyDeleted)
            Button { showingSteps = true } label: {
                Text("How to empty").font(.body.weight(.semibold)).frame(minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier(AXID.homeHowToEmpty)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
        .sheet(isPresented: $showingSteps) { GetSpaceBackSheet() }
    }
}

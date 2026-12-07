import MakeRoomCore
import SwiftUI

/// "Items above: 38 · 74.0 GB", following the top row on screen, so people can see when they have found enough.
struct RunningTotalBar: View {
    let snapshot: BiggestSnapshot
    let tracker: ScrollTracker

    var body: some View {
        if let above = ItemsAbove.tally(snapshot.result, topIndex: tracker.top(in: snapshot.indexByID)) {
            Text("Items above: \(above.count) · \(ByteFormat.string(above.bytes))")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 32)
                .padding(.horizontal, 16)
                .background(.regularMaterial)
                // It covers the top of the list, so at the largest sizes it stays at the first accessibility size, like
                // the dropdowns above it (Ruling 65).
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityIdentifier(AXID.biggestItemsAbove)
        }
    }
}

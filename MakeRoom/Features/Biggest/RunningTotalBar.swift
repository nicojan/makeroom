import MakeRoomCore
import SwiftUI

/// "Items above: 38 · 74.0 GB", following the top row on screen, so people can see when they have found enough.
struct RunningTotalBar: View {
    let result: QueryResult
    let tracker: ScrollTracker

    var body: some View {
        if let above = ItemsAbove.tally(result, topIndex: tracker.top) {
            Text("Items above: \(above.count) · \(ByteFormat.string(above.bytes))")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 32)
                .padding(.horizontal, 16)
                .background(.regularMaterial)
                .accessibilityIdentifier(AXID.biggestItemsAbove)
        }
    }
}

import MakeRoomCore
import SwiftUI

/// The Start here card, then the Biggest wins rows.
struct StartHereCard: View {
    let row: WinRow
    let onShow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Start here").font(.headline).foregroundStyle(.tint)
            Text(WinCopy.title(row.kind)).font(.title2.bold())
            Text("Together they use \(ByteFormat.string(row.tally.bytes)).").font(.body)
            Button(action: onShow) {
                Text("Show me").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.homeStartHere)
    }
}

struct WinsSection: View {
    let rows: [WinRow]
    let onShow: (ItemQuery) -> Void
    let onOneByOne: (DeckKind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Biggest wins").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                VStack(alignment: .leading, spacing: 8) {
                    Text(WinCopy.title(row.kind)).font(.headline)
                    Text("\(row.tally.count) items · \(ByteFormat.string(row.tally.bytes))")
                        .font(.subheadline).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        if case .show(let query) = row.action {
                            button("Show", id: AXID.homeWin(index, "show")) { onShow(query) }
                        }
                        button("One by one", id: AXID.homeWin(index, "oneByOne")) {
                            onOneByOne(WinCopy.deck(for: row.action))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if index < rows.count - 1 { Divider() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    private func button(_ title: LocalizedStringKey, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.body.weight(.semibold)).frame(minWidth: 88, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier(id)
    }
}

import MakeRoomCore
import SwiftUI

/// The Start here card, then the Biggest wins rows.
struct StartHereCard: View {
    let row: WinRow
    let onShow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Start here").font(.headline).foregroundStyle(.tint)
            Text(WinCopy.title(row.kind)).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text("Together they use \(ByteFormat.string(row.tally.bytes)).").font(.body)
            Button(action: onShow) {
                Text("Show me").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel("Show me: \(WinCopy.title(row.kind))")
            .accessibilityIdentifier(AXID.homeStartHere)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }
}

struct WinsSection: View {
    let rows: [WinRow]
    let onShow: (ItemQuery) -> Void
    let onOneByOne: (DeckKind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("More ideas").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                let title = WinCopy.title(row.kind)
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.headline)
                        Text("\(row.tally.count) items · \(ByteFormat.string(row.tally.bytes))")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier(AXID.homeWin(index, "text"))
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { buttons(index, row, title) }
                        VStack(alignment: .leading, spacing: 8) { buttons(index, row, title) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if index < rows.count - 1 { Divider() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }

    @ViewBuilder private func buttons(_ index: Int, _ row: WinRow, _ title: String) -> some View {
        if case .show(let query) = row.action {
            button("Show", label: "Show \(title)", id: AXID.homeWin(index, "show")) { onShow(query) }
        }
        button("One by one", label: "One by one: \(title)", id: AXID.homeWin(index, "oneByOne")) {
            onOneByOne(WinCopy.deck(for: row.action))
        }
    }

    private func button(
        _ title: LocalizedStringKey, label: LocalizedStringKey, id: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title).font(.body.weight(.semibold)).frame(minWidth: 88, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

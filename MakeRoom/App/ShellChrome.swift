import MakeRoomCore
import SwiftUI

extension View {
    /// Adds the scanning banner on top and the undo toast and delete-list bar above the tab bar.
    func shellChrome() -> some View { modifier(ShellChrome()) }
}

private struct ShellChrome: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                if model.scan.running { ScanBanner(done: model.scan.done, total: model.scan.total) }
            }
            .safeAreaInset(edge: .bottom, spacing: 8) {
                VStack(spacing: 8) {
                    if let toast = model.undo {
                        UndoToast(model: toast, onUndo: model.performUndo)
                            .id(toast.id)  // a new toast is a new view, so it is announced again
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if !model.deleteList.isEmpty { DeleteBar() }
                }
                .animation(.default, value: model.undo)
            }
    }
}

private struct ScanBanner: View {
    let done: Int
    let total: Int

    var body: some View {
        Text("Still scanning: \(done.formatted()) of \(total.formatted()) · order may change")
            .font(.subheadline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 16)
            .background(.regularMaterial)
            .accessibilityIdentifier(AXID.scanBanner)
    }
}

private struct DeleteBar: View {
    @Environment(AppModel.self) private var model
    @State private var showingCheck = false

    var body: some View {
        let tally = model.deleteListTally
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { summary(tally); open }
            VStack(alignment: .leading, spacing: 8) { summary(tally); open }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.deleteBar)
        .sheet(isPresented: $showingCheck) { DeleteCheckPlaceholder() }
    }

    private func summary(_ tally: Tally) -> some View {
        Text("Delete list: \(tally.count) items · \(ByteFormat.string(tally.bytes))")
            .font(.body)
            .accessibilityIdentifier(AXID.deleteBarSummary)
    }

    private var open: some View {
        Button { showingCheck = true } label: {
            Text("Check & delete").frame(minHeight: 44)
        }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .accessibilityIdentifier(AXID.deleteBarOpen)
    }
}

/// Stands in for the check-and-delete flow until its task lands. Internal so One by one can open it from a deck summary.
struct DeleteCheckPlaceholder: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Color.clear
                .navigationTitle("Check & delete")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Close") { dismiss() }
                            .frame(minWidth: 44, minHeight: 44)
                            .accessibilityIdentifier(AXID.deleteCheckClose)
                    }
                }
        }
        .accessibilityIdentifier(AXID.deleteCheck)
    }
}

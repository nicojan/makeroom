import MakeRoomCore
import SwiftUI

extension View {
    /// Adds the scanning banner on top and the undo toast and delete-list bar above the tab bar.
    func shellChrome() -> some View { modifier(ShellChrome()) }
}

private struct ShowsDeleteBarKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// False inside the delete list itself, so a Preview opened from it never offers a second list on top of it.
    var showsDeleteBar: Bool {
        get { self[ShowsDeleteBarKey.self] }
        set { self[ShowsDeleteBarKey.self] = newValue }
    }
}

private struct ShellChrome: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.showsDeleteBar) private var showsDeleteBar
    /// Held here, not on the bar: the bar leaves when the list empties, and the Done screen must stay.
    @State private var showingList = false

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $showingList) { DeleteListView() }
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
                    if showsDeleteBar && !model.deleteList.isEmpty { DeleteBar { showingList = true } }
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
    let onOpen: () -> Void

    var body: some View {
        let tally = model.deleteListTally
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { summary(tally); open }
            VStack(alignment: .leading, spacing: 8) { summary(tally); open }
        }
        // At the largest sizes the bar would fill a third of the screen above the tab bar. It stays at the first
        // accessibility size, which is still far larger than the default, and the screens keep room to scroll.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.deleteBar)
    }

    private func summary(_ tally: Tally) -> some View {
        Text(MatchLine.deleteBar(
            count: tally.count, bytes: tally.bytes, unknownSize: DeleteListHeader.unknownSizes(in: model.deleteList)))
            .font(.body)
            .accessibilityIdentifier(AXID.deleteBarSummary)
    }

    private var open: some View {
        Button(action: onOpen) {
            Text("Check and delete").frame(minHeight: 44)
        }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .accessibilityIdentifier(AXID.deleteBarOpen)
    }
}

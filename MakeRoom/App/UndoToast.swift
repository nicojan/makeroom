import SwiftUI

/// A short-lived bar offering to take back the last bulk change.
struct UndoToast: View {
    struct Model: Identifiable, Equatable {
        let id = UUID()
        let message: String
        /// Takes back exactly what the action changed, and nothing made after it. Nil for a plain notice.
        let undoAction: (@MainActor () -> Void)?

        static func == (lhs: Model, rhs: Model) -> Bool { lhs.id == rhs.id }
    }

    let model: Model
    let onUndo: () -> Void
    var onDeckCard = false

    var body: some View {
        HStack(spacing: 12) {
            Text(model.message)
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
            if model.undoAction != nil {
                Button("Undo", action: onUndo)
                    .font(.body.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier(AXID.undoButton)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, model.undoAction == nil ? 12 : 4)
        .floatingCard(onDeckCard: onDeckCard)
        // A deck's card sits 16 pt from the screen's edges, and the toast 12 pt inside it, as the first card's note does.
        .padding(.horizontal, onDeckCard ? 28 : 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.undoToast)
        .onAppear { DeckSpeech.announce(model.message, DeckSpeech.toast(isNotice: model.undoAction == nil)) }
    }
}

extension View {
    /// The undo toast above the bottom edge, for screens in a sheet that have no tab chrome of their own.
    func undoToastInset() -> some View { modifier(UndoToastInset()) }
}

private struct UndoToastInset: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 8) {
                if let toast = model.undo {
                    UndoToast(model: toast, onUndo: model.performUndo)
                        .id(toast.id)  // a new toast is a new view, so it is announced again
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.default, value: model.undo)
    }
}

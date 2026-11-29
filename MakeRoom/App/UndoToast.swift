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
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.undoToast)
        .onAppear { AccessibilityNotification.Announcement(model.message).post() }
    }
}

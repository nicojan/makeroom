import SwiftUI

extension View {
    /// For a button inside a sheet's scroll view: a scroll that starts on it cancels it. On iOS 18 a scroll inside a
    /// sheet does not cancel the touch on the button it started on, and the button fires when the finger lifts (Apple
    /// FB18927179; developer forums thread 763436), so scrolling Choose what to look at switched decks or opened a
    /// year. An empty tap gesture alongside the button's own makes the scroll cancel the touch, as it does outside a
    /// sheet; a tap still presses the button, and VoiceOver hears the same button. It does not cover a press of most of
    /// a second before the drag, so buttons use `SheetButton`; this stays on the navigation links (Things you kept),
    /// whose push cannot be held back that way.
    func cancelsWhenScrolled() -> some View { simultaneousGesture(TapGesture()) }
}

/// A button for inside a sheet's scroll view that only a real tap presses. On iOS 18 a scroll or a pull on the sheet
/// that starts on a SwiftUI button does not cancel its touch, and the button fires when the finger lifts (Apple
/// FB18927179). `cancelsWhenScrolled()` covers a quick drag but not a press held most of a second first (the iOS 18.6
/// Simulator picked a deck that way). Here the button's own touch does nothing; a tap gesture, which fails as soon as
/// the finger moves however long it rested first, runs the action, and so does VoiceOver's activate (and anything else
/// that activates through accessibility). The button keeps its style, its pressed look and its trait.
struct SheetButton<Label: View>: View {
    private let action: () -> Void
    private let label: Label

    init(action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.action = action
        self.label = label()
    }

    var body: some View {
        Button {} label: { label }
            .simultaneousGesture(TapGesture().onEnded { action() })
            .accessibilityAction { action() }
    }
}

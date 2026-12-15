import SwiftUI

extension View {
    /// For a button inside a sheet's scroll view: a scroll that starts on it cancels it. On iOS 18 a scroll inside a
    /// sheet does not cancel the touch on the button it started on, and the button fires when the finger lifts (Apple
    /// FB18927179; developer forums thread 763436), so scrolling Choose what to look at switched decks or opened a
    /// year. An empty tap gesture alongside the button's own makes the scroll cancel the touch, as it does outside a
    /// sheet; a tap still presses the button, and VoiceOver hears the same button. `ShellUITests` drags on a tile and
    /// on a year's row.
    func cancelsWhenScrolled() -> some View { simultaneousGesture(TapGesture()) }
}

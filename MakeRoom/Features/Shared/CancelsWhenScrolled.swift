import SwiftUI

extension View {
    /// For a button inside a sheet's scroll view: a scroll that starts on it cancels it. On iOS 18 a scroll inside a
    /// sheet does not cancel the touch on the button it started on, and the button fires when the finger lifts (Apple
    /// FB18927179; developer forums thread 763436), so scrolling Choose what to look at switched decks or opened a
    /// year. An empty tap gesture alongside the button's own makes the scroll cancel the touch, as it does outside a
    /// sheet; a tap still presses the button, and VoiceOver hears the same button. `ShellUITests` and `SheetDragUITests`
    /// drag on the tiles, a year's row, Settings, the role question and the confirmation buttons.
    ///
    /// Known residual: a press held most of a second before the drag or the pull still fires the button on lift (the
    /// iOS 18.6 and 27.2 Simulators both picked a deck, opened Settings and answered the role question that way). A
    /// button that acts only from a tap gesture fixed that but missed a press held 1.5 s without moving, so a slow,
    /// still press did nothing; a missed tap for everyone is worse than this rare misfire.
    func cancelsWhenScrolled() -> some View { simultaneousGesture(TapGesture()) }
}

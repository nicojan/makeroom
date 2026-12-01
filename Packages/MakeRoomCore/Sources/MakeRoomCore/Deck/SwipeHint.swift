/// When a deck shows people that cards can be swiped: the first card of the first few decks slides a little left and
/// right on its own, then settles. It never decides anything (Ruling 58.2).
public enum SwipeHint {
    /// The hint plays in this many decks, then never again.
    public static let decks = 3
    /// How far the card slides each way, in points. Well short of the distance a swipe needs to decide.
    public static let distance: Double = 40

    public static func shouldPlay(shown: Int, position: Int, reduceMotion: Bool, voiceOver: Bool) -> Bool {
        shown < decks && position == 0 && !reduceMotion && !voiceOver
    }
}

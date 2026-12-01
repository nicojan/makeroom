/// When a deck reminds the person to delete what it has put on the delete list, so space actually comes back.
public enum DeckReminder {
    /// A reminder after every this many items put on the list in one deck.
    public static let every = 20

    /// The milestone to remind at now, or nil. `added` is what the deck has on the list (net of undo) and `lastShown` the
    /// highest milestone already reminded in this deck, so undoing back to a milestone and deleting again stays quiet.
    /// `every` is the interval; only a Debug UI test launch passes anything but the real one.
    public static func milestone(added: Int, lastShown: Int, every: Int = DeckReminder.every) -> Int? {
        guard every > 0, added > 0, added % every == 0, added > lastShown else { return nil }
        return added
    }
}

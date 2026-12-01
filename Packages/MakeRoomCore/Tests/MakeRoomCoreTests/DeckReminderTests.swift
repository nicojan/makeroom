import Testing
@testable import MakeRoomCore

@Test func test_reminderEveryTwentyOnTheList() {
    #expect(DeckReminder.every == 20)
    #expect(DeckReminder.milestone(added: 19, lastShown: 0) == nil)
    #expect(DeckReminder.milestone(added: 20, lastShown: 0) == 20)
    #expect(DeckReminder.milestone(added: 21, lastShown: 0) == nil)
    #expect(DeckReminder.milestone(added: 0, lastShown: 0) == nil)
}

@Test func test_reminderDoesNotRepeatAMilestoneAfterUndo() {
    #expect(DeckReminder.milestone(added: 20, lastShown: 20) == nil, "undo then delete reaches 20 again")
    #expect(DeckReminder.milestone(added: 40, lastShown: 20) == 40)
    #expect(DeckReminder.milestone(added: 40, lastShown: 40) == nil)
    #expect(DeckReminder.milestone(added: 20, lastShown: 40) == nil)
}

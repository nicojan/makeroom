import MakeRoomCore
import Photos
import struct MakeRoomCore.LibraryItem
import XCTest
@testable import MakeRoom

/// A scanner that only holds a fixed library, so the model can be started on it.
private actor StaticScanner: LibraryScanning {
    let items: [LibraryItem]
    private var removals: [String] = []

    init(items: [LibraryItem]) { self.items = items }

    /// The next reconcile reports these ids as gone, as if they were deleted in Photos.
    func queueRemoval(_ ids: [String]) { removals = ids }

    func cached() async -> [LibraryItem] { items }
    func fullScan() async -> AsyncStream<ScanEvent> { AsyncStream { $0.finish() } }
    func reconcile() async -> AsyncStream<ScanEvent> {
        let gone = removals
        removals = []
        return AsyncStream { continuation in
            if !gone.isEmpty { continuation.yield(.removed(gone)) }
            continuation.yield(.finished)
            continuation.finish()
        }
    }
    func existingIDs() async -> Set<String>? { nil }
    func contributorsKnown() async -> Bool { true }
    func commitEmptyLibrary() async -> Bool { false }
}

private struct NoDeleter: AssetDeleting {
    func delete(ids: [String]) async throws(DeleteError) {}
}

private func entry(
    _ id: String, bytes: Int64, scope: LibraryScope = .personal, favourite: Bool = false, kind: MediaKind = .photo,
    created: Date = Date(timeIntervalSince1970: 1_700_000_000)
) -> LibraryItem {
    LibraryItem(id: id, memberIDs: [id], kind: kind, traits: [], isFavorite: favourite, hasEdits: false,
                isHidden: false, created: created, duration: kind == .video ? 30 : 0, pixelWidth: 4, pixelHeight: 3,
                primaryBytes: bytes, allResourcesBytes: bytes, sizeKnown: true, scope: scope, isLocal: true)
}

@MainActor
final class DeckModelTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appending(path: "deckmodel-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: directory) }

    private var scanner: StaticScanner!

    private func makeApp(_ items: [LibraryItem]) async -> AppModel {
        scanner = StaticScanner(items: items)
        let app = AppModel(
            scanner: scanner, deleter: NoDeleter(), storeDirectory: directory,
            authorization: { .authorized }, requestAuthorization: { .authorized }, watchesLibrary: false)
        await app.start()
        return app
    }

    private func makeDeck(
        _ app: AppModel, kind: DeckKind = .biggestFirst, skipFavourites: Bool = true
    ) async -> DeckModel {
        var options = DeckOptions()
        options.skipFavourites = skipFavourites
        let deck = DeckModel(launch: DeckLaunch(kind: kind, options: options), app: app)
        await deck.prepare()
        return deck
    }

    /// A decision on the card on screen, the way a button on that card makes it.
    @discardableResult
    private func act(_ deck: DeckModel, _ action: CardAction) -> DeckModel.Outcome {
        deck.decide(action, for: deck.current?.id ?? "")
    }

    private func loaded(_ deck: DeckModel) { deck.mediaPhase(.loaded, for: deck.current?.id ?? "") }

    private let library = [entry("A", bytes: 300), entry("B", bytes: 200), entry("C", bytes: 100)]

    func test_deleteWaitsForThePictureButKeepAndSkipDoNot() async {
        let app = await makeApp(library)
        let deck = await makeDeck(app)
        XCTAssertEqual(deck.current?.id, "A")
        XCTAssertEqual(deck.outcome(for: .delete, cardID: "A"), .refused, "nothing has loaded yet")
        XCTAssertEqual(act(deck, .delete), .refused)
        XCTAssertTrue(app.deleteList.isEmpty)
        loaded(deck)
        XCTAssertEqual(act(deck, .delete), .done)
        XCTAssertEqual(app.deleteList.map(\.id), ["A"])
        XCTAssertEqual(deck.current?.id, "B")
        XCTAssertEqual(deck.phase, .loading, "the next card starts unloaded")
        XCTAssertEqual(act(deck, .keep), .done)
        XCTAssertEqual(act(deck, .skip), .done)
    }

    // MARK: Milestones

    /// 950 MB, then 100 MB: the first Delete passes 900 MB, the second 1 GB.
    private let milestoneLibrary = [
        entry("A", bytes: 950_000_000), entry("B", bytes: 100_000_000), entry("C", bytes: 40_000_000),
    ]

    func test_eachMilestoneIsCelebratedOncePerLaunch() async {
        let app = await makeApp(milestoneLibrary)
        let deck = await makeDeck(app)
        XCTAssertNil(deck.milestone)
        loaded(deck); act(deck, .delete)
        XCTAssertEqual(deck.milestone?.bytes, 900_000_000, "0 to 950 MB passes 900 MB")
        loaded(deck); act(deck, .delete)
        XCTAssertEqual(deck.milestone?.bytes, 1_000_000_000, "950 MB to 1.05 GB passes 1 GB")
        let celebrated = deck.milestone
        XCTAssertEqual(app.celebratedMilestone, 1_000_000_000)
        deck.undo()
        XCTAssertEqual(app.deleteListTally.bytes, 950_000_000, "undone to below 1 GB")
        loaded(deck); act(deck, .delete)
        XCTAssertEqual(app.deleteListTally.bytes, 1_050_000_000)
        XCTAssertEqual(deck.milestone, celebrated, "passing 1 GB again does not cue the goose again")
        loaded(deck); act(deck, .delete)
        XCTAssertEqual(deck.milestone, celebrated, "1.09 GB passes no new milestone")
    }

    func test_aNewDeckInTheSameLaunchDoesNotRepeatAMilestone() async {
        let app = await makeApp(milestoneLibrary)
        let first = await makeDeck(app)
        loaded(first); act(first, .delete); loaded(first); act(first, .delete)
        XCTAssertEqual(app.celebratedMilestone, 1_000_000_000)
        first.undo()
        let second = await makeDeck(app)
        XCTAssertEqual(second.current?.id, "B")
        loaded(second); act(second, .delete)
        XCTAssertNil(second.milestone, "1 GB was already celebrated in this launch")
    }

    func test_keepAndSkipNeverCelebrate() async {
        let app = await makeApp(milestoneLibrary)
        let deck = await makeDeck(app)
        loaded(deck); act(deck, .keep)
        loaded(deck); act(deck, .skip)
        XCTAssertNil(deck.milestone)
        XCTAssertEqual(app.celebratedMilestone, 0)
    }

    func test_celebrateMilestoneRaisesTheHighestCelebrated() async {
        let app = await makeApp([])
        XCTAssertEqual(app.celebrateMilestone(from: 0, to: 2_500_000_000), 2_000_000_000)
        XCTAssertNil(app.celebrateMilestone(from: 1_500_000_000, to: 2_100_000_000), "2 GB again")
        XCTAssertNil(app.celebrateMilestone(from: 900_000_000, to: 1_100_000_000), "1 GB is below what was celebrated")
        XCTAssertEqual(app.celebrateMilestone(from: 2_900_000_000, to: 3_000_000_000), 3_000_000_000)
        XCTAssertNil(app.celebrateMilestone(from: 3_000_000_000, to: 2_000_000_000), "a shrinking list")
    }

    func test_aLateReportFromAnEarlierCardIsIgnored() async {
        let app = await makeApp(library)
        let deck = await makeDeck(app)
        loaded(deck)
        act(deck, .delete)
        deck.mediaPhase(.loaded, for: "A")
        XCTAssertEqual(deck.phase, .loading)
    }

    func test_undoPutsTheDecisionAndPositionBack() async {
        let app = await makeApp(library)
        let deck = await makeDeck(app)
        loaded(deck)
        act(deck, .delete)
        act(deck, .keep)
        act(deck, .skip)
        XCTAssertEqual(deck.position, 3)
        deck.undo(); deck.undo(); deck.undo()
        XCTAssertEqual(deck.position, 0)
        XCTAssertTrue(app.deleteList.isEmpty)
        XCTAssertTrue(app.decisions.keptIDsNewestFirst.isEmpty)
        XCTAssertFalse(deck.canUndo)
    }

    /// Deleted for real: there is no card to bring back, so Undo is off.
    func test_undoNeverBringsBackAnItemThatLeftTheLibrary() async {
        let app = await makeApp(library)
        let deck = await makeDeck(app)
        loaded(deck)
        act(deck, .delete)
        XCTAssertTrue(deck.canUndo)
        app.libraryNoLongerHolds(["A"])
        deck.itemsChanged()
        XCTAssertFalse(deck.canUndo)
        deck.undo()
        XCTAssertEqual(deck.current?.id, "B")
    }

    func test_undoPassesOverGoneItemsToTheLatestOneStillThere() async {
        let app = await makeApp(library)
        let deck = await makeDeck(app)
        act(deck, .keep)
        loaded(deck)
        act(deck, .delete)
        app.libraryNoLongerHolds(["B"])
        deck.itemsChanged()
        XCTAssertTrue(deck.canUndo)
        deck.undo()
        XCTAssertEqual(deck.current?.id, "A")
        XCTAssertEqual(deck.returning, DeckModel.Returning(cardID: "A", action: .keep))
        XCTAssertNil(app.decisions.decision(for: "A"))
        XCTAssertFalse(deck.canUndo)
        act(deck, .keep)
        XCTAssertEqual(deck.current?.id, "C", "the gone card is passed again")
    }

    func test_undoSaysWhichWayTheCardComesBack() async {
        let app = await makeApp(library)
        let deck = await makeDeck(app)
        XCTAssertNil(deck.returning, "nothing undone yet")
        loaded(deck)
        act(deck, .delete)
        act(deck, .keep)
        act(deck, .skip)
        XCTAssertNil(deck.returning, "a decision is not a return")
        deck.undo()
        XCTAssertEqual(deck.returning?.action, .skip)
        XCTAssertEqual(deck.returning?.cardID, deck.current?.id)
        deck.undo()
        XCTAssertEqual(deck.returning?.action, .keep)
        deck.undo()
        XCTAssertEqual(deck.returning?.action, .delete)
        XCTAssertEqual(deck.returning?.cardID, "A")
        loaded(deck)
        act(deck, .keep)
        XCTAssertNil(deck.returning, "the next decision ends the return")
    }

    // MARK: Swipe hint (Ruling 58.2)

    private func hints(_ deck: DeckModel) -> Bool { deck.hintAllowed(reduceMotion: false, voiceOver: false) }

    func test_hintWaitsForThePictureAndCountsOnlyWhenPlayed() async {
        let app = await makeApp(library)
        let deck = await makeDeck(app)
        XCTAssertFalse(hints(deck), "the picture has not loaded")
        loaded(deck)
        XCTAssertTrue(hints(deck))
        XCTAssertFalse(deck.hintAllowed(reduceMotion: true, voiceOver: false))
        XCTAssertFalse(deck.hintAllowed(reduceMotion: false, voiceOver: true))
        XCTAssertEqual(app.settings.swipeHintsShown, 0, "allowed is not played")
        deck.hintPlayed()
        XCTAssertEqual(app.settings.swipeHintsShown, 1)
        XCTAssertFalse(hints(deck), "once per deck")
        deck.hintPlayed()
        XCTAssertEqual(app.settings.swipeHintsShown, 1, "a second report from the same deck does not count")
    }

    func test_aDecisionOrTouchStopsTheHintWithoutCounting() async {
        let app = await makeApp(library)
        let deck = await makeDeck(app)
        loaded(deck)
        deck.stopHint()
        XCTAssertFalse(hints(deck))
        deck.hintPlayed()
        XCTAssertEqual(app.settings.swipeHintsShown, 0, "a stopped hint never counts")

        let other = await makeDeck(app)
        loaded(other)
        act(other, .keep)
        other.undo()
        loaded(other)
        XCTAssertEqual(other.position, 0)
        XCTAssertFalse(hints(other), "after any decision in this deck the hint is done")
    }

    func test_hintStopsAfterThreeDecks() async {
        let app = await makeApp(library)
        for _ in 0..<3 {
            let deck = await makeDeck(app)
            loaded(deck)
            XCTAssertTrue(hints(deck))
            deck.hintPlayed()
        }
        XCTAssertEqual(app.settings.swipeHintsShown, 3)
        let fourth = await makeDeck(app)
        loaded(fourth)
        XCTAssertFalse(hints(fourth))
    }

    func test_debugFlagTurnsTheHintOff() async {
        let app = await makeApp(library)
        app.debugNoSwipeHint = true
        let deck = await makeDeck(app)
        loaded(deck)
        XCTAssertFalse(hints(deck))
    }

    private let sharedLibrary = [
        entry("A", bytes: 300, scope: .sharedOthers), entry("B", bytes: 200, scope: .sharedOthers), entry("C", bytes: 100),
    ]

    func test_sharedWarningComesForEverySharedItemAndMustBeAnswered() async {
        let app = await makeApp(sharedLibrary)
        let deck = await makeDeck(app)
        loaded(deck)
        XCTAssertEqual(act(deck, .delete), .needsWarning)
        XCTAssertEqual(deck.warning?.id, "A")
        XCTAssertTrue(app.deleteList.isEmpty, "nothing happens until the sheet is answered")
        XCTAssertEqual(act(deck, .keep), .refused, "no other decision while the sheet is up")
        deck.answerWarning(.delete)
        XCTAssertNil(deck.warning)
        XCTAssertEqual(app.deleteList.map(\.id), ["A"])
        loaded(deck)
        XCTAssertEqual(act(deck, .delete), .needsWarning, "the next shared item asks again")
        XCTAssertEqual(deck.warning?.id, "B")
    }

    func test_warningAnswerKeepKeepsTheItem() async {
        let app = await makeApp(sharedLibrary)
        let deck = await makeDeck(app)
        loaded(deck)
        act(deck, .delete)
        deck.answerWarning(.keep)
        XCTAssertEqual(app.decisions.keptIDsNewestFirst, ["A"])
        XCTAssertTrue(app.deleteList.isEmpty)
        XCTAssertEqual(deck.current?.id, "B")
    }

    func test_warningAnswerDontAskAddsToTheListAndSilencesTheRestOfTheDeck() async {
        let app = await makeApp(sharedLibrary)
        let deck = await makeDeck(app)
        loaded(deck)
        act(deck, .delete)
        deck.answerWarning(.dontAskAgain)
        XCTAssertEqual(app.deleteList.map(\.id), ["A"])
        loaded(deck)
        XCTAssertEqual(act(deck, .delete), .done, "B is shared too, but the warning was switched off for this deck")
        XCTAssertEqual(Set(app.deleteList.map(\.id)), ["A", "B"])
    }

    func test_aNewDeckAsksAgainAfterDontAsk() async {
        let app = await makeApp(sharedLibrary)
        let first = await makeDeck(app)
        loaded(first)
        act(first, .delete)
        first.answerWarning(.dontAskAgain)
        let second = await makeDeck(app)
        loaded(second)
        XCTAssertEqual(act(second, .delete), .needsWarning)
    }

    // MARK: A decision is for one card

    func test_aDecisionForACardThatIsNoLongerOnScreenIsRefused() async {
        let app = await makeApp(library)
        let deck = await makeDeck(app)
        loaded(deck)
        XCTAssertEqual(deck.decide(.keep, for: "A"), .done)
        loaded(deck)
        XCTAssertEqual(deck.decide(.delete, for: "A"), .refused, "A was already decided; B is on screen")
        XCTAssertEqual(deck.outcome(for: .delete, cardID: "A"), .refused)
        XCTAssertTrue(app.deleteList.isEmpty)
        XCTAssertEqual(deck.current?.id, "B")
    }

    func test_inputIsBlockedWhileACardIsLeavingExceptItsOwnSwipe() async {
        let app = await makeApp(library)
        let deck = await makeDeck(app)
        loaded(deck)
        XCTAssertTrue(deck.beginLeaving("A"))
        XCTAssertFalse(deck.beginLeaving("A"), "a second swipe cannot start")
        XCTAssertEqual(deck.decide(.keep, for: "A"), .refused, "a button press meanwhile is ignored")
        XCTAssertEqual(deck.decide(.keep, for: "A", viaSwipe: true), .done)
        XCTAssertEqual(deck.current?.id, "B")
        loaded(deck)
        XCTAssertEqual(act(deck, .skip), .done, "the next card is free again")
    }

    /// The card the warning was for goes away (deleted in Photos) before the sheet is answered, and the next card
    /// has loaded by then. The answer was for A: it must not decide anything for B.
    private func deckWithAWarningForACardThatThenVanishes() async -> (AppModel, DeckModel) {
        let app = await makeApp(sharedLibrary)
        let deck = await makeDeck(app)
        loaded(deck)
        act(deck, .delete)
        XCTAssertEqual(deck.warning?.id, "A")
        await scanner.queueRemoval(["A"])
        await app.reconcileNow()
        deck.itemsChanged()
        XCTAssertEqual(deck.current?.id, "B")
        loaded(deck)
        return (app, deck)
    }

    func test_aDeleteAnswerCannotLandOnAnotherCard() async {
        let (app, deck) = await deckWithAWarningForACardThatThenVanishes()
        deck.answerWarning(.delete)
        XCTAssertTrue(app.deleteList.isEmpty, "the answer was for A, and B must not be deleted by it")
        XCTAssertEqual(deck.current?.id, "B")
        XCTAssertNil(deck.warning)
    }

    func test_aKeepAnswerCannotLandOnAnotherCard() async {
        let (app, deck) = await deckWithAWarningForACardThatThenVanishes()
        deck.answerWarning(.keep)
        XCTAssertTrue(app.decisions.keptIDsNewestFirst.isEmpty, "B must not be kept by an answer meant for A")
        XCTAssertEqual(deck.current?.id, "B")
    }

    func test_aDontAskAnswerCannotLandOnAnotherCardEither() async {
        let (app, deck) = await deckWithAWarningForACardThatThenVanishes()
        deck.answerWarning(.dontAskAgain)
        XCTAssertTrue(app.deleteList.isEmpty)
        XCTAssertEqual(act(deck, .delete), .needsWarning, "and the deck was not silenced")
    }

    func test_aRefusedSwipeEndDoesNotReleaseAnotherCardsClaim() async {
        let app = await makeApp(library)
        let deck = await makeDeck(app)
        loaded(deck)
        XCTAssertTrue(deck.beginLeaving("A"))
        XCTAssertEqual(deck.decide(.keep, for: "B", viaSwipe: true), .refused)
        XCTAssertEqual(deck.leaving, "A", "B's stale swipe must not clear A's claim")
        XCTAssertEqual(deck.decide(.keep, for: "A", viaSwipe: true), .done)
        XCTAssertNil(deck.leaving)
    }

    func test_dismissingTheWarningSheetDecidesNothingAndFreesTheDeck() async {
        let app = await makeApp(sharedLibrary)
        let deck = await makeDeck(app)
        loaded(deck)
        XCTAssertEqual(act(deck, .delete), .needsWarning)
        deck.dismissWarning()
        XCTAssertNil(deck.warning)
        XCTAssertTrue(app.deleteList.isEmpty)
        XCTAssertEqual(act(deck, .delete), .needsWarning, "the next Delete asks again")
        deck.dismissWarning()
        XCTAssertEqual(act(deck, .skip), .done, "everything works after a dismissal")
        XCTAssertTrue(deck.canUndo)
    }

    func test_aWarningInsideSeeItBiggerNeverTouchesTheDecksOwnSheet() async {
        let app = await makeApp(sharedLibrary)
        let deck = await makeDeck(app)
        loaded(deck)
        XCTAssertTrue(deck.needsWarning(for: "A"))
        XCTAssertNil(deck.warning, "asking must not raise the deck's sheet")
        deck.answer(.dontAskAgain, for: "A")
        XCTAssertEqual(app.deleteList.map(\.id), ["A"])
        XCTAssertEqual(deck.current?.id, "B")
        loaded(deck)
        XCTAssertFalse(deck.needsWarning(for: "B"))
        deck.answer(.delete, for: "A")  // a late answer for the old card
        XCTAssertEqual(app.deleteList.map(\.id), ["A"])
    }

    func test_needsWarningIsExactlyTheOutcomeForDelete() async {
        let app = await makeApp(sharedLibrary)
        let deck = await makeDeck(app)
        XCTAssertEqual(deck.outcome(for: .delete, cardID: "A"), .refused, "not loaded yet")
        XCTAssertFalse(deck.needsWarning(for: "A"))
        loaded(deck)
        XCTAssertEqual(deck.outcome(for: .delete, cardID: "A"), .needsWarning)
        XCTAssertTrue(deck.needsWarning(for: "A"))
        XCTAssertFalse(deck.needsWarning(for: "B"), "a card that is not on screen never warns")
        XCTAssertEqual(deck.outcome(for: .delete, cardID: "B"), .refused)
        XCTAssertTrue(deck.beginLeaving("A"))
        XCTAssertEqual(deck.needsWarning(for: "A"), deck.outcome(for: .delete, cardID: "A") == .needsWarning)
        XCTAssertFalse(deck.needsWarning(for: "A"), "mid-swipe is refused, so it cannot warn")
    }

    // MARK: From a Home row

    func test_aDeckFromAHomeRowIgnoresTheTabTogglesAndFollowsTheSetting() {
        var settings = AppSettings()
        settings.skipFavouritesInDecks = false
        let launch = DeckLaunch.fromHomeRow(.period(PeriodKey(year: 2026, month: 1)), settings: settings)
        XCTAssertFalse(launch.options.videosOnly)
        XCTAssertFalse(launch.options.skipFavourites)
        XCTAssertEqual(launch.options.library, .all)
        XCTAssertTrue(DeckLaunch.fromHomeRow(.biggestFirst, settings: AppSettings()).options.skipFavourites)
    }

    func test_aFavouritesOnlyDeckThatSkipsFavouritesExplainsItself() async {
        var query = ItemQuery()
        query.favourites = .only
        let app = await makeApp([entry("A", bytes: 300, favourite: true), entry("B", bytes: 200, favourite: true), entry("C", bytes: 100)])
        let deck = await makeDeck(app, kind: .query(query))
        XCTAssertEqual(deck.count, 0)
        XCTAssertEqual(deck.emptyReason, .onlyFavourites(2))
        let open = await makeDeck(app, kind: .query(query), skipFavourites: false)
        XCTAssertEqual(open.count, 2)
        XCTAssertNil(open.emptyReason)
    }

    func test_aDeckSmallerThanTheListThatOpenedItSaysSo() async {
        let app = await makeApp([entry("A", bytes: 300, favourite: true), entry("B", bytes: 200), entry("C", bytes: 100)])
        app.addToList(["C"])
        let deck = await makeDeck(app)
        XCTAssertEqual(deck.overview?.total.count, 3)
        XCTAssertEqual(deck.overview?.left, 1)
        XCTAssertEqual(deck.note, .both)
        deck.mediaPhase(.loaded, for: "B")
        act(deck, .keep)
        XCTAssertNil(deck.note, "only over the first card")
    }

    func test_finishingTheLastCardShowsTheSummary() async {
        let app = await makeApp([entry("A", bytes: 300)])
        let deck = await makeDeck(app)
        act(deck, .keep)
        XCTAssertEqual(deck.stage, .summary)
        XCTAssertEqual(deck.looked, 1)
    }

    // MARK: Reminder

    private func deleteOne(_ deck: DeckModel) {
        loaded(deck)
        act(deck, .delete)
    }

    func test_everyTwentiethDeleteShowsTheReminderOnceAndKeepGoingResumes() async {
        let app = await makeApp((0..<45).map { entry("I\($0)", bytes: Int64(1000 - $0)) })
        let deck = await makeDeck(app)
        for _ in 0..<19 { deleteOne(deck) }
        XCTAssertEqual(deck.stage, .playing)
        deleteOne(deck)
        XCTAssertEqual(deck.stage, .summary)
        XCTAssertEqual(deck.summaryKind, .reminder)
        XCTAssertEqual(deck.addedThisDeck.count, 20)
        deck.keepGoing()
        XCTAssertEqual(deck.stage, .playing)

        deck.undo()
        XCTAssertEqual(deck.addedThisDeck.count, 19)
        deleteOne(deck)
        XCTAssertEqual(deck.addedThisDeck.count, 20)
        XCTAssertEqual(deck.stage, .playing, "reaching 20 again after an undo is not a new reminder")

        for _ in 0..<19 { deleteOne(deck) }
        XCTAssertEqual(deck.stage, .playing, "at 39")
        deleteOne(deck)
        XCTAssertEqual(deck.stage, .summary)
        XCTAssertEqual(deck.summaryKind, .reminder, "40 reminds again")
    }

    /// The reminder is about what waits on the delete list, not about what this deck ever put there.
    func test_theReminderCountsOnlyWhatIsStillOnTheDeleteList() async {
        let app = await makeApp((0..<45).map { entry("I\($0)", bytes: Int64(1000 - $0)) })
        let deck = await makeDeck(app)
        for _ in 0..<12 { deleteOne(deck) }
        app.clearDeleteList()
        deck.decisionsChanged()
        for _ in 0..<8 { deleteOne(deck) }
        XCTAssertEqual(deck.addedThisDeck.count, 20, "what the goose answers to still counts every Delete")
        XCTAssertEqual(deck.stage, .playing, "only 8 are on the list")
        XCTAssertEqual(deck.listedThisDeck, app.deleteListTally, "count and bytes")
        for _ in 0..<12 { deleteOne(deck) }
        XCTAssertEqual(deck.summaryKind, .reminder, "20 really are on the list now")
        XCTAssertEqual(deck.stage, .summary)
        XCTAssertEqual(deck.listedThisDeck.count, 20)
    }

    /// Items on the list from elsewhere are not this deck's.
    func test_theReminderLeavesOutWhatOtherScreensPutOnTheList() async {
        let app = await makeApp(library)
        app.addToList(["C"])
        let deck = await makeDeck(app)
        deleteOne(deck)
        XCTAssertEqual(deck.listedThisDeck, Tally(count: 1, bytes: 300))
    }

    /// Deleted for real from the reminder: it must not stay up saying "0 on your delete list", and the next 20 remind.
    func test_emptyingTheListFromTheReminderGoesBackToTheCardsAndTheNextTwentyRemind() async {
        let app = await makeApp((0..<45).map { entry("I\($0)", bytes: Int64(1000 - $0)) })
        let deck = await makeDeck(app)
        for _ in 0..<20 { deleteOne(deck) }
        XCTAssertEqual(deck.summaryKind, .reminder)
        app.clearDeleteList()
        deck.decisionsChanged()
        XCTAssertEqual(deck.stage, .playing)
        for _ in 0..<19 { deleteOne(deck) }
        XCTAssertEqual(deck.stage, .playing)
        deleteOne(deck)
        XCTAssertEqual(deck.stage, .summary, "another 20 on the list")
        XCTAssertEqual(deck.summaryKind, .reminder)
    }

    // MARK: A deck with no cards

    private func until(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    func test_aDeckWithNoCardsFillsWhenTheListIsEmptied() async {
        let app = await makeApp(library)
        app.addToList(library.map(\.id))
        let deck = await makeDeck(app)
        XCTAssertEqual(deck.emptyReason, .allListed)
        app.clearDeleteList()
        deck.decisionsChanged()
        await until { deck.current != nil }
        XCTAssertEqual(deck.current?.id, "A")
        XCTAssertEqual(deck.count, 3)
        XCTAssertNil(deck.emptyReason)
        XCTAssertEqual(deck.stage, .playing)
    }

    func test_aDeckWithNoCardsSaysWhyAgainWhenTheItemsAreGone() async {
        let app = await makeApp(library)
        app.addToList(library.map(\.id))
        let deck = await makeDeck(app)
        app.libraryNoLongerHolds(library.map(\.id))
        deck.itemsChanged()
        await until { deck.emptyReason == .nothingHere }
        XCTAssertEqual(deck.emptyReason, .nothingHere, "not 'everything is on your delete list'")
    }

    /// The list is emptied, and its items leave the library while the deck is still being built again from them.
    func test_aRefillLeavesOutItemsThatVanishWhileItBuilds() async {
        let app = await makeApp(library)
        app.addToList(library.map(\.id))
        let deck = await makeDeck(app)
        app.clearDeleteList()
        deck.decisionsChanged()
        await Task.yield()  // the rebuild has read the items by now
        app.libraryNoLongerHolds(library.map(\.id))
        deck.itemsChanged()
        await until { deck.emptyReason == .nothingHere }
        XCTAssertEqual(deck.emptyReason, .nothingHere, "not the end of a deck nobody saw")
        XCTAssertEqual(deck.count, 0)
    }

    func test_aChangeDuringTheFirstBuildOfAnEmptyDeckIsNotMissed() async {
        let app = await makeApp(library)
        app.addToList(library.map(\.id))
        let deck = DeckModel(launch: DeckLaunch(kind: .biggestFirst, options: DeckOptions()), app: app)
        let first = Task { await deck.prepare() }
        await Task.yield()  // the first build has read the decisions by now
        app.clearDeleteList()
        deck.decisionsChanged()
        await first.value
        await until { deck.current != nil }
        XCTAssertEqual(deck.current?.id, "A")
    }

    func test_aDeckWithCardsKeepsItsPlaceAndUndoWhenTheListIsEmptied() async {
        let app = await makeApp(library)
        app.addToList(["C"])
        let deck = await makeDeck(app)
        act(deck, .keep)
        app.clearDeleteList()
        deck.decisionsChanged()
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(deck.current?.id, "B")
        XCTAssertEqual(deck.count, 2)
        XCTAssertTrue(deck.canUndo)
    }

    func test_undoFromTheReminderGoesBackToPlaying() async {
        let app = await makeApp((0..<25).map { entry("I\($0)", bytes: Int64(1000 - $0)) })
        let deck = await makeDeck(app)
        for _ in 0..<20 { deleteOne(deck) }
        XCTAssertEqual(deck.stage, .summary)
        deck.undo()
        XCTAssertEqual(deck.stage, .playing)
        XCTAssertEqual(deck.addedThisDeck.count, 19)
    }

    /// The last card vanishes (deleted in Photos) while the reminder is up: Keep going must land on the end summary,
    /// never on a deck with no card and no empty-state text.
    func test_keepGoingAfterTheLastCardVanishedShowsTheEndSummary() async {
        let app = await makeApp((0..<21).map { entry("I\($0)", bytes: Int64(1000 - $0)) })
        let deck = await makeDeck(app)
        for _ in 0..<20 { deleteOne(deck) }
        XCTAssertEqual(deck.summaryKind, .reminder)
        let last = deck.current?.id ?? ""
        XCTAssertEqual(last, "I20")
        await scanner.queueRemoval([last])
        await app.reconcileNow()
        deck.itemsChanged()
        XCTAssertNil(deck.current)
        XCTAssertFalse(deck.canKeepGoing)
        deck.keepGoing()
        XCTAssertEqual(deck.stage, .summary)
        XCTAssertEqual(deck.summaryKind, .ending)
    }

    /// The end summary can take over from the reminder (Keep going with no card left shows it).
    func test_theEndSummaryTakesOverFromTheReminder() async {
        let app = await makeApp((0..<25).map { entry("I\($0)", bytes: Int64(1000 - $0)) })
        let deck = await makeDeck(app)
        for _ in 0..<20 { deleteOne(deck) }
        XCTAssertEqual(deck.summaryKind, .reminder)
        deck.showSummary()
        XCTAssertEqual(deck.summaryKind, .ending)
    }

    func test_theDeckEndingOnTheTwentiethShowsTheEndSummaryNotTheReminder() async {
        let app = await makeApp((0..<20).map { entry("I\($0)", bytes: Int64(1000 - $0)) })
        let deck = await makeDeck(app)
        for _ in 0..<20 { deleteOne(deck) }
        XCTAssertEqual(deck.stage, .summary)
        XCTAssertEqual(deck.summaryKind, .ending)
        XCTAssertNil(deck.current)
    }

    func test_firstAddFromADeckSaysNothingIsDeletedYet() async {
        let app = await makeApp(library)
        let deck = await makeDeck(app)
        loaded(deck)
        act(deck, .delete)
        XCTAssertEqual(app.undo?.message, "Added to your delete list. Nothing is deleted yet.")
    }

    // MARK: See it bigger

    func test_aPictureThatLoadedInSeeItBiggerLetsTheFailedCardBeDeleted() async {
        let deck = await makeDeck(await makeApp(library))
        deck.mediaPhase(.failed, for: "A")
        XCTAssertEqual(deck.outcome(for: .delete, cardID: "A"), .refused)
        deck.loadedBigger("A")
        XCTAssertEqual(deck.outcome(for: .delete, cardID: "A"), .done)
        // The card trying its own picture again takes nothing back.
        deck.mediaPhase(.loading, for: "A")
        deck.mediaPhase(.failed, for: "A")
        XCTAssertEqual(deck.outcome(for: .delete, cardID: "A"), .done)
    }

    func test_seeItBiggerCountsOnlyForItsOwnCard() async {
        let deck = await makeDeck(await makeApp(library))
        deck.loadedBigger("B")
        XCTAssertEqual(deck.outcome(for: .delete, cardID: "A"), .refused)
        deck.loadedBigger("A")
        act(deck, .keep)
        XCTAssertEqual(deck.current?.id, "B")
        deck.mediaPhase(.failed, for: "B")
        XCTAssertEqual(deck.outcome(for: .delete, cardID: "B"), .refused)
    }

    // MARK: Autoplay

    func test_autoplayNeedsTheSystemSettingAndAFreeConnectionOrTheCellularChoice() {
        func allows(_ system: Bool, _ expensive: Bool, _ constrained: Bool, _ cellular: Bool) -> Bool {
            AutoplayPolicy.allows(systemAllows: system, expensive: expensive, constrained: constrained, onCellularSetting: cellular)
        }
        XCTAssertTrue(allows(true, false, false, false))
        XCTAssertFalse(allows(false, false, false, true), "the system setting always wins")
        XCTAssertFalse(allows(true, true, false, false))
        XCTAssertFalse(allows(true, false, true, false), "Low Data Mode counts as expensive")
        XCTAssertTrue(allows(true, true, false, true))
    }

    // MARK: Viewer buttons

    func test_deleteFromViewerAddsWithUndoAndTakesOffWithUndo() async {
        let app = await makeApp(library)
        app.toggleOnListFromViewer("A")
        XCTAssertEqual(app.deleteList.map(\.id), ["A"])
        XCTAssertNotNil(app.undo?.undoAction, "the first add explains itself and can still be undone")
        XCTAssertEqual(app.undo?.message, "Added to your delete list. Nothing is deleted yet.")
        app.performUndo()
        XCTAssertTrue(app.deleteList.isEmpty)
        app.toggleOnListFromViewer("A")
        app.toggleOnListFromViewer("A")
        XCTAssertTrue(app.deleteList.isEmpty)
        XCTAssertNotNil(app.undo?.undoAction)
    }

    func test_takingOffKeptIsUndoable() async {
        let app = await makeApp(library)
        app.keep(["A"])
        app.takeOffKept(["A"])
        XCTAssertTrue(app.decisions.keptIDsNewestFirst.isEmpty)
        app.performUndo()
        XCTAssertEqual(app.decisions.keptIDsNewestFirst, ["A"])
    }

    // MARK: Cost of a decision

    /// Carry 3: one decision recomputes the delete list on the main actor.
    func test_timingOfOneDecisionOnA30kLibrary() async {
        let calendar = Calendar.current
        let base = Date(timeIntervalSince1970: 1_500_000_000)
        let big = (0..<30_000).map { index -> LibraryItem in
            let when = calendar.date(byAdding: .day, value: -(index % 1800), to: base) ?? base
            return entry("I\(index)", bytes: Int64(1_000_000 + (index * 7919) % 900_000_000),
                         favourite: index % 40 == 0, kind: index % 9 == 0 ? .video : .photo, created: when)
        }
        let app = await makeApp(big)
        let clock = ContinuousClock()
        func milliseconds(_ duration: Duration) -> Double {
            Double(duration.components.attoseconds) / 1e15 + Double(duration.components.seconds) * 1000
        }
        let runs = 40
        let keeping = milliseconds(clock.measure {
            for index in 0..<runs { app.keep(["I\(index + 100)"]) }
        }) / Double(runs)
        let listing = milliseconds(clock.measure {
            for index in 0..<runs { app.addToList(["I\(index + 500)"]) }
        }) / Double(runs)
        print("TIMING per decision on 30k items (main actor): keep \(keeping) ms, add to list \(listing) ms")
        XCTAssertLessThan(keeping, 16)
        XCTAssertLessThan(listing, 16)
        XCTAssertEqual(app.decisions.keptIDsNewestFirst.count, runs)
    }

    // MARK: Swipe-first words

    func test_checkAndDeleteControlSaysHowManyAndHowBig() {
        XCTAssertEqual(DeckCopy.checkAndDelete(count: 1, bytes: 4_200_000_000, unknownSize: 0),
                       "Check and delete · 1 item · 4.2\u{00A0}GB")
        XCTAssertEqual(DeckCopy.checkAndDelete(count: 12, bytes: 4_200_000_000, unknownSize: 0),
                       "Check and delete · 12 items · 4.2\u{00A0}GB")
    }

    func test_checkAndDeleteNeverShowsAZeroSizeWhenNoSizeIsKnown() {
        XCTAssertEqual(DeckCopy.checkAndDelete(count: 2, bytes: 0, unknownSize: 2), "Check and delete · 2 items · size unknown")
    }

    func test_aMilestoneIsSaidAsASizeOnTheDeleteList() {
        XCTAssertEqual(DeckCopy.milestoneAnnouncement(bytes: 4_000_000_000), "\(ByteFormat.string(4_000_000_000)) on your delete list")
        XCTAssertTrue(DeckCopy.milestoneAnnouncement(bytes: 4_000_000_000).hasPrefix("4"))
    }

    func test_endLineNamesTheDeck() {
        XCTAssertEqual(DeckCopy.endLine(deckName: "Biggest first"), "You've seen everything in Biggest first")
    }

    func test_captionReplacesTheCountOnlyForBiggestDecksWhileTheFirstScanRuns() {
        let biggest = DeckLaunch(kind: .biggestFirst, options: DeckOptions())
        var videosOnly = DeckOptions()
        videosOnly.videosOnly = true
        let videos = DeckLaunch(kind: .biggestFirst, options: videosOnly)
        let surprise = DeckLaunch(kind: .surprise(seed: 1), options: DeckOptions())
        XCTAssertTrue(DeckCopy.showsFindingCaption(biggest, hasFullItemSet: false))
        XCTAssertTrue(DeckCopy.showsFindingCaption(videos, hasFullItemSet: false))
        XCTAssertFalse(DeckCopy.showsFindingCaption(surprise, hasFullItemSet: false), "other decks keep the count")
        XCTAssertFalse(DeckCopy.showsFindingCaption(biggest, hasFullItemSet: true), "the scan is over")
        XCTAssertEqual(DeckCopy.findingCaption, "Still finding your biggest items…")
    }
}

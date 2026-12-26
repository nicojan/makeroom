import Testing
@testable import MakeRoom

/// When a deck card's video may start, and when a card that could not load tries again.
@MainActor
@Suite struct MediaViewTests {
    @Test func aVideoThatMayNotPlayIsNeverAskedFor() async {
        var asked = false
        let result = await PlayerStart.item(mayPlay: { false }, request: { asked = true; return .success(1) })
        #expect(result == .failure(.cancelled))
        #expect(asked == false)
    }

    @Test func aConnectionThatTurnsCellularWhileTheVideoIsFetchedStopsIt() async {
        var allowed = true
        let result = await PlayerStart.item(mayPlay: { allowed }, request: { allowed = false; return .success(1) })
        #expect(result == .failure(.cancelled))
    }

    @Test func anAllowedVideoPlaysAndAFailureIsPassedOn() async {
        #expect(await PlayerStart.item(mayPlay: { true }, request: { .success(1) }) == .success(1))
        let failed: Result<Int, MediaLoadError> = await PlayerStart.item(mayPlay: { true }, request: { .failure(.failed) })
        #expect(failed == .failure(.failed))
    }

    @Test func aFailedCardTriesAgainWhenTheAppOrTheConnectionComesBack() {
        for autoplay in [true, false] {
            #expect(MediaRetry.isDue(phase: .failed, mode: .card(autoplay: autoplay), couldReach: false, canReach: true))
        }
    }

    @Test func nothingElseTriesAgainByItself() {
        let card = MediaView.Mode.card(autoplay: false)
        #expect(!MediaRetry.isDue(phase: .loaded, mode: card, couldReach: false, canReach: true))
        #expect(!MediaRetry.isDue(phase: .loading, mode: card, couldReach: false, canReach: true))
        #expect(!MediaRetry.isDue(phase: .failed, mode: card, couldReach: true, canReach: false))
        #expect(!MediaRetry.isDue(phase: .failed, mode: .preview, couldReach: false, canReach: true))
    }

    @Test func aLoadThatFailsAfterTheConnectionCameBackTriesOnceMore() {
        #expect(MediaRetry.isDueAfterFailure(returnsAtStart: 0, returns: 1))
        #expect(!MediaRetry.isDueAfterFailure(returnsAtStart: 1, returns: 1))
    }
}

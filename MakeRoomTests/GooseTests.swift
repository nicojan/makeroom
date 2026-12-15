import CoreGraphics
import MakeRoomCore
import Testing
@testable import MakeRoom

@Suite struct GooseTests {
    // MARK: SVG paths

    @Test func absoluteCommandsBuildTheRightBounds() {
        let path = SVGPath.parse("M10 20 L30 20 L30 50 Z")
        #expect(path.boundingRect == CGRect(x: 10, y: 20, width: 20, height: 30))
    }

    @Test func relativeCommandsFollowTheCurrentPoint() {
        // h and v from the leg paths, q from the feet.
        let path = SVGPath.parse("M104 166 v34 h-10")
        #expect(path.currentPoint == CGPoint(x: 94, y: 200))
        let foot = SVGPath.parse("M110 198 q-16 0 -24 8 q2 4 8 4 h18 q4 -2 4 -6 q0 -6 -6 -6z")
        // Closing returns to the start.
        #expect(foot.currentPoint == CGPoint(x: 110, y: 198))
    }

    @Test func numbersWithoutSpacesAndWithDecimalsParse() {
        let path = SVGPath.parse("M.5-1.5L2,3")
        #expect(path.boundingRect == CGRect(x: 0.5, y: -1.5, width: 1.5, height: 4.5))
    }

    @Test func cubicCurvesEndWhereTheyShould() {
        let path = SVGPath.parse("M176 126 C192 120 206 122 216 130")
        #expect(path.currentPoint == CGPoint(x: 216, y: 130))
    }

    @Test func everyGoosePathParsesToSomething() {
        for source in GooseArt.allPathSources {
            #expect(!SVGPath.parse(source).isEmpty, "\(source)")
        }
    }

    @Test func garbageGivesAnEmptyPathNotACrash() {
        #expect(SVGPath.parse("hello").isEmpty)
        #expect(SVGPath.parse("M10").isEmpty)
        // A broken number must not shift the pairs after it into a wrong but drawable shape.
        #expect(SVGPath.parse("M10 - 20 L30 40").isEmpty)
    }

    @Test func realGooseShapesLandWhereTheMockupDrewThem() {
        let body = SVGPath.parse(GooseArt.body).boundingRect
        #expect(abs(body.minX - 70) < 1 && abs(body.maxX - 188) < 2)
        #expect(abs(body.minY - 92) < 2 && abs(body.maxY - 178) < 2)
        let beak = SVGPath.parse(GooseArt.beak).boundingRect
        #expect(abs(beak.minX - 40) < 1 && abs(beak.maxX - 61) < 1)
    }

    @Test func theBroomNeverLeavesTheDrawingInAnyFrame() {
        let moves = [GooseMove.flick, .sweep, .hop, .sweepingLoop]
        for move in moves {
            for step in 0...Int(move.duration * 100) {
                let pose = move.pose(at: Double(step) / 100)
                for point in GooseArt.broomOutline(pose) {
                    #expect(GooseArt.canvas.contains(point), "\(pose) puts \(point) outside")
                }
            }
        }
        #expect(GooseArt.canvas.contains(GooseArt.footprint))
    }

    // MARK: The broom stays in the beak

    @Test func sweepPoseKeepsTheGripAtTheBeak() {
        // The stand pose holds the grip at (50, 43). Bending the head down about the neck's base must carry the grip
        // with it, to the point the v8 mockup drew by hand.
        let grip = GoosePose.sweep.gripPoint
        #expect(abs(grip.x - 8.6) < 0.5)
        #expect(abs(grip.y - 85.0) < 0.5)
        #expect(GoosePose.stand.gripPoint == CGPoint(x: 50, y: 43))
    }

    // MARK: Reactions

    @Test func aGrowingListFlicks() {
        let reaction = GooseReaction.forChange(from: Tally(count: 1, bytes: 3_000_000), to: Tally(count: 2, bytes: 6_000_000))
        #expect(reaction == .flick)
    }

    @Test func aBigItemGetsTheFullSweep() {
        let reaction = GooseReaction.forChange(from: Tally(count: 1, bytes: 3_000_000), to: Tally(count: 2, bytes: 303_000_000))
        #expect(reaction == .sweep)
    }

    @Test func manyItemsAtOnceAddingUpToALotSweep() {
        let reaction = GooseReaction.forChange(from: .zero, to: Tally(count: 40, bytes: 400_000_000))
        #expect(reaction == .sweep)
    }

    @Test func aShrinkingOrSameListDoesNothing() {
        #expect(GooseReaction.forChange(from: Tally(count: 2, bytes: 9), to: Tally(count: 1, bytes: 4)) == nil)
        #expect(GooseReaction.forChange(from: Tally(count: 2, bytes: 9), to: Tally(count: 2, bytes: 9)) == nil)
    }

    @Test func inADeckEveryDeleteIsASweepHoweverSmall() {
        // The deck's goose stands on the photo and sweeps it off on every Delete, not only the big ones.
        let small = GooseReaction.forChange(
            from: Tally(count: 1, bytes: 3_000_000), to: Tally(count: 2, bytes: 4_000_000), alwaysSweeps: true)
        #expect(small == .sweep)
        #expect(GooseReaction.forChange(from: Tally(count: 2, bytes: 9), to: Tally(count: 1, bytes: 4), alwaysSweeps: true) == nil)
    }

    @Test func aMilestoneCuesThePleasedHop() {
        #expect(GooseMove.forReaction(.hop) == .hop)
        #expect(GooseMove.forReaction(.sweep) == .sweep)
    }

    @Test func theBroomAtRestClearsTheDecksCaption() {
        // The goose stands on the photo's top corner and its broom reaches above it. At rest it must stay in the gap
        // under the count beneath the deck's name; a sweep's or hop's tip may slip behind the opaque header.
        let rise = GooseArt.broomRise(.stand, height: GooseSize.onCardLargest)
        #expect(rise > 0, "the broom does reach above the goose")
        #expect(rise <= MainDeckScreen.headerGap + MainDeckScreen.cardTopPadding, "rise \(rise)")
    }

    @Test func theDeckGooseFitsTheCard() {
        // 160 pt on a phone-sized card, never more than 40 % of its width or 45 % of its height.
        #expect(GooseSize.onCard(CGSize(width: 408, height: 610)) == 160)
        #expect(abs(GooseSize.onCard(CGSize(width: 343, height: 610)) - 137.2) < 0.001)
        #expect(GooseSize.onCard(CGSize(width: 408, height: 220)) == 99)
    }

    @MainActor @Test func thePinnedDecksToastFloatsUnderTheGooseAndWaitsForTheCard() {
        // Over a card the toast floats just under the goose on the picture's top corner; over the goose it hid its
        // sweep. Before the card is measured (its first frame) there is no such place: the toast waits, rather than
        // flashing over the goose at the top. Off a card (the summary, an empty deck) it floats at the top.
        let card = CGSize(width: 370, height: 520)
        #expect(MainDeckScreen.toastDrop(overCard: true, cardSize: card)
            == MainDeckScreen.cardTopPadding + GooseSize.onCard(card))
        #expect(MainDeckScreen.toastDrop(overCard: true, cardSize: nil) == nil, "the first frame holds the toast back")
        #expect(MainDeckScreen.toastDrop(overCard: false, cardSize: nil) == 0)
        #expect(MainDeckScreen.toastDrop(overCard: false, cardSize: card) == 0)
    }

    // MARK: Moves

    @Test func everyOneOffMoveStartsAndEndsStanding() {
        for move in [GooseMove.flick, .sweep, .hop] {
            #expect(move.pose(at: 0) == .stand)
            #expect(move.pose(at: move.duration) == .stand)
            #expect(move.pose(at: move.duration + 5) == .stand)
        }
    }

    @Test func movesStayWithinTheirPromisedLength() {
        #expect(GooseMove.flick.duration <= 0.35)
        #expect(GooseMove.sweep.duration <= 0.7)
        #expect(GooseMove.hop.duration <= 0.45)
        #expect(GooseMove.forReaction(.flick) == .flick)
        #expect(GooseMove.forReaction(.sweep) == .sweep)
    }

    @Test func theSweepIsOneBigStrokeTowardsTheTrashCan() {
        // Nico (Ruling 78): one big sweep, not a swish back and forth. The broom winds up behind, then swings forward
        // (towards the trash can, down and to the goose's front) in one stroke, then only comes back to standing.
        let move = GooseMove.sweep
        let angles = stride(from: 0.0, through: move.duration, by: 0.01).map { move.pose(at: $0).broom }
        let low = angles.firstIndex(of: angles.min()!)!
        let high = angles.firstIndex(of: angles.max()!)!
        #expect(angles[low] < GoosePose.stand.broom, "winds up behind first")
        #expect(low < high)
        #expect(angles[high] >= GoosePose.sweep.broom, "the stroke reaches the ground in front")
        #expect(zip(angles[low...high], angles[low...high].dropFirst()).allSatisfy { $0 <= $1 + 1e-9 }, "one stroke forward")
        #expect(zip(angles[high...], angles[high...].dropFirst()).allSatisfy { $0 >= $1 - 1e-9 }, "then straight back")
        // The stroke lands while the card shrinks into the trash can (0.4 s).
        #expect(Double(high) * 0.01 <= 0.4)
        #expect(move.pose(at: Double(high) * 0.01).head <= GoosePose.sweep.head + 1e-9, "head down with it")
    }

    @Test func theFlickIsAFlick() {
        let middle = GooseMove.flick.pose(at: 0.05)
        #expect(middle.broom > 37 && middle.broom < 75)
    }

    @Test func theLoopJoinsUpWithoutAJump() {
        let loop = GooseMove.sweepingLoop
        #expect(loop.pose(at: 0) == loop.pose(at: loop.duration))
    }

    @Test func blinkGapsStayInRange() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            let gap = GooseTiming.nextBlinkGap(using: &generator)
            #expect(gap >= 3 && gap <= 6)
        }
    }

    // MARK: Milestone hop

    @Test func theHopPlaysWhenNothingNewerArrived() {
        let sweep = GooseCue(id: 4, reaction: .sweep)
        #expect(GooseCue.hopStillDue(cueWhenCelebrating: sweep, now: sweep))
        #expect(GooseCue.hopStillDue(cueWhenCelebrating: nil, now: nil))
    }

    @Test func aNewerDeletesSweepIsNeverReplacedByTheHop() {
        let first = GooseCue(id: 4, reaction: .sweep)
        let second = GooseCue(id: 5, reaction: .sweep)
        #expect(!GooseCue.hopStillDue(cueWhenCelebrating: first, now: second))
    }

    // MARK: Deck screen

    @Test func theSpinnerStaysOutOfTheFade() {
        #expect(DeckFade.opacity(stage: .preparing, fade: 0) == 1)
        #expect(DeckFade.opacity(stage: .playing, fade: 0) == 0)
        #expect(DeckFade.opacity(stage: .summary, fade: 0.4) == 0.4)
    }

    @Test func tileIconsStopGrowingAtTheLargestText() {
        #expect(DeckIconDisc.cappedSize(40) == 40)
        #expect(DeckIconDisc.cappedSize(100) == DeckIconDisc.largestSize)
    }
}

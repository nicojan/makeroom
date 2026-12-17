import CoreGraphics
import Testing
@testable import MakeRoom

/// Pinch to zoom on the deck's photo (Nico, 2026-12-12: it stays zoomed until pinched or double-tapped back out).
@Suite struct CardZoomTests {
    private let photo = CGSize(width: 400, height: 600)

    @Test func aPinchScalesFromWhereThePreviousPinchLeftOff() {
        #expect(CardZoom.scale(from: 2, pinch: 1.5) == 3)
    }

    @Test func zoomStaysBetweenOneAndFive() {
        #expect(CardZoom.scale(from: 4, pinch: 2) == 5)
        #expect(CardZoom.scale(from: 1, pinch: 0.5) == 1)
    }

    @Test func aPinchThatEndsNearlyAtOneSettlesAtOne() {
        #expect(CardZoom.settled(1.04) == 1)
        #expect(CardZoom.settled(1.5) == 1.5)
    }

    @Test func theZoomedPhotoCannotBeMovedPastItsEdges() {
        // At 2x the photo is 800 x 1200 in a 400 x 600 frame: it can move 200 sideways and 300 up or down.
        #expect(CardZoom.clampedPan(CGSize(width: 500, height: -900), scale: 2, in: photo) == CGSize(width: 200, height: -300))
        #expect(CardZoom.clampedPan(CGSize(width: -50, height: 40), scale: 2, in: photo) == CGSize(width: -50, height: 40))
    }

    @Test func atNormalSizeThePhotoDoesNotMove() {
        #expect(CardZoom.clampedPan(CGSize(width: 80, height: 80), scale: 1, in: photo) == .zero)
    }

    @Test func doubleTapZoomsInThenBackOut() {
        #expect(CardZoom.doubleTapped(from: 1) == 2.5)
        #expect(CardZoom.doubleTapped(from: 3.2) == 1)
    }

    @Test func swipingIsOffOnlyWhileZoomed() {
        #expect(CardZoom.isZoomed(1) == false)
        #expect(CardZoom.isZoomed(1.2))
    }

    // MARK: Moving the zoomed photo

    @Test func aFingerLeftOverFromAPinchMovesThePhotoOnlyByWhatItDoesNext() {
        let pinched = CardPan().pinched(to: 3, in: photo)
        let first = pinched.dragged(to: CGSize(width: 120, height: 40), scale: 3, in: photo)
        #expect(first.offset == .zero)
        #expect(first.dragged(to: CGSize(width: 130, height: 45), scale: 3, in: photo).offset == CGSize(width: 10, height: 5))
    }

    @Test func aNewDragMovesThePhotoFromWhereTheLastOneLeftIt() {
        // Lifted or cancelled by the system alike.
        let left = CardPan().dragged(to: CGSize(width: 50, height: 20), scale: 3, in: photo).released()
        #expect(left.offset == CGSize(width: 50, height: 20))
        #expect(left.dragged(to: CGSize(width: 10, height: 0), scale: 3, in: photo).offset == CGSize(width: 60, height: 20))
    }

    @Test func aNewTouchAfterAPinchCountsItsWholeDrag() {
        let next = CardPan().pinched(to: 3, in: photo).released()
        #expect(next.dragged(to: CGSize(width: 16, height: 0), scale: 3, in: photo).offset == CGSize(width: 16, height: 0))
    }

    // MARK: Lifting the finger

    private func end(_ width: CGFloat, _ height: CGFloat = 0, predicted: CGFloat = 0, zoomTookPart: Bool = false) -> CardDragEnd {
        .of(translation: CGSize(width: width, height: height), predicted: CGSize(width: predicted, height: 0),
            zoomTookPart: zoomTookPart)
    }

    @Test func aDragThatTookPartInAPinchNeverDecides() {
        #expect(end(-200, zoomTookPart: true) == .snapBack)
        #expect(end(200, zoomTookPart: true) == .snapBack)
        #expect(end(-40, predicted: -900, zoomTookPart: true) == .snapBack)
    }

    @Test func aPlainSwipeStillDecides() {
        #expect(end(-90) == .decide(.delete))
        #expect(end(90) == .decide(.keep))
        #expect(end(-40, predicted: -300) == .decide(.delete))
        #expect(end(-89) == .snapBack)
        #expect(end(-100, 120) == .snapBack)
    }
}

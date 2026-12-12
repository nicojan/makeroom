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
}

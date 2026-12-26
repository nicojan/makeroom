import CoreGraphics
import MakeRoomCore

/// Pinch to zoom on the deck's photo. It stays zoomed until it is pinched back out or double-tapped; while zoomed, one
/// finger moves the photo instead of swiping, and Delete and Keep still work (Nico, 2026-12-12).
enum CardZoom {
    static let largest: CGFloat = 5
    static let doubleTapScale: CGFloat = 2.5
    /// A pinch that ends this close to normal size settles at normal size, so the deck is not left slightly zoomed.
    static let snapBelow: CGFloat = 1.05

    /// The scale during a pinch that started at `base`.
    static func scale(from base: CGFloat, pinch: CGFloat) -> CGFloat {
        min(largest, max(1, base * pinch))
    }

    /// Where a pinch comes to rest.
    static func settled(_ scale: CGFloat) -> CGFloat { scale < snapBelow ? 1 : scale }

    static func isZoomed(_ scale: CGFloat) -> Bool { scale > 1 }

    static func doubleTapped(from scale: CGFloat) -> CGFloat { isZoomed(scale) ? 1 : doubleTapScale }

    /// Keeps the zoomed photo covering its frame: it moves at most half of what it grew by, each way.
    static func clampedPan(_ pan: CGSize, scale: CGFloat, in frame: CGSize) -> CGSize {
        let room = CGSize(width: frame.width * (scale - 1) / 2, height: frame.height * (scale - 1) / 2)
        return CGSize(
            width: min(room.width, max(-room.width, pan.width)),
            height: min(room.height, max(-room.height, pan.height)))
    }
}

/// Where the zoomed photo sits while one finger moves it. A drag's translation is counted from where that finger came
/// down, so after a pinch the photo moves only by what the finger does from then on.
struct CardPan: Equatable {
    private(set) var offset: CGSize = .zero
    private var base: CGSize = .zero
    /// The drag's translation that counts as "not moved yet"; nil until the first move after a pinch.
    private var origin: CGSize? = .zero

    func dragged(to translation: CGSize, scale: CGFloat, in frame: CGSize) -> CardPan {
        var next = self
        let start = origin ?? translation
        next.origin = start
        next.offset = CardZoom.clampedPan(
            CGSize(width: base.width + translation.width - start.width, height: base.height + translation.height - start.height),
            scale: scale, in: frame)
        return next
    }

    /// The photo was pinched to `scale`: it stays covering its frame, and a finger still down starts again from here.
    func pinched(to scale: CGFloat, in frame: CGSize) -> CardPan {
        var next = self
        next.offset = CardZoom.clampedPan(offset, scale: scale, in: frame)
        next.base = next.offset
        next.origin = nil
        return next
    }

    /// No finger moves the photo any more (lifted, or cancelled by the system): the next one starts from where it is.
    func released() -> CardPan {
        var next = self
        next.base = offset
        next.origin = .zero
        return next
    }
}

/// What lifting the finger off the card does.
enum CardDragEnd: Equatable {
    case decide(CardAction)
    case snapBack

    /// How far (or how hard, a third of the predicted distance) a sideways drag must go to decide.
    static let commit: CGFloat = 90

    /// `zoomTookPart`: at any time since the first finger came down the photo was pinched or zoomed. Such a drag never
    /// decides, even when the zoom is back to normal: its translation was built up by the pinch.
    static func of(translation: CGSize, predicted: CGSize, zoomTookPart: Bool) -> CardDragEnd {
        guard !zoomTookPart else { return .snapBack }
        let travelled = max(abs(translation.width), abs(predicted.width) / 3)
        guard abs(translation.width) > abs(translation.height), travelled >= commit else { return .snapBack }
        return .decide(translation.width < 0 ? .delete : .keep)
    }
}

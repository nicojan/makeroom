import CoreGraphics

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

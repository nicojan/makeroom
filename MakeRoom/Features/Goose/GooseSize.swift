import CoreGraphics

/// How big the goose stands on the deck's card (Nico's pick in the v3 mockup, 2026-12-12; the delete bar's goose retired
/// with swipe first). The UI tests compile this file too (project.yml), so they place the deck's toast under the same goose
/// the app draws instead of copying the formula.
enum GooseSize {
    /// The deck's goose, standing on the photo's top-right corner.
    static let onCardLargest: CGFloat = 160

    /// The deck's goose for a card this size: 160 pt, but never more than 40 % of the card's width or 45 % of its
    /// height, so a small card (an SE, the largest text sizes) keeps most of its picture in view.
    static func onCard(_ card: CGSize) -> CGFloat {
        min(onCardLargest, card.width * 0.4, card.height * 0.45)
    }
}

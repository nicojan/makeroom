import CoreGraphics
import Foundation
import MakeRoomCore

/// What the goose does when something lands on the delete list.
enum GooseReaction: Equatable {
    /// A quick flick of the broom, for most items.
    case flick
    /// Head down and a full sweep, for something big: the effort matches the size.
    case sweep
    /// A small, pleased hop, when the delete list passes a milestone.
    case hop

    /// An item at least this big, or several adding up to it, gets the full sweep.
    static let sweepBytes: Int64 = 250_000_000

    /// The reaction to the list going from `old` to `new`, or none when nothing was added. `alwaysSweeps` is for the
    /// deck, where the goose stands on the photo and sweeps it off on every Delete.
    static func forChange(from old: Tally, to new: Tally, alwaysSweeps: Bool = false) -> GooseReaction? {
        guard new.count > old.count else { return nil }
        return alwaysSweeps || new.bytes - old.bytes >= sweepBytes ? .sweep : .flick
    }
}

/// How big the goose stands on the deck's card (Nico's pick in the v3 mockup, 2026-12-12; the delete bar's goose retired
/// with swipe first).
enum GooseSize {
    /// The deck's goose, standing on the photo's top-right corner.
    static let onCardLargest: CGFloat = 160

    /// The deck's goose for a card this size: 160 pt, but never more than 40 % of the card's width or 45 % of its
    /// height, so a small card (an SE, the largest text sizes) keeps most of its picture in view.
    static func onCard(_ card: CGSize) -> CGFloat {
        min(onCardLargest, card.width * 0.4, card.height * 0.45)
    }
}

/// One cue to react, with a fresh id each time so two flicks in a row are two changes.
struct GooseCue: Equatable {
    let id: Int
    let reaction: GooseReaction
    /// When the list changed. A goose that appears with the change still plays a cue this fresh; an old one it never
    /// replays.
    var at = Date()

    static let freshFor: TimeInterval = 0.5

    func isFresh(now: Date = Date()) -> Bool { now.timeIntervalSince(at) < Self.freshFor }

    /// The milestone hop waits for the Delete's sweep to end. It still plays only if no newer cue (another Delete's
    /// sweep) arrived meanwhile; every Delete does one big sweep and nothing cuts it off.
    static func hopStillDue(cueWhenCelebrating: GooseCue?, now: GooseCue?) -> Bool {
        cueWhenCelebrating?.id == now?.id
    }
}

/// A movement as poses at points in time, eased between them.
struct GooseMove: Equatable {
    struct Key: Equatable {
        let time: Double
        let pose: GoosePose
    }

    let keys: [Key]
    var duration: Double { keys.last?.time ?? 0 }

    /// The pose `time` seconds in, held at the last pose after the end.
    func pose(at time: Double) -> GoosePose {
        guard let first = keys.first else { return .stand }
        guard time > first.time else { return first.pose }
        for (from, to) in zip(keys, keys.dropFirst()) where time <= to.time {
            let span = max(to.time - from.time, .ulpOfOne)
            let t = (time - from.time) / span
            let eased = t * t * (3 - 2 * t)  // smoothstep: eases out of one pose and into the next
            return GoosePose(
                head: from.pose.head + (to.pose.head - from.pose.head) * eased,
                broom: from.pose.broom + (to.pose.broom - from.pose.broom) * eased,
                hop: from.pose.hop + (to.pose.hop - from.pose.hop) * eased)
        }
        return keys[keys.count - 1].pose
    }

    private static func key(_ time: Double, _ head: Double, _ broom: Double, hop: Double = 0) -> Key {
        Key(time: time, pose: GoosePose(head: head, broom: broom, hop: hop))
    }

    /// 0.35 s: a dip of the head and a flick of the broom.
    static let flick = GooseMove(keys: [
        key(0, 0, 37), key(0.1, -10, 75), key(0.2, -6, 22), key(0.35, 0, 37),
    ])

    /// 0.7 s: one big stroke (Ruling 78). The broom winds up behind, then the head goes down and the broom swings
    /// through to the ground in front, towards the Delete button's trash can, landing as the card shrinks into it
    /// (0.4 s); a moment's hold, and up again.
    static let sweep = GooseMove(keys: [
        key(0, 0, 37), key(0.12, 6, 8), key(0.32, -48, 175), key(0.42, -46, 172), key(0.7, 0, 37),
    ])

    /// 0.45 s: a small, pleased hop.
    static let hop = GooseMove(keys: [
        key(0, 0, 37), key(0.15, 0, 37, hop: 14), key(0.3, 0, 37), key(0.38, 0, 37, hop: 4), key(0.45, 0, 37),
    ])

    /// 1.1 s, played on a loop while the scan runs: sweeping in place.
    static let sweepingLoop = GooseMove(keys: [
        key(0, -45, 150), key(0.35, -40, 172), key(0.7, -46, 135), key(1.1, -45, 150),
    ])

    static func forReaction(_ reaction: GooseReaction) -> GooseMove {
        switch reaction {
        case .flick: flick
        case .sweep: sweep
        case .hop: hop
        }
    }
}

enum GooseTiming {
    /// Seconds between blinks: irregular, so it looks alive rather than mechanical.
    static func nextBlinkGap<G: RandomNumberGenerator>(using generator: inout G) -> Double {
        Double.random(in: 3...6, using: &generator)
    }

    static let blinkLength: Double = 0.12
}

import MakeRoomCore
import SwiftUI

/// The goose with its broom (`docs/superpowers/specs/2026-12-12-goose-design.md`). Decorative only: hidden from
/// VoiceOver, never takes a tap, and adds no words. It blinks now and then, reacts to `cue`, sweeps on a loop while
/// `sweeping`, and hops once when it appears if `hopsOnAppear`. With Reduce Motion it stands still and only blinks.
struct GooseView: View {
    /// The goose's height in points. The broom's ends reach a little past its frame and are drawn there, outside layout.
    let height: CGFloat
    var cue: GooseCue?
    var sweeping = false
    var hopsOnAppear = false
    /// For the small goose beside words (the delete bar, the scan banner, the deck's count): at the accessibility
    /// text sizes it steps aside and the words get the room.
    var hidesAtLargeText = false

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var move: GooseMove?
    @State private var moveStart = Date.distantPast
    @State private var eyeOpen = true

    @ViewBuilder var body: some View {
        if hidesAtLargeText && typeSize.isAccessibilitySize { EmptyView() } else { goose }
    }

    private var goose: some View {
        let unit = height / GooseArt.footprint.height
        return Color.clear
            .frame(width: GooseArt.footprint.width * unit, height: height)
            .overlay(alignment: .topLeading) {
                drawing(unit: unit)
                    .frame(width: GooseArt.canvas.width * unit, height: GooseArt.canvas.height * unit)
                    .offset(
                        x: (GooseArt.canvas.minX - GooseArt.footprint.minX) * unit,
                        y: (GooseArt.canvas.minY - GooseArt.footprint.minY) * unit)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task { await blink() }
            .onChange(of: cue, initial: true) { _, new in
                guard let new, new.isFresh(), !reduceMotion else { return }
                start(GooseMove.forReaction(new.reaction))
            }
            .task {
                guard hopsOnAppear, !reduceMotion else { return }
                // Once the screen has settled, so the hop is seen rather than lost in the screen's own transition.
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                start(.hop)
            }
    }

    private var looping: Bool { sweeping && !reduceMotion }

    @ViewBuilder private func drawing(unit: CGFloat) -> some View {
        // The timeline ticks only while something moves; a standing goose costs nothing between blinks.
        // 30 frames a second is plenty for a small goose, and half the work of the screen's own rate.
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !looping && move == nil)) { timeline in
            canvas(pose: pose(at: timeline.date), unit: unit)
        }
    }

    private func pose(at date: Date) -> GoosePose {
        if looping {
            let period = GooseMove.sweepingLoop.duration
            return GooseMove.sweepingLoop.pose(at: date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period))
        }
        guard let move else { return .stand }
        return move.pose(at: date.timeIntervalSince(moveStart))
    }

    private func canvas(pose: GoosePose, unit: CGFloat) -> some View {
        let palette = GoosePalette.forScheme(scheme)
        let open = eyeOpen
        return Canvas { context, _ in
            var art = context
            art.scaleBy(x: unit, y: unit)
            art.translateBy(x: -GooseArt.canvas.minX, y: -GooseArt.canvas.minY)
            GooseArt.draw(pose, eyeOpen: open, palette: palette, in: art)
        }
    }

    private func start(_ next: GooseMove) {
        move = next
        moveStart = .now
        let started = moveStart
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(next.duration + 0.05))
            // A newer move started meanwhile keeps the timeline running.
            if moveStart == started { move = nil }
        }
    }

    private func blink() async {
        var generator = SystemRandomNumberGenerator()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(GooseTiming.nextBlinkGap(using: &generator)))
            guard !Task.isCancelled else { return }
            eyeOpen = false
            try? await Task.sleep(for: .seconds(GooseTiming.blinkLength))
            eyeOpen = true
        }
    }
}

/// Watches the delete list's tally and hands the goose a cue each time it grows.
struct GooseListWatcher: ViewModifier {
    let tally: Tally
    @Binding var cue: GooseCue?
    var alwaysSweeps = false

    func body(content: Content) -> some View {
        content.onChange(of: tally) { old, new in
            guard let reaction = GooseReaction.forChange(from: old, to: new, alwaysSweeps: alwaysSweeps) else { return }
            cue = GooseCue(id: (cue?.id ?? 0) + 1, reaction: reaction)
        }
    }
}

extension View {
    func gooseWatches(_ tally: Tally, cue: Binding<GooseCue?>, alwaysSweeps: Bool = false) -> some View {
        modifier(GooseListWatcher(tally: tally, cue: cue, alwaysSweeps: alwaysSweeps))
    }
}

import MakeRoomCore
import SwiftUI

extension View {
    /// Adds the scanning banner, the undo toast and the delete-list bar at the bottom of the screen.
    func shellChrome() -> some View { modifier(ShellChrome()) }
}

private struct ShowsDeleteBarKey: EnvironmentKey { static let defaultValue = true }
private struct ShowsScanBannerKey: EnvironmentKey { static let defaultValue = true }
private struct ShowsToastKey: EnvironmentKey { static let defaultValue = true }
private struct ShellAboveTabBarKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// False inside the delete list itself, so a Preview opened from it never offers a second list on top of it.
    var showsDeleteBar: Bool {
        get { self[ShowsDeleteBarKey.self] }
        set { self[ShowsDeleteBarKey.self] = newValue }
    }

    /// False inside a deck and in Preview: their Delete and Keep sit at the bottom, where the banner's leaving at the
    /// end of the scan would move them under the person's finger (Ruling 61). The deck's own count shows it growing.
    var showsScanBanner: Bool {
        get { self[ShowsScanBannerKey.self] }
        set { self[ShowsScanBannerKey.self] = newValue }
    }

    /// False in a deck whose Delete and Keep are pinned to the bottom: the deck shows the toast itself, over the card,
    /// so its coming and going never moves the buttons (Ruling 62).
    var showsToast: Bool {
        get { self[ShowsToastKey.self] }
        set { self[ShowsToastKey.self] = newValue }
    }

    /// False everywhere since the tab bar went (swipe first): the bottom stack's backing runs on to the screen's bottom
    /// edge, or the card shows in a strip under the delete bar (Ruling 70). Under a tab bar it would stop there.
    var shellAboveTabBar: Bool {
        get { self[ShellAboveTabBarKey.self] }
        set { self[ShellAboveTabBarKey.self] = newValue }
    }
}

private struct ShellChrome: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.showsDeleteBar) private var showsDeleteBar
    @Environment(\.showsScanBanner) private var showsScanBanner
    @Environment(\.showsToast) private var showsToast
    @Environment(\.shellAboveTabBar) private var aboveTabBar
    /// Held here, not on the bar: the bar leaves when the list empties, and the Done screen must stay.
    @State private var showingList = false
    /// Held here too, so the list's first item, which brings the bar with it, still gets its flick.
    @State private var gooseCue: GooseCue?

    @ViewBuilder func body(content: Content) -> some View {
        // The banner sits at the bottom with the toast and the delete bar (Ruling 61). On top it either covered the
        // toolbar buttons (a top inset outside the NavigationStack) or pushed the screen down and let it jump up when
        // the scan ended (a row above the screen), so a tap at that moment could land on the wrong row. Down here its
        // leaving moves nothing on screen: a bottom inset only changes how far the list can scroll.
        let sheeted = content.sheet(isPresented: $showingList) { DeleteListView() }
        // A bar, not a plain inset, from iOS 26: rows scrolling under it fade out like under the tab bar, instead of
        // showing in pieces around the floating cards (Ruling 63). Layout is the same either way.
        if #available(iOS 26.0, *) {
            // Soft, not the automatic hard edge: the page fades under the glass cards instead of being cut in a line
            // above them (Ruling 76).
            // The floating tab bar is a card too, so the stack keeps the same 8 pt gap above it as between its own
            // cards; without it the delete bar's bottom edge touched the tab bar's top.
            sheeted.safeAreaBar(edge: .bottom, spacing: 8) { bottomStack.padding(.bottom, aboveTabBar ? 8 : 0) }
                .scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            // A plain inset has no backing, so rows showed in slices in the 8 pt gaps between the cards (Ruling 68). The
            // bar's own material, the tab bar's on these versions, fills the stack behind the cards, from 8 pt above
            // the top card down to the tab bar, only while there is a card to back. With no tab bar under it (a deck) it
            // runs on to the screen's bottom edge, or the card shows in a strip under the delete bar (Ruling 70); under a
            // tab bar it stops there, since a second layer of material behind the tab bar's own would show a seam.
            sheeted.safeAreaInset(edge: .bottom, spacing: 8) {
                bottomStack
                    .padding(.top, hasCards ? 8 : 0)
                    .background {
                        if hasCards { Rectangle().fill(.bar).ignoresSafeArea(edges: aboveTabBar ? [] : .bottom) }
                    }
            }
        }
    }

    private var hasCards: Bool {
        (showsScanBanner && model.scan.running) || (showsToast && model.undo != nil)
            || (showsDeleteBar && !model.deleteList.isEmpty)
    }

    private var bottomStack: some View {
        VStack(spacing: 8) {
            // Both sit above the bar's goose, whose head rises out of the bar into their place: it must never cover
            // the toast's Undo.
            if showsScanBanner && model.scan.running {
                ScanBanner(done: model.scan.done, total: model.scan.total).zIndex(1)
            }
            if showsToast, let toast = model.undo {
                UndoToast(model: toast, onUndo: model.performUndo)
                    .id(toast.id)  // a new toast is a new view, so it is announced again
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(1)
            }
            if showsDeleteBar && !model.deleteList.isEmpty { DeleteBar(gooseCue: gooseCue) { showingList = true } }
        }
        // The goose minds the delete list: each time something goes on it, it flicks its broom, or sweeps for
        // something big (the goose design).
        .gooseWatches(model.deleteListTally, cue: $gooseCue)
        // A bar is offered only the width its content asks for; the cards span the screen as before.
        .frame(maxWidth: .infinity)
        .animation(.default, value: model.undo)
    }
}

extension View {
    /// The look of the cards floating above the page: the scan banner, the undo toast and the delete bar (Ruling 76).
    /// From iOS 26 they are Liquid Glass, like the tab bar under them. Before, a material card on the page read grey on
    /// grey in dark mode, so it gets a thin outline and a soft shadow to sit above the page as its own layer.
    @ViewBuilder func floatingCard() -> some View {
        let shape = RoundedRectangle(cornerRadius: 14)
        if #available(iOS 26.0, *) {
            // Washed at half strength with the colour of a raised surface (white in light mode, a lighter grey than the
            // page's own cards in dark mode). Plain glass let the rows behind the toast show through its words, and a
            // wash with the page colour made the cards darker than the page in dark mode, so they read as lower.
            glassEffect(.regular.tint(Color(uiColor: .tertiarySystemBackground).opacity(0.5)), in: shape)
        } else {
            // The shadow sits on the card's shape only, so the words on it stay sharp.
            background {
                shape.fill(.regularMaterial)
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
            }
            .overlay { shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 1) }
        }
    }
}

private struct ScanBanner: View {
    let done: Int
    let total: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ZStack {
            // Takes the room of a long count, so the banner keeps its height as the numbers grow and does not change
            // the screen's bottom edge when a count gains a digit and wraps.
            Text("Still scanning: \(99_999.formatted()) of \(99_999.formatted()) · order may change")
                .hidden()
                .accessibilityHidden(true)
            Text("Still scanning: \(done.formatted()) of \(total.formatted()) · order may change")
        }
        // The goose sweeps while the app looks through the library: the longest wait, made a little lighter. At the
        // accessibility sizes it steps aside and leaves no gap.
        .padding(.leading, typeSize.isAccessibilitySize ? 0 : 30)
        .overlay(alignment: .leading) { GooseView(height: 24, sweeping: true, hidesAtLargeText: true) }
        .font(.subheadline)
        // Like the delete bar: at the largest sizes it would take a quarter of the screen above every screen
        // during the first scan. It stays at the first accessibility size, still far larger than the default.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .padding(.horizontal, 16)
        .floatingCard()
        .padding(.horizontal, 12)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(AXID.scanBanner)
    }
}

private struct DeleteBar: View {
    @Environment(AppModel.self) private var model
    let gooseCue: GooseCue?
    let onOpen: () -> Void

    var body: some View {
        let tally = model.deleteListTally
        Group {
            if showsGoose {
                // Always stacked while the goose stands at the bar's right end: on one line the button would end
                // there and the goose would cover "delete". Spanning the bar, its words sit clear of the goose.
                stacked(tally)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { summary(tally); open(fill: false) }
                    stacked(tally)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // At the largest sizes the bar would fill a third of the screen above the tab bar. It stays at the first
        // accessibility size, which is still far larger than the default, and the screens keep room to scroll.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .floatingCard()
        .padding(.horizontal, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.deleteBar)
        // The goose stands at the bar's right end, taller than the bar and drawn over it and its button, its feet on
        // the bar's bottom edge. It takes no taps: a tap on it reaches "Check and delete" underneath. It sits outside
        // the bar's own element, so the bar's frame stays the bar's (inside, its head made the bar 160 pt taller).
        .overlay(alignment: .bottomTrailing) {
            GooseView(height: GooseSize.onBar, cue: gooseCue, hidesAtLargeText: true)
                .offset(x: GooseSize.barOverhang - 12)
        }
    }

    /// The button spans the bar under the line: one clear target (most phones at the default size, and always while
    /// the goose shows).
    private func stacked(_ tally: Tally) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // The line wraps before it reaches the goose, which stands over the bar's right end.
            summary(tally)
                .padding(.trailing, gooseRoom)
                .frame(maxWidth: .infinity, alignment: .leading)
            open(fill: true)
        }
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    /// The goose steps aside at the accessibility sizes and leaves the words the room.
    private var showsGoose: Bool { !typeSize.isAccessibilitySize }
    /// The part of the line the goose covers (its width, less its overhang past the bar and the bar's own padding),
    /// kept free so the words wrap before it.
    private var gooseRoom: CGFloat {
        guard showsGoose else { return 0 }
        let width = GooseSize.onBar * GooseArt.footprint.width / GooseArt.footprint.height
        return width - GooseSize.barOverhang - 16 + 4
    }

    private func summary(_ tally: Tally) -> some View {
        Text(MatchLine.deleteBar(
            count: tally.count, bytes: tally.bytes, unknownSize: DeleteListHeader.unknownSizes(in: model.deleteList)))
            .font(.body)
            .accessibilityIdentifier(AXID.deleteBarSummary)
    }

    private func open(fill: Bool) -> some View {
        Button(action: onOpen) {
            Text("Check and delete").frame(maxWidth: fill ? .infinity : nil, minHeight: 44)
        }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .accessibilityIdentifier(AXID.deleteBarOpen)
    }
}

/// The undo toast floating at the top of a screen whose Delete and Keep are pinned to the bottom (a deck, Preview), so
/// its coming and going moves nothing (Rulings 62 and 63). Only the toast animates, never the screen under it.
struct TopToast: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if let toast = model.undo {
                UndoToast(model: toast, onUndo: model.performUndo)
                    .id(toast.id)  // a new toast is a new view, so it is announced again
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.top, 12)
        .animation(.default, value: model.undo)
    }
}

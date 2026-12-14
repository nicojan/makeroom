import SwiftUI

/// "Check and delete · 12 items · 4.2 GB" beside a trash can: the one label for the deck's control under the card and
/// for the end of a deck, so both read the same. Its numbers count up when something is added (each digit rolls to
/// its new value); with Reduce Motion they simply change. Digits are all one width, so a count that rolls never
/// changes the label's size under the person's finger (Ruling 62).
struct CheckAndDeleteLabel: View {
    let text: String
    var minHeight: CGFloat = 44

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    /// A rounded rectangle that reads as a capsule at the usual height. A capsule several lines tall (the accessibility
    /// sizes) turned into a near circle whose curved sides squeezed the words.
    static let shape = ButtonBorderShape.roundedRectangle(radius: 28)

    var body: some View {
        Group {
            // At the accessibility sizes the trash can sits above the words, which then have the whole width: beside
            // them, an iPhone SE at the largest size wrapped the words one or two to a line.
            if typeSize.isAccessibilitySize {
                VStack(spacing: 4) { icon; words }
            } else {
                Label { words } icon: { icon }
            }
        }
        .font(.body.weight(.semibold))
        .frame(maxWidth: .infinity, minHeight: minHeight)
    }

    private var words: some View {
        Text(verbatim: text)
            .multilineTextAlignment(.center)
            .monospacedDigit()
            .contentTransition(.numericText())
            .animation(reduceMotion ? nil : .snappy, value: text)
    }

    private var icon: some View {
        Image(systemName: "trash").accessibilityHidden(true)
    }
}

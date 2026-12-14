import SwiftUI

/// "Check and delete · 12 items · 4.2 GB" beside a trash can: the one label for the deck's control under the card and
/// for the end of a deck, so both read the same. Its numbers count up when something is added (each digit rolls to
/// its new value); with Reduce Motion they simply change. Digits are all one width, so a count that rolls never
/// changes the label's size under the person's finger (Ruling 62).
struct CheckAndDeleteLabel: View {
    let text: String
    var minHeight: CGFloat = 44

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Label {
            Text(verbatim: text)
                .multilineTextAlignment(.center)
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .snappy, value: text)
        } icon: {
            Image(systemName: "trash").accessibilityHidden(true)
        }
        .font(.body.weight(.semibold))
        .frame(maxWidth: .infinity, minHeight: minHeight)
    }
}

#if DEBUG && targetEnvironment(simulator)
import SwiftUI
import UIKit

/// Which Biggest rows SwiftUI has built, so a UI test can prove the list builds only the rows on screen (Ruling 75).
/// Before, it built every row in the result on opening and after every Keep or Delete: about 30,000 rows on a real
/// library, seconds of a frozen screen each time. Simulator Debug builds only.
@MainActor
enum RowBuildCounter {
    private(set) static var built: Set<String> = []

    static func note(_ id: String) { built.insert(id) }
}

/// A one-point element whose value is the number of different rows built. The number is read when XCUITest asks
/// for it, not while SwiftUI draws, so reading it never changes what is on screen.
struct RowBuildCounterMarker: UIViewRepresentable {
    func makeUIView(context: Context) -> CounterView { CounterView() }
    func updateUIView(_ uiView: CounterView, context: Context) {}

    final class CounterView: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            isAccessibilityElement = true
            accessibilityIdentifier = AXID.debugRowsBuilt
            accessibilityLabel = "Rows built"
        }

        required init?(coder: NSCoder) { nil }

        override var accessibilityValue: String? {
            get { String(RowBuildCounter.built.count) }
            set {}
        }
    }
}
#endif

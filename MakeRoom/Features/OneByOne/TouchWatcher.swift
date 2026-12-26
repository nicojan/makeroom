import SwiftUI
import UIKit.UIGestureRecognizerSubclass

/// Says when a finger comes down on a view that no finger was touching. SwiftUI's drag speaks up only after 16 points and
/// cannot tell a new touch from a finger left over from a pinch. It never recognises anything, so it takes no touch away
/// from the drag, the pinch, the taps or a scroll.
struct TouchWatcher: UIGestureRecognizerRepresentable {
    let onNewTouch: () -> Void

    func makeUIGestureRecognizer(context: Context) -> Recognizer {
        let recognizer = Recognizer(target: nil, action: nil)
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesEnded = false
        recognizer.onNewTouch = onNewTouch
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: Recognizer, context: Context) {
        recognizer.onNewTouch = onNewTouch
    }

    final class Recognizer: UIGestureRecognizer {
        var onNewTouch: () -> Void = {}
        private var down = Set<UITouch>()

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            if down.isEmpty { onNewTouch() }
            down.formUnion(touches)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches) }

        override func reset() {
            super.reset()
            down = []
        }

        /// The drag or the pinch winning must not stop it from following the fingers.
        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }

        private func lift(_ touches: Set<UITouch>) {
            down.subtract(touches)
            if down.isEmpty { state = .failed }
        }
    }
}

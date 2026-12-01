import SwiftUI

/// In the DeviceCheck build only, a one-point element that the device UI tests look for right after launch,
/// before any tap, so they never run against an app that can still delete. Adds nothing to any other build.
struct BuildMarker: ViewModifier {
    func body(content: Content) -> some View {
        #if MAKEROOM_NO_DELETE
        content.overlay(alignment: .topLeading) {
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: "Deleting is off in this test build"))
                .accessibilityIdentifier(AXID.buildNoDelete)
        }
        #if DEBUG
        .overlay(alignment: .topTrailing) { ScanTimingsMarker() }
        #endif
        #else
        content
        #endif
    }
}

#if MAKEROOM_NO_DELETE && DEBUG
/// The last full scan's phase timings, for the device tests to read (Ruling 55). DeviceCheck build only.
private struct ScanTimingsMarker: View {
    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: ScanTimings.shared.summary.isEmpty ? "no scan yet" : ScanTimings.shared.summary))
            .accessibilityIdentifier(AXID.debugScanTimings)
    }
}
#endif

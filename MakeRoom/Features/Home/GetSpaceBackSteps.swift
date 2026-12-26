import SwiftUI

/// How to empty Recently Deleted for iOS 18 and later. Your space shows it in a sheet; the Done screen reuses it.
struct GetSpaceBackSteps: View {
    var showsOpenPhotos = true
    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .body) private var circle: CGFloat = 32
    @State private var couldNotOpen = false

    /// iOS 26 gave Photos a Collections tab and moved Delete behind the More button; before that, Photos is one long page.
    static func steps(photosHasCollectionsTab: Bool) -> [LocalizedStringKey] {
        [
            "Open the Photos app.",
            photosHasCollectionsTab
                ? "Tap Collections, scroll down to Utilities, then tap Recently Deleted."
                : "Scroll down to Utilities, then tap Recently Deleted.",
            // Recently Deleted opens on a lock with a View Album button (seen in Photos on iOS 18.6 and 27.2).
            "If you see View Album, tap it. Then unlock with Face ID or your passcode.",
            photosHasCollectionsTab
                ? "Tap Select, tap the items you just deleted, tap the More button (…), then tap Delete."
                : "Tap Select, tap the items you just deleted, then tap Delete.",
        ]
    }

    private static var stepsForThisIOS: [LocalizedStringKey] {
        if #available(iOS 26, *) { return steps(photosHasCollectionsTab: true) }
        return steps(photosHasCollectionsTab: false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(Self.stepsForThisIOS.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(index + 1)")
                        .font(.body.weight(.bold))
                        .frame(width: circle, height: circle)
                        .background(Color.accentColor.opacity(0.15), in: Circle())
                        .accessibilityHidden(true)
                    Text(step).font(.body)
                }
                .accessibilityElement(children: .combine)
            }
            Text("Select just these items, or Delete All only if nothing else in there matters to you.")
                .font(.body.weight(.semibold))
            Text("The space comes back only after the items are gone from Recently Deleted.")
                .font(.body)
            if showsOpenPhotos {
                // In a sheet's scroll view (Get your space back, Done): see `cancelsWhenScrolled()`.
                Button {
                    guard let url = URL(string: "photos-redirect://") else { return }
                    openURL(url) { accepted in couldNotOpen = !accepted }
                } label: {
                    Text("Open Photos").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.borderedProminent)
                .cancelsWhenScrolled()
                .accessibilityIdentifier(AXID.openPhotos)
                if couldNotOpen { Text("Open Photos from your Home Screen.").font(.body) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The steps in a sheet with a Close button.
struct GetSpaceBackSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                GetSpaceBackSteps().padding(24)
            }
            .navigationTitle("Get your space back")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") { dismiss() }.frame(minWidth: 44, minHeight: 44)
                }
            }
        }
    }
}

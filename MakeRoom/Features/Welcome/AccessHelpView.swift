import SwiftUI

/// Shown when Photos access is limited or turned off. Plain words and one button.
struct AccessHelpView: View {
    let access: AccessState
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Spacer()
            Image(systemName: "photo.badge.exclamationmark")
                .font(.system(size: 44))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(access == .limited ? "Make Room can only see some of your photos" : "Make Room can’t see your photos")
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
            Text("To find the biggest photos and videos, it needs to see all of them. Open Settings, tap Photos, then choose Full Access.")
                .font(.body)
            Spacer()
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                Text("Open Settings")
                    .font(.title3.bold())
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier(AXID.accessButton)
        }
        .padding(24)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.screenAccess)
    }
}

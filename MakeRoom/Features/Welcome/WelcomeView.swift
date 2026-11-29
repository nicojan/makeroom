import SwiftUI

/// First run: what the app does, the privacy promise, a picture of the permission prompt, then Continue.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 36))
                    .foregroundStyle(.white)
                    .frame(width: 72, height: 72)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 18))
                    .accessibilityHidden(true)
                Text("Welcome to Make Room")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("See which photos and videos take up the most iCloud space, and choose what to delete.")
                    .font(.title3)
                Label {
                    Text("Your photos stay on your iPhone. Nothing is sent anywhere.").font(.body)
                } icon: {
                    Image(systemName: "lock.fill").foregroundStyle(.green)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Next, your iPhone will ask about access to your photos. Tap Allow Full Access so the app can see your whole library.")
                        .font(.body)
                    PermissionPicture()
                }
                .padding(16)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
            }
            .padding(24)
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                Task { await model.requestAccess() }
            } label: {
                Text("Continue")
                    .font(.title3.bold())
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier(AXID.welcomeContinue)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .background(Color(.systemGroupedBackground))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.screenWelcome)
    }
}

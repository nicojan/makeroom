import SwiftUI

/// First run (Ruling 58.4): the title, one line saying to tap Allow Full Access, a picture of the permission prompt,
/// then Continue. iOS asks only once, so this step stays; the privacy promise lives in Settings.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                GooseView(height: 80)
                Text("Welcome to Make Room")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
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

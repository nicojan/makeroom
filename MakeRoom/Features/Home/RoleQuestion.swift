import MakeRoomCore
import SwiftUI

/// Asked once under the Shared Library row: did the person set it up? Not sure keeps the answer open.
struct RoleQuestion: View {
    let onAnswer: (SharedRole) -> Void
    let onNotSure: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Did you set up this Shared Library?").font(.headline)
            Text("This tells Make Room whether the Shared Library uses your iCloud space.")
                .font(.subheadline).foregroundStyle(.secondary)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons }
                VStack(spacing: 8) { buttons }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AXID.homeRoleQuestion)
    }

    @ViewBuilder private var buttons: some View {
        answer("Yes") { onAnswer(.organizer) }
        answer("No") { onAnswer(.participant) }
        answer("Not sure", action: onNotSure)
    }

    private func answer(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        // Your space is a sheet: on iOS 18 a scroll or a pull that started here answered the question.
        Button(action: action) {
            Text(title).font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .cancelsWhenScrolled()
    }
}

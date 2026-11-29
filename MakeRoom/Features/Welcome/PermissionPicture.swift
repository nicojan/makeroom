import SwiftUI

/// A drawn stand-in for the iOS photo-access prompt, so people know which button to tap.
/// It is decorative: VoiceOver reads one sentence instead of the individual lines.
struct PermissionPicture: View {
    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                row("Select Photos", highlighted: false)
                Divider()
                row("Allow Full Access", highlighted: true)
                Divider()
                row("Don’t Allow", highlighted: false)
            }
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(.separator), lineWidth: 1))
            Text("Tap Allow Full Access")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.accentColor)
            Text("This is only a picture.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Picture of the question your iPhone will ask. Allow Full Access, the one with the box around it, is the one to tap."))
    }

    private func row(_ title: LocalizedStringKey, highlighted: Bool) -> some View {
        Text(title)
            .font(.body.weight(highlighted ? .bold : .regular))
            .foregroundStyle(highlighted ? Color.accentColor : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
                if highlighted {
                    RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.14))
                }
            }
            .overlay {
                if highlighted {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, lineWidth: 3)
                }
            }
    }
}

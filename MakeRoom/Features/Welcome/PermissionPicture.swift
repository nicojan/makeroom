import SwiftUI

/// A drawn stand-in for the iOS photo-access prompt, so people know which button to tap.
/// It is decorative: VoiceOver reads one sentence instead of the individual lines.
struct PermissionPicture: View {
    /// The prompt's first button, as iOS words it: "Limit Access…" (限制取用⋯) up to iOS 25, read from the iOS 18.6
    /// Simulator's prompt and its own strings; "Select Photos" (選取照片) from iOS 26 (Ruling 66).
    static var limitedTitle: LocalizedStringKey {
        if #available(iOS 26.0, *) { "Select Photos" } else { "Limit Access…" }
    }

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                row(Self.limitedTitle, highlighted: false)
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

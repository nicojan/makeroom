import SwiftUI

/// The active choices as removable chips, then Clear all.
struct FilterChipsBar: View {
    let chips: [FilterChip]
    let onRemove: (FilterChip.Kind) -> Void
    let onClearAll: () -> Void

    var body: some View {
        if !chips.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(chips) { chip in
                        Button { onRemove(chip.kind) } label: {
                            HStack(spacing: 6) {
                                Text(chip.label)
                                Image(systemName: "xmark").font(.caption.weight(.bold))
                            }
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(Color(.secondarySystemFill), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(chip.label)")
                    }
                    Button(action: onClearAll) {
                        Text("Clear all").font(.subheadline.weight(.semibold)).frame(minHeight: 44).padding(.horizontal, 8)
                    }
                    .accessibilityIdentifier(AXID.biggestClearAll)
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

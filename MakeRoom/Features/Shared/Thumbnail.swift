import MakeRoomCore
import SwiftUI
import struct MakeRoomCore.LibraryItem

/// A 64 pt picture of the item, or a plain stand-in while it loads or when it cannot be loaded.
struct Thumbnail: View {
    static let side: CGFloat = 64

    let item: LibraryItem
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Color(.tertiarySystemFill)
                Image(systemName: symbol).font(.title2).foregroundStyle(.secondary)
            }
        }
        .frame(width: Self.side, height: Self.side)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .bottomLeading) {
            if item.kind == .video && image != nil {
                Image(systemName: "play.fill")
                    .font(.caption2).foregroundStyle(.white).padding(4)
                    .background(.black.opacity(0.55), in: Circle()).padding(4)
            }
        }
        // The text beside it says what the item is, so the picture adds nothing for VoiceOver.
        .accessibilityHidden(true)
        .task(id: item.id) {
            let loaded = await MediaLoader.shared.thumbnail(for: item.id, pixels: Self.side * displayScale)
            // A row that scrolled away has nothing to show; it also skips the decode, which cannot be cancelled.
            guard !Task.isCancelled else { return }
            guard let loaded else {
                image = nil
                return
            }
            let ready = await MediaLoader.preparedForDisplay(loaded)
            guard !Task.isCancelled else { return }
            image = ready
        }
    }

    private var symbol: String {
        switch item.kind {
        case .video: "video.fill"
        case .photo: "photo"
        case .audio: "waveform"
        case .unknown: "questionmark"
        }
    }
}

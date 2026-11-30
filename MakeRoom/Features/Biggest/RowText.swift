import Foundation
import MakeRoomCore
import struct MakeRoomCore.LibraryItem

/// The words on one row, in plain language.
enum RowText {
    static func size(_ item: LibraryItem) -> String {
        item.sizeKnown ? ByteFormat.string(item.primaryBytes) : String(localized: "Size unknown")
    }

    static func kind(_ item: LibraryItem) -> String {
        if item.isBurst { return String(localized: "Burst of \(item.memberIDs.count) photos") }
        switch item.kind {
        case .video:
            return item.traits.contains(.screenRecording) ? String(localized: "Screen recording") : String(localized: "Video")
        case .photo:
            if item.traits.contains(.livePhoto) { return String(localized: "Live Photo") }
            if item.traits.contains(.screenshot) { return String(localized: "Screenshot") }
            if item.traits.contains(.highQuality) { return String(localized: "Photo (high quality)") }
            return String(localized: "Photo")
        case .audio: return String(localized: "Audio")
        case .unknown: return String(localized: "Photo or video")
        }
    }

    static func length(_ item: LibraryItem) -> String? {
        guard item.kind == .video, item.duration >= 1 else { return nil }
        let seconds = Int(item.duration.rounded())
        if seconds < 60 { return String(localized: "\(seconds) sec") }
        return String(localized: "\(Int((item.duration / 60).rounded())) min")
    }

    /// "Video · 12 min"
    static func description(_ item: LibraryItem) -> String {
        guard let length = length(item) else { return kind(item) }
        return String(localized: "\(kind(item)) · \(length)")
    }

    /// "14 Jul 2021", then which library it is in when that is not the person's own.
    static func dateLine(_ item: LibraryItem, contributorsKnown: Bool) -> String {
        let date = item.created.map { $0.formatted(.dateTime.day().month(.abbreviated).year()) }
            ?? String(localized: "No date")
        let note: String?
        switch item.scope {
        case .personal, .unknown: note = nil
        case .sharedMine: note = String(localized: "Shared Library")
        case .sharedOthers:
            note = contributorsKnown ? String(localized: "Shared Library, added by someone else") : String(localized: "Shared Library")
        }
        guard let note else { return date }
        return String(localized: "\(date) · \(note)")
    }

    static func badges(_ item: LibraryItem) -> [RowBadge] {
        var list: [RowBadge] = []
        if item.isLocal == false { list.append(RowBadge(symbol: "icloud", label: String(localized: "Not on this iPhone"))) }
        if item.isFavorite { list.append(RowBadge(symbol: "heart.fill", label: String(localized: "Favourite"))) }
        if item.hasEdits { list.append(RowBadge(symbol: "pencil", label: String(localized: "Edited"))) }
        return list
    }

    /// What VoiceOver reads for the whole text block, size first.
    static func spoken(_ item: LibraryItem, contributorsKnown: Bool) -> String {
        let parts = [size(item), description(item), dateLine(item, contributorsKnown: contributorsKnown)]
            + badges(item).map(\.label)
        // One catalog key joins the parts, so Chinese can use its own comma.
        return parts.dropFirst().reduce(parts[0]) { String(localized: "\($0). \($1)") }
    }
}

struct RowBadge: Identifiable, Equatable {
    let symbol: String
    let label: String
    var id: String { symbol }
}

enum MatchLine {
    /// "38 items · 74.0 GB", with how many sizes are unknown when any are.
    static func text(count: Int, bytes: Int64, unknownSize: Int) -> String {
        // With no known size at all, "0 KB" would read as a real total, so the size is left out.
        if bytes == 0 && unknownSize > 0 { return String(localized: "\(count) items · size unknown") }
        let base = String(localized: "\(count) items · \(ByteFormat.string(bytes))")
        guard unknownSize > 0 else { return base }
        return String(localized: "\(base) (\(unknownSize) size unknown)")
    }

    /// The delete bar: the same rule, so a list with no known size never shows "0 KB".
    static func deleteBar(count: Int, bytes: Int64, unknownSize: Int) -> String {
        if bytes == 0 && unknownSize > 0 { return String(localized: "Delete list: \(count) items · size unknown") }
        return String(localized: "Delete list: \(count) items · \(ByteFormat.string(bytes))")
    }
}

import Foundation

public enum MediaKind: String, Codable, Sendable {
    case photo, video, audio, unknown
}

/// Persisted: raw values must never change. New traits take the next free bit.
public struct MediaTraits: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let livePhoto = MediaTraits(rawValue: 1 << 0)
    public static let screenshot = MediaTraits(rawValue: 1 << 1)
    public static let screenRecording = MediaTraits(rawValue: 1 << 2)
    /// RAW and other high quality originals.
    public static let highQuality = MediaTraits(rawValue: 1 << 3)
    public static let hdr = MediaTraits(rawValue: 1 << 4)
    public static let panorama = MediaTraits(rawValue: 1 << 5)
}

public enum LibraryScope: String, Codable, Sendable {
    case personal, sharedMine, sharedOthers, unknown
}

public enum SharedRole: String, Codable, Sendable {
    case organizer, participant, noSharedLibrary
}

public struct Tally: Codable, Hashable, Sendable {
    public var count: Int
    public var bytes: Int64

    public init(count: Int, bytes: Int64) {
        self.count = count
        self.bytes = bytes
    }

    public static let zero = Tally(count: 0, bytes: 0)

    public func adding(_ item: LibraryItem) -> Tally {
        Tally(count: count + 1, bytes: bytes + item.primaryBytes)
    }

    public static func + (lhs: Tally, rhs: Tally) -> Tally {
        Tally(count: lhs.count + rhs.count, bytes: lhs.bytes + rhs.bytes)
    }
}

public struct LibraryItem: Codable, Hashable, Identifiable, Sendable {
    /// localIdentifier of the item (burst: the representative).
    public let id: String
    /// What deleting this item deletes; `[id]` unless a burst.
    public let memberIDs: [String]
    public let kind: MediaKind
    public let traits: MediaTraits
    public let isFavorite: Bool
    public let hasEdits: Bool
    public let isHidden: Bool
    public let created: Date?
    public let duration: TimeInterval
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let primaryBytes: Int64
    public let allResourcesBytes: Int64
    public let sizeKnown: Bool
    public let scope: LibraryScope
    public let isLocal: Bool?

    public var isBurst: Bool { memberIDs.count > 1 }

    public init(
        id: String,
        memberIDs: [String],
        kind: MediaKind,
        traits: MediaTraits,
        isFavorite: Bool,
        hasEdits: Bool,
        isHidden: Bool,
        created: Date?,
        duration: TimeInterval,
        pixelWidth: Int,
        pixelHeight: Int,
        primaryBytes: Int64,
        allResourcesBytes: Int64,
        sizeKnown: Bool,
        scope: LibraryScope,
        isLocal: Bool?
    ) {
        self.id = id
        self.memberIDs = memberIDs
        self.kind = kind
        self.traits = traits
        self.isFavorite = isFavorite
        self.hasEdits = hasEdits
        self.isHidden = isHidden
        self.created = created
        self.duration = duration
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.primaryBytes = primaryBytes
        self.allResourcesBytes = allResourcesBytes
        self.sizeKnown = sizeKnown
        self.scope = scope
        self.isLocal = isLocal
    }
}

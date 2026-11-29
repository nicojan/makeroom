import Foundation

public struct LibrarySummary: Equatable, Sendable {
    public let counted: Tally
    /// Videos and photos are within `counted`; audio and unknown kinds are in neither.
    public let videos: Tally
    public let photos: Tally
    public let personal: Tally
    public let shared: Tally
    public let sharedMine: Tally
    public let sharedOthers: Tally
    /// Items whose library could not be told (never shown as shared).
    public let unknown: Tally
    public let hidden: Tally
    public let unknownSizeCount: Int
    public let hasSharedLibrary: Bool

    /// The person's own library as lists show it: personal plus items of unknown scope.
    public var own: Tally { personal + unknown }
}

public enum Counting {
    /// Whether items in `scope` count against the person's iCloud storage.
    /// A nil role (not asked yet) behaves as organizer.
    public static func counts(_ scope: LibraryScope, role: SharedRole?) -> Bool {
        switch scope {
        case .personal, .unknown: true
        case .sharedMine, .sharedOthers: role != .participant
        }
    }

    public static func summarize(_ items: [LibraryItem], role: SharedRole?) -> LibrarySummary {
        var counted = Tally.zero, videos = Tally.zero, photos = Tally.zero
        var personal = Tally.zero, unknown = Tally.zero, sharedMine = Tally.zero, sharedOthers = Tally.zero
        var hidden = Tally.zero
        var unknownSizeCount = 0

        for item in items {
            guard item.sizeKnown else {
                if counts(item.scope, role: role) { unknownSizeCount += 1 }
                continue
            }
            switch item.scope {
            case .personal: personal = personal.adding(item)
            case .sharedMine: sharedMine = sharedMine.adding(item)
            case .sharedOthers: sharedOthers = sharedOthers.adding(item)
            case .unknown: unknown = unknown.adding(item)
            }
            guard counts(item.scope, role: role) else { continue }
            counted = counted.adding(item)
            if item.isHidden { hidden = hidden.adding(item) }
            switch item.kind {
            case .video: videos = videos.adding(item)
            case .photo: photos = photos.adding(item)
            case .audio, .unknown: break
            }
        }

        return LibrarySummary(
            counted: counted, videos: videos, photos: photos,
            personal: personal, shared: sharedMine + sharedOthers,
            sharedMine: sharedMine, sharedOthers: sharedOthers, unknown: unknown,
            hidden: hidden, unknownSizeCount: unknownSizeCount,
            hasSharedLibrary: items.contains { $0.scope == .sharedMine || $0.scope == .sharedOthers }
        )
    }
}

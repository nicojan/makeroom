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
    public let hidden: Tally
    public let unknownSizeCount: Int
    public let hasSharedLibrary: Bool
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
        var personal = Tally.zero, sharedMine = Tally.zero, sharedOthers = Tally.zero
        var hidden = Tally.zero
        var unknownSizeCount = 0
        var sawShared = false

        for item in items {
            guard item.sizeKnown else {
                unknownSizeCount += 1
                continue
            }
            switch item.scope {
            case .personal: personal = personal.adding(item)
            case .sharedMine: sharedMine = sharedMine.adding(item); sawShared = true
            case .sharedOthers: sharedOthers = sharedOthers.adding(item); sawShared = true
            case .unknown: break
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
            sharedMine: sharedMine, sharedOthers: sharedOthers,
            hidden: hidden, unknownSizeCount: unknownSizeCount,
            hasSharedLibrary: role.map { $0 != .noSharedLibrary } ?? sawShared
        )
    }
}

import Foundation

/// What a first, cheap pass over the library knows about an asset.
public struct AssetStub: Hashable, Sendable {
    public let id: String
    public let kind: MediaKind
    public let duration: TimeInterval
    public let pixels: Int
    public let created: Date?

    public init(id: String, kind: MediaKind, duration: TimeInterval, pixels: Int, created: Date?) {
        self.id = id
        self.kind = kind
        self.duration = duration
        self.pixels = pixels
        self.created = created
    }
}

public enum ScanOrder {
    /// Videos by duration times pixels (largest first), then audio, then photos newest first, then the rest. Ties by id.
    public static func ordered(_ stubs: [AssetStub]) -> [AssetStub] {
        stubs.sorted { a, b in
            let (rankA, rankB) = (rank(a.kind), rank(b.kind))
            if rankA != rankB { return rankA < rankB }
            switch a.kind {
            case .video:
                let (weightA, weightB) = (a.duration * Double(a.pixels), b.duration * Double(b.pixels))
                if weightA != weightB { return weightA > weightB }
            case .photo:
                if a.created != b.created {
                    guard let ca = a.created else { return false }
                    guard let cb = b.created else { return true }
                    return ca > cb
                }
            case .audio, .unknown: break
            }
            return a.id < b.id
        }
    }

    /// One item standing for a burst: the first frame's metadata, all frames' bytes. `frames` must not be empty.
    public static func mergingBurst(_ frames: [LibraryItem]) -> LibraryItem {
        guard let first = frames.first else { preconditionFailure("a burst needs at least one frame") }
        return LibraryItem(
            id: first.id,
            memberIDs: frames.map(\.id),
            kind: first.kind,
            traits: first.traits,
            isFavorite: frames.contains(where: \.isFavorite),
            hasEdits: first.hasEdits,
            isHidden: first.isHidden,
            created: first.created,
            duration: first.duration,
            pixelWidth: first.pixelWidth,
            pixelHeight: first.pixelHeight,
            primaryBytes: frames.reduce(0) { $0 + $1.primaryBytes },
            allResourcesBytes: frames.reduce(0) { $0 + $1.allResourcesBytes },
            sizeKnown: frames.allSatisfy(\.sizeKnown),
            scope: first.scope,
            isLocal: first.isLocal
        )
    }

    private static func rank(_ kind: MediaKind) -> Int {
        switch kind {
        case .video: 0
        case .audio: 1
        case .photo: 2
        case .unknown: 3
        }
    }
}

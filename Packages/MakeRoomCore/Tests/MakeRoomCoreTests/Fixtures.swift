import Foundation
@testable import MakeRoomCore

/// 2026-01-15 12:00:00 UTC
let defaultCreated = Date(timeIntervalSince1970: 1_768_478_400)

func item(
    _ id: String,
    kind: MediaKind = .photo,
    bytes: Int64,
    scope: LibraryScope = .personal,
    created: Date? = defaultCreated,
    duration: TimeInterval = 0,
    favorite: Bool = false,
    hidden: Bool = false,
    local: Bool? = true,
    traits: MediaTraits = [],
    sizeKnown: Bool = true,
    members: [String]? = nil
) -> LibraryItem {
    LibraryItem(
        id: id,
        memberIDs: members ?? [id],
        kind: kind,
        traits: traits,
        isFavorite: favorite,
        hasEdits: false,
        isHidden: hidden,
        created: created,
        duration: duration,
        pixelWidth: 4032,
        pixelHeight: 3024,
        primaryBytes: bytes,
        allResourcesBytes: bytes,
        sizeKnown: sizeKnown,
        scope: scope,
        isLocal: local
    )
}

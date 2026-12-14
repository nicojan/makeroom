import Foundation
import MakeRoomCore

/// Which library a deck starts on. Pure, so unit tests cover it.
enum BiggestDefaults {
    /// Participants start on their own photos (that is what their storage holds); everyone else sees everything.
    /// Without a Shared Library there is nothing to choose between.
    static func library(role: SharedRole?, hasSharedLibrary: Bool, preference: LibraryFilter?) -> LibraryFilter {
        guard hasSharedLibrary else { return .all }
        return preference ?? (role == .participant ? .personal : .all)
    }
}

/// The plain-word names of the libraries, for the Show first choice in Settings.
enum LibraryChoice {
    static let all: [LibraryFilter] = [.all, .personal, .shared]

    static func label(_ library: LibraryFilter) -> String {
        switch library {
        case .all: String(localized: "Everything")
        case .personal: String(localized: "Only my own")
        case .shared: String(localized: "Only Shared Library")
        }
    }
}

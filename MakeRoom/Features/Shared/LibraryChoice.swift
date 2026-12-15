import Foundation
import MakeRoomCore

/// Which library a deck starts on. Pure, so unit tests cover it.
enum BiggestDefaults {
    /// Show first wins when the person set it. Otherwise only someone who said they set up the Shared Library starts
    /// on everything; participants, and anyone who has not answered, start on their own photos (that is what their
    /// storage holds), so a deck never leads with other people's shared items nobody chose to see. Your space's
    /// totals do not use this. Without a Shared Library there is nothing to choose between.
    static func library(role: SharedRole?, hasSharedLibrary: Bool, preference: LibraryFilter?) -> LibraryFilter {
        guard hasSharedLibrary else { return .all }
        if let preference { return preference }
        switch role {
        case .organizer?, .noSharedLibrary?: return .all
        case .participant?, nil: return .personal
        }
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

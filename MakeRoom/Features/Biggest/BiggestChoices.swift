import Foundation
import MakeRoomCore
import enum MakeRoomCore.SortOrder

/// Plain-word names for every choice Biggest offers, and the small rules around them. Pure, so unit tests cover it.
enum BiggestDefaults {
    /// Participants start on their own photos (that is what their storage holds); everyone else sees everything.
    /// Without a Shared Library there is nothing to choose between.
    static func library(role: SharedRole?, hasSharedLibrary: Bool, preference: LibraryFilter?) -> LibraryFilter {
        guard hasSharedLibrary else { return .all }
        return preference ?? (role == .participant ? .personal : .all)
    }
}

enum ShowChoice {
    /// The dropdown on the main screen. Live photos live in More options.
    static let menu: [ShowFilter] = [.everything, .videos, .photos, .screenRecordings, .screenshots]
    static let all: [ShowFilter] = [.everything, .videos, .photos, .livePhotos, .screenRecordings, .screenshots]

    static func label(_ show: ShowFilter) -> String {
        switch show {
        case .everything: String(localized: "Everything")
        case .videos: String(localized: "Videos")
        case .photos: String(localized: "Photos")
        case .livePhotos: String(localized: "Live photos")
        case .screenRecordings: String(localized: "Screen recordings")
        case .screenshots: String(localized: "Screenshots")
        }
    }
}

enum DateChoice {
    static let inTheLast: [DateFilter] = [.lastDays(7), .lastDays(30), .lastYear]
    static let olderThan: [DateFilter] = [.olderThanYears(1), .olderThanYears(2), .olderThanYears(5)]

    static func label(_ date: DateFilter) -> String {
        switch date {
        case .anyTime: String(localized: "Any time")
        case .lastDays(let days): String(localized: "Last \(days) days")
        case .lastYear: String(localized: "Last year")
        case .olderThanYears(let years): String(localized: "Older than \(years) years")
        case .years(let from, let to): String(localized: "\(min(from, to)) to \(max(from, to))")
        }
    }

    /// Years the pickers offer: this year back 25 years.
    static func years(now: Date, calendar: Calendar) -> [Int] {
        let current = calendar.component(.year, from: now)
        return Array((current - 25...current).reversed())
    }
}

enum SizeChoice {
    static let options: [Int64] = [0, 10_000_000, 100_000_000, 500_000_000, 1_000_000_000]

    static func label(_ bytes: Int64) -> String {
        switch bytes {
        case 0: String(localized: "Any size")
        case 10_000_000: String(localized: "Over 10 MB")
        case 100_000_000: String(localized: "Over 100 MB")
        case 500_000_000: String(localized: "Over 500 MB")
        case 1_000_000_000: String(localized: "Over 1 GB")
        default: String(localized: "Over \(ByteFormat.string(bytes))")
        }
    }
}

enum LengthChoice {
    static let options: [TimeInterval] = [0, 60, 300, 600]

    static func label(_ seconds: TimeInterval) -> String {
        switch Int(seconds) {
        case 0: String(localized: "Any length")
        case 60: String(localized: "Over 1 min")
        case 300: String(localized: "Over 5 min")
        case 600: String(localized: "Over 10 min")
        default: String(localized: "Over \(Int(seconds / 60)) min")
        }
    }
}

enum SortChoice {
    static let all: [SortOrder] = [.sizeDesc, .sizeAsc, .dateNewest, .dateOldest, .lengthDesc]

    static func label(_ sort: SortOrder) -> String {
        switch sort {
        case .sizeDesc: String(localized: "Biggest first")
        case .sizeAsc: String(localized: "Smallest first")
        case .dateNewest: String(localized: "Newest first")
        case .dateOldest: String(localized: "Oldest first")
        case .lengthDesc: String(localized: "Longest videos first")
        }
    }
}

enum GroupChoice {
    static let all: [Grouping] = [
        .none, .year(heaviestFirst: false), .year(heaviestFirst: true),
        .month(heaviestFirst: false), .month(heaviestFirst: true),
    ]

    static func label(_ grouping: Grouping) -> String {
        switch grouping {
        case .none: String(localized: "Don't group")
        case .year(let heaviest): heaviest ? String(localized: "By year, biggest first") : String(localized: "By year, newest first")
        case .month(let heaviest): heaviest ? String(localized: "By month, biggest first") : String(localized: "By month, newest first")
        }
    }
}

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

enum AddedByChoice {
    static let all: [AddedBy] = [.anyone, .me, .others]

    static func label(_ value: AddedBy) -> String {
        switch value {
        case .anyone: String(localized: "Anyone")
        case .me: String(localized: "Me")
        case .others: String(localized: "Other people")
        }
    }
}

enum FavouriteChoice {
    static let all: [FavouriteFilter] = [.include, .exclude, .only]

    static func label(_ value: FavouriteFilter) -> String {
        switch value {
        case .include: String(localized: "Show them")
        case .exclude: String(localized: "Hide them")
        case .only: String(localized: "Only favourites")
        }
    }
}

enum StoredChoice {
    static let all: [StoredFilter] = [.anywhere, .cloudOnly, .onDevice]

    static func label(_ value: StoredFilter) -> String {
        switch value {
        case .anywhere: String(localized: "Anywhere")
        case .cloudOnly: String(localized: "Not on this iPhone")
        case .onDevice: String(localized: "On this iPhone")
        }
    }
}

enum StatusChoice {
    static let all: [StatusFilter] = [.hideKept, .showKept, .keptOnly, .onListOnly]

    static func label(_ value: StatusFilter) -> String {
        switch value {
        case .hideKept: String(localized: "Hide them")
        case .showKept: String(localized: "Show them")
        case .keptOnly: String(localized: "Only those")
        case .onListOnly: String(localized: "Only my delete list")
        }
    }
}

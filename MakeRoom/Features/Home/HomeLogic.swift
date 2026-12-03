import Foundation
import MakeRoomCore

/// Which words head the big number: where the library's space is really used.
enum HeadlineWording: Equatable {
    case iCloud, thisPhone, library

    /// `cloudPhotos` is whether iCloud Photos is on; nil when the phone would not say.
    init(cloudPhotos: Bool?) {
        switch cloudPhotos {
        case true?: self = .iCloud
        case false?: self = .thisPhone
        case nil: self = .library
        }
    }

    /// A plan size is an iCloud plan, so it only makes sense when iCloud Photos is on or unknown.
    var showsPlan: Bool { self != .thisPhone }

    var text: String {
        switch self {
        case .iCloud: String(localized: "Counts against your iCloud")
        case .thisPhone: String(localized: "On this iPhone")
        case .library: String(localized: "Photo library")
        }
    }
}

enum CloudPhotos {
    /// Whether iCloud Photos is on. Simulator UI tests can force it with `-uitest-cloud-photos on|off|unknown`.
    static func current() -> Bool? {
        #if DEBUG && targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-uitest-cloud-photos"), index + 1 < args.count {
            switch args[index + 1] {
            case "on": return true
            case "off": return false
            default: return nil
            }
        }
        #endif
        return HiddenPhotoKit.isCloudPhotosEnabled()
    }
}

/// How the photo library compares with the plan size the person typed in.
enum PlanStatus: Equatable {
    case left(Int64), over(Int64)

    /// nil when there is no plan size. Exactly using the whole plan counts as nothing left, not over.
    static func make(planBytes: Int64?, countedBytes: Int64) -> PlanStatus? {
        guard let planBytes, planBytes > 0 else { return nil }
        let counted = max(countedBytes, 0)
        return counted > planBytes ? .over(counted - planBytes) : .left(planBytes - counted)
    }

    var text: String {
        switch self {
        case .left(let bytes): String(localized: "\(ByteFormat.string(bytes)) left")
        case .over(let bytes): String(localized: "\(ByteFormat.string(bytes)) over")
        }
    }
}

enum HomeTotals {
    /// What counts against the person's storage: the library plus what Make Room moved to Recently Deleted
    /// that has not been emptied yet.
    static func total(counted: Tally, recentlyDeleted: Tally) -> Tally { counted + recentlyDeleted }
}

enum PlanSize {
    /// "50 GB", "2 TB", "2,5 TB": whole numbers where possible, formatted for the person's language.
    static func label(_ bytes: Int64, locale: Locale = .current) -> String {
        let (unit, size): (String, Double) = bytes >= 1_000_000_000_000 ? ("TB", 1e12) : ("GB", 1e9)
        let text = (Double(bytes) / size).formatted(.number.precision(.fractionLength(0...1)).grouping(.never).locale(locale))
        return "\(text) \(unit)"
    }

    static let minCustomGB = 1.0
    static let maxCustomGB = 1_000_000.0

    /// A custom size typed in GB. Rejects empty, zero, negative, non-numbers and absurd values.
    static func parseGB(_ text: String, locale: Locale = .current) -> Int64? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty,
              let value = (try? Double(trimmed, format: .number.locale(locale))) ?? Double(trimmed),
              value.isFinite, value >= minCustomGB, value <= maxCustomGB else { return nil }
        return Int64((value * 1e9).rounded())
    }
}

enum StartHere {
    /// The win that moves the most space; the first one on a tie. While the first scan is `counting`, the biggest
    /// items instead when they are a row (Ruling 61): the scan finds them first, and other wins (a month, long videos)
    /// would overtake them as it goes on and change the card's title, height and button under the person's finger.
    static func topWin(_ rows: [WinRow], counting: Bool = false) -> WinRow? {
        if counting, let biggest = rows.first(where: { if case .largest = $0.kind { true } else { false } }) {
            return biggest
        }
        return rows.reduce(nil) { best, row in
            guard let best else { return row }
            return row.tally.bytes > best.tally.bytes ? row : best
        }
    }
}

enum RoleQuestionPolicy {
    /// Asked when the Shared row shows and the role is unknown. "Not sure" hides it until the next launch.
    static func shouldAsk(hasSharedLibrary: Bool, role: SharedRole?, putOffThisLaunch: Bool) -> Bool {
        hasSharedLibrary && role == nil && !putOffThisLaunch
    }
}

enum SharedNote: Equatable {
    case youSetItUp, someoneElseSetItUp, none

    /// A role of nil or noSharedLibrary gets no claim either way.
    init(role: SharedRole?) {
        switch role {
        case .organizer?: self = .youSetItUp
        case .participant?: self = .someoneElseSetItUp
        case .noSharedLibrary?, nil: self = .none
        }
    }

    var text: String? {
        switch self {
        case .youSetItUp: String(localized: "You set it up, so it counts for you")
        case .someoneElseSetItUp: String(localized: "Counts for the person who set it up")
        case .none: nil
        }
    }
}

/// Plain-words titles for Biggest wins rows.
enum WinCopy {
    static func title(_ kind: WinKind, calendar: Calendar = .current, locale: Locale = .current) -> String {
        switch kind {
        case .largest(let count): String(localized: "Your \(count) biggest items")
        case .videosOver(let bytes): String(localized: "Videos over \(ByteFormat.string(bytes))")
        case .longVideos(let minutes): String(localized: "Videos over \(minutes) minutes")
        case .screenRecordings: String(localized: "Screen recordings")
        case .heaviestMonth(let key):
            String(localized: "Your biggest month: \(monthName(key, calendar: calendar, locale: locale))")
        case .shortcut(let shortcut): shortcut.name
        }
    }

    static func monthName(_ key: PeriodKey, calendar: Calendar, locale: Locale) -> String {
        guard let month = key.month,
              let date = calendar.date(from: DateComponents(year: key.year, month: month, day: 1))
        else { return String(key.year) }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("yMMMM")
        return formatter.string(from: date)
    }

    /// Show rows also offer One by one on the same items; month rows already are one.
    static func deck(for action: WinAction) -> DeckKind {
        switch action {
        case .show(let query): .query(query)
        case .oneByOne(let kind): kind
        }
    }
}

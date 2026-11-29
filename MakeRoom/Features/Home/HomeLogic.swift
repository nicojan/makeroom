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

    var text: String {
        switch self {
        case .iCloud: String(localized: "Counts against your iCloud")
        case .thisPhone: String(localized: "On this iPhone")
        case .library: String(localized: "Photo library")
        }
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

enum PlanSize {
    /// "50 GB", "2 TB": whole numbers where possible, as people read them on their iCloud plan.
    static func label(_ bytes: Int64) -> String {
        let (unit, size): (String, Double) = bytes >= 1_000_000_000_000 ? ("TB", 1e12) : ("GB", 1e9)
        let value = Double(bytes) / size
        let text = value.rounded() == value ? String(Int64(value)) : String(format: "%.1f", value)
        return "\(text) \(unit)"
    }

    static let maxCustomGB = 1_000_000.0

    /// A custom size typed in GB. Rejects empty, zero, negative, non-numbers and absurd values.
    static func parseGB(_ text: String, locale: Locale = .current) -> Int64? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty,
              let value = (try? Double(trimmed, format: .number.locale(locale))) ?? Double(trimmed),
              value.isFinite, value > 0, value <= maxCustomGB else { return nil }
        return Int64((value * 1e9).rounded())
    }
}

enum StartHere {
    /// The win that moves the most space; the first one on a tie.
    static func topWin(_ rows: [WinRow]) -> WinRow? {
        rows.reduce(nil) { best, row in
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

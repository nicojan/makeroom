import MakeRoomCore
import SwiftUI

/// By period: years newest first, each opening to its months. Heavy ones are tinted and say so in words.
struct PeriodList: View {
    let years: [YearPeriod]
    let onStart: (PeriodKey) -> Void

    @State private var open: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(years, id: \.key) { year in
                yearRow(year)
                if open.contains(year.key.year) {
                    ForEach(year.months, id: \.key) { month in monthRow(month) }
                }
            }
        }
        .accessibilityIdentifier(AXID.oneByOnePeriods)
    }

    private func yearRow(_ year: YearPeriod) -> some View {
        let isOpen = open.contains(year.key.year)
        return HStack(spacing: 8) {
            Button {
                if isOpen { open.remove(year.key.year) } else { open.insert(year.key.year) }
            } label: {
                HStack {
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right").frame(width: 24)
                    label(PeriodText.title(year.key), year.tally, heavy: year.isHeavy)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? Text("Hides the months") : Text("Shows the months"))
            startButton(year.key)
        }
        .padding(12)
        .background(background(heavy: year.isHeavy), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityIdentifier(AXID.deckPeriod("\(year.key.year)"))
    }

    private func monthRow(_ month: MonthPeriod) -> some View {
        HStack(spacing: 8) {
            label(PeriodText.title(month.key), month.tally, heavy: month.isHeaviest)
                .frame(maxWidth: .infinity, alignment: .leading)
            startButton(month.key)
        }
        .padding(12)
        .padding(.leading, 24)
        .background(background(heavy: month.isHeaviest), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityIdentifier(AXID.deckPeriod("\(month.key.year)-\(month.key.month ?? 0)"))
    }

    private func label(_ title: String, _ tally: Tally, heavy: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            Text("\(tally.count) items · \(ByteFormat.string(tally.bytes))")
                .font(.subheadline).foregroundStyle(.secondary)
            if heavy { Text("Uses a lot of space").font(.subheadline.weight(.semibold)).foregroundStyle(.tint) }
        }
        .accessibilityElement(children: .combine)
    }

    private func startButton(_ key: PeriodKey) -> some View {
        Button { onStart(key) } label: {
            Text("Start").font(.body.weight(.semibold)).frame(minWidth: 64, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("Start \(PeriodText.title(key))")
    }

    private func background(heavy: Bool) -> Color {
        heavy ? Color.accentColor.opacity(0.14) : Color(.secondarySystemGroupedBackground)
    }
}

enum PeriodText {
    /// "2021" or "Jul 2021".
    static func title(_ key: PeriodKey, calendar: Calendar = .current, locale: Locale = .current) -> String {
        guard let month = key.month,
              let date = calendar.date(from: DateComponents(year: key.year, month: month, day: 1))
        else { return String(key.year) }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("yMMM")
        return formatter.string(from: date)
    }
}

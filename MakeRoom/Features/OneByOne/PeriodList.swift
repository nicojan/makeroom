import MakeRoomCore
import SwiftUI

/// By period: years newest first, each opening to its months, in one grouped card. The biggest year, and
/// each year's biggest month, say so with a small tag.
/// Each row has one "Start" in plain blue words, and the arrow on the left opens the months (Ruling 63: the big grey
/// Start pills, the blue backgrounds and the link-blue "Uses a lot of space" made the list busy).
struct PeriodList: View {
    let years: [YearPeriod]
    let onStart: (PeriodKey) -> Void

    @State private var open: Set<Int> = []
    @Environment(\.dynamicTypeSize) private var typeSize

    /// At the accessibility text sizes "Start" goes under the words, or it squeezes them into a narrow column
    /// ("Sep" over "2021", the size line in four lines). Ruling 64.
    private var stacked: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(years.enumerated()), id: \.element.key) { index, year in
                if index > 0 { Divider().padding(.leading, 52) }
                yearRow(year)
                if open.contains(year.key.year) {
                    ForEach(year.months, id: \.key) { month in
                        Divider().padding(.leading, 52)
                        monthRow(month)
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func yearRow(_ year: YearPeriod) -> some View {
        let isOpen = open.contains(year.key.year)
        return rowLayout {
            Button {
                withAnimation(.snappy) { if isOpen { open.remove(year.key.year) } else { open.insert(year.key.year) } }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .frame(width: 32)
                        .accessibilityHidden(true)
                    label(PeriodText.title(year.key), year.tally, heaviest: year.isHeaviest)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .cancelsWhenScrolled()
            // Open or closed is said as the value, so it is heard even with hints turned off.
            .accessibilityValue(isOpen ? Text("Months shown") : Text("Months hidden"))
            .accessibilityHint(isOpen ? Text("Hides the months") : Text("Shows the months"))
            startButton(year.key, id: AXID.chooserYear(year.key.year))
                .padding(.leading, stacked ? 40 : 0)
        }
        .padding(.vertical, 8).padding(.leading, 12).padding(.trailing, 8)
    }

    private func monthRow(_ month: MonthPeriod) -> some View {
        rowLayout {
            label(PeriodText.title(month.key), month.tally, heaviest: month.isHeaviest)
                .frame(maxWidth: .infinity, alignment: .leading)
            startButton(month.key, id: AXID.chooserMonth(month.key.year, month.key.month ?? 0))
        }
        .padding(.vertical, 8).padding(.leading, 52).padding(.trailing, 8)
    }

    /// Side by side, or "Start" under the words at the accessibility text sizes.
    @ViewBuilder
    private func rowLayout<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if stacked {
            VStack(alignment: .leading, spacing: 4, content: content)
        } else {
            HStack(spacing: 8, content: content)
        }
    }

    private func label(_ title: String, _ tally: Tally, heaviest: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text("\(tally.count) items · \(ByteFormat.string(tally.bytes))")
                .font(.subheadline).foregroundStyle(.secondary)
            if heaviest {
                Text("Uses the most space")
                    .font(.footnote.weight(.semibold))
                    // Primary words on a light orange tag: orange text on white falls short of readable contrast.
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Color.orange.opacity(0.22), in: Capsule())
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// `id` is on the Start button itself, so a test can start that period's deck.
    private func startButton(_ key: PeriodKey, id: String) -> some View {
        Button { onStart(key) } label: {
            Text("Start").font(.body.weight(.semibold)).frame(minWidth: 64, minHeight: 44)
        }
        .buttonStyle(.borderless)
        .cancelsWhenScrolled()
        .accessibilityLabel("Start \(PeriodText.title(key))")
        .accessibilityIdentifier(id)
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

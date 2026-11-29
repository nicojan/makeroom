import MakeRoomCore
import SwiftUI

/// The two everyday dropdowns. They look like one control each, with the current choice written on them.
private struct MenuLabel: View {
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(.body).lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 12))
        .contentShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct ShowMenu: View {
    @Binding var show: ShowFilter

    var body: some View {
        Menu {
            Picker("Show", selection: $show) {
                ForEach(choices, id: \.self) { Text(ShowChoice.label($0)).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            MenuLabel(text: String(localized: "Show: \(ShowChoice.label(show))"))
        }
        .accessibilityLabel(Text("Show: \(ShowChoice.label(show))"))
        .accessibilityIdentifier(AXID.biggestShow)
    }

    /// Live photos are not on the everyday menu, but an active choice of it must still be listed.
    private var choices: [ShowFilter] {
        ShowChoice.menu.contains(show) ? ShowChoice.menu : ShowChoice.menu + [show]
    }
}

struct DateMenu: View {
    @Binding var date: DateFilter
    var identifier = AXID.biggestDate
    let onPickYears: () -> Void

    var body: some View {
        Menu {
            Picker("Date", selection: $date) {
                Text(DateChoice.label(.anyTime)).tag(DateFilter.anyTime)
            }
            .pickerStyle(.inline)
            Section("In the last…") { group(DateChoice.inTheLast) }
            Section("Older than…") { group(DateChoice.olderThan) }
            Button("Pick years…", action: onPickYears)
        } label: {
            MenuLabel(text: String(localized: "Date: \(DateChoice.label(date))"))
        }
        .accessibilityLabel(Text("Date: \(DateChoice.label(date))"))
        .accessibilityIdentifier(identifier)
    }

    private func group(_ options: [DateFilter]) -> some View {
        Picker("Date", selection: $date) {
            ForEach(options, id: \.self) { Text(DateChoice.label($0)).tag($0) }
        }
        .pickerStyle(.inline)
    }
}

/// From and To year pickers, for a range of years.
struct YearRangeSheet: View {
    let current: DateFilter
    let onApply: (DateFilter) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var from: Int
    @State private var to: Int
    private let years = DateChoice.years(now: .now, calendar: .current)

    init(current: DateFilter, onApply: @escaping (DateFilter) -> Void) {
        self.current = current
        self.onApply = onApply
        let thisYear = Calendar.current.component(.year, from: .now)
        if case .years(let a, let b) = current {
            _from = State(initialValue: a)
            _to = State(initialValue: b)
        } else {
            _from = State(initialValue: thisYear - 2)
            _to = State(initialValue: thisYear)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("From", selection: $from) { ForEach(years, id: \.self) { Text(String($0)).tag($0) } }
                Picker("To", selection: $to) { ForEach(years, id: \.self) { Text(String($0)).tag($0) } }
            }
            .navigationTitle("Pick years")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.frame(minWidth: 44, minHeight: 44)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onApply(.years(from: min(from, to), to: max(from, to)))
                        dismiss()
                    }
                    .frame(minWidth: 44, minHeight: 44)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

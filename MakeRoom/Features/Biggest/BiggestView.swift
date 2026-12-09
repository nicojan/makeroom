import MakeRoomCore
import SwiftUI
import struct MakeRoomCore.LibraryItem

/// Biggest: the library's items largest first, with two plain dropdowns and everything else under More options.
struct BiggestView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var state = BiggestQueryState()
    @State private var results = BiggestResults()
    @State private var tracker = ScrollTracker()
    @State private var showingMore = false
    @State private var showingYears = false
    @State private var preview: PreviewRequest?

    private var query: ItemQuery {
        state.effective(defaultLibrary: BiggestDefaults.library(
            role: model.settings.role, hasSharedLibrary: model.summary.hasSharedLibrary,
            preference: model.settings.defaultLibrary))
    }

    private var queryBinding: Binding<ItemQuery> {
        Binding(get: { query }, set: { state.set($0) })
    }

    var body: some View {
        let query = query
        let snapshot = results.snapshot
        NavigationStack {
            VStack(spacing: 8) {
                controls(query)
                if let snapshot { matchLine(snapshot) }
                FilterChipsBar(
                    chips: FilterChips.make(query),
                    onRemove: { kind in state.set(FilterChips.removing(kind, from: query)) },
                    onClearAll: { state.set(FilterChips.clearingAll(query)) })
                content(snapshot, query: query)
            }
            .navigationTitle("Biggest")
            // The title, dropdowns and count stay put above the rows. At the accessibility sizes a large title left
            // no row in view on a small iPhone (Ruling 65), so the title sits in the bar there.
            .navigationBarTitleDisplayMode(typeSize.isAccessibilitySize ? .inline : .automatic)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingMore = true } label: {
                        Text("More options").frame(minHeight: 44)
                    }
                    .accessibilityIdentifier(AXID.biggestMore)
                }
            }
            .background(ScreenMarker(id: AXID.screenBiggest))
        }
        .shellChrome()
        .fullScreenCover(item: $preview) { request in
            PreviewPager(request: request) { preview = nil }
        }
        .sheet(isPresented: $showingMore) { moreOptions(snapshot) }
        .sheet(isPresented: $showingYears) {
            YearRangeSheet(current: query.date) { var copy = query; copy.date = .years(from: $0.fromYear, to: $0.toYear); state.set(copy) }
        }
        .onAppear {
            markLaunchStep("biggestShown")
            take()
        }
        .onChange(of: model.pendingBiggestQuery) { _, _ in take() }
        .onChange(of: ResultKey(query: query, itemsVersion: model.itemsVersion, decisionsVersion: model.decisionsVersion),
                  initial: true) { _, _ in
            results.refresh(query: query, model: model)
        }
    }

    // MARK: Pieces

    private func controls(_ query: ItemQuery) -> some View {
        let binding = queryBinding
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { showMenu(binding); dateMenu(binding) }.environment(\.menuLabelOneLine, true)
            VStack(spacing: 8) { showMenu(binding); dateMenu(binding) }
        }
        // The two dropdowns stay at the first accessibility size at most: at the very largest they would push the
        // rows (and each row's Delete button) down to a sliver of the screen.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 16)
    }

    private func showMenu(_ binding: Binding<ItemQuery>) -> some View { ShowMenu(show: binding.show) }

    private func dateMenu(_ binding: Binding<ItemQuery>) -> some View {
        DateMenu(date: binding.date) { showingYears = true }
    }

    private func matchLine(_ snapshot: BiggestSnapshot) -> some View {
        let total = snapshot.result.total
        return Text(MatchLine.text(count: total.count, bytes: total.bytes, unknownSize: snapshot.unknownSizeCount))
            .font(.body)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            // Capped like the dropdowns and the delete bar: it stays above the rows (Ruling 65).
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityIdentifier(AXID.biggestMatchLine)
    }

    @ViewBuilder private func content(_ snapshot: BiggestSnapshot?, query: ItemQuery) -> some View {
        if let snapshot {
            switch BiggestContent.kind(snapshotEmpty: snapshot.isEmpty, hasFullItemSet: model.hasFullItemSet) {
            case .stillLooking:
                stillLooking
            case .nothingMatches:
                emptyState(query)
            case .list:
                BiggestList(snapshot: snapshot, grouped: query.grouping != .none,
                            contributorsKnown: model.contributorsKnown, tracker: tracker,
                            onOpen: { item in
                                preview = PreviewRequest(
                                    items: snapshot.result.items, indexByID: snapshot.indexByID, startID: item.id)
                            })
                    .overlay(alignment: .top) { RunningTotalBar(snapshot: snapshot, tracker: tracker) }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Before the first scan has finished, an empty list only means nothing has arrived yet.
    private var stillLooking: some View {
        VStack(spacing: 16) {
            ProgressView()
            Text("Still looking through your photos…").font(.title3).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
        .accessibilityElement(children: .combine)
    }

    private func emptyState(_ query: ItemQuery) -> some View {
        VStack(spacing: 16) {
            Text("Nothing matches these choices.").font(.title3).multilineTextAlignment(.center)
            if !FilterChips.make(query).isEmpty {
                Button { state.set(FilterChips.clearingAll(query)) } label: {
                    Text("Clear filters").font(.title3.bold()).frame(minHeight: 56).padding(.horizontal, 24)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier(AXID.biggestClearFilters)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
        .accessibilityIdentifier(AXID.biggestEmpty)
    }

    private func moreOptions(_ snapshot: BiggestSnapshot?) -> some View {
        MoreOptionsSheet(
            query: queryBinding,
            // Nil while the list is still catching up with the choices just made.
            shownCount: snapshot.flatMap { $0.isCurrent(for: query) ? $0.result.items.count : nil },
            hasSharedLibrary: model.summary.hasSharedLibrary,
            contributorsKnown: model.contributorsKnown,
            onAddAll: {
                // Exactly the items shown (`result.items` honours the limit), and never a stale list.
                if let ids = snapshot?.idsToAdd(for: query) { model.addToList(ids, undoable: true) }
                showingMore = false
            },
            onSave: { name in
                let query = query
                model.saveShortcut(name: name.isEmpty ? ShortcutNaming.suggestedName(for: query) : name, query: query)
                showingMore = false
            })
    }

    /// Home sends the query behind a row once; Biggest takes it and starts from it, limit included.
    private func take() {
        if let pending = model.takePendingBiggestQuery() { state.adopt(pending) }
    }
}

private extension DateFilter {
    var fromYear: Int { if case .years(let from, _) = self { from } else { 0 } }
    var toYear: Int { if case .years(_, let to) = self { to } else { 0 } }
}

/// The rows. Takes the snapshot by reference, so scrolling and toggling a button never rebuild the 30,000 ids.
private struct BiggestList: View {
    let snapshot: BiggestSnapshot
    let grouped: Bool
    let contributorsKnown: Bool
    let tracker: ScrollTracker
    let onOpen: (LibraryItem) -> Void

    var body: some View {
        // List builds only the rows on screen when each ForEach element is one fixed view. A ForEach of sections
        // that put out a variable number of rows (the ungrouped branch) made it build every row in the result, up to
        // 30,000, on opening and again after every Keep or Delete (Ruling 75). So: real Sections when grouped, one
        // flat ForEach when not.
        List {
            if grouped {
                ForEach(snapshot.result.sections, id: \.period) { section in
                    Section {
                        rows(section.items)
                    } header: {
                        SectionHeader(section: section)
                    }
                }
            } else {
                rows(snapshot.result.items)
            }
        }
        .listStyle(.plain)
        .background { ThumbnailWindow(snapshot: snapshot, tracker: tracker) }
        #if DEBUG && targetEnvironment(simulator)
        .overlay(alignment: .bottomTrailing) { RowBuildCounterMarker().frame(width: 1, height: 1) }
        #endif
    }

    private func rows(_ items: [LibraryItem]) -> some View {
        ForEach(items) { item in
            ItemRow(item: item, contributorsKnown: contributorsKnown, tracker: tracker) { onOpen(item) }
        }
    }
}

private struct SectionHeader: View {
    let section: ItemSection

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            Text("\(section.tally.count) items · \(ByteFormat.string(section.tally.bytes))")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var title: String {
        guard let period = section.period else { return String(localized: "No date") }
        let calendar = Calendar.current
        guard let date = calendar.date(from: DateComponents(year: period.year, month: period.month ?? 1)) else {
            return String(period.year)
        }
        return period.month == nil ? date.formatted(.dateTime.year()) : date.formatted(.dateTime.month(.wide).year())
    }
}

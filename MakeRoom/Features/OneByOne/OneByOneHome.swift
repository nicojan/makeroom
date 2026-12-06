import MakeRoomCore
import SwiftUI

/// One by one: pick a deck. By period, Biggest first or Surprise me, with Videos only and Skip favourites above.
struct OneByOneHome: View {
    @Environment(AppModel.self) private var app
    @State private var videosOnly = false
    @State private var skipFavourites: Bool?
    @State private var launch: DeckLaunch?
    @State private var years: [YearPeriod] = []
    @State private var showingCheck = false
    @State private var checkAfterDismiss = false
    /// The deck that just closed came from the first run: closing it lands on Home (Ruling 58.3).
    @State private var homeAfterDismiss = false

    private var skip: Bool { skipFavourites ?? app.settings.skipFavouritesInDecks }

    private var options: DeckOptions {
        var options = DeckOptions()
        options.videosOnly = videosOnly
        options.skipFavourites = skip
        options.library = BiggestDefaults.library(
            role: app.settings.role, hasSharedLibrary: app.summary.hasSharedLibrary, preference: app.settings.defaultLibrary)
        return options
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("See one photo or video at a time, then pick Delete or Keep. Nothing is deleted until you check your list.")
                        .font(.body)
                    starts
                    toggles
                    periods
                    keptLink
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("One by one")
            .navigationDestination(for: KeptRoute.self) { _ in KeptListView() }
            .background(ScreenMarker(id: AXID.screenOneByOne))
        }
        .shellChrome()
        .fullScreenCover(item: $launch, onDismiss: afterDeck) { launch in
            DeckCover(launch: launch, onLeave: { check in
                checkAfterDismiss = check
                homeAfterDismiss = launch.firstRun
                self.launch = nil
            }, onRelaunch: { self.launch = $0 })
        }
        .sheet(isPresented: $showingCheck) { DeleteListView() }
        .onAppear(perform: takePending)
        .onChange(of: app.pendingDeck) { _, _ in takePending() }
        .task(id: PeriodsKey(items: app.itemsVersion, decisions: launch == nil ? app.decisionsVersion : -1, options: options)) {
            await loadPeriods()
        }
    }

    // MARK: Pieces

    private var starts: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Best place to start").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            // One filled button for the best place to start; Surprise me is a plain row, so the eye lands on one
            // thing (Ruling 63). Before, two identical blue pills competed.
            Button { launch = DeckLaunch(kind: .biggestFirst, options: options) } label: {
                HStack(spacing: 12) {
                    startText("Biggest first", "Start with the things that take up the most space.")
                    Image(systemName: "arrow.right").font(.title3.bold()).accessibilityHidden(true)
                }
                .padding(.vertical, 10).padding(.horizontal, 4)
                .frame(minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 16))
            .accessibilityIdentifier(AXID.oneByOneBiggestFirst)
            Button { launch = DeckLaunch(kind: .surprise(seed: .random(in: .min ... .max)), options: options) } label: {
                HStack(spacing: 12) {
                    startText("Surprise me", "A random mix from any year.")
                    Image(systemName: "chevron.right").font(.body.weight(.semibold)).foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 10).padding(.horizontal, 16)
                .frame(minHeight: 56)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                .contentShape(RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(AXID.oneByOneSurprise)
        }
    }

    private func startText(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title3.bold()).multilineTextAlignment(.leading)
            // Full white and semibold: at 85% white on the blue button it fell below readable contrast (Ruling 64).
            Text(detail).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var toggles: some View {
        VStack(spacing: 0) {
            Toggle("Videos only", isOn: $videosOnly)
                .frame(minHeight: 44)
                .accessibilityIdentifier(AXID.oneByOneVideosOnly)
            Divider()
            Toggle("Skip favourites", isOn: Binding(get: { skip }, set: { skipFavourites = $0 }))
                .frame(minHeight: 44)
                .accessibilityIdentifier(AXID.oneByOneSkipFavourites)
        }
        .font(.body)
        .padding(.horizontal, 16).padding(.vertical, 4)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private var periods: some View {
        if !years.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Or pick a time").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                PeriodList(years: years) { key in launch = DeckLaunch(kind: .period(key), options: options) }
            }
        }
    }

    private var keptLink: some View {
        NavigationLink(value: KeptRoute()) {
            HStack {
                Text("Things you kept").font(.body)
                Spacer()
                Text(app.decisions.keptIDsNewestFirst.count.formatted()).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(AXID.oneByOneKept)
    }

    // MARK: Behaviour

    /// Home sends a deck once. It opens with the row's own options, not the toggles on this tab.
    private func takePending() {
        // A deck already on screen stays; a second request (a double tap on Continue) is taken and dropped, so it
        // cannot open later.
        guard let pending = app.takePendingDeck(), launch == nil else { return }
        launch = pending.firstRun
            ? DeckLaunch.firstRun(pending.kind, settings: app.settings)
            : DeckLaunch.fromHomeRow(pending.kind, settings: app.settings)
    }

    private func afterDeck() {
        let home = homeAfterDismiss
        homeAfterDismiss = false
        if checkAfterDismiss {
            // "Check your delete list" opens it here, on One by one, even after the first-run deck.
            checkAfterDismiss = false
            showingCheck = true
        } else if home {
            app.selectedTab = .home
        }
    }

    private struct PeriodsKey: Hashable {
        let items: Int
        let decisions: Int
        let options: DeckOptions
    }

    /// Off the main actor: grouping 30,000 items by month is not work for the screen's own thread. While a deck is
    /// open the list is left alone, and it is rebuilt when the deck closes.
    private func loadPeriods() async {
        guard launch == nil else { return }
        let items = app.items
        let decisions = app.decisions
        let role = app.settings.role
        let options = options
        let built = await Task.detached(priority: .userInitiated) {
            DeckBuilder.periods(items: items, decisions: decisions, options: options, calendar: .current, role: role)
        }.value
        guard !Task.isCancelled else { return }
        years = built
    }
}

struct KeptRoute: Hashable {}

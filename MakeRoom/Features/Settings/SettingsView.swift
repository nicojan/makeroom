import MakeRoomCore
import SwiftUI

/// Settings, from Your space. Plain words; the lists and the scan each ask before they change anything.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var askingClearList = false
    @State private var askingResetKept = false
    @State private var askingRescan = false
    @State private var capabilities: Capabilities?

    var body: some View {
        NavigationStack {
            Form {
                yourChoices
                yourLists
                Section {
                    Text("No data leaves your iPhone").font(.body.weight(.semibold))
                        .accessibilityIdentifier(AXID.settingsPrivacy)
                    Text("Make Room has no accounts and no tracking. It only reads your photo library on this iPhone.")
                        .font(.body)
                } header: { Text("Privacy") }
                capabilitySection
                Section {
                    Text("Version \(Self.version) (\(Self.build))").font(.body)
                        .accessibilityIdentifier(AXID.settingsVersion)
                } header: { Text("About") }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") { dismiss() }
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier(AXID.settingsClose)
                }
            }
            .undoToastInset()
            .alerts(
                clearList: $askingClearList, resetKept: $askingResetKept, rescan: $askingRescan,
                listCount: model.deleteList.count, keptCount: model.keptCount, model: model)
        }
        .task { capabilities = HiddenPhotoKit.capabilities() }
        .accessibilityIdentifier(AXID.settingsScreen)
    }

    // MARK: Choices

    @ViewBuilder private var yourChoices: some View {
        let settings = model.settings
        Section {
            if HeadlineWording(cloudPhotos: CloudPhotos.current()).showsPlan {
                HStack {
                    Text("iCloud plan size").font(.body)
                    Spacer()
                    PlanSizeMenu(plan: settings.planBytes) { plan in
                        model.update { var copy = $0; copy.planBytes = plan; return copy }
                    }
                }
            }
            if model.summary.hasSharedLibrary { sharedLibraryChoices(settings) }
            Toggle("Skip favourites", isOn: setting(\.skipFavouritesInDecks))
                .font(.body).frame(minHeight: 44)
            Toggle("Play videos on mobile data", isOn: setting(\.autoplayOnCellular))
                .font(.body).frame(minHeight: 44)
        } header: { Text("Your choices") } footer: {
            Text("Videos can use a lot of mobile data, so they only play by themselves on Wi-Fi unless you turn this on.")
        }
    }

    @ViewBuilder private func sharedLibraryChoices(_ settings: AppSettings) -> some View {
        Picker("Did you set up this Shared Library?", selection: roleAnswer) {
            Text("Yes").tag(RoleAnswer.yes)
            Text("No").tag(RoleAnswer.no)
            Text("Not sure").tag(RoleAnswer.notSure)
        }
        .pickerStyle(.menu).font(.body).frame(minHeight: 44)
        .accessibilityIdentifier(AXID.settingsRole)
        Picker("Show first", selection: libraryChoice) {
            ForEach(LibraryChoice.all, id: \.self) { Text(LibraryChoice.label($0)).tag($0) }
        }
        .pickerStyle(.menu).font(.body).frame(minHeight: 44)
    }

    private enum RoleAnswer: Hashable { case yes, no, notSure }

    /// Only the person's own answer is saved; "Not sure" puts the question back in Your space.
    private var roleAnswer: Binding<RoleAnswer> {
        Binding(
            get: {
                switch model.settings.role {
                case .organizer?: .yes
                case .participant?: .no
                case .noSharedLibrary?, nil: .notSure
                }
            },
            set: { answer in
                let role: SharedRole? = switch answer {
                case .yes: .organizer
                case .no: .participant
                case .notSure: nil
                }
                model.update { var copy = $0; copy.role = role; return copy }
            })
    }

    private var libraryChoice: Binding<LibraryFilter> {
        Binding(
            get: {
                BiggestDefaults.library(
                    role: model.settings.role, hasSharedLibrary: model.summary.hasSharedLibrary,
                    preference: model.settings.defaultLibrary)
            },
            set: { choice in model.update { var copy = $0; copy.defaultLibrary = choice; return copy } })
    }

    private func setting(_ keyPath: WritableKeyPath<AppSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { model.settings[keyPath: keyPath] },
            set: { value in model.update { var copy = $0; copy[keyPath: keyPath] = value; return copy } })
    }

    // MARK: Lists and scan

    private var yourLists: some View {
        Section {
            // Shown only when there is something to clear: a greyed-out row read as an empty, broken row (Ruling 63).
            if !model.deleteList.isEmpty {
                Button("Clear delete list", role: .destructive) { askingClearList = true }
                    .font(.body).frame(minHeight: 44)
                    .accessibilityIdentifier(AXID.settingsClearList)
            }
            if model.keptCount > 0 {
                Button("Reset kept items", role: .destructive) { askingResetKept = true }
                    .font(.body).frame(minHeight: 44)
                    .accessibilityIdentifier(AXID.settingsResetKept)
            }
            Button("Scan library again") { askingRescan = true }
                .font(.body).frame(minHeight: 44)
                .disabled(model.scan.running)
                .accessibilityIdentifier(AXID.settingsRescan)
            if model.scan.running {
                Text("Still scanning: \(model.scan.done.formatted()) of \(model.scan.total.formatted()) · order may change")
                    .font(.subheadline)
            }
        } header: { Text("Your lists and your library") } footer: {
            Text("Nothing here deletes a photo or video.")
        }
    }

    // MARK: What this iPhone supports

    @ViewBuilder private var capabilitySection: some View {
        if let capabilities {
            Section {
                capability(capabilities.fileSize, yes: "Can read the size of each photo and video",
                           no: "Can't read file sizes, so sizes show as unknown")
                capability(capabilities.libraryScope, yes: "Can tell Shared Library items from your own",
                           no: "Can't tell Shared Library items from your own")
                capability(capabilities.contributedByMe, yes: "Can tell who added Shared Library items",
                           no: "Can't tell who added Shared Library items")
                capability(capabilities.locallyAvailable, yes: "Can tell which items are on this iPhone",
                           no: "Can't tell which items are on this iPhone")
                capability(capabilities.cloudPhotosFlag, yes: "Can tell if iCloud Photos is on",
                           no: "Can't tell if iCloud Photos is on")
            } header: { Text("What Make Room can see on this iPhone") } footer: {
                Text("If something looks wrong, this tells whoever helps you what to check.")
            }
            .accessibilityIdentifier(AXID.settingsCapabilities)
        }
    }

    private func capability(_ works: Bool, yes: LocalizedStringKey, no: LocalizedStringKey) -> some View {
        Label {
            Text(works ? yes : no).font(.body)
        } icon: {
            Image(systemName: works ? "checkmark.circle" : "exclamationmark.triangle")
        }
        .accessibilityElement(children: .combine)
    }

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    private static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }
}

private extension View {
    /// The three questions Settings asks before it changes anything.
    func alerts(
        clearList: Binding<Bool>, resetKept: Binding<Bool>, rescan: Binding<Bool>,
        listCount: Int, keptCount: Int, model: AppModel
    ) -> some View {
        self
            .alert("Clear your delete list?", isPresented: clearList) {
                Button("Clear delete list", role: .destructive) { model.clearDeleteList() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This takes \(listCount) items off your delete list. Nothing is deleted. You can undo it for a few seconds.")
            }
            .alert("Reset your kept items?", isPresented: resetKept) {
                Button("Reset kept items", role: .destructive) { model.resetKept() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\(keptCount) items you kept can show up again as you look through your photos. Nothing is deleted. You can undo it for a few seconds.")
            }
            .alert("Scan your library again?", isPresented: rescan) {
                Button("Scan again") { Task { await model.rescanLibrary() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Make Room looks through all your photos and videos again. This can take a minute. Your delete list and kept items stay as they are.")
            }
    }
}

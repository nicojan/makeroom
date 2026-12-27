import AVFoundation
import AVKit
import MakeRoomCore
import Photos
import PhotosUI
import SwiftUI
import struct MakeRoomCore.LibraryItem

enum MediaPhase: Equatable { case loading, loaded, failed }

/// The picture or video of one item, for Preview (full size, Live Photos press to play, videos play on tap) and
/// for deck cards (card size, a video may autoplay muted). It reports whether the media has loaded, because a
/// deck card cannot be deleted until it has.
struct MediaView: View {
    enum Mode: Equatable {
        case preview
        case card(autoplay: Bool)
    }

    let item: LibraryItem
    let mode: Mode
    var onPhase: (MediaPhase) -> Void = { _ in }
    /// A deck card's picture did not load. True when the item has left the library: the card is on its way out, so it says nothing.
    var onMissing: () async -> Bool = { false }
    /// A deck card's video: whether it may play by itself right now. `mode` says it too, but a load that is already
    /// running keeps the answer it started with.
    var mayAutoplay: () -> Bool = { true }

    @Environment(\.scenePhase) private var scenePhase
    @State private var image: UIImage?
    @State private var live: PHLivePhoto?
    @State private var player: AVPlayer?
    @State private var phase = MediaPhase.loading
    @State private var progress: Double?
    @State private var attempt = 0
    /// How many times the app or the connection came back while this card was up.
    @State private var returns = 0
    /// The person tapped Play. Playback is started from a `.task` keyed on this, so it is cancelled with the page.
    @State private var playRequested = false
    @State private var loadingPlayer = false

    private struct LoadKey: Hashable { let id: String; let attempt: Int }
    private struct AutoplayKey: Hashable { let id: String; let on: Bool }

    private var autoplays: Bool { mode == .card(autoplay: true) && item.kind == .video }
    /// The app is in front and has a connection.
    private var canReach: Bool { scenePhase == .active && NetworkCost.shared.isOnline }

    var body: some View {
        ZStack {
            content
            overlay
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: LoadKey(id: item.id, attempt: attempt)) { await load() }
        .task(id: playRequested) {
            guard playRequested else { return }
            await startPlayer()
            if player == nil { playRequested = false }
        }
        // Keyed on the policy, so turning it off also stops a video that is still being fetched.
        .task(id: AutoplayKey(id: item.id, on: autoplays && phase == .loaded)) {
            if autoplays, phase == .loaded { await startPlayer() }
        }
        .onChange(of: mode) { stopAutoplayIfNotAllowed() }
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.videoAutoplayStatusDidChangeNotification)) { _ in
            stopAutoplayIfNotAllowed()
        }
        .onChange(of: canReach) { was, now in
            if now, !was { returns += 1 }
            if MediaRetry.isDue(phase: phase, mode: mode, couldReach: was, canReach: now) { attempt += 1 }
        }
        .onChange(of: phase) { _, new in onPhase(new) }
        .onDisappear { player?.pause() }
    }

    // MARK: Pieces

    @ViewBuilder private var content: some View {
        if let player {
            if case .card = mode {
                PlayerLayerView(player: player)
            } else {
                VideoPlayer(player: player)
            }
        } else if let live {
            LivePhotoView(livePhoto: live, description: RowText.description(item))
        } else if let image {
            Image(uiImage: image).resizable().scaledToFit()
                .overlay { if showsPlayGlyph { playControl } }
                .accessibilityLabel(RowText.description(item))
        } else {
            // A deck card is one shade all over, also while its picture loads.
            (mode == .preview ? Color(.tertiarySystemFill) : .clear).overlay {
                Image(systemName: placeholderSymbol).font(.largeTitle).foregroundStyle(.secondary)
            }
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var overlay: some View {
        switch phase {
        case .loading:
            ProgressRing(progress: progress)
        case .loaded where loadingPlayer:
            ProgressRing(progress: progress)
        case .failed:
            if mode == .preview { failure }
        case .loaded:
            EmptyView()
        }
    }

    /// Preview's "Couldn't load" with a way to try again. A deck card shows its own, under the card.
    private var failure: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle").font(.largeTitle)
            Text("Couldn't load")
                .font(.title3.bold())
                .accessibilityIdentifier(AXID.previewLoadFailed)
            Button { attempt += 1 } label: {
                Text("Try again").font(.title3.bold()).frame(minWidth: 160, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier(AXID.previewRetry)
        }
        .padding(24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
    }

    private var showsPlayGlyph: Bool { item.kind == .video && phase == .loaded && player == nil }

    /// Preview: a labelled button that starts the video. A deck card only shows the symbol.
    @ViewBuilder private var playControl: some View {
        if mode == .preview {
            // Taps while the video is still being fetched do nothing: one request at a time.
            Button { if !playRequested { playRequested = true } } label: { PlayGlyph() }
                .disabled(playRequested)
                .accessibilityLabel("Play video")
        } else {
            PlayGlyph()
        }
    }

    private var placeholderSymbol: String { item.kind == .video ? "video.fill" : "photo" }

    // MARK: Loading

    private func load() async {
        phase = .loading
        progress = nil
        image = nil
        live = nil
        dropPlayer()
        playRequested = false
        loadingPlayer = false
        switch mode {
        case .card: await loadCard()
        case .preview: await loadPreview()
        }
    }

    private func loadCard() async {
        let returnsAtStart = returns
        let result = await MediaLoader.shared.cardImage(for: item.id)
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let picture):
            image = picture
            phase = .loaded
        case .failure(.cancelled): break
        case .failure(let error)
            where error != .notFound && MediaRetry.isDueAfterFailure(returnsAtStart: returnsAtStart, returns: returns):
            attempt += 1
        case .failure:
            // Any failure, not only "not found": the lookup may still hold an item deleted a moment ago.
            if await !onMissing(), !Task.isCancelled { phase = .failed }
        }
    }

    private func loadPreview() async {
        // A small picture first, so something shows while the full one comes from iCloud.
        if let small = await MediaLoader.shared.thumbnail(for: item.id, pixels: 400), !Task.isCancelled { image = small }
        let report: MediaLoader.Progress = { progress = $0 }
        if item.kind == .photo, item.traits.contains(.livePhoto) {
            switch await MediaLoader.shared.livePhoto(for: item.id, onProgress: report) {
            case .success(let photo): finish(live: photo)
            case .failure(let error): fail(error)
            }
            return
        }
        switch await MediaLoader.shared.fullImage(for: item.id, onProgress: report) {
        case .success(let picture): finish(image: picture)
        case .failure(let error): fail(error)
        }
    }

    private func finish(image picture: UIImage) {
        guard !Task.isCancelled else { return }
        image = picture
        phase = .loaded
    }

    private func finish(live photo: PHLivePhoto) {
        guard !Task.isCancelled else { return }
        live = photo
        phase = .loaded
    }

    private func fail(_ error: MediaLoadError) {
        guard !Task.isCancelled, error != .cancelled else { return }
        image = nil
        phase = .failed
    }

    /// Plays the video. Muted in a deck card; in Preview it starts after a tap on the picture.
    private func startPlayer() async {
        let muted = mode != .preview
        let report: MediaLoader.Progress = { progress = $0 }
        loadingPlayer = true
        progress = nil
        defer { loadingPlayer = false }
        let mayPlay = mode == .preview ? { true } : mayAutoplay
        let outcome = await PlayerStart.item(mayPlay: mayPlay) {
            await MediaLoader.shared.playerItem(for: item.id, onProgress: report)
        }
        switch outcome {
        case .success(let playerItem):
            guard !Task.isCancelled else { return }
            let next = AVPlayer(playerItem: playerItem)
            next.isMuted = muted
            player = next
            next.play()
            progress = nil
        case .failure(let error):
            guard !Task.isCancelled, error != .cancelled else { return }
            if mode == .preview { phase = .failed }
        }
    }

    /// A deck card goes back to its still picture. A video started with a tap in Preview is the person's own choice.
    private func stopAutoplayIfNotAllowed() {
        guard mode != .preview, mode == .card(autoplay: false) || !mayAutoplay() else { return }
        dropPlayer()
    }

    /// Letting go of the item is what stops the streaming; a paused player goes on loading.
    private func dropPlayer() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }
}

/// Gets a video ready to play, asking `mayPlay` before the request and again when it answers: the connection can become
/// cellular in between. Not allowed counts as cancelled, so the still picture stays.
@MainActor
enum PlayerStart {
    static func item<Item>(
        mayPlay: () -> Bool, request: () async -> Result<Item, MediaLoadError>
    ) async -> Result<Item, MediaLoadError> {
        guard mayPlay() else { return .failure(.cancelled) }
        let outcome = await request()
        return mayPlay() ? outcome : .failure(.cancelled)
    }
}

/// A deck card that could not load tries again by itself when the app comes back to the front or the connection returns.
/// Preview has its own "Try again".
enum MediaRetry {
    static func isDue(phase: MediaPhase, mode: MediaView.Mode, couldReach: Bool, canReach: Bool) -> Bool {
        guard phase == .failed, case .card = mode else { return false }
        return !couldReach && canReach
    }

    /// The app or the connection came back while the load was still running: it had started without, so its failure says
    /// nothing about now. Once per return, so it never loops.
    static func isDueAfterFailure(returnsAtStart: Int, returns: Int) -> Bool {
        returns != returnsAtStart
    }
}

private struct PlayGlyph: View {
    var body: some View {
        Image(systemName: "play.fill")
            .font(.title)
            .foregroundStyle(.white)
            .padding(18)
            .frame(minWidth: 44, minHeight: 44)
            .background(.black.opacity(0.55), in: Circle())
    }
}

/// A ring that fills as an iCloud download progresses, or spins when the amount is not known.
struct ProgressRing: View {
    let progress: Double?

    var body: some View {
        Group {
            if let progress {
                ZStack {
                    Circle().stroke(Color.secondary.opacity(0.3), lineWidth: 6)
                    Circle().trim(from: 0, to: max(0.03, min(progress, 1)))
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 56, height: 56)
            } else {
                ProgressView().controlSize(.large)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: Circle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
        .accessibilityValue(progress.map { Text($0, format: .percent.precision(.fractionLength(0))) } ?? Text(""))
    }
}

/// Plays a Live Photo when the person presses and holds it (PhotoKit's own gesture).
struct LivePhotoView: UIViewRepresentable {
    let livePhoto: PHLivePhoto
    /// What VoiceOver says for it, as for a still picture.
    let description: String

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = Self.makeView(description: description)
        view.livePhoto = livePhoto
        return view
    }

    static func makeView(description: String) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFit
        view.isAccessibilityElement = true
        view.accessibilityTraits = .image
        view.accessibilityLabel = description
        return view
    }

    func updateUIView(_ view: PHLivePhotoView, context: Context) {
        if view.livePhoto !== livePhoto { view.livePhoto = livePhoto }
        view.accessibilityLabel = description
    }
}

/// A video with no controls, for deck cards: a drag on it moves the card instead of scrubbing.
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }  // swiftlint:disable:this force_cast
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }
}

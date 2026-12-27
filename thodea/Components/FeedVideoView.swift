import SwiftUI
import AVFoundation
import Combine
import Kingfisher

final class FeedVideoModel: ObservableObject {
    @Published private(set) var player: AVPlayer?
    @Published private(set) var videoAspect: CGFloat = 1.0
    var aspect: CGFloat { min(max(videoAspect, Self.minAspect), Self.maxAspect) }
    @Published private(set) var hasStartedPlaying = false
    @Published private(set) var isBuffering = false
    @Published private(set) var isProcessing = false
    @Published private(set) var userPaused = false

    private let url: URL
    private static let headers = ["Referer": "https://www.thodea.com", "User-Agent": "MobileAppClient/1.0"]
    private static let maxAspect: CGFloat = 2.4
    private static let minAspect: CGFloat = 9.0 / 16.0
    private var asset: AVURLAsset?
    private var bag = Set<AnyCancellable>()
    private var pollTask: Task<Void, Never>?
    private var bufferingTask: Task<Void, Never>?
    private var wantsPlay = false
    private var muted = false

    init(url: URL, aspect: CGFloat? = nil) {
        self.url = url
        if let aspect, aspect > 0 { self.videoAspect = aspect }
    }

    deinit {
        pollTask?.cancel()
        bufferingTask?.cancel()
        bag.removeAll()
        player?.pause()
        player = nil
    }

    private func makeAsset() -> AVURLAsset {
        AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": Self.headers])
    }

    func prepare() {
        guard asset == nil, !isProcessing else { return }
        let a = makeAsset()
        asset = a
        buildPlayer()
        if videoAspect == 1.0 {
            Task { @MainActor [weak self] in
                do {
                    guard let track = try await a.loadTracks(withMediaType: .video).first else { return }
                    let (size, tf) = try await track.load(.naturalSize, .preferredTransform)
                    let s = size.applying(tf)
                    guard s.width != 0, s.height != 0 else { return }
                    self?.setVideoSize(s)
                } catch {
                    self?.enterProcessing()
                }
            }
        }
    }

    private func setVideoSize(_ s: CGSize) {
        let w = abs(s.width), h = abs(s.height)
        guard w > 0, h > 0 else { return }
        let r = w / h
        if abs(r - videoAspect) > 0.001 { videoAspect = r }
    }

    func setPlaying(_ play: Bool) {
        wantsPlay = play
        applyPlayback()
    }

    func togglePause() {
        userPaused.toggle()
        applyPlayback()
    }

    /// Pauses safely when off-screen or pushing another view without destroying buffered AVPlayer
    func pauseForDisappear() {
        wantsPlay = false
        player?.pause()
    }

    private func applyPlayback() {
        guard wantsPlay, !userPaused else {
            player?.pause()
            return
        }
        if player == nil { buildPlayer() }
        if player?.currentItem?.status == .readyToPlay {
            player?.play()
        }
    }

    func setMuted(_ m: Bool) {
        muted = m
        player?.isMuted = m
    }

    func recheckIfProcessing() {
        guard isProcessing else { return }
        pollTask?.cancel()
        pollTask = nil
        isProcessing = false
        asset = nil
        URLCache.shared.removeCachedResponse(for: URLRequest(url: url))
        prepare()
        if wantsPlay { setPlaying(true) }
    }

    private func buildPlayer() {
        guard !isProcessing else { return }
        bag.removeAll()
        bufferingTask?.cancel()

        let item = AVPlayerItem(asset: asset ?? makeAsset())
        item.preferredForwardBufferDuration = 2.0 // Let AVPlayer retain segments in buffer for repeat playback

        let p = AVPlayer(playerItem: item)
        p.automaticallyWaitsToMinimizeStalling = true
        p.isMuted = muted
        p.actionAtItemEnd = .none
        player = p

        NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime, object: item)
            .sink { [weak self, weak p] _ in
                guard let self, let p else { return }
                p.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { finished in
                    guard finished else { return }
                    Task { @MainActor [weak self, weak p] in
                        guard let self, let p else { return }
                        if self.wantsPlay && !self.userPaused {
                            p.play()
                        }
                    }
                }
            }.store(in: &bag)

        item.publisher(for: \.status).receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                if status == .failed {
                    self.enterProcessing()
                } else if status == .readyToPlay {
                    if self.wantsPlay && !self.userPaused {
                        self.applyPlayback()
                    } else if !self.userPaused {
                        self.player?.preroll(atRate: 1.0)
                    }
                }
            }.store(in: &bag)

        item.publisher(for: \.presentationSize).receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.setVideoSize($0) }
            .store(in: &bag)

        p.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                self.bufferingTask?.cancel()
                if status == .waitingToPlayAtSpecifiedRate {
                    self.bufferingTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        guard let self, !Task.isCancelled else { return }
                        self.isBuffering = true
                    }
                } else {
                    self.isBuffering = false
                    if status == .playing { self.hasStartedPlaying = true }
                }
            }.store(in: &bag)
    }

    private func enterProcessing() {
        guard !isProcessing else { return }
        isProcessing = true
        player?.pause(); player = nil; bag.removeAll()
        hasStartedPlaying = false; isBuffering = false
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self, !Task.isCancelled else { return }

                var req = URLRequest(
                    url: self.url,
                    cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
                    timeoutInterval: 10
                )
                req.httpMethod = "GET"
                Self.headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }

                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   let code = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(code),
                   let manifest = String(data: data, encoding: .utf8),
                   manifest.contains("#EXTM3U"),
                   (manifest.contains("#EXT-X-STREAM-INF") || manifest.contains("#EXTINF")) {
                    URLCache.shared.removeCachedResponse(for: URLRequest(url: self.url))
                    self.isProcessing = false
                    self.asset = nil
                    self.prepare()
                    if self.wantsPlay { self.setPlaying(true) }
                    return
                }
            }
        }
    }
}

final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct PlayerLayerRepresentable: UIViewRepresentable {
    let player: AVPlayer?
    var gravity: AVLayerVideoGravity = .resizeAspectFill

    func makeUIView(context: Context) -> PlayerLayerView { PlayerLayerView() }
    func updateUIView(_ v: PlayerLayerView, context: Context) {
        v.playerLayer.player = player
        v.playerLayer.videoGravity = gravity
    }
}

struct FeedVideoView: View {
    let url: URL
    let posterUrl: URL?

    @Environment(\.isTabVisible) private var isTabVisible
    @State private var id = UUID().uuidString
    @StateObject private var model: FeedVideoModel
    @StateObject private var progress = PlaybackProgress()
    @ObservedObject private var manager = FeedVideoManager.shared
    @State private var showFullScreen = false
    @State private var isAppeared = false
    @State private var lastFrame: CGRect = .zero

    init(url: URL, posterUrl: URL?, aspect: CGFloat? = nil) {
        self.url = url
        self.posterUrl = posterUrl
        _model = StateObject(wrappedValue: FeedVideoModel(url: url, aspect: aspect))
    }

    private var isVisiblyActive: Bool { isTabVisible && isAppeared }
    private var shouldPlay: Bool { isVisiblyActive && manager.playingIDs.contains(id) }
    private var hasAudio: Bool { manager.soundEnabled && manager.audioVideoID == id }

    private var containerHeight: CGFloat {
        let availableWidth = max(220, UIScreen.main.bounds.width - 48)
        let naturalHeight = availableWidth / max(model.aspect, 0.4)
        return min(max(220, naturalHeight), 420)
    }

    var body: some View {
        Color.black
            .frame(maxWidth: .infinity)
            .frame(height: containerHeight)
            .background(GeometryReader { geo in
                Color.clear
                    .onAppear {
                        lastFrame = geo.frame(in: .global)
                        if isVisiblyActive { manager.report(id: id, frame: lastFrame) }
                    }
                    .onChange(of: geo.frame(in: .global)) { _, f in
                        lastFrame = f
                        if isVisiblyActive { manager.report(id: id, frame: f) }
                    }
            })
            .overlay { mediaLayers }
            .overlay(alignment: .bottom) {
                if !model.isProcessing && model.player != nil {
                    timelineOverlay
                }
            }
            .cornerRadius(10)
            .clipped()
            .onAppear {
                isAppeared = true
                if isVisiblyActive {
                    activateVideo()
                }
            }
            .onDisappear {
                isAppeared = false
                guard !showFullScreen else { return }
                manager.remove(id: id)
                model.pauseForDisappear()
            }
            .onChange(of: isTabVisible) { _, visible in
                if visible && isAppeared {
                    activateVideo()
                } else if !visible {
                    manager.remove(id: id)
                    model.pauseForDisappear()
                }
            }
            .onChange(of: shouldPlay) { _, v in model.setPlaying(v) }
            .onChange(of: hasAudio) { _, v in model.setMuted(!v) }
            .onChange(of: model.player) { _, newPlayer in
                progress.attach(to: newPlayer)
            }
            .onReceive(NotificationCenter.default.publisher(for: .recheckProcessingVideos)) { _ in
                if isVisiblyActive {
                    model.recheckIfProcessing()
                }
            }
            .fullScreenCover(isPresented: $showFullScreen, onDismiss: {
                manager.setFullScreen(nil)
                // Keep userPaused intact and re-sync inline state cleanly
                if isVisiblyActive {
                    model.setMuted(!hasAudio)
                    model.setPlaying(shouldPlay)
                }
            }) {
                if let p = model.player {
                    FullScreenVideoView(
                        videoID: id,
                        player: p,
                        progress: progress,
                        model: model
                    )
                } else {
                    Color.clear.onAppear { showFullScreen = false }
                }
            }
    }

    private func activateVideo() {
        model.prepare()
        model.recheckIfProcessing()
        progress.attach(to: model.player)
        model.setMuted(!hasAudio)
        if lastFrame != .zero {
            manager.report(id: id, frame: lastFrame)
        }
        if shouldPlay {
            model.setPlaying(true)
        }
    }

    private var mediaLayers: some View {
        ZStack {
            if let posterUrl, !model.hasStartedPlaying {
                KFImage(posterUrl)
                    .requestModifier(AnyModifier { r in
                        var r = r
                        r.setValue("https://www.thodea.com", forHTTPHeaderField: "Referer")
                        r.setValue("MobileAppClient/1.0", forHTTPHeaderField: "User-Agent")
                        return r
                    })
                    .retry(maxCount: 20, interval: .seconds(3))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .allowsHitTesting(false)
            }

            if let p = model.player {
                PlayerLayerRepresentable(player: p, gravity: .resizeAspect)
                    .allowsHitTesting(false)
            }

            // Tap video body to toggle play/pause
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    guard !model.isProcessing else { return }
                    model.togglePause()
                }

            if model.isProcessing {
                VStack(spacing: 10) {
                    ProgressView().tint(.white)
                    Text("Processing Media").font(.caption.weight(.semibold))
                }
                .foregroundColor(.white)
                .padding(16)
                .background(Color(white: 0.15), in: RoundedRectangle(cornerRadius: 12))
                .allowsHitTesting(false)
            } else if (!model.hasStartedPlaying && !model.userPaused) || model.isBuffering {
                ProgressView()
                    .tint(.white)
                    .allowsHitTesting(false)
            } else if model.userPaused {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 54))
                    .foregroundColor(.white.opacity(0.9))
                    .shadow(radius: 4)
                    .allowsHitTesting(false)
            }
        }
    }

    private var timelineOverlay: some View {
        VStack(spacing: 4) {
            HStack(spacing: 12) {
                Button(action: { model.togglePause() }) {
                    Image(systemName: model.userPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)

                Text("\(formatTime(progress.current)) / \(formatTime(progress.duration))")
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.white)

                Spacer()

                Button(action: { manager.toggleSound(for: id) }) {
                    Image(systemName: manager.soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)

                Button(action: { openFullScreen() }) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
            }

            Slider(
                value: $progress.current,
                in: 0...max(progress.duration, 0.1),
                onEditingChanged: { scrubbing in
                    progress.isScrubbing = scrubbing
                    if !scrubbing {
                        progress.seek(to: progress.current)
                    }
                }
            )
            .controlSize(.mini)
            .tint(.white)
        }
        .padding(.horizontal, 12)
        .padding(.top, 20)
        .padding(.bottom, 8)
        .background(
            LinearGradient(
                colors: [.clear, .black.opacity(0.75)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private func openFullScreen() {
        guard model.player != nil, !model.isProcessing else { return }
        manager.setFullScreen(id)
        showFullScreen = true
    }

    private func formatTime(_ t: Double) -> String {
        guard t.isFinite, t >= 0 else { return "0:00" }
        return String(format: "%d:%02d", Int(t) / 60, Int(t) % 60)
    }
}



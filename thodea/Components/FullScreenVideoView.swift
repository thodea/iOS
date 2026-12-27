import SwiftUI
import AVFoundation
import Combine

final class PlaybackProgress: ObservableObject {
    @Published var current: Double = 0
    @Published var duration: Double = 0
    var isScrubbing = false

    private weak var player: AVPlayer?
    private var token: Any?

    init(player: AVPlayer? = nil) {
        attach(to: player)
    }

    func attach(to newPlayer: AVPlayer?) {
        if let token, let oldPlayer = player {
            oldPlayer.removeTimeObserver(token)
        }
        token = nil
        player = newPlayer

        guard let newPlayer else { return }
        if let d = newPlayer.currentItem?.duration.seconds, d.isFinite, d > 0 {
            duration = d
        }
        let now = newPlayer.currentTime().seconds
        current = now.isFinite ? max(0, now) : 0

        token = newPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main
        ) { [weak self, weak newPlayer] t in
            guard let self, let p = newPlayer, !self.isScrubbing else { return }
            if t.seconds.isFinite {
                self.current = max(0, t.seconds)
            }
            if let d = p.currentItem?.duration.seconds, d.isFinite, d > 0 {
                self.duration = d
            }
        }
    }

    func seek(to s: Double) {
        let target = CMTime(seconds: max(0, s), preferredTimescale: 600)
        player?.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    deinit {
        if let token, let player {
            player.removeTimeObserver(token)
        }
    }
}

struct FullScreenVideoView: View {
    let videoID: String
    let player: AVPlayer
    @ObservedObject private var manager = FeedVideoManager.shared
    @ObservedObject var progress: PlaybackProgress
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: FeedVideoModel

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
                .onTapGesture { model.togglePause() }

            PlayerLayerRepresentable(player: player, gravity: .resizeAspect)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            if model.userPaused {
                Button { model.togglePause() } label: {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 72))
                        .foregroundColor(.white.opacity(0.9))
                }
            }

            VStack {
                HStack {
                    Button { dismiss() } label: { icon("arrow.down.right.and.arrow.up.left") }
                    Spacer()
                    Button { manager.toggleSound(for: videoID) } label: {
                        icon(manager.soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    }
                }
                .padding(.top, 5)
                Spacer()
                VStack(spacing: 4) {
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
                    .tint(.white)

                    HStack {
                        Button { model.togglePause() } label: {
                            Image(systemName: model.userPaused ? "play.fill" : "pause.fill")
                                .font(.system(size: 18))
                                .frame(width: 32, height: 32)
                        }
                        Text(format(progress.current))
                        Spacer()
                        Text(format(progress.duration))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.white)
                }
            }
            .padding()
        }
        .onAppear { player.isMuted = !manager.soundEnabled }
        .onChange(of: manager.soundEnabled) { _, on in player.isMuted = !on }
        .onChange(of: progress.current) { _, v in if progress.isScrubbing { progress.seek(to: v) } }
        .gesture(DragGesture().onEnded { if $0.translation.height > 120 { dismiss() } })
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 18, weight: .semibold))
            .foregroundColor(.white)
            .frame(width: 40, height: 40)
            .background(Color.black.opacity(0.6), in: Circle())
            .overlay(Circle().strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
    }

    private func format(_ t: Double) -> String {
        guard t.isFinite, t >= 0 else { return "0:00" }
        return String(format: "%d:%02d", Int(t) / 60, Int(t) % 60)
    }
}


import AVFoundation
import SwiftUI

struct PopBoxRoot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingIntro = true
    @State private var player: AVPlayer?

    var body: some View {
        ZStack {
            HomeView()
                .allowsHitTesting(!showingIntro)
                .accessibilityHidden(showingIntro)
            if showingIntro {
                GeometryReader { geometry in
                    ZStack {
                        PopBackground()
                        if let player {
                            Image("IntroFrierenSmile")
                                .resizable().scaledToFill()
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .clipped()
                                .blur(radius: 40, opaque: true)
                                .overlay(.black.opacity(0.22))
                                .accessibilityHidden(true)
                            IntroVideo(player: player, isLandscape: geometry.size.width > geometry.size.height)
                                .accessibilityLabel("Frieren scans a Funko with her phone, packs it, wipes her brow, and smiles.")
                        } else {
                            VStack(spacing: 16) {
                                Image("PopBoxHero").resizable().scaledToFit()
                                    .frame(width: 128, height: 128)
                                    .clipShape(RoundedRectangle(cornerRadius: 27))
                                    .accessibilityHidden(true)
                                Text("PopBox").font(.system(size: 40, weight: .heavy, design: .rounded))
                            }
                        }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                }
                .ignoresSafeArea()
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .task {
            do {
                try await Task.sleep(for: .seconds(1))
                guard !reduceMotion, let clip = Bundle.main.url(forResource: "PopBoxIntro", withExtension: "mp4") else {
                    finishIntro()
                    return
                }
                let video = AVPlayer(url: clip)
                video.isMuted = true
                withAnimation(.easeInOut(duration: 0.2)) { player = video }
                video.play()
                // Dismiss even if the player can't start on this device.
                try await Task.sleep(for: .seconds(7))
                finishIntro()
            } catch {
                player?.pause()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { notification in
            if let item = notification.object as? AVPlayerItem, item === player?.currentItem { finishIntro() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime)) { notification in
            if let item = notification.object as? AVPlayerItem, item === player?.currentItem { finishIntro() }
        }
    }

    private func finishIntro() {
        guard showingIntro else { return }
        player?.pause()
        withAnimation(.easeOut(duration: 0.22)) { showingIntro = false }
    }
}

private struct IntroVideo: UIViewRepresentable {
    let player: AVPlayer
    let isLandscape: Bool

    func makeUIView(context: Context) -> PlayerSurface {
        PlayerSurface()
    }

    func updateUIView(_ view: PlayerSurface, context: Context) {
        view.playerLayer.player = player
        view.playerLayer.videoGravity = isLandscape ? .resizeAspectFill : .resizeAspect
    }

    final class PlayerSurface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

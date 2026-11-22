import SwiftUI

struct PopBoxRoot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingIntro = true
    @State private var showingScene = false
    @State private var progress = 0.0

    var body: some View {
        ZStack {
            HomeView()
                .accessibilityHidden(showingIntro)
            if showingIntro {
                ZStack {
                    PopBackground()
                    if showingScene {
                        PackingAnimation(progress: progress)
                            .aspectRatio(793.0 / 496.0, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                            .shadow(color: .black.opacity(0.55), radius: 26, y: 12)
                            .frame(maxWidth: 460)
                            .padding(24)
                            .accessibilityLabel("Frieren packs two Funkos, then wipes her brow.")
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .task {
            do {
                try await Task.sleep(for: .seconds(2))
                if !reduceMotion {
                    withAnimation(.easeInOut(duration: 0.18)) { showingScene = true }
                    try await Task.sleep(for: .milliseconds(140))
                    withAnimation(.linear(duration: 3.0)) { progress = 1 }
                    try await Task.sleep(for: .milliseconds(3250))
                }
                withAnimation(.easeOut(duration: 0.22)) { showingIntro = false }
            } catch {
                showingIntro = false
            }
        }
    }
}

private struct PackingAnimation: View, Animatable {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let position = min(7, max(0, progress * 7.5))
            let index = Int(position)
            let next = min(7, index + 1)
            let blend = max(0, (position - Double(index) - 0.66) / 0.34)
            let firstSheet = context.resolve(Image("IntroFrieren"))
            let secondSheet = context.resolve(Image("IntroFrierenFinish"))
            func draw(_ frame: Int, opacity: Double) {
                var layer = context
                layer.opacity = opacity
                layer.clip(to: Path(CGRect(origin: .zero, size: size)))
                let tile = frame % 4
                let area = CGRect(x: -CGFloat(tile % 2) * size.width,
                                  y: -CGFloat(tile / 2) * size.height,
                                  width: size.width * 2, height: size.height * 2)
                layer.draw(frame < 4 ? firstSheet : secondSheet, in: area)
            }
            draw(index, opacity: 1)
            if next != index && blend > 0 { draw(next, opacity: blend) }
        }
    }
}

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
                            .aspectRatio(320.0 / 220.0, contentMode: .fit)
                            .frame(maxWidth: 460)
                            .padding(24)
                            .accessibilityLabel("An animated character puts a Funko into a box.")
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
                    withAnimation(.linear(duration: 1.65)) { progress = 1 }
                    try await Task.sleep(for: .milliseconds(1800))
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

    private let ink = Color(red: 0.055, green: 0.055, blue: 0.16)
    private let skin = Color(red: 1, green: 0.69, blue: 0.53)
    private let cardboard = Color(red: 0.82, green: 0.47, blue: 0.23)

    var body: some View {
        Canvas { context, size in
            var ctx = context
            ctx.scaleBy(x: size.width / 320, y: size.height / 220)
            func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: Color) {
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h)), with: .color(color))
            }
            func block(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat, _ color: Color) {
                ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: radius), with: .color(color))
            }
            func polygon(_ points: [CGPoint], _ color: Color) {
                guard let first = points.first else { return }
                var path = Path()
                path.move(to: first)
                for point in points.dropFirst() { path.addLine(to: point) }
                path.closeSubpath()
                ctx.fill(path, with: .color(color))
            }
            func line(_ start: CGPoint, _ end: CGPoint, _ color: Color, width: CGFloat) {
                var path = Path()
                path.move(to: start)
                path.addLine(to: end)
                ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            let carry = eased(progress / 0.49)
            let lower = eased((progress - 0.49) / 0.30)
            let release = eased((progress - 0.75) / 0.22)
            let close = eased((progress - 0.82) / 0.18)
            let x = 129 + 91 * carry
            let y = 92 - 28 * sin(.pi * carry) + 61 * lower

            oval(33, 190, 251, 15, ink.opacity(0.72))
            block(61, 119, 59, 72, 20, PopTheme.mint)
            block(59, 176, 63, 12, 5, PopTheme.indigo)
            block(71, 185, 19, 13, 5, ink)
            block(96, 185, 19, 13, 5, ink)
            oval(55, 41, 66, 73, ink)
            oval(65, 59, 53, 55, skin)
            polygon([CGPoint(x:56,y:74), CGPoint(x:53,y:47), CGPoint(x:66,y:52),
                     CGPoint(x:74,y:30), CGPoint(x:82,y:45), CGPoint(x:96,y:32),
                     CGPoint(x:101,y:45), CGPoint(x:121,y:48), CGPoint(x:119,y:66),
                     CGPoint(x:99,y:57), CGPoint(x:91,y:76), CGPoint(x:85,y:61),
                     CGPoint(x:72,y:77), CGPoint(x:70,y:65)], ink)
            oval(80, 82, 10, 14, .white)
            oval(102, 79, 9, 13, .white)
            oval(84, 85, 5, 10, ink)
            oval(106, 82, 4, 9, ink)
            oval(88, 101, 10, 4, PopTheme.coral)

            block(181, 130, 89, 55, 7, cardboard.opacity(0.66))
            polygon([CGPoint(x:179,y:134), CGPoint(x:164,y:119), CGPoint(x:192,y:115),
                     CGPoint(x:200,y:132)], cardboard.opacity(0.9))
            polygon([CGPoint(x:251,y:134), CGPoint(x:264,y:116), CGPoint(x:288,y:122),
                     CGPoint(x:270,y:135)], cardboard.opacity(0.9))

            let wrist = CGPoint(x: x - 17 - 68 * release, y: y + 25 - 27 * lower - 14 * release)
            let elbow = CGPoint(x: 112 + 27 * carry, y: 143 - 14 * carry)
            line(CGPoint(x: 98, y: 133), elbow, PopTheme.mint, width: 15)
            line(elbow, wrist, skin, width: 10)
            oval(wrist.x - 5, wrist.y - 5, 10, 10, skin)

            block(x - 10, y + 21, 19, 19, 5, PopTheme.coral)
            block(x - 18, y - 4, 36, 30, 10, ink)
            block(x - 15, y + 3, 30, 22, 8, skin)
            oval(x - 9, y + 11, 5, 6, ink)
            oval(x + 4, y + 11, 5, 6, ink)

            block(180, 140, 92, 57, 6, cardboard)
            block(218, 142, 16, 24, 2, .orange.opacity(0.58))
            let flapTip = 119 + 21 * close
            polygon([CGPoint(x:181,y:140), CGPoint(x:272,y:140), CGPoint(x:259,y:flapTip),
                     CGPoint(x:194,y:flapTip)], Color(red: 0.93, green: 0.59, blue: 0.31))
            if close > 0.55 {
                ctx.draw(Text("POPBOX").font(.system(size: 9, weight: .black, design: .rounded))
                    .foregroundStyle(ink), at: CGPoint(x: 226, y: 180))
            }
        }
    }

    private func eased(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }
}

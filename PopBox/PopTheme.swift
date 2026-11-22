import SwiftUI

enum PopTheme {
    static let midnight = Color(red: 0.035, green: 0.045, blue: 0.14)
    static let indigo = Color(red: 0.13, green: 0.12, blue: 0.35)
    static let coral = Color(red: 1, green: 0.40, blue: 0.20)
    static let mint = Color(red: 0.20, green: 0.94, blue: 0.83)
    static let card = Color(red: 0.10, green: 0.115, blue: 0.23)
}

struct PopBackground: View {
    var body: some View {
        LinearGradient(colors: [PopTheme.indigo, PopTheme.midnight, PopTheme.midnight], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(alignment: .topTrailing) {
                Circle().fill(PopTheme.mint.opacity(0.07)).frame(width: 260, height: 260).blur(radius: 60).offset(x: 100, y: -100)
            }.ignoresSafeArea()
    }
}

struct PopScreen: ViewModifier {
    func body(content: Content) -> some View {
        content.scrollContentBackground(.hidden)
            .background { PopBackground() }
            .tint(PopTheme.mint)
            .toolbarBackground(PopTheme.midnight.opacity(0.95), for: .navigationBar, .tabBar)
            .toolbarBackground(.visible, for: .tabBar)
            .fontDesign(.rounded)
    }
}
extension View {
    func popScreen() -> some View { modifier(PopScreen()) }
    func popCard() -> some View {
        padding(18).background(PopTheme.card.gradient, in: RoundedRectangle(cornerRadius: 24))
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.09), lineWidth: 1) }
    }
}

struct PopButtonStyle: ButtonStyle {
    var primary = true
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(.headline, design: .rounded))
            .frame(maxWidth: .infinity, minHeight: 28).padding(.horizontal, 16).padding(.vertical, 13)
            .foregroundStyle(primary ? Color.white : PopTheme.mint)
            .background {
                RoundedRectangle(cornerRadius: 19).fill(
                    LinearGradient(colors: primary ? [PopTheme.coral, Color(red: 0.87, green: 0.23, blue: 0.13)] : [PopTheme.card, PopTheme.indigo], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(primary ? 0.18 : 0.09), lineWidth: 1) }
            .shadow(color: primary ? PopTheme.coral.opacity(0.18) : .clear, radius: 12, y: 5)
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct PopHero: View {
    let figures: Int
    let boxes: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("YOUR COLLECTION,\nORGANIZED.").font(.system(.title, design: .rounded, weight: .heavy))
                    Text("Keep track of every Funko\nand where it’s stored.").font(.subheadline).foregroundStyle(.white.opacity(0.7))
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image("PopBoxHero").resizable().scaledToFit().frame(width: 112, height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 27))
                    .rotationEffect(.degrees(5)).shadow(color: PopTheme.coral.opacity(0.20), radius: 18, y: 8)
                    .accessibilityHidden(true)
            }
            HStack(spacing: 12) {
                Label("\(figures) figures", systemImage: "square.stack.3d.up.fill")
                Spacer()
                Label("\(boxes) boxes", systemImage: "shippingbox.fill")
            }.font(.system(.subheadline, design: .rounded, weight: .semibold)).foregroundStyle(PopTheme.mint)
        }.popCard()
    }
}

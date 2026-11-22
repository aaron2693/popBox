import SwiftUI

struct CollectionLanding: View {
    private enum Collection { case funkos, hotWheels }
    @State private var collection: Collection?

    var body: some View {
        switch collection {
        case .funkos:
            HomeView(onCollections: { collection = nil })
        case .hotWheels:
            HotWheelsGarage(onCollections: { collection = nil })
        case nil:
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("What do you collect?")
                            .font(.largeTitle.bold())
                            .accessibilityAddTraits(.isHeader)
                        collectionCard("Funkos", subtitle: "Figures, boxes, and stickers", color: PopTheme.indigo) {
                            Image("PopBoxHero").resizable().scaledToFit()
                                .frame(height: 106).rotationEffect(.degrees(-7))
                        } action: { collection = .funkos }
                        collectionCard("Hot Wheels", subtitle: "Models, variants, and locations", color: PopTheme.coral.opacity(0.45)) {
                            Image(systemName: "car.side.fill")
                                .font(.system(size: 76)).foregroundStyle(PopTheme.coral)
                        } action: { collection = .hotWheels }
                    }
                    .frame(maxWidth: 540)
                    .padding()
                    .frame(maxWidth: .infinity)
                }
                .popScreen()
                .navigationTitle("PopBox")
            }
        }
    }

    private func collectionCard<Artwork: View>(
        _ title: String, subtitle: String, color: Color,
        @ViewBuilder artwork: () -> Artwork, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                artwork().accessibilityHidden(true)
                    .frame(maxWidth: .infinity)
                    .frame(height: 128)
                    .background(LinearGradient(colors: [color, PopTheme.card], startPoint: .topLeading, endPoint: .bottomTrailing))
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.title2.bold())
                        Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").accessibilityHidden(true)
                }
                .padding()
                .background(PopTheme.card)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

import SwiftUI
import SwiftData

@Model final class StorageBox {
    var name: String
    var saga: String
    var location: String
    init(name: String, saga: String, location: String) {
        self.name = name; self.saga = saga; self.location = location
    }
}

@Model final class Figure {
    var name: String
    var saga: String
    var number: String
    var size: String
    var year: String?
    var lastScannedAt: Date?
    var tags: [String]
    @Attribute(.externalStorage) var photoData: Data?
    @Attribute(.externalStorage) var officialImageData: Data?
    @Attribute(.externalStorage) var seriesLogoData: Data?
    var stickerDetails: String?
    var barcodeDetails: String?
    var barcode: String?
    var catalogURL: String?
    var box: StorageBox?
    init(name: String, saga: String, number: String, size: String, tags: [String], box: StorageBox?) {
        self.name = name; self.saga = saga; self.number = number
        self.size = size; self.tags = tags; self.box = box
    }
}


@Model final class StickerSample {
    var name: String
    var matchWord: String
    @Attribute(.externalStorage) var imageData: Data
    init(name: String, matchWord: String = "", imageData: Data) {
        self.name = name; self.matchWord = matchWord; self.imageData = imageData
    }
}

@main struct PopBoxApp: App {
    var body: some Scene {
        WindowGroup { PopBoxRoot().tint(PopTheme.mint).preferredColorScheme(.dark) }
            .modelContainer(for: [StorageBox.self, Figure.self, StickerSample.self, DieCastCar.self])
    }
}

struct HomeView: View {
    private enum ImageSearchDestination: Hashable { case logo, sticker }
    @State private var imageSearchDestination: ImageSearchDestination?
    var onCollections: (() -> Void)? = nil
    @Environment(\.modelContext) private var context
    @Query(sort: \StorageBox.name) private var boxes: [StorageBox]
    @Query(sort: \Figure.name) private var figures: [Figure]
    @State private var query = ""
    @State private var collectionOrder = CollectionOrder.byBox
    @State private var selectingFigures = false
    @State private var selectedFigureIDs: Set<PersistentIdentifier> = []
    @State private var confirmingFigureDeletion = false
    @State private var figureDeletionError: String?
    @State private var newBox = false
    @State private var selectingBoxes = false
    @State private var selectedBoxForDeletion: StorageBox?
    @State private var newFigure = false
    @State private var exporting = false
    @ViewBuilder private var collectionsButton: some View {
        if let onCollections {
            Button(action: onCollections) {
                Image(systemName: "square.grid.2x2")
            }
            .accessibilityLabel("Collections")
        }
    }

    private var visibleFigures: [Figure] {
        figures.filter { $0.modelContext != nil && !$0.isDeleted && $0.matchesCollectionSearch(query) }
    }

    private var collectionSections: [CollectionSection] {
        Dictionary(grouping: visibleFigures, by: { $0.box?.persistentModelID }).map { id, figures in
            CollectionSection(id: id, title: figures.first?.box?.name ?? "No Box", figures: figures, order: collectionOrder)
        }.sorted { first, second in
            if collectionOrder == .newestScans, first.lastScan != second.lastScan {
                return first.lastScan > second.lastScan
            }
            if (first.id == nil) != (second.id == nil) { return second.id == nil }
            return first.title.localizedStandardCompare(second.title) == .orderedAscending
        }
    }

    var body: some View {
        TabView {
            NavigationStack {
                List {
                    VStack(alignment: .leading, spacing: 20) {
                        PopHero(figures: figures.count, boxes: boxes.count)
                        Button("Scan and Save", systemImage: "barcode.viewfinder") { newFigure = true }
                            .buttonStyle(PopButtonStyle())
                        HStack {
                            Text("My Boxes").font(.title2.bold())
                            Spacer()
                            Button {
                                selectingBoxes = true
                            } label: {
                                Label("Select", systemImage: "checkmark.circle")
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .disabled(boxes.isEmpty)
                            Button {
                                newBox = true
                            } label: {
                                Label("New", systemImage: "plus.circle")
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .font(.subheadline.bold())
                        }
                        .buttonStyle(.borderless)
                        .labelStyle(.titleAndIcon)
                    }.boxListRow()
                    ForEach(boxes.filter { $0.modelContext != nil && !$0.isDeleted }) { box in
                            NavigationLink { BoxDetail(box: box) } label: {
                                HStack(spacing: 16) {
                                    Image(systemName: "shippingbox.fill").font(.title2).foregroundStyle(PopTheme.coral)
                                        .frame(width: 52, height: 56).background(PopTheme.coral.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(box.name).font(.headline).foregroundStyle(.white)
                                        Text(box.saga.isEmpty ? "Mixed Series" : box.saga).font(.subheadline).foregroundStyle(.secondary)
                                        Text("\(figures.filter { $0.modelContext != nil && !$0.isDeleted && $0.box == box }.count) figures").font(.caption.bold()).foregroundStyle(PopTheme.mint)
                                        if !box.location.isEmpty { Text(box.location).font(.caption).foregroundStyle(.secondary) }
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                                }.popCard()
                            }.buttonStyle(.plain)
                                .deleteSwipe { selectedBoxForDeletion = box }
                                .boxListRow()
                        }
                        if boxes.isEmpty {
                            ContentUnavailableView("No Boxes Yet", systemImage: "shippingbox", description: Text("Create a box to start scanning your collection."))
                                .boxListRow()
                        }
                }.listStyle(.plain).popScreen()
                .navigationTitle("PopBox")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { collectionsButton }
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Export to Excel", systemImage: "square.and.arrow.up") { exporting = true }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("New Box", systemImage: "plus") { newBox = true }
                    }
                }
            }.tabItem { Label("Boxes", systemImage: "shippingbox") }
            NavigationStack {
                List {
                    if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("\(visibleFigures.count) matches").font(.caption)
                    }
                    if !selectingFigures {
                        Menu {
                            Button("Search by Logo", systemImage: "photo") { imageSearchDestination = .logo }
                            Button("Search by Sticker", systemImage: "tag") { imageSearchDestination = .sticker }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "photo.magnifyingglass")
                                    .foregroundStyle(PopTheme.mint)
                                    .accessibilityHidden(true)
                                Text("Image Search")
                                Spacer(minLength: 12)
                                Image(systemName: "chevron.down")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .menuStyle(.borderlessButton)
                    }
                    ForEach(collectionSections) { group in
                        Section {
                            ForEach(group.figures.map(FigureListItem.init)) { item in
                                collectionRow(item).listRowBackground(PopTheme.card)
                            }
                        } header: {
                            HStack {
                                Label(group.title, systemImage: "shippingbox").font(.headline)
                                Spacer()
                                Text(group.figures.count.formatted()).font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                    .listStyle(.plain)
                    .popScreen()
                    .overlay {
                        if figures.isEmpty {
                            ContentUnavailableView("Your Collection Is Empty", systemImage: "square.stack.3d.up", description: Text("Tap + to add your first figure."))
                        } else if visibleFigures.isEmpty {
                            ContentUnavailableView.search(text: query)
                        }
                    }
                    .navigationTitle("Collection")
                    .navigationDestination(item: $imageSearchDestination) { destination in
                        switch destination {
                        case .logo: LogoLibrary()
                        case .sticker: StickerImageSearch()
                        }
                    }
                    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Character, Series, Number, or Variant")
                    .safeAreaInset(edge: .bottom) {
                        if selectingFigures {
                            HStack {
                                Text("\(selectedFigures.count) selected")
                                Spacer()
                                Button("Delete Selected", systemImage: "trash", role: .destructive) {
                                    confirmingFigureDeletion = true
                                }
                                .disabled(selectedFigures.isEmpty)
                            }
                            .padding()
                            .background(.bar)
                        }
                    }
                    .confirmationDialog("Delete Selected Funkos?", isPresented: $confirmingFigureDeletion, titleVisibility: .visible) {
                        Button("Delete \(selectedFigures.count) Funkos", role: .destructive, action: deleteSelectedFigures)
                        Button("Cancel", role: .cancel) {}
                    }
                    .alert("Couldn't Delete Selected Funkos", isPresented: Binding(
                        get: { figureDeletionError != nil },
                        set: { if !$0 { figureDeletionError = nil } }
                    )) {
                        Button("OK", role: .cancel) {}
                    } message: {
                        Text(figureDeletionError ?? "")
                    }
                    .toolbar {
                        if selectingFigures {
                            ToolbarItem(placement: .topBarLeading) {
                                Button("Cancel", action: finishFigureSelection)
                            }
                        } else {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("Select", systemImage: "checkmark.circle") { selectingFigures = true }
                                    .disabled(figures.isEmpty)
                            }
                            ToolbarItem(placement: .topBarLeading) { collectionsButton }
                            ToolbarItem(placement: .topBarTrailing) {
                                Menu {
                                    Picker("Collection Order", selection: $collectionOrder) {
                                        Text("Box Name").tag(CollectionOrder.byBox)
                                        Text("Newest Scans First").tag(CollectionOrder.newestScans)
                                    }
                                } label: {
                                    Label("Sort Collection", systemImage: "arrow.up.arrow.down")
                                }
                            }
                            ToolbarItem(placement: .topBarTrailing) { Button("Add Funko", systemImage: "plus") { newFigure = true } }
                        }
                    }
            }.tabItem { Label("Collection", systemImage: "square.stack.3d.up") }
            NavigationStack { StickerReferenceGallery() }
                .tabItem { Label("Stickers", systemImage: "tag") }
        }
        .sheet(isPresented: $exporting) { ExcelExportView() }
        .sheet(isPresented: $selectingBoxes) { BoxDeletionForm() }
        .sheet(item: $selectedBoxForDeletion) { box in
            BoxDeletionForm(initialSelection: box.persistentModelID)
        }
        .sheet(isPresented: $newBox) { BoxForm() }
        .sheet(isPresented: $newFigure) { FigureForm() }
    }

    private var selectedFigures: [Figure] {
        figures.filter { $0.modelContext != nil && !$0.isDeleted && selectedFigureIDs.contains($0.persistentModelID) }
    }

    @ViewBuilder private func collectionRow(_ item: FigureListItem) -> some View {
        if selectingFigures {
            let selected = selectedFigureIDs.contains(item.id)
            Button {
                if selected { selectedFigureIDs.remove(item.id) } else { selectedFigureIDs.insert(item.id) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? PopTheme.mint : Color.secondary)
                        .accessibilityHidden(true)
                    FigureRow(figure: item)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
        } else {
            item.listLink
        }
    }

    private func finishFigureSelection() {
        selectedFigureIDs.removeAll()
        selectingFigures = false
    }

    private func deleteSelectedFigures() {
        let targets = selectedFigures
        guard !targets.isEmpty else { return }
        for figure in targets { context.delete(figure) }
        do {
            try context.save()
            finishFigureSelection()
        } catch {
            context.rollback()
            figureDeletionError = error.localizedDescription
        }
    }
}

private enum CollectionOrder {
    case byBox
    case newestScans
}

private struct CollectionSection: Identifiable {
    let id: PersistentIdentifier?
    let title: String
    let figures: [Figure]
    let lastScan: Date

    init(id: PersistentIdentifier?, title: String, figures: [Figure], order: CollectionOrder) {
        self.id = id
        self.title = title
        lastScan = figures.compactMap(\.lastScannedAt).max() ?? .distantPast
        self.figures = figures.sorted { first, second in
            if order == .newestScans, first.lastScannedAt != second.lastScannedAt {
                return (first.lastScannedAt ?? .distantPast) > (second.lastScannedAt ?? .distantPast)
            }
            return first.name.localizedStandardCompare(second.name) == .orderedAscending
        }
    }
}

private extension Figure {
    func matchesCollectionSearch(_ query: String) -> Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || [name, saga, number, FigureSize.displayName(size), box?.name ?? "No Box"]
            .joined(separator: " ").appending(" " + tags.joined(separator: " ")).localizedStandardContains(term)
    }
}

private extension View {
    func boxListRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
    }
}

extension View {
    func deleteSwipe(_ action: @escaping () -> Void) -> some View {
        swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button(action: action) { Label("Delete", systemImage: "trash") }.tint(.red)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(action: action) { Label("Delete", systemImage: "trash") }.tint(.red)
        }
    }
}

struct BoxDeletionForm: View {
    var initialSelection: PersistentIdentifier? = nil
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \StorageBox.name) private var boxes: [StorageBox]
    @Query private var figures: [Figure]
    @State private var selection: Set<PersistentIdentifier> = []
    @State private var confirming = false
    @State private var error: String?

    private var selectedBoxes: [StorageBox] {
        boxes.filter { selection.contains($0.persistentModelID) }
    }

    private var affectedFigures: [Figure] {
        figures.filter { figure in
            guard figure.modelContext != nil, !figure.isDeleted, let box = figure.box else { return false }
            return selection.contains(box.persistentModelID)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(boxes.filter { initialSelection == nil || $0.persistentModelID == initialSelection }) { box in
                    let id = box.persistentModelID
                    Toggle(box.name, isOn: Binding(get: { selection.contains(id) }, set: { enabled in
                        if enabled { selection.insert(id) } else { selection.remove(id) }
                    }))
                }
                Button("Delete Selected Boxes", role: .destructive) { confirming = true }
                    .disabled(selectedBoxes.isEmpty)
                if let error { Text(error).foregroundStyle(.red) }
            }.popScreen().navigationTitle(initialSelection == nil ? "Select Boxes" : "Delete Box")
                .onAppear {
                    if let initialSelection { selection.insert(initialSelection) }
                }
                .toolbar { Button("Cancel") { dismiss() } }
                .confirmationDialog("Delete the Selected Boxes?", isPresented: $confirming, titleVisibility: .visible) {
                    Button(affectedFigures.isEmpty ? "Delete Boxes" : "Delete Boxes and Keep Figures", role: .destructive) {
                        deleteSelection(includingFigures: false)
                    }
                    if !affectedFigures.isEmpty {
                        Button("Delete Boxes and Figures", role: .destructive) { deleteSelection(includingFigures: true) }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("You selected \(selectedBoxes.count) boxes containing \(affectedFigures.count) figures.")
                }
        }
    }

    private func deleteSelection(includingFigures: Bool) {
        for figure in affectedFigures {
            if includingFigures { context.delete(figure) } else { figure.box = nil }
        }
        for box in selectedBoxes { context.delete(box) }
        do {
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            self.error = "Couldn't delete the boxes. \(error.localizedDescription)"
        }
    }
}

struct FigureListItem: Identifiable {
    let id: PersistentIdentifier
    let name: String
    let number: String
    let saga: String
    let size: String
    let tags: [String]
    let boxName: String
    let photo: Data?

    init(_ figure: Figure) {
        id = figure.persistentModelID
        name = figure.name
        number = figure.number
        saga = figure.saga
        size = figure.size
        tags = figure.tags
        boxName = figure.box?.name ?? "No Box"
        photo = figure.photoData
    }

    var listLink: some View {
        FigureListLink(item: self)
    }
}

private struct FigureListLink: View {
    let item: FigureListItem
    @Environment(\.modelContext) private var context
    @State private var confirming = false
    @State private var error: String?

    var body: some View {
        NavigationLink { FigureDestination(id: item.id) } label: { FigureRow(figure: item) }
            .deleteSwipe { confirming = true }
            .confirmationDialog("Delete \(item.name)?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Delete Funko", role: .destructive) { delete() }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Couldn't Delete Funko", isPresented: Binding(
                get: { error != nil },
                set: { if !$0 { error = nil } }
            )) { Button("OK", role: .cancel) {} } message: { Text(error ?? "") }
    }

    private func delete() {
        do {
            let figures = try context.fetch(FetchDescriptor<Figure>())
            guard let figure = figures.first(where: { $0.persistentModelID == item.id && !$0.isDeleted }) else { return }
            context.delete(figure)
            try context.save()
        } catch {
            context.rollback()
            self.error = error.localizedDescription
        }
    }
}

private struct FigureDestination: View {
    let id: PersistentIdentifier
    @Query private var figures: [Figure]

    var body: some View {
        if let figure = figures.first(where: { $0.persistentModelID == id && $0.modelContext != nil && !$0.isDeleted }) {
            FigureDetail(figure: figure)
        } else {
            ContentUnavailableView("This Funko Is No Longer in the Collection", systemImage: "shippingbox")
        }
    }
}

private struct FigureRow: View {
    let figure: FigureListItem

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let data = figure.photo, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "cube.transparent.fill").font(.title).foregroundStyle(PopTheme.mint)
                }
            }
            .frame(width: 66, height: 78)
            .background(PopTheme.indigo)
            .clipShape(RoundedRectangle(cornerRadius: 15))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                Text("\(figure.name) #\(figure.number)").font(.headline)
                Text("\(figure.saga) · \(FigureSize.displayName(figure.size))").font(.subheadline).foregroundStyle(.secondary)
                if !figure.tags.isEmpty {
                    Text(figure.tags.joined(separator: " · ")).font(.caption).foregroundStyle(PopTheme.mint)
                }
                Label(figure.boxName, systemImage: "shippingbox").font(.caption)
            }.padding(.vertical, 4)
        }
    }
}

struct BoxDetail: View {
    let box: StorageBox
    @Environment(\.modelContext) private var context
    @Query(sort: \Figure.name) private var figures: [Figure]
    @State private var search = ""
    @State private var adding = false
    @State private var editingLocation = false
    @State private var locationDraft = ""
    @State private var locationError: String?
    var body: some View {
        List {
            Button("Add New Funko", systemImage: "camera.fill") { adding = true }.buttonStyle(PopButtonStyle()).listRowBackground(Color.clear).listRowSeparator(.hidden)
            Section("Location") {
                Text(box.location.isEmpty ? "No Location" : box.location)
                Button("Edit Location", systemImage: "pencil") {
                    locationDraft = box.location
                    locationError = nil
                    editingLocation = true
                }
                if let locationError { Text(locationError).foregroundStyle(.red) }
            }
            let inBox = figures.filter { $0.modelContext != nil && !$0.isDeleted && $0.box == box }
            Section {
                let items = inBox.filter { $0.matchesCollectionSearch(search) }.map(FigureListItem.init)
                if !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("\(items.count) matches").font(.caption)
                }
                if items.isEmpty && !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ContentUnavailableView.search(text: search)
                }
                ForEach(items) { $0.listLink }
            } header: {
                Text("\(inBox.count) Funkos")
            }
        }.popScreen().navigationTitle(box.name)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search This Box")
            .toolbar { Button("Add", systemImage: "plus") { adding = true } }
            .sheet(isPresented: $adding) { FigureForm(initialBox: box) }
            .alert("Edit Location", isPresented: $editingLocation) {
                TextField("Location or Shelf", text: $locationDraft)
                Button("Cancel", role: .cancel) {}
                Button("Save", action: saveLocation)
            }
    }

    private func saveLocation() {
        guard box.modelContext != nil, !box.isDeleted else { return }
        let previous = box.location
        box.location = locationDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try context.save()
        } catch {
            box.location = previous
            locationError = "Couldn't save the location. " + error.localizedDescription
        }
    }
}

struct BoxForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var saga = ""
    @State private var location = ""
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Group {
                TextField("Box Name", text: $name)
                TextField("Series (Leave Blank for Mixed Series)", text: $saga)
                TextField("Location or Shelf", text: $location)
                if let error { Text(error).foregroundStyle(.red) }

                }.listRowBackground(PopTheme.card)
            }.popScreen().navigationTitle("New Box")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            let box = StorageBox(name: name.trimmingCharacters(in: .whitespacesAndNewlines), saga: saga, location: location)
                            context.insert(box)
                            do { try context.save(); dismiss() } catch { context.delete(box); self.error = error.localizedDescription }
                        }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
        }
    }
}

struct FigureDetail: View {
    @Bindable var figure: Figure
    @Query(sort: \StorageBox.name) private var boxes: [StorageBox]
    @Query(sort: \StickerSample.name) private var stickerSamples: [StickerSample]
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var deleting = false
    @State private var takingPhoto = false
    @State private var pendingSignatureReview = false
    @State private var showingSignatureReview = false
    @State private var showingCatalog = false
    @State private var startsCatalogWithPhoto = false
    @State private var editingLogo = false
    @State private var variantsOnly = false
    @State private var customSticker = ""
    @State private var addingSticker = false
    @State private var error: String?
    var body: some View {
        if figure.modelContext != nil && !figure.isDeleted {
            detailForm
        } else {
            ContentUnavailableView("This Funko Is No Longer in the Collection", systemImage: "shippingbox")
        }
    }

    private var detailForm: some View {
        Form {
                Group {
            if let data = figure.photoData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 300)
            }
            Section("Funko Catalog") {
                if let savedURL = figure.catalogURL, let url = URL(string: savedURL), CatalogFields.isProductPage(url) {
                    Link("View on Funko.com", destination: url)
                }
                if let data = figure.officialImageData, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 240)
                        .accessibilityLabel("Official Funko photo")
                }
                Button("Find Listing on Funko.com") {
                    startsCatalogWithPhoto = false
                    showingCatalog = true
                }
                Button("Search by Photo", systemImage: "photo.magnifyingglass") {
                    startsCatalogWithPhoto = true
                    showingCatalog = true
                }
                .disabled(figure.photoData == nil || (figure.name.isEmpty && figure.number.isEmpty && figure.saga.isEmpty))
            }
            Section("Series Logo") {
                if let data = figure.seriesLogoData, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 100)
                    NavigationLink("Search for This Logo") {
                        LogoMatches(reference: data) { selectedLogo, series in
                            let previousLogo = figure.seriesLogoData
                            let previousSeries = figure.saga
                            figure.seriesLogoData = selectedLogo
                            if let series { figure.saga = series }
                            do {
                                try context.save()
                            } catch {
                                figure.seriesLogoData = previousLogo
                                figure.saga = previousSeries
                                self.error = error.localizedDescription
                            }
                        }
                    }
                }
                Button("Crop Logo from Photo") { editingLogo = true }.disabled(figure.photoData == nil)
            }
            Section("Edit Figure") {
                TextField("Name", text: $figure.name)
                TextField("Series", text: $figure.saga)
                TextField("Number", text: $figure.number)
                FigureSizePicker(size: $figure.size)
                TextField("Year", text: Binding(get: { figure.year ?? "" }, set: { figure.year = $0 }))
                    .keyboardType(.numberPad)
                Button("Take Front Photo") { variantsOnly = false; takingPhoto = true }
                Button("Scan Chase or Glow Sticker Up Close", systemImage: "viewfinder") {
                    variantsOnly = true
                    takingPhoto = true
                }
            }
            Section("Barcode Details") {
                TextEditor(text: Binding(get: { figure.barcodeDetails ?? "" }, set: { figure.barcodeDetails = $0 }))
                    .frame(minHeight: 130)
            }
            Section("Sticker Details") {
                TextEditor(text: Binding(get: { figure.stickerDetails ?? "" }, set: { figure.stickerDetails = $0 }))
                    .frame(minHeight: 100)
            }
            Section("Stickers") {
                NavigationLink("Sticker Catalog") { StickerReferenceGallery() }
                ForEach(Array(Set(PackageRecognition.stickerLabels + stickerSamples.map(\.name) + figure.tags)).sorted(), id: \.self) { tag in
                    Toggle(tag, isOn: Binding(get: { figure.tags.contains(tag) }, set: { selected in
                        figure.tags.removeAll { $0 == tag }
                        if selected { figure.tags.append(tag) }
                    }))
                }
                TextField("Other Sticker", text: $customSticker)
                Button("Add Sticker by Name") { applySticker(customSticker) }
                    .disabled(customSticker.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Add Sticker with Photo", systemImage: "camera") { addingSticker = true }
            }
            Button("Save Changes") {
                do { try context.save(); dismiss() } catch { self.error = error.localizedDescription }
            }.buttonStyle(PopButtonStyle()).listRowBackground(Color.clear)
            Text("Changes are also saved automatically.").font(.caption).foregroundStyle(.secondary)
            Section("Move to Another Box") {
                Picker("Box", selection: $figure.box) {
                    Text("No Box").tag(nil as StorageBox?)
                    ForEach(boxes) { Text($0.name).tag(Optional($0)) }
                }
            }
            Button("Delete Figure", role: .destructive) { deleting = true }
            if let error { Text(error).foregroundStyle(.red) }

                }.listRowBackground(PopTheme.card)
            }.popScreen().navigationTitle(figure.name)
            .sheet(isPresented: $addingSticker) {
                StickerSampleCaptureView(initialName: customSticker, frontPhoto: figure.photoData) { label in
                    applySticker(label)
                }
            }
            .sheet(isPresented: $editingLogo) {
                if let data = figure.photoData {
                    LogoCropEditor(data: data) { cropped in
                        figure.seriesLogoData = cropped
                        do { try context.save() } catch { self.error = error.localizedDescription }
                    }
                }
            }
            .sheet(isPresented: $showingCatalog) {
                FunkoCatalog(query: figure.barcode ?? "",
                             fallbackQuery: figure.name, expectedSeries: figure.saga, expectedNumber: figure.number,
                             frontPhoto: figure.photoData,
                             existingURL: figure.catalogURL.flatMap { URL(string: $0) },
                             startsWithPhotoSearch: startsCatalogWithPhoto) { fields, image, _ in
                    let previousURL = figure.catalogURL
                    let previousImage = figure.officialImageData
                    figure.catalogURL = fields.url
                    figure.officialImageData = image
                    do {
                        try context.save()
                    } catch {
                        figure.catalogURL = previousURL
                        figure.officialImageData = previousImage
                        self.error = error.localizedDescription
                    }
                }
            }
            .sheet(isPresented: $takingPhoto, onDismiss: {
                if pendingSignatureReview {
                    pendingSignatureReview = false
                    showingSignatureReview = true
                }
            }) {
                PackageScanner(boxName: figure.name, frontOnly: true, sealOnly: variantsOnly) { result, data, _ in
                    if variantsOnly {
                        figure.tags = PackageRecognition.mergingScanTags(result.tags, into: Set(figure.tags)).sorted()
                        figure.stickerDetails = [figure.stickerDetails ?? "", result.stickerDetails].filter { !$0.isEmpty }.joined(separator: "\n")
                        do { try context.save() } catch { self.error = error.localizedDescription }
                        if !result.tags.contains("Chase") && !result.tags.contains("Glow in the Dark") {
                            self.error = "No Chase or Glow sticker detected. Move closer and avoid glare."
                        }
                        variantsOnly = false
                        takingPhoto = false
                        return
                    }
                    if figure.saga.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        figure.saga = result.saga
                    }
                    pendingSignatureReview = result.stickerCandidates.contains { $0.label == SignatureRecognition.tag }
                    figure.photoData = data
                    if data != nil { figure.lastScannedAt = .now }
                    figure.stickerDetails = result.stickerDetails
                    figure.tags = PackageRecognition.mergingScanTags(result.tags, into: Set(figure.tags), replacingEditionSeal: true).sorted()
                    do { try context.save() } catch { self.error = error.localizedDescription }
                    takingPhoto = false
                }
            }
            .alert("Is this Funko signed?", isPresented: $showingSignatureReview) {
                Button("Yes, Signed") { setSigned(true) }
                Button("Not Signed") { setSigned(false) }
                Button("Decide Later", role: .cancel) {}
            } message: {
                Text("PopBox found a possible signature in the front photo.")
            }
            .confirmationDialog("Delete This Figure?", isPresented: $deleting) {
                Button("Delete", role: .destructive) {
                    context.delete(figure)
                    do { try context.save(); dismiss() } catch { context.rollback(); self.error = error.localizedDescription }
                }
            }
    }

    private func applySticker(_ value: String) {
        let label = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { return }
        if !figure.tags.contains(where: { $0.localizedCaseInsensitiveCompare(label) == .orderedSame }) {
            figure.tags.append(label)
        }
        customSticker = ""
    }

    private func setSigned(_ signed: Bool) {
        let previous = figure.tags
        var tags = Set(previous)
        if signed { tags.insert(SignatureRecognition.tag) } else { tags.remove(SignatureRecognition.tag) }
        figure.tags = tags.sorted()
        do {
            try context.save()
        } catch {
            figure.tags = previous
            self.error = error.localizedDescription
        }
    }

}

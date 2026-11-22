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
    var tags: [String]
    @Attribute(.externalStorage) var photoData: Data?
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
        WindowGroup { HomeView().tint(PopTheme.mint).preferredColorScheme(.dark) }
            .modelContainer(for: [StorageBox.self, Figure.self, StickerSample.self])
    }
}

struct HomeView: View {
    @Query(sort: \StorageBox.name) private var boxes: [StorageBox]
    @Query(sort: \Figure.name) private var figures: [Figure]
    @State private var query = ""
    @State private var newBox = false
    @State private var selectingBoxes = false
    @State private var selectedBoxForDeletion: StorageBox?
    @State private var newFigure = false
    @State private var exporting = false
    var filtered: [Figure] {
        figures.filter { $0.modelContext != nil && !$0.isDeleted && (query.isEmpty || "\($0.name) \($0.saga) \($0.number) \($0.tags.joined(separator: " "))".localizedStandardContains(query)) }
    }
    var body: some View {
        TabView {
            NavigationStack {
                List {
                    VStack(alignment: .leading, spacing: 20) {
                        PopHero(figures: figures.count, boxes: boxes.count)
                        Button("Escanear y guardar", systemImage: "barcode.viewfinder") { newFigure = true }
                            .buttonStyle(PopButtonStyle())
                        HStack {
                            Text("Mis cajas").font(.title2.bold())
                            Spacer()
                            Button("Seleccionar") { selectingBoxes = true }.disabled(boxes.isEmpty)
                            Button("Nueva", systemImage: "plus") { newBox = true }.font(.subheadline.bold())
                        }
                    }.boxListRow()
                    ForEach(boxes.filter { $0.modelContext != nil && !$0.isDeleted }) { box in
                            NavigationLink { BoxDetail(box: box) } label: {
                                HStack(spacing: 16) {
                                    Image(systemName: "shippingbox.fill").font(.title2).foregroundStyle(PopTheme.coral)
                                        .frame(width: 52, height: 56).background(PopTheme.coral.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(box.name).font(.headline).foregroundStyle(.white)
                                        Text(box.saga.isEmpty ? "Series mixtas" : box.saga).font(.subheadline).foregroundStyle(.secondary)
                                        Text("\(figures.filter { $0.modelContext != nil && !$0.isDeleted && $0.box == box }.count) figuras").font(.caption.bold()).foregroundStyle(PopTheme.mint)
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
                            ContentUnavailableView("Tu primera caja te espera", systemImage: "shippingbox", description: Text("Crea una caja y empieza a escanear tu colección."))
                                .boxListRow()
                        }
                }.listStyle(.plain).popScreen()
                .navigationTitle("PopBox")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Exportar a Excel", systemImage: "square.and.arrow.up") { exporting = true }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Nueva caja", systemImage: "plus") { newBox = true }
                    }
                }
            }.tabItem { Label("Cajas", systemImage: "shippingbox") }
            NavigationStack {
                List { ForEach(filtered.map(FigureListItem.init)) { $0.listLink.listRowBackground(PopTheme.card) } }.popScreen()
                    .overlay { if figures.isEmpty { ContentUnavailableView("Tu colección empieza aquí", systemImage: "square.stack.3d.up", description: Text("Añade tu primera figura con el botón +.")) } }
                    .navigationTitle("Colección")
                    .searchable(text: $query, prompt: "Personaje, saga, número o variante")
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) { NavigationLink("Buscar por logo", destination: LogoLibrary()) }
                        ToolbarItem(placement: .topBarTrailing) { Button("Añadir Funko", systemImage: "plus") { newFigure = true } }
                    }
            }.tabItem { Label("Colección", systemImage: "square.stack.3d.up") }
        }
        .sheet(isPresented: $exporting) { ExcelExportView() }
        .sheet(isPresented: $selectingBoxes) { BoxDeletionForm() }
        .sheet(item: $selectedBoxForDeletion) { box in
            BoxDeletionForm(initialSelection: box.persistentModelID)
        }
        .sheet(isPresented: $newBox) { BoxForm() }
        .sheet(isPresented: $newFigure) { FigureForm() }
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
            Button(action: action) { Label("Borrar", systemImage: "trash") }.tint(.red)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(action: action) { Label("Borrar", systemImage: "trash") }.tint(.red)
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
                Button("Borrar cajas seleccionadas", role: .destructive) { confirming = true }
                    .disabled(selectedBoxes.isEmpty)
                if let error { Text(error).foregroundStyle(.red) }
            }.popScreen().navigationTitle(initialSelection == nil ? "Seleccionar cajas" : "Borrar caja")
                .onAppear {
                    if let initialSelection { selection.insert(initialSelection) }
                }
                .toolbar { Button("Cancelar") { dismiss() } }
                .confirmationDialog("¿Borrar las cajas seleccionadas?", isPresented: $confirming, titleVisibility: .visible) {
                    Button(affectedFigures.isEmpty ? "Borrar cajas" : "Borrar cajas y dejar los Funkos sin caja", role: .destructive) {
                        deleteSelection(includingFigures: false)
                    }
                    if !affectedFigures.isEmpty {
                        Button("Borrar cajas y Funkos", role: .destructive) { deleteSelection(includingFigures: true) }
                    }
                    Button("Cancelar", role: .cancel) {}
                } message: {
                    Text("Seleccionaste \(selectedBoxes.count) cajas con \(affectedFigures.count) Funkos.")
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
            self.error = "No se pudieron borrar las cajas. \(error.localizedDescription)"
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
        boxName = figure.box?.name ?? "Sin caja"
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
            .confirmationDialog("¿Borrar \(item.name)?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Borrar Funko", role: .destructive) { delete() }
                Button("Cancelar", role: .cancel) {}
            }
            .alert("No se pudo borrar el Funko", isPresented: Binding(
                get: { error != nil },
                set: { if !$0 { error = nil } }
            )) { Button("Aceptar", role: .cancel) {} } message: { Text(error ?? "") }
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
            ContentUnavailableView("Este Funko ya no está en la colección", systemImage: "shippingbox")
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
                Text("\(figure.saga) · \(figure.size)").font(.subheadline).foregroundStyle(.secondary)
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
    @Query private var figures: [Figure]
    @State private var adding = false
    var body: some View {
        List {
            Button("Armar esta caja", systemImage: "camera.fill") { adding = true }.buttonStyle(PopButtonStyle()).listRowBackground(Color.clear).listRowSeparator(.hidden)
            Section("Ubicación") { Text(box.location.isEmpty ? "Sin ubicación" : box.location) }
            Section("Figuras") {
                let items = figures.filter { $0.modelContext != nil && !$0.isDeleted && $0.box == box }
                    .map(FigureListItem.init)
                ForEach(items) { $0.listLink }
            }
        }.popScreen().navigationTitle(box.name)
            .toolbar { Button("Añadir", systemImage: "plus") { adding = true } }
            .sheet(isPresented: $adding) { FigureForm(initialBox: box) }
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
                TextField("Nombre de la caja", text: $name)
                TextField("Saga (vacío para series mixtas)", text: $saga)
                TextField("Ubicación o estante", text: $location)
                if let error { Text(error).foregroundStyle(.red) }

                }.listRowBackground(PopTheme.card)
            }.popScreen().navigationTitle("Nueva caja")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Guardar") {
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
    @State private var editingLogo = false
    @State private var variantsOnly = false
    @State private var customSticker = ""
    @State private var error: String?
    var body: some View {
        if figure.modelContext != nil && !figure.isDeleted {
            detailForm
        } else {
            ContentUnavailableView("Este Funko ya no está en la colección", systemImage: "shippingbox")
        }
    }

    private var detailForm: some View {
        Form {
                Group {
            if let data = figure.photoData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 300)
            }
            Section("Logo de la saga") {
                if let data = figure.seriesLogoData, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 100)
                    NavigationLink("Buscar por este logo") { LogoMatches(reference: data) }
                }
                Button("Recortar logo de la foto") { editingLogo = true }.disabled(figure.photoData == nil)
            }
            Section("Editar figura") {
                TextField("Nombre", text: $figure.name)
                TextField("Saga", text: $figure.saga)
                TextField("Número", text: $figure.number)
                TextField("Tamaño o formato", text: $figure.size)
                TextField("Año", text: Binding(get: { figure.year ?? "" }, set: { figure.year = $0 }))
                    .keyboardType(.numberPad)
                Button("Tomar foto frontal") { variantsOnly = false; takingPhoto = true }
                Button("Leer sello Chase / Glow de cerca", systemImage: "viewfinder") {
                    variantsOnly = true
                    takingPhoto = true
                }
            }
            Section("Detalles del código de barras") {
                TextEditor(text: Binding(get: { figure.barcodeDetails ?? "" }, set: { figure.barcodeDetails = $0 }))
                    .frame(minHeight: 130)
            }
            Section("Detalles de stickers") {
                TextEditor(text: Binding(get: { figure.stickerDetails ?? "" }, set: { figure.stickerDetails = $0 }))
                    .frame(minHeight: 100)
            }
            Section("Stickers") {
                NavigationLink("Catálogo de stickers") { StickerReferenceGallery() }
                ForEach(Array(Set(PackageRecognition.stickerLabels + stickerSamples.map(\.name) + figure.tags)).sorted(), id: \.self) { tag in
                    Toggle(tag, isOn: Binding(get: { figure.tags.contains(tag) }, set: { selected in
                        figure.tags.removeAll { $0 == tag }
                        if selected { figure.tags.append(tag) }
                    }))
                }
                TextField("Otro sticker", text: $customSticker)
                Button("Añadir sticker") {
                    let value = customSticker.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !value.isEmpty && !figure.tags.contains(value) { figure.tags.append(value) }
                    customSticker = ""
                }
            }
            Button("Guardar cambios") {
                do { try context.save(); dismiss() } catch { self.error = error.localizedDescription }
            }.buttonStyle(PopButtonStyle()).listRowBackground(Color.clear)
            Text("Los cambios también se guardan automáticamente.").font(.caption).foregroundStyle(.secondary)
            Section("Mover a otra caja") {
                Picker("Caja", selection: $figure.box) {
                    Text("Sin caja").tag(nil as StorageBox?)
                    ForEach(boxes) { Text($0.name).tag(Optional($0)) }
                }
            }
            Button("Eliminar ejemplar", role: .destructive) { deleting = true }
            if let error { Text(error).foregroundStyle(.red) }

                }.listRowBackground(PopTheme.card)
            }.popScreen().navigationTitle(figure.name)
            .sheet(isPresented: $editingLogo) {
                if let data = figure.photoData {
                    LogoCropEditor(data: data) { cropped in
                        figure.seriesLogoData = cropped
                        do { try context.save() } catch { self.error = error.localizedDescription }
                    }
                }
            }
            .sheet(isPresented: $takingPhoto) {
                PackageScanner(boxName: figure.name, frontOnly: true, sealOnly: variantsOnly) { result, data, _ in
                    if variantsOnly {
                        figure.tags = PackageRecognition.mergingScanTags(result.tags, into: Set(figure.tags)).sorted()
                        figure.stickerDetails = [figure.stickerDetails ?? "", result.stickerDetails].filter { !$0.isEmpty }.joined(separator: "\n")
                        do { try context.save() } catch { self.error = error.localizedDescription }
                        if !result.tags.contains("Chase") && !result.tags.contains("Glow in the Dark") {
                            self.error = "No se leyó Chase ni Glow. Acerca el sello y evita reflejos."
                        }
                        variantsOnly = false
                        takingPhoto = false
                        return
                    }
                    if figure.saga.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        figure.saga = result.saga
                    }
                    figure.photoData = data
                    figure.stickerDetails = result.stickerDetails
                    figure.tags = PackageRecognition.mergingScanTags(result.tags, into: Set(figure.tags), replacingEditionSeal: true).sorted()
                    do { try context.save() } catch { self.error = error.localizedDescription }
                    takingPhoto = false
                }
            }
            .confirmationDialog("¿Eliminar este ejemplar?", isPresented: $deleting) {
                Button("Eliminar", role: .destructive) {
                    context.delete(figure)
                    do { try context.save(); dismiss() } catch { context.rollback(); self.error = error.localizedDescription }
                }
            }
    }
}

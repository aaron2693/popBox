import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct InventoryExcelDocument: FileDocument {
    static let readableContentTypes = [UTType(filenameExtension: "xlsx")!]
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct ExcelExportView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \StorageBox.name) private var boxes: [StorageBox]
    @Query(sort: \Figure.name) private var figures: [Figure]
    @State private var preparing = false
    @State private var document: InventoryExcelDocument?
    @State private var showingExporter = false
    @State private var error: String?
    @State private var saved = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Tu inventario") {
                    Text("\(boxes.count) cajas · \(figures.count) Funkos")
                    Text("Incluye cajas vacías y Funkos sin caja.")
                }
                Section("Contenido del Excel") {
                    Text("Cajas: nombre, saga, ubicación y cantidad.")
                    Text("Funkos: caja, saga, número, nombre, tamaño, año, etiquetas y casilla Chase.")
                    Text("Puedes completar el año al registrar o editar una figura. Los años sin registrar se exportan vacíos.")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("La casilla Chase requiere una versión reciente de Excel. Otros lectores pueden mostrar VERDADERO o FALSO.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button("Generar y guardar Excel", systemImage: "square.and.arrow.up") {
                    Task { await prepareExport() }
                }.buttonStyle(PopButtonStyle()).listRowBackground(Color.clear)
                    .disabled(preparing || showingExporter)
                if preparing { ProgressView("Generando Excel…") }
                if saved { Label("Excel guardado", systemImage: "checkmark.circle.fill").foregroundStyle(PopTheme.mint) }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .popScreen()
            .navigationTitle("Exportar a Excel")
            .toolbar { Button("Cerrar") { dismiss() }.disabled(preparing || showingExporter) }
            .interactiveDismissDisabled(preparing || showingExporter)
            .fileExporter(
                isPresented: $showingExporter,
                document: document,
                contentType: InventoryExcelDocument.readableContentTypes[0],
                defaultFilename: "PopBox-Inventario"
            ) { result in
                switch result {
                case .success: saved = true
                case .failure(let failure): error = "No se pudo guardar el Excel. \(failure.localizedDescription)"
                }
            }
        }
    }

    @MainActor private func prepareExport() async {
        guard !preparing else { return }
        error = nil
        saved = false
        preparing = true
        // Snapshot values on the model's actor before creating the archive in the background.
        let liveBoxes = boxes.filter { $0.modelContext != nil && !$0.isDeleted }
        let liveFigures = figures.filter { $0.modelContext != nil && !$0.isDeleted }
        let boxKeys = Dictionary(uniqueKeysWithValues: liveBoxes.enumerated().map { ($0.element.persistentModelID, String($0.offset)) })
        let workbook = InventoryWorkbook(
            boxes: liveBoxes.map {
                .init(key: boxKeys[$0.persistentModelID]!, name: $0.name, saga: $0.saga, location: $0.location)
            },
            figures: liveFigures.map {
                .init(boxKey: $0.box.flatMap { boxKeys[$0.persistentModelID] },
                      number: $0.number, name: $0.name, saga: $0.saga, size: $0.size,
                      year: $0.year ?? "", tags: $0.tags.sorted())
            }
        )
        do {
            let data = try await Task.detached(priority: .userInitiated) { try workbook.data() }.value
            document = InventoryExcelDocument(data: data)
            showingExporter = true
        } catch {
            self.error = "No se pudo generar el Excel. \(error.localizedDescription)"
        }
        preparing = false
    }
}

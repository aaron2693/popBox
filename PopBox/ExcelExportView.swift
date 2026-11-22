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
                Section("Your Inventory") {
                    Text("\(boxes.count) boxes · \(figures.count) Funkos")
                    Text("Includes empty boxes and figures without a box.")
                }
                Section("Spreadsheet Contents") {
                    Text("Boxes: name, series, location, and count.")
                    Text("Figures: box, series, number, name, size, year, tags, and a Chase checkbox.")
                    Text("Enter the year when adding or editing a figure. Missing years are exported as blank cells.")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("The Chase checkbox requires a recent version of Excel. Other spreadsheet apps may show TRUE or FALSE.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button("Create and Save Excel File", systemImage: "square.and.arrow.up") {
                    Task { await prepareExport() }
                }.buttonStyle(PopButtonStyle()).listRowBackground(Color.clear)
                    .disabled(preparing || showingExporter)
                if preparing { ProgressView("Creating Spreadsheet…") }
                if saved { Label("Spreadsheet Saved", systemImage: "checkmark.circle.fill").foregroundStyle(PopTheme.mint) }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .popScreen()
            .navigationTitle("Export to Excel")
            .toolbar { Button("Close") { dismiss() }.disabled(preparing || showingExporter) }
            .interactiveDismissDisabled(preparing || showingExporter)
            .fileExporter(
                isPresented: $showingExporter,
                document: document,
                contentType: InventoryExcelDocument.readableContentTypes[0],
                defaultFilename: "PopBox-Inventory"
            ) { result in
                switch result {
                case .success: saved = true
                case .failure(let failure): error = "Couldn't save the spreadsheet. \(failure.localizedDescription)"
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
                      number: $0.number, name: $0.name, saga: $0.saga, size: FigureSize.displayName($0.size),
                      year: $0.year ?? "", tags: $0.tags.sorted())
            }
        )
        do {
            let data = try await Task.detached(priority: .userInitiated) { try workbook.data() }.value
            document = InventoryExcelDocument(data: data)
            showingExporter = true
        } catch {
            self.error = "Couldn't create the spreadsheet. \(error.localizedDescription)"
        }
        preparing = false
    }
}

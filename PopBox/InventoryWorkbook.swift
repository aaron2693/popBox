import Foundation

struct InventoryWorkbook: Sendable {
    struct Box: Sendable {
        let key: String
        let name: String
        let saga: String
        let location: String
    }

    struct Figure: Sendable {
        let boxKey: String?
        let number: String
        let name: String
        let saga: String
        let size: String
        let year: String
        let tags: [String]
    }

    let boxes: [Box]
    let figures: [Figure]

    private enum Cell {
        case text(String)
        case count(Int)
        case checkbox(Bool)
    }

    func data() throws -> Data {
        let boxNames = Dictionary(uniqueKeysWithValues: boxes.map { ($0.key, $0.name) })
        let counts = Dictionary(grouping: figures, by: \.boxKey).mapValues(\.count)
        let boxRows: [[Cell]] = boxes.map {
            [.text($0.name), .text($0.saga), .text($0.location), .count(counts[$0.key] ?? 0)]
        } + (counts[nil, default: 0] > 0
             ? [[.text("Sin caja"), .text(""), .text(""), .count(counts[nil, default: 0])]] : [])
        let sortedFigures = figures.sorted {
            let firstBox = $0.boxKey.flatMap { boxNames[$0] } ?? "Sin caja"
            let secondBox = $1.boxKey.flatMap { boxNames[$0] } ?? "Sin caja"
            if firstBox != secondBox { return firstBox.localizedStandardCompare(secondBox) == .orderedAscending }
            if $0.number != $1.number { return $0.number.localizedStandardCompare($1.number) == .orderedAscending }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        let figureRows: [[Cell]] = sortedFigures.map { figure in
            [.text(figure.boxKey.flatMap { boxNames[$0] } ?? "Sin caja"),
             .text(figure.saga), .text(figure.number), .text(figure.name),
             .text(figure.size), .text(figure.year), .text(figure.tags.joined(separator: ", ")),
             .checkbox(figure.tags.contains("Chase"))]
        }
        guard figureRows.count < 1_048_576, boxRows.count < 1_048_576 else {
            throw ExportError.tooManyRows
        }
        let files: [(String, String)] = [
            ("[Content_Types].xml", Self.contentTypes),
            ("_rels/.rels", """
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>
            """),
            ("xl/workbook.xml", """
            <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><bookViews><workbookView/></bookViews><sheets><sheet name="Cajas" sheetId="1" r:id="rId1"/><sheet name="Funkos" sheetId="2" r:id="rId2"/></sheets></workbook>
            """),
            ("xl/_rels/workbook.xml.rels", Self.workbookRelationships),
            ("xl/styles.xml", Self.styles),
            ("xl/featurePropertyBag/featurePropertyBag.xml", Self.checkboxProperties),
            ("xl/worksheets/sheet1.xml", Self.sheet(
                headers: ["Caja", "Serie / saga", "Ubicación", "Cantidad de Funkos"],
                widths: [26, 30, 30, 24], rows: boxRows)),
            ("xl/worksheets/sheet2.xml", Self.sheet(
                headers: ["Caja", "Serie / saga", "Número de Funko", "Nombre de Funko", "Tamaño", "Año", "Etiquetas", "Chase"],
                widths: [26, 28, 20, 38, 22, 12, 55, 12], rows: figureRows))
        ]
        var zip = StoredZip()
        for (name, xml) in files {
            try zip.add(name: name, data: Data(("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" + xml).utf8))
        }
        return try zip.finish()
    }

    enum ExportError: LocalizedError {
        case tooManyRows
        case tooLarge

        var errorDescription: String? {
            switch self {
            case .tooManyRows: return "La colección supera el límite de filas de Excel."
            case .tooLarge: return "El inventario es demasiado grande para exportarlo en un solo archivo."
            }
        }
    }

    private static func xml(_ value: String) -> String {
        let valid = value.unicodeScalars.filter {
            $0.value == 9 || $0.value == 10 || $0.value == 13
                || (0x20...0xD7FF).contains($0.value)
                || (0xE000...0xFFFD).contains($0.value)
                || (0x10000...0x10FFFF).contains($0.value)
        }
        return String(String.UnicodeScalarView(valid)).prefix(32767)
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func sheet(headers: [String], widths: [Int], rows: [[Cell]]) -> String {
        let lastColumn = String(UnicodeScalar(64 + headers.count)!)
        let range = "A1:\(lastColumn)\(rows.count + 1)"
        func cell(_ value: Cell, row: Int, column: Int, header: Bool = false) -> String {
            let address = "\(String(UnicodeScalar(65 + column)!))\(row)"
            switch value {
            case .text(let text):
                return "<c r=\"\(address)\" s=\"\(header ? 2 : 0)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(xml(text))</t></is></c>"
            case .count(let count):
                return "<c r=\"\(address)\" t=\"n\"><v>\(count)</v></c>"
            case .checkbox(let selected):
                return "<c r=\"\(address)\" s=\"1\" t=\"b\"><v>\(selected ? 1 : 0)</v></c>"
            }
        }
        var sheet = """
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><dimension ref="\(range)"/><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><sheetFormatPr defaultRowHeight="28"/><cols>
        """
        for (index, width) in widths.enumerated() {
            sheet += "<col min=\"\(index + 1)\" max=\"\(index + 1)\" width=\"\(width)\" customWidth=\"1\"/>"
        }
        sheet += "</cols><sheetData><row r=\"1\" ht=\"32\" customHeight=\"1\">"
        for (index, title) in headers.enumerated() { sheet += cell(.text(title), row: 1, column: index, header: true) }
        sheet += "</row>"
        for (index, values) in rows.enumerated() {
            sheet += "<row r=\"\(index + 2)\">"
            for (column, value) in values.enumerated() { sheet += cell(value, row: index + 2, column: column) }
            sheet += "</row>"
        }
        return sheet + "</sheetData><autoFilter ref=\"\(range)\"/></worksheet>"
    }
}

/// ZIP's stored method keeps XLSX generation available offline without an external dependency.
private struct StoredZip {
    private var output = Data()
    private var directory = Data()
    private var count: UInt16 = 0
    private static let crcTable: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 { value = value & 1 == 0 ? value >> 1 : (value >> 1) ^ 0xEDB88320 }
        return value
    }

    mutating func add(name: String, data: Data) throws {
        let filename = Data(name.utf8)
        guard data.count <= Int(UInt32.max), output.count <= Int(UInt32.max),
              filename.count <= Int(UInt16.max), count < UInt16.max else {
            throw InventoryWorkbook.ExportError.tooLarge
        }
        var crc = UInt32.max
        for byte in data { crc = (crc >> 8) ^ Self.crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] }
        crc ^= UInt32.max
        let offset = UInt32(output.count)
        output.appendLE(UInt32(0x04034B50))
        output.appendLE(UInt16(20))
        output.appendLE(UInt16(0))
        output.appendLE(UInt16(0))
        output.appendLE(UInt16(0))
        output.appendLE(UInt16(0x21))
        output.appendLE(crc)
        output.appendLE(UInt32(data.count))
        output.appendLE(UInt32(data.count))
        output.appendLE(UInt16(filename.count))
        output.appendLE(UInt16(0))
        output.append(filename)
        output.append(data)

        directory.appendLE(UInt32(0x02014B50))
        directory.appendLE(UInt16(20))
        directory.appendLE(UInt16(20))
        directory.appendLE(UInt16(0))
        directory.appendLE(UInt16(0))
        directory.appendLE(UInt16(0))
        directory.appendLE(UInt16(0x21))
        directory.appendLE(crc)
        directory.appendLE(UInt32(data.count))
        directory.appendLE(UInt32(data.count))
        directory.appendLE(UInt16(filename.count))
        directory.appendLE(UInt16(0))
        directory.appendLE(UInt16(0))
        directory.appendLE(UInt16(0))
        directory.appendLE(UInt16(0))
        directory.appendLE(UInt32(0))
        directory.appendLE(offset)
        directory.append(filename)
        count += 1
    }

    mutating func finish() throws -> Data {
        guard output.count <= Int(UInt32.max), directory.count <= Int(UInt32.max) else {
            throw InventoryWorkbook.ExportError.tooLarge
        }
        let offset = UInt32(output.count)
        output.append(directory)
        output.appendLE(UInt32(0x06054B50))
        output.appendLE(UInt16(0))
        output.appendLE(UInt16(0))
        output.appendLE(count)
        output.appendLE(count)
        output.appendLE(UInt32(directory.count))
        output.appendLE(offset)
        output.appendLE(UInt16(0))
        return output
    }
}

private extension Data {
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { append(contentsOf: $0) }
    }
}

private extension InventoryWorkbook {
    static let styles = """
    <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="2"><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font><font><sz val="11"/><color theme="1"/><name val="Calibri"/><family val="2"/><scheme val="minor"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF23265A"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="1" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="3"><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0"><extLst><ext uri="{C7286773-470A-42A8-94C5-96B5CB345126}" xmlns:xfpb="http://schemas.microsoft.com/office/spreadsheetml/2022/featurepropertybag"><xfpb:xfComplement i="0"/></ext></extLst></xf><xf numFmtId="0" fontId="0" fillId="2" borderId="0" xfId="0" applyFill="1" applyFont="1" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles><dxfs count="0"/><tableStyles count="0" defaultTableStyle="TableStyleMedium9" defaultPivotStyle="PivotStyleLight16"/></styleSheet>
    """
    static let checkboxProperties = """
    <FeaturePropertyBags xmlns="http://schemas.microsoft.com/office/spreadsheetml/2022/featurepropertybag"><bag type="Checkbox"/><bag type="XFControls"><bagId k="CellControl">0</bagId></bag><bag type="XFComplement"><bagId k="XFControls">1</bagId></bag><bag type="XFComplements" extRef="XFComplementsMapperExtRef"><a k="MappedFeaturePropertyBags"><bagId>2</bagId></a></bag></FeaturePropertyBags>
    """
    static let workbookRelationships = """
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/><Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/><Relationship Id="rId4" Type="http://schemas.microsoft.com/office/2022/11/relationships/FeaturePropertyBag" Target="featurePropertyBag/featurePropertyBag.xml"/></Relationships>
    """
    static let contentTypes = """
    <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/featurePropertyBag/featurePropertyBag.xml" ContentType="application/vnd.ms-excel.featurepropertybag+xml"/><Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>
    """
}

import Foundation

enum FigureSize {
    static let standard = "Standard"
    static let unspecified = "Unspecified"
    static let other = "Other"
    static let options = [standard, "Premium", "Plus", "6 inches", "10 inches",
                          "18 inches", "Multipack", unspecified, other]

    static func displayName(_ stored: String) -> String {
        switch stored {
        case "Estándar": standard
        case "Por confirmar": unspecified
        case "6 pulgadas": "6 inches"
        case "10 pulgadas": "10 inches"
        case "18 pulgadas": "18 inches"
        case "Otro": other
        default: stored
        }
    }
}

struct PackageRecognition: Hashable {
    var name = ""
    var saga = ""
    var number = ""
    var size = FigureSize.unspecified
    var year = ""
    var tags: Set<String> = []
    var rawText = ""
    var stickerDetails = ""
    var stickerCandidates: [StickerCandidate] = []

    static let stickerLabels = [
        "Chase", "Glow in the Dark", "Flocked", "Metallic", "Diamond", "Exclusive",
        "Special Edition", "Limited Edition", "Convention Exclusive", "Funko Shop",
        "GameStop", "Hot Topic", "Target", "Walmart", "BoxLunch", "Signed"
    ]

    private static let series = ["Solo Leveling", "One Piece", "Dragon Ball Z", "Dragon Ball Super", "Dragon Ball", "Naruto Shippuden", "Naruto", "Demon Slayer", "Jujutsu Kaisen", "My Hero Academia", "Harry Potter", "Star Wars", "The Lord of the Rings", "Pokémon", "Disney", "Marvel", "DC Comics", "Stranger Things", "Bleach", "Attack on Titan", "Hunter x Hunter", "Chainsaw Man", "The Seven Deadly Sins"]

    private static func compact(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
            .filter { $0.isLetter || $0.isNumber }
    }

    static func recognizeSaga(_ lines: [String]) -> String? {
        let normalized = compact(lines.joined(separator: " "))
        // Prefer a specific franchise over an imprint such as Marvel or Disney.
        let additional = ["Spider-Man", "X-Men", "Avengers", "Guardians of the Galaxy",
                          "One Punch Man", "Sailor Moon", "Digimon", "Yu-Gi-Oh!",
                          "Sonic the Hedgehog", "Teenage Mutant Ninja Turtles", "Batman"]
        let imprints = ["Disney", "Marvel", "DC Comics"]
        if normalized.contains("ranma") { return "Ranma ½" }
        let candidates = series.filter { !imprints.contains($0) } + additional + imprints
        return candidates.first { normalized.contains(compact($0)) }
    }

    static func recognizeSagaLogo(_ lines: [String]) -> String? {
        if let saga = recognizeSaga(lines) { return saga }
        let text = compact(lines.joined(separator: " "))
        if text.contains("kimetsunoyaiba") || text.contains("demonsiayer") { return "Demon Slayer" }
        if text.contains("ramma12") || text.contains("ranrna12") { return "Ranma ½" }
        return lines.lazy.compactMap { recognizeSaga([$0]) }.first
    }

    static func boxNumber(from text: String) -> String? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"^(?:#|N[º°.]|NO\.?)\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
        guard clean.range(of: #"^[0-9][0-9 \t]{0,9}$"#, options: .regularExpression) != nil else { return nil }
        let digits = clean.filter { !$0.isWhitespace }
        return (1...5).contains(digits.count) ? digits : nil
    }

    static func isChaseText(_ line: String) -> Bool {
        // Stylized lettering can read as CH4SE, CHA5E, or split letters.
        line.uppercased().range(
            of: #"(?<![A-Z0-9])C[ .-]*H[ .-]*[A4][ .-]*[S5][ .-]*[E3](?![A-Z0-9])"#,
            options: .regularExpression
        ) != nil
    }

    static let editionSealTags: Set<String> = ["Chase", "Glow in the Dark"]

    private static let pieceCountPattern = #"\b[0-9][0-9,.]*\s*(?:PIEZAS?|PIECES?|PCS)\b"#

    var hasPieceCountSeal: Bool {
        Self.hasPieceCount(rawText) || Self.hasPieceCount(stickerDetails)
    }

    private static func hasPieceCount(_ text: String) -> Bool {
        text.range(of: pieceCountPattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    mutating func addPieceCountEvidence(from lines: [String]) {
        let text = lines.joined(separator: " ")
        guard !hasPieceCountSeal,
              let range = text.range(of: Self.pieceCountPattern, options: [.regularExpression, .caseInsensitive]) else { return }
        let count = String(text[range])
        tags.insert(count.uppercased())
        stickerDetails = [stickerDetails, count].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    var hasEditionSeal: Bool { !tags.isDisjoint(with: Self.editionSealTags) }

    static func mergingScanTags(_ detected: Set<String>, into existing: Set<String>, replacingEditionSeal: Bool = false) -> Set<String> {
        let seal = detected.intersection(editionSealTags)
        if seal.count == 1 {
            return existing.subtracting(editionSealTags).union(detected)
        }
        let previous = replacingEditionSeal ? existing.subtracting(editionSealTags) : existing
        return previous.union(detected.subtracting(editionSealTags))
    }

    mutating func addEditionSeal(_ tag: String, detail: String) {
        guard !hasEditionSeal else { return }
        tags.insert(tag)
        stickerDetails = [stickerDetails, detail].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    mutating func addVariantEvidence(from lines: [String]) {
        guard !hasEditionSeal else { return }
        let text = lines.joined(separator: " ").uppercased()
        if let chase = lines.first(where: Self.isChaseText) {
            addEditionSeal("Chase", detail: "Chase sticker: " + chase)
        } else if text.range(of: #"\bGL[O0]WS?\s+IN\s+(?:THE\s+)?DARK\b|\bGITD\b|BRILLA EN LA OSCURIDAD"#,
                             options: .regularExpression) != nil {
            addEditionSeal("Glow in the Dark", detail: "Glow in the Dark sticker identified by its text")
        } else if !Self.hasPieceCount(text), !hasPieceCountSeal, text.contains("LIMITED"), text.contains("EDITION"), let chase = lines.first(where: {
            $0.uppercased().range(of: #"\b(?:THRSE|CHRSE|THASE)\b"#, options: .regularExpression) != nil
        }) {
            addEditionSeal("Chase", detail: "Chase sticker: " + chase)
        }
    }

    static func stickerMarkers(in text: String) -> Set<String> {
        let markers = ["Flocked": ["FLOCKED"], "Metallic": ["METALLIC"], "Diamond": ["DIAMOND", "GLITTER"], "Exclusive": ["EXCLUSIVE"], "Special Edition": ["SPECIAL EDITION"], "Limited Edition": ["LIMITED EDITION"], "Convention Exclusive": ["CONVENTION EXCLUSIVE", "COMIC CON EXCLUSIVE"], "Funko Shop": ["FUNKO SHOP", "FUNKO.COM EXCLUSIVE"], "GameStop": ["GAMESTOP"], "Hot Topic": ["HOT TOPIC"], "Target": ["TARGET EXCLUSIVE", "ONLY AT TARGET"], "Walmart": ["WALMART"], "BoxLunch": ["BOXLUNCH"]]
        return Set(markers.compactMap { label, words in
            words.contains(where: { text.contains($0) }) ? label : nil
        })
    }

    // Packaging text supplies suggestions. Unknown series and sizes remain editable.
    static func recognize(_ lines: [String], nameLines: [String]? = nil) -> Self {
        var result = Self()
        let lines = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        result.rawText = lines.joined(separator: "\n")
        let full = result.rawText.uppercased()
        result.saga = recognizeSaga(lines) ?? ""
        result.tags.formUnion(stickerMarkers(in: full))
        let stickers = StickerRecognition.recognize(lines)
        result.tags.formUnion(stickers.labels)
        result.stickerDetails = stickers.details
        result.addPieceCountEvidence(from: lines)
        result.addVariantEvidence(from: lines)
        result.number = lines.lazy.compactMap { boxNumber(from: $0) }.first ?? ""
        if full.range(of: #"\bPOP[!. ]*PLUS\b|\bPOP!\s*\+"#, options: .regularExpression) != nil {
            result.size = "Plus"
        }
        let excluded = ["POP", "FUNKO", "VINYL", "FIGURE", "FIGURINE", "WARNING", "CHOKING", "ATTENTION", "ADVERTENCIA", "MADE IN", "AGES", "YEARS", "ANIMATION", "TELEVISION", "MOVIES", "COMICS", "GAMES", "COLLECT", "CHASE", "GLOW", "EXCLUSIVE", "EDITION", "FLOCKED", "DIAMOND", "METALLIC", "WWW.", "©"]
        let candidates = (nameLines ?? lines.reversed().map { $0 }).filter { line in
            let upper = line.uppercased()
            return line.count > 1 && line.count < 55 && line.rangeOfCharacter(from: .letters) != nil
                && !excluded.contains(where: { word in
                    upper.range(of: #"\b"# + NSRegularExpression.escapedPattern(for: word) + #"\b"#, options: .regularExpression) != nil
                })
                && !series.contains(where: { compact(upper) == compact($0) })
                && !isChaseText(line)
        }
        // On the front panel the character name is normally below the window.
        result.name = candidates.first?.capitalized ?? ""
        return result
    }
}

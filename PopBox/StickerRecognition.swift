import Foundation

struct StickerCandidate: Identifiable, Hashable, Sendable {
    let label: String
    let photo: Data
    let region: CGRect
    let id = UUID()

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    func overlaps(_ other: Self) -> Bool {
        let intersection = region.intersection(other.region)
        guard !intersection.isNull else { return false }
        let area = intersection.width * intersection.height
        let smallerArea = min(region.width * region.height, other.region.width * other.region.height)
        return area >= 0.7 * smallerArea &&
            abs(region.midX - other.region.midX) < min(region.width, other.region.width) * 0.55 &&
            abs(region.midY - other.region.midY) < min(region.height, other.region.height) * 0.8
    }
}

struct StickerRecognition {
    var labels: Set<String> = []
    var details = ""
    var candidates: [StickerCandidate] = []

    static func recognize(_ lines: [String]) -> Self {
        let text = lines.joined(separator: " ").uppercased()
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        let aliases: [String: [String]] = [
            "Specialty Series": ["SPECIALTY SERIES"],
            "Entertainment Earth": ["ENTERTAINMENT EARTH"],
            "Amazon": ["AMAZON EXCLUSIVE", "AMAZON.COM"],
            "PX Previews": ["PREVIEWS EXCLUSIVE", "PX EXCLUSIVE"],
            "WonderCon": ["WONDERCON"],
            "New York Comic Con": ["NEW YORK COMIC CON", "NYCC"],
            "San Diego Comic-Con": ["SAN DIEGO COMIC", "SDCC"],
            "Emerald City Comic Con": ["EMERALD CITY", "ECCC"],
            "Summer Convention": ["SUMMER CONVENTION"],
            "Fall Convention": ["FALL CONVENTION"],
            "Spring Convention": ["SPRING CONVENTION"],
            "FunKon": ["FUNKON"],
            "Octane5": ["OCTANE5", "OCTANE 5"],
            "Black Light": ["BLACK LIGHT", "BLACKLIGHT"],
            "Scented": ["SCENTED"]
        ]
        var result = Self()
        for (label, terms) in aliases where terms.contains(where: { text.contains($0) }) {
            result.labels.insert(label)
        }
        let patterns = [
            #"(?:19|20)\d{2}\s+(?:SPRING|SUMMER|FALL|WINTER)\s+CONVENTION(?:\s+(?:LIMITED EDITION|EXCLUSIVE))?"#,
            #"(?:LIMITED\s+(?:EDITION\s+)?(?:TO\s+)?)?\d[\d,.]*\s*(?:PCS|PIECES?|PIEZAS?)(?:\s+LIMITED EDITION)?"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range, in: text) else { continue }
                result.labels.insert(String(text[range]).capitalized)
            }
        }
        let signals = ["CHASE", "GLOW", "EXCLUSIVE", "EDITION", "FLOCKED", "DIAMOND", "METALLIC", "CONVENTION", "COMIC CON", "PCS", "PIECES", "PIEZAS", "HOT TOPIC", "GAMESTOP", "BOXLUNCH", "WALMART", "FUNKO SHOP"]
            + aliases.values.flatMap { $0 }
        let evidence = lines.filter { line in
            signals.contains { line.uppercased().contains($0) }
        }
        result.details = Array(Set(evidence)).sorted().joined(separator: "\n")
        return result
    }
}

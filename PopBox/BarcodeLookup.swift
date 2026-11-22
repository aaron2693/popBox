import Foundation

struct BarcodeProduct: Decodable {
    var description: String?
    var category: String?
    var model: String?
    var title: String
    var upc: String?
    var ean: String?
    var brand: String?
    var offers: [Offer]?
    struct Offer: Decodable { var link: String? }

    var officialURL: URL? {
        offers?.compactMap { URL(string: $0.link ?? "") }.first {
            $0.scheme == "https" && ["funko.com", "www.funko.com"].contains($0.host ?? "")
                && $0.path.hasSuffix(".html")
        }
    }
}

actor BarcodeLookup {
    static let shared = BarcodeLookup()
    private var cache: [String: BarcodeProduct] = [:]
    private var lastRequest: Date?
    struct Response: Decodable { var items: [BarcodeProduct]? }

    func lookup(_ code: String) async throws -> BarcodeProduct? {
        guard [8, 12, 13, 14].contains(code.count), code.allSatisfy({ $0.isNumber }) else { return nil }
        if let cached = cache[code] { return cached }
        if let lastRequest, Date().timeIntervalSince(lastRequest) < 10 {
            throw LookupError.rateLimit
        }
        lastRequest = Date()
        var url = URLComponents(string: "https://api.upcitemdb.com/prod/trial/lookup")!
        url.queryItems = [URLQueryItem(name: "upc", value: code)]
        var request = URLRequest(url: url.url!)
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if response.statusCode == 429 { throw LookupError.rateLimit }
        guard response.statusCode == 200 else { throw URLError(.badServerResponse) }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        let matches = (decoded.items ?? []).filter {
            [$0.upc, $0.ean].compactMap { $0 }.contains { normalize($0) == normalize(code) }
                && ($0.brand?.localizedCaseInsensitiveContains("funko") == true || $0.title.localizedCaseInsensitiveContains("funko"))
        }
        guard matches.count == 1, let product = matches.first else { return nil }
        cache[code] = product
        return product
    }

    private func normalize(_ code: String) -> String { String(code.drop(while: { $0 == "0" })) }
    enum LookupError: LocalizedError {
        case rateLimit
        var errorDescription: String? { "The barcode lookup reached its rate limit. The app will use the text on the package." }
    }
}

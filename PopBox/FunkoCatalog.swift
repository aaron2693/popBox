import SwiftUI
import WebKit
import ImageIO
import UniformTypeIdentifiers

struct CatalogFields {
    var name: String
    var saga: String
    var number: String
    var plus: Bool
    var url: String
    var imageURL: URL?

    static func parse(title: String, text: String, url: String, image: String) -> Self? {
        guard let address = URL(string: url), address.scheme == "https",
              ["funko.com", "www.funko.com"].contains(address.host ?? ""),
              address.path.range(of: #"/[^/]+/[^/]+\.html$"#, options: .regularExpression) != nil else { return nil }
        func field(_ label: String) -> String {
            let pattern = NSRegularExpression.escapedPattern(for: label) + #"\s*:\s*([^\r\n]+)"#
            guard let expression = try? NSRegularExpression(pattern: pattern),
                  let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range(at: 1), in: text) else { return "" }
            return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let number = field("Box Number")
        let license = field("License")
        guard !title.isEmpty, !number.isEmpty, !license.isEmpty else { return nil }
        let sublicense = field("Sublicense")
        return Self(name: title, saga: sublicense.isEmpty ? license : license + " · " + sublicense,
                    number: number, plus: title.localizedCaseInsensitiveContains("pop! plus") || field("Product Subtype").contains("Plus"),
                    url: url, imageURL: officialImageURL(image, relativeTo: address))
    }

    private static func officialImageURL(_ value: String, relativeTo address: URL) -> URL? {
        guard !value.isEmpty, let url = URL(string: value, relativeTo: address)?.absoluteURL,
              isOfficialSite(url) else { return nil }
        return url
    }

    static func isOfficialSite(_ url: URL) -> Bool {
        url.scheme == "https" && ["funko.com", "www.funko.com"].contains(url.host ?? "")
    }

    func officialImage() async throws -> Data {
        guard let imageURL else { throw URLError(.badURL) }
        let request = URLRequest(url: imageURL, timeoutInterval: 15)
        let (file, response) = try await URLSession.shared.download(for: request)
        guard let response = response as? HTTPURLResponse, response.statusCode == 200,
              let url = response.url, Self.isOfficialSite(url),
              let bytes = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              (1...12_000_000).contains(bytes),
              let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 1000
              ] as CFDictionary),
              let data = CFDataCreateMutable(nil, 0),
              let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw URLError(.cannotDecodeContentData) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw URLError(.cannotDecodeContentData) }
        return data as Data
    }

}

struct FunkoCatalog: View {
    let query: String
    let fallbackQuery: String
    var frontPhoto: Data? = nil
    var existingURL: URL? = nil
    var canImportDetails = false
    let onImport: (CatalogFields, Data?, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var resolvedQuery = ""
    @State private var directURL: URL?
    @State private var loading = true
    @State private var lookupStatus = ""
    @State private var fields: CatalogFields?
    @State private var imageData: Data?
    @State private var imageLoading = false
    @State private var imageUnavailable = false
    @State private var importDetails = false
    @State private var status = "Open the product listing to import its details."
    var body: some View {
        NavigationStack {
            VStack {
                if loading {
                    ProgressView("Looking up barcode…")
                } else {
                OfficialCatalogPage(query: resolvedQuery, directURL: directURL, onPage: { title, text, url, image in
                    imageData = nil
                    imageLoading = false
                    fields = CatalogFields.parse(title: title, text: text, url: url, image: image)
                    imageUnavailable = fields != nil && fields?.imageURL == nil
                    status = fields == nil ? "Select the product listing and complete any verification requested by Funko." : "Check that the figure and number match your package."
                }, onError: { status = $0 })
                }
                if !lookupStatus.isEmpty { Text(lookupStatus).font(.caption).padding(.horizontal) }
                Text(status).font(.caption).padding(.horizontal)
                if let fields {
                    Text("\(fields.name) · #\(fields.number)").font(.headline)
                    Text(fields.saga).font(.subheadline)
                    HStack(spacing: 16) {
                        if let frontPhoto { photoPreview(frontPhoto, label: "Your Photo") }
                        if let imageData { photoPreview(imageData, label: "Official Photo") }
                    }
                    if imageLoading { ProgressView("Loading official photo…").font(.caption) }
                    if imageUnavailable { Text("Official photo unavailable. You can still save the link.").font(.caption) }
                    if canImportDetails {
                        Toggle("Also import name, series, and number", isOn: $importDetails)
                            .font(.caption).padding(.horizontal)
                    }
                    if let imageData {
                        Button("Save Link and Official Photo") { save(fields, image: imageData) }
                            .buttonStyle(PopButtonStyle()).padding(.horizontal)
                    }
                    Button("Save Link Only") { save(fields, image: nil) }
                        .padding(.bottom)
                }
            }.popScreen().navigationTitle("Funko Catalog")
                .toolbar { Button("Back") { dismiss() } }
                .task {
                    resolvedQuery = fallbackQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let existingURL, CatalogFields.isOfficialSite(existingURL) {
                        directURL = existingURL
                        loading = false
                        return
                    }
                    do {
                        if let product = try await BarcodeLookup.shared.lookup(query) {
                            resolvedQuery = product.title
                            directURL = product.officialURL
                            lookupStatus = "Barcode found on UPCitemdb: " + product.title
                        } else {
                            lookupStatus = "No unique barcode match. Searching by the text on the front."
                        }
                    } catch {
                        lookupStatus = "Barcode lookup unavailable. Searching by the text on the front."
                    }
                    if resolvedQuery.isEmpty { resolvedQuery = query }
                    loading = false
                }
                .task(id: fields?.imageURL) {
                    guard let fields, fields.imageURL != nil else {
                        imageUnavailable = fields != nil
                        return
                    }
                    imageLoading = true
                    do {
                        let downloaded = try await fields.officialImage()
                        try Task.checkCancellation()
                        imageData = downloaded
                        imageLoading = false
                    } catch {
                        guard !Task.isCancelled else { return }
                        imageUnavailable = true
                        imageLoading = false
                    }
                }
        }
    }

    private func photoPreview(_ data: Data, label: String) -> some View {
        VStack(spacing: 4) {
            if let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFit().frame(width: 104, height: 82)
            }
            Text(label).font(.caption)
        }
    }

    private func save(_ fields: CatalogFields, image: Data?) {
        onImport(fields, image, canImportDetails && importDetails)
        dismiss()
    }
}

struct OfficialCatalogPage: UIViewRepresentable {
    let query: String
    let directURL: URL?
    let onPage: (String, String, String, String) -> Void
    let onError: (String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onPage: onPage, onError: onError) }
    func makeUIView(context: Context) -> WKWebView {
        let web = WKWebView()
        web.navigationDelegate = context.coordinator
        var components = URLComponents(string: "https://funko.com/search/")!
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        web.load(URLRequest(url: directURL ?? components.url!))
        web.allowsBackForwardNavigationGestures = true
        return web
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
    final class Coordinator: NSObject, WKNavigationDelegate {
        let onPage: (String, String, String, String) -> Void
        let onError: (String) -> Void
        init(onPage: @escaping (String, String, String, String) -> Void, onError: @escaping (String) -> Void) {
            self.onPage = onPage
            self.onError = onError
        }
        private var activeNavigation: WKNavigation?

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            activeNavigation = navigation
            onPage("", "", "", "")
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let url = webView.url?.absoluteString ?? ""
            let script = """
                (() => {
                    const primary = Array.from(document.images).find(image =>
                        (image.alt || '').toLowerCase().includes('hi-res view 1'));
                    const fallback = document.querySelector('meta[property="og:image"]')?.content;
                    return {
                        title: document.querySelector('h1')?.innerText || '',
                        text: document.body?.innerText || '',
                        image: primary?.currentSrc || primary?.src || fallback || ''
                    };
                })()
                """
            webView.evaluateJavaScript(script) { [weak self, weak webView] value, error in
                guard let self, self.activeNavigation === navigation,
                      webView?.url?.absoluteString == url, error == nil,
                      let page = value as? [String: String] else { return }
                self.onPage(page["title"] ?? "", page["text"] ?? "", url, page["image"] ?? "")
            }
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            onError("Couldn't open Funko.com. You can keep your scanned details and try again later.")
        }
    }
}

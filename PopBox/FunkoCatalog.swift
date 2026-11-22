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
        guard let address = URL(string: url), isProductPage(address) else { return nil }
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

    static func isProductPage(_ url: URL) -> Bool {
        isOfficialSite(url) && url.path.range(of: #"/[^/]+/[0-9]+\.html$"#, options: .regularExpression) != nil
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
    var expectedSeries = ""
    var expectedNumber = ""
    var frontPhoto: Data? = nil
    var existingURL: URL? = nil
    var startsWithPhotoSearch = false
    var canImportDetails = false
    let onImport: (CatalogFields, Data?, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var resolvedQuery = ""
    @State private var directURL: URL?
    @State private var searchByPhoto = false
    @State private var showingManualSearch = false
    @State private var manualSearchText = ""
    @State private var manualQuery: String?
    @State private var browserRevision = UUID()
    @FocusState private var manualSearchFocused: Bool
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
                if showingManualSearch {
                    HStack {
                        TextField("Search Funko.com", text: $manualSearchText)
                            .textFieldStyle(.roundedBorder)
                            .focused($manualSearchFocused)
                            .submitLabel(.search)
                            .onSubmit(submitManualSearch)
                        Button("Search", action: submitManualSearch)
                            .disabled(manualSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(.horizontal)
                }
                if loading {
                    ProgressView("Finding the official listing…")
                } else {
                    catalogBrowser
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
                        Text("Is this the official photo you want to save?")
                            .font(.subheadline)
                        Button("Save Link and Official Photo") { save(fields, image: imageData) }
                            .buttonStyle(PopButtonStyle()).padding(.horizontal)
                    }
                    HStack {
                        Button("Save Link Only") { save(fields, image: nil) }
                        if !showingManualSearch {
                            Button("Search Manually", action: showManualSearch)
                        }
                    }
                    .padding(.bottom)
                }
            }.popScreen().navigationTitle("Funko Catalog")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Back") { dismiss() } }
                    if !showingManualSearch && directURL != nil && !searchByPhoto && !photoQuery.isEmpty {
                        ToolbarItem(placement: .primaryAction) {
                            Button("Search by Photo") {
                                lookupStatus = "Searching by the text on the front."
                                searchByPhoto = true
                                resetCatalogPreview()
                                browserRevision = UUID()
                            }
                        }
                    }
                }
                .task {
                    resolvedQuery = photoQuery
                    if startsWithPhotoSearch {
                        lookupStatus = "Searching by the text on the front."
                        loading = false
                        return
                    }
                    if let existingURL, CatalogFields.isProductPage(existingURL) {
                        directURL = existingURL
                        loading = false
                        return
                    }
                    do {
                        if let product = try await BarcodeLookup.shared.lookup(query) {
                            if resolvedQuery.isEmpty { resolvedQuery = product.title }
                            directURL = product.officialURL
                            lookupStatus = "Barcode match: " + product.title
                        } else {
                            lookupStatus = "No unique barcode match. Searching by the text on the front."
                        }
                    } catch {
                        lookupStatus = "Barcode lookup unavailable. Searching by the text on the front."
                    }
                    if resolvedQuery.isEmpty { resolvedQuery = query }
                    loading = false
                }
                .task(id: fields?.url) {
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

    private var catalogBrowser: some View {
        let revision = browserRevision
        return OfficialCatalogPage(
            query: manualQuery ?? (searchByPhoto ? photoQuery : resolvedQuery),
            photoName: manualQuery == nil ? fallbackQuery : "",
            series: expectedSeries,
            number: expectedNumber,
            directURL: manualQuery == nil && !searchByPhoto ? directURL : nil,
            onPage: { title, text, url, image in
                guard browserRevision == revision else { return }
                let listing = CatalogFields.parse(title: title, text: text, url: url, image: image)
                if fields?.url != listing?.url { resetCatalogPreview() }
                fields = listing
                if let listing {
                    status = expectedNumber.isEmpty || listing.number == expectedNumber
                        ? "Check that the figure and number match your package."
                        : "The listing shows box #\(listing.number), but the scan read #\(expectedNumber). Check the package before saving."
                } else {
                    status = "Select a matching product or complete any verification requested by Funko."
                }
            },
            onError: { if browserRevision == revision { status = $0 } }
        )
        .id(revision)
    }

    private func showManualSearch() {
        manualSearchText = photoQuery.isEmpty ? resolvedQuery : photoQuery
        showingManualSearch = true
        manualSearchFocused = true
    }

    private func submitManualSearch() {
        let term = manualSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        manualSearchFocused = false
        resetCatalogPreview()
        lookupStatus = ""
        status = "Choose a product from the search results."
        manualQuery = term
        browserRevision = UUID()
    }

    private func resetCatalogPreview() {
        fields = nil
        imageData = nil
        imageLoading = false
        imageUnavailable = false
    }

    private var photoQuery: String {
        let name = fallbackQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? [expectedSeries, expectedNumber].filter { !$0.isEmpty }.joined(separator: " ") : name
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
    let photoName: String
    let series: String
    let number: String
    let directURL: URL?
    let onPage: (String, String, String, String) -> Void
    let onError: (String) -> Void

    private var searchURL: URL {
        var components = URLComponents(string: "https://funko.com/search/")!
        components.queryItems = [URLQueryItem(name: "q", value: query),
                                 URLQueryItem(name: "search-button", value: "")]
        return components.url!
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(catalog: self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let web = WKWebView()
        web.navigationDelegate = context.coordinator
        web.load(URLRequest(url: directURL ?? searchURL))
        web.allowsBackForwardNavigationGestures = true
        return web
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let catalog: OfficialCatalogPage
        private var activeNavigation: WKNavigation?
        private var attemptedMatch = false
        private var retriedSearch = false

        init(catalog: OfficialCatalogPage) { self.catalog = catalog }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            activeNavigation = navigation
            catalog.onPage("", "", "", "")
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let url = webView.url, CatalogFields.isOfficialSite(url) else { return }
            let isHome = url.path.isEmpty || url.path == "/" ||
                url.path.range(of: #"^/[a-z]{2}/?$"#, options: .regularExpression) != nil
            if isHome, !retriedSearch, !catalog.query.isEmpty {
                retriedSearch = true
                webView.load(URLRequest(url: catalog.searchURL))
                return
            }

            let script = """
                (() => {
                    const image = Array.from(document.images).find(image =>
                        (image.alt || '').toLowerCase().includes('hi-res view 1'));
                    const fallback = document.querySelector('meta[property="og:image"]')?.content;
                    return {
                        title: document.querySelector('h1')?.innerText || '',
                        text: document.body?.innerText || '',
                        image: image?.closest('a[download]')?.href || image?.currentSrc || fallback || ''
                    };
                })()
                """
            webView.evaluateJavaScript(script) { [weak self, weak webView] value, error in
                guard let self, let webView, self.activeNavigation === navigation,
                      webView.url == url, error == nil,
                      let page = value as? [String: String] else { return }
                self.catalog.onPage(page["title"] ?? "", page["text"] ?? "", url.absoluteString, page["image"] ?? "")
                if url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).hasSuffix("search") {
                    self.openMatchingResult(in: webView, navigation: navigation)
                }
            }
        }

        private func openMatchingResult(in webView: WKWebView, navigation: WKNavigation) {
            guard !attemptedMatch, !catalog.photoName.isEmpty, !catalog.number.isEmpty else { return }
            attemptedMatch = true
            let script = #"""
                const normalize = value => (value || '').normalize('NFKD').toLowerCase()
                    .replace(/\p{M}/gu, '').replace(/[^\p{L}\p{N}]/gu, '');
                const numberKey = value => value.replace(/^0+(?=\d)/, '');
                const nameKey = normalize(name);
                const seriesKey = normalize(series);
                const tiles = [...document.querySelectorAll('.product-tile .pdp-link a[href]')];
                const matches = tiles.filter(link => {
                    const title = normalize(link.textContent.replace(/^\s*Pop!\s*/i, ''));
                    const license = normalize(link.closest('.product-tile')
                        ?.querySelector('.product-license')?.textContent);
                    return title.includes(nameKey) &&
                        (!seriesKey || !license || license.includes(seriesKey) || seriesKey.includes(license)) &&
                        new URL(link.href).hostname === location.hostname &&
                        /\/\d+\.html$/.test(new URL(link.href).pathname);
                });
                if (!nameKey || matches.length === 0 || matches.length > 8) return '';
                const links = [...new Set(matches.map(link => link.href))];
                const verified = await Promise.all(links.map(async link => {
                    try {
                        const response = await fetch(link, { signal: AbortSignal.timeout(5000) });
                        if (!response.ok || !/\/\d+\.html$/.test(new URL(response.url).pathname)) return '';
                        const product = new DOMParser().parseFromString(await response.text(), 'text/html');
                        const boxNumber = product.body.textContent.match(/\bbox\s+number\s*:\s*(\d+)\b/i)?.[1];
                        return boxNumber && numberKey(boxNumber) === numberKey(number) ? response.url : '';
                    } catch { return ''; }
                }));
                const exact = [...new Set(verified.filter(Boolean))];
                return exact.length === 1 ? exact[0] : '';
                """#
            let arguments = ["name": catalog.photoName, "series": catalog.series, "number": catalog.number]
            Task { @MainActor [weak self, weak webView] in
                guard let webView,
                      let value = try? await webView.callAsyncJavaScript(script, arguments: arguments,
                                                                         in: nil, contentWorld: .page),
                      let self, self.activeNavigation === navigation,
                      let link = value as? String, let url = URL(string: link),
                      CatalogFields.isProductPage(url) else { return }
                webView.load(URLRequest(url: url))
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            guard activeNavigation === navigation, (error as NSError).code != NSURLErrorCancelled else { return }
            if !retriedSearch, catalog.directURL != nil, !catalog.query.isEmpty {
                retriedSearch = true
                webView.load(URLRequest(url: catalog.searchURL))
            } else {
                catalog.onError("Couldn't open Funko.com. Your scanned details are still available.")
            }
        }
    }
}

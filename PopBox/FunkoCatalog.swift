import SwiftUI
import WebKit

struct CatalogFields {
    var name: String
    var saga: String
    var number: String
    var plus: Bool
    var url: String

    static func parse(title: String, text: String, url: String) -> Self? {
        guard let address = URL(string: url), address.scheme == "https",
              address.host == "funko.com",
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
                    number: number, plus: title.localizedCaseInsensitiveContains("pop! plus") || field("Product Subtype").contains("Plus"), url: url)
    }
}

struct FunkoCatalog: View {
    let query: String
    let fallbackQuery: String
    let onImport: (CatalogFields) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var resolvedQuery = ""
    @State private var directURL: URL?
    @State private var loading = true
    @State private var lookupStatus = ""
    @State private var fields: CatalogFields?
    @State private var status = "Abre la ficha de tu figura para importar sus datos."
    var body: some View {
        NavigationStack {
            VStack {
                if loading {
                    ProgressView("Identificando el código de barras…")
                } else {
                OfficialCatalogPage(query: resolvedQuery, directURL: directURL, onPage: { title, text, url in
                    fields = CatalogFields.parse(title: title, text: text, url: url)
                    status = fields == nil ? "Selecciona la ficha. Completa cualquier verificación que solicite Funko." : "Revisa que la figura y el número coincidan con tu empaque."
                }, onError: { status = $0 })
                }
                if !lookupStatus.isEmpty { Text(lookupStatus).font(.caption).padding(.horizontal) }
                Text(status).font(.caption).padding(.horizontal)
                if let fields {
                    Text("\(fields.name) · #\(fields.number)").font(.headline)
                    Text(fields.saga).font(.subheadline)
                    Button("Usar esta ficha") { onImport(fields); dismiss() }.buttonStyle(PopButtonStyle()).padding(.bottom)
                }
            }.popScreen().navigationTitle("Catálogo de Funko")
                .toolbar { Button("Volver") { dismiss() } }
                .task {
                    resolvedQuery = fallbackQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                    do {
                        if let product = try await BarcodeLookup.shared.lookup(query) {
                            resolvedQuery = product.title
                            directURL = product.officialURL
                            lookupStatus = "Código identificado por UPCitemdb: " + product.title
                        } else {
                            lookupStatus = "Código sin coincidencia única. Buscando por el texto del frente."
                        }
                    } catch {
                        lookupStatus = "Consulta de código no disponible. Buscando por el texto del frente."
                    }
                    if resolvedQuery.isEmpty { resolvedQuery = query }
                    loading = false
                }
        }
    }
}

struct OfficialCatalogPage: UIViewRepresentable {
    let query: String
    let directURL: URL?
    let onPage: (String, String, String) -> Void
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
        let onPage: (String, String, String) -> Void
        let onError: (String) -> Void
        init(onPage: @escaping (String, String, String) -> Void, onError: @escaping (String) -> Void) {
            self.onPage = onPage
            self.onError = onError
        }
        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            onPage("", "", "")
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let url = webView.url?.absoluteString ?? ""
            webView.evaluateJavaScript("({title: document.querySelector('h1')?.innerText || '', text: document.body.innerText})") { value, error in
                guard error == nil, let page = value as? [String: String] else { return }
                self.onPage(page["title"] ?? "", page["text"] ?? "", url)
            }
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            onError("No se pudo abrir Funko. Puedes conservar los datos de la cámara e intentar después.")
        }
    }
}

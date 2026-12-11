import SwiftUI
import WebKit

/// The header animation from the web page. The drawing stays in web/lib/heroes; this view only hosts it.
struct HeroView: View {
    let style: String
    let mode: String
    let height: CGFloat
    @State private var running = true

    var body: some View {
        HeroWeb(style: style, mode: mode, running: running)
            .frame(height: max(140, height))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .allowsHitTesting(false)
            .background(
                GeometryReader { geometry in
                    Color.clear.preference(
                        key: HeroFrameKey.self,
                        value: geometry.frame(in: .named("viewport"))
                    )
                }
            )
            .onPreferenceChange(HeroFrameKey.self) { frame in
                let next = HeroVisibility.visible(frame, in: viewportSize)
                if next != running { running = next }
            }
            .onPreferenceChange(ViewportSizeKey.self) { size in
                if size != .zero { viewportSize = size }
            }
    }

    @State private var viewportSize = CGSize.zero
}

struct ViewportSizeKey: PreferenceKey {
    static var defaultValue = CGSize.zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

struct HeroFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

enum HeroVisibility {
    /// True while any part of the picture is inside the scrolled page. Scrolling does not hide it;
    /// only leaving the page does. A zero viewport means the page has not been measured yet.
    static func visible(_ frame: CGRect, in viewport: CGSize) -> Bool {
        guard frame.width > 1, frame.height > 1 else { return true }
        guard viewport.width > 1, viewport.height > 1 else { return true }
        return frame.intersects(CGRect(origin: .zero, size: viewport))
    }
}

struct HeroWeb: NSViewRepresentable {
    let style: String
    let mode: String
    let running: Bool

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(context.coordinator, forURLScheme: "todoweb")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.setValue(false, forKey: "drawsBackground")
        webView.navigationDelegate = context.coordinator
        context.coordinator.load(pageURL, in: webView)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.load(pageURL, in: webView)
        context.coordinator.setRunning(running, in: webView)
    }

    func makeCoordinator() -> HeroFiles {
        HeroFiles()
    }

    private var pageURL: URL {
        var parts = URLComponents()
        parts.scheme = "todoweb"
        parts.host = "board"
        parts.path = "/frame.html"
        parts.queryItems = [
            URLQueryItem(name: "style", value: style),
            URLQueryItem(name: "mode", value: mode),
        ]
        return parts.url ?? URL(string: "todoweb://board/frame.html")!
    }
}

/// Serves the hero scripts out of the app bundle. The board server would also serve them, but only after login.
final class HeroFiles: NSObject, WKURLSchemeHandler {
    private var loaded: URL?
    private weak var page: WKWebView?
    private var running = true
    private var pageReady = false

    func load(_ url: URL, in webView: WKWebView) {
        page = webView
        guard loaded != url else { return }
        pageReady = false
        loaded = url
        webView.load(URLRequest(url: url))
    }

    func setRunning(_ on: Bool, in webView: WKWebView) {
        page = webView
        running = on
        applyRunning()
    }

    private func applyRunning() {
        guard pageReady, let page else { return }
        let flag = running ? "true" : "false"
        page.evaluateJavaScript("window.setHeroRunning(\(flag))", completionHandler: nil)
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        let path = url.path
        let data: Data
        let mime: String
        if path == "/frame.html" {
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let style = query.first { $0.name == "style" }?.value ?? "landscape"
            let mode = query.first { $0.name == "mode" }?.value ?? "auto"
            data = Data(HeroPage.html(style: style, mode: mode).utf8)
            mime = "text/html"
        } else if let file = Self.file(for: path), let contents = try? Data(contentsOf: file) {
            data = contents
            mime = Self.mime(for: file)
        } else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Type": mime,
                "Content-Length": "\(data.count)",
                "Access-Control-Allow-Origin": "*",
            ]
        )!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    private static func file(for path: String) -> URL? {
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("hero") else { return nil }
        let relative = String(path.dropFirst())
        let file = root.appendingPathComponent(relative)
        guard file.path.hasPrefix(root.path), FileManager.default.fileExists(atPath: file.path) else { return nil }
        return file
    }

    private static func mime(for file: URL) -> String {
        switch file.pathExtension {
        case "js": return "text/javascript"
        case "woff2": return "font/woff2"
        case "txt", "md": return "text/plain"
        default: return "application/octet-stream"
        }
    }
}

extension HeroFiles: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        page = webView
        pageReady = true
        applyRunning()
    }
}

enum HeroPage {
    static func html(style: String, mode: String) -> String {
        let safeStyle = style.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        let scheme = mode == "dark" ? "dark" : mode == "light" ? "light" : "light dark"
        return """
        <!doctype html>
        <html style="color-scheme: \(scheme)">
        <head>
        <meta charset="utf-8">
        <style>
          html, body { margin: 0; height: 100%; overflow: hidden; background: transparent; }
          canvas { width: 100%; height: 100%; display: block; }
          @font-face { font-family: "Adventor Todo"; src: url("fonts/adventor-todo-bold.woff2") format("woff2"); font-weight: 700; }
        </style>
        </head>
        <body>
        <canvas id="c"></canvas>
        <script>
          Object.defineProperty(window, "devicePixelRatio", { configurable: true, get: () => 1 });
          window.setHeroRunning = () => {};
        </script>
        <script type="module">
        import { heroById } from "./heroes/index.js";
        const dark = \(mode == "dark" ? "true" : mode == "light" ? "false" : "matchMedia('(prefers-color-scheme: dark)').matches");
        const engine = heroById("\(safeStyle)").mount(document.getElementById("c"));
        engine.setColors(dark
          ? { ink: "0 0% 98%", paper: "240 10% 3.9%", red: "352 80% 64%" }
          : { ink: "240 10% 3.9%", paper: "0 0% 100%", red: "352 65% 43%" });
        </script>
        </body>
        </html>
        """
    }
}

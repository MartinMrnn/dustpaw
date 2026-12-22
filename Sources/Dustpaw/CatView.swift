import SwiftUI
import WebKit

/// The cat, drawn by Open Bot Avatar's own engine in a system web view: a page built into the app, no network.
struct CatView: NSViewRepresentable {
    let act: Mood.Act
    var framesPerSecond = 30

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> CatWebView {
        let web = CatWebView()
        web.navigationDelegate = context.coordinator
        web.load()
        return web
    }
    func updateNSView(_ web: CatWebView, context: Context) {
        context.coordinator.play("show('\(act.rawValue)')", framesPerSecond, in: web)
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate {
        private var show = "", pace = 0, isReady = false

        func play(_ show: String, _ pace: Int, in web: WKWebView) {
            let isNew = show != self.show
            self.show = show
            if pace != self.pace { self.pace = pace; if isReady { web.evaluateJavaScript("pace(\(pace))") } }
            if isNew, isReady { web.evaluateJavaScript(show) }
        }
        func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) {
            isReady = true
            web.evaluateJavaScript("pace(\(pace)); \(show)")
        }
        func webViewWebContentProcessDidTerminate(_ web: WKWebView) {
            isReady = false
            (web as? CatWebView)?.load()
        }
    }
}

final class CatWebView: WKWebView {
    private(set) static weak var current: CatWebView?

    init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        super.init(frame: .zero, configuration: configuration)
        // Lets the hero's colour through. Not in the public headers, so checked first: without it the cat sits on white.
        if responds(to: Selector(("_setDrawsBackground:"))) { setValue(false, forKey: "drawsBackground") }
        Self.current = self
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    func load() { loadHTMLString(String(decoding: PackageResources.cat_html, as: UTF8.self), baseURL: nil) }

    /// `point` in the window, from its top left; nil when the pointer is elsewhere.
    func look(at point: CGPoint?) {
        guard let point, let height = window?.contentView?.bounds.height else { evaluateJavaScript("look()"); return }
        let frame = convert(bounds, to: nil)
        evaluateJavaScript("look(\(point.x - frame.minX), \(point.y - (height - frame.maxY)))")
    }

    // A picture: clicks, scrolling and the keyboard go to the app.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var acceptsFirstResponder: Bool { false }
}

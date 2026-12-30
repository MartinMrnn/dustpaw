import SwiftUI
import WebKit

/// The cat, drawn by Open Bot Avatar's own engine in a system web view: a page built into the app, no network.
struct CatView: NSViewRepresentable {
    let act: Mood.Act
    var framesPerSecond = 30

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> CatBox {
        let box = CatBox()
        box.web.navigationDelegate = context.coordinator
        box.web.load()
        return box
    }
    func updateNSView(_ box: CatBox, context: Context) {
        context.coordinator.play("show('\(act.rawValue)')", framesPerSecond, in: box.web)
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

/// Holds the page at one size, whatever the place, and scales it. WebKit draws a page in its own time: at a new size, its old picture would show for a few frames.
final class CatBox: NSView {
    let web = CatWebView()
    /// The cat on the largest stage.
    static let drawn = CGSize(width: 330 * 1.3 * 1.1, height: 330 * 1.3)
    var scale: CGFloat { bounds.width / Self.drawn.width }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        web.frame.size = Self.drawn
        addSubview(web)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        guard bounds.width > 0, let layer else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        // From the bottom left corner, wherever the layer turns around.
        let x = layer.anchorPoint.x * bounds.width, y = layer.anchorPoint.y * bounds.height
        layer.sublayerTransform = CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(-x, -y, 0), scale, scale, 1), x / scale, y / scale, 0)
        CATransaction.commit()
    }
    override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); needsLayout = true }
    // A picture: clicks, scrolling and the keyboard go to the app.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class CatWebView: WKWebView {
    /// The one in front.
    private(set) static weak var current: CatWebView?
    /// The one of the page, under the one of the welcome: its turn comes back.
    private weak var below: CatWebView?
    /// Both in the window, from its top left. The cat looks at a file on stage first, then at the pointer.
    var prey: CGPoint? { didSet { if prey != nil || oldValue != nil { look(at: prey ?? pointer) } } }
    var pointer: CGPoint? { didSet { if prey == nil { look(at: pointer) } } }

    init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        super.init(frame: .zero, configuration: configuration)
        // Lets the hero's colour through. Not in the public headers, so checked first: without it the cat sits on white.
        if responds(to: Selector(("_setDrawsBackground:"))) { setValue(false, forKey: "drawsBackground") }
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    func load() { loadHTMLString(String(decoding: PackageResources.cat_html, as: UTF8.self), baseURL: nil) }

    private func look(at point: CGPoint?) {
        guard let point, let box = superview as? CatBox, let height = window?.contentView?.bounds.height else { evaluateJavaScript("look()"); return }
        let frame = box.convert(box.bounds, to: nil)
        evaluateJavaScript("look(\((point.x - frame.minX) / box.scale), \((point.y - (height - frame.maxY)) / box.scale))")
    }
    /// One of the small moves in Avatar/cat.js.
    func play(_ move: String) { evaluateJavaScript("window.\(move)?.()") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { if Self.current === self { Self.current = below } } else if Self.current !== self { (below, Self.current) = (Self.current, self) }
    }
    override var acceptsFirstResponder: Bool { false }
}

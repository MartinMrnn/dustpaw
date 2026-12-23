import SwiftUI
import WebKit

/// The cat, drawn by Open Bot Avatar's own engine in a system web view: a page built into the app, no network.
struct CatView: NSViewRepresentable {
    let act: Mood.Act
    var framesPerSecond = 30
    /// Its size once it has stopped moving.
    let size: CGSize

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> CatBox {
        let box = CatBox()
        box.web.navigationDelegate = context.coordinator
        box.web.load()
        return box
    }
    func updateNSView(_ box: CatBox, context: Context) {
        let turn = context.transaction
        box.settle(at: size, after: turn.disablesAnimations && turn.animation != nil ? PageTurn.out : nil)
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

/// Holds the page at one size and stretches it while the cat walks: laying the page out again at every step would stutter.
final class CatBox: NSView {
    let web = CatWebView()
    private var goal = CGSize.zero, drawn = CGSize.zero

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        addSubview(web)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    func settle(at size: CGSize, after unseen: Double?) {
        guard size != goal, size.width > 0 else { return }
        goal = size
        // Between two pages, while it is out of sight. Else larger at once, smaller once it is there: never blurred on the way.
        let wait = unseen ?? (size.width >= drawn.width ? 0 : 0.8)
        if wait == 0 { drawn = size; needsLayout = true } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self, self.goal == size else { return }
                self.drawn = size; self.needsLayout = true
            }
        }
    }
    var scale: CGFloat { drawn.width > 0 ? bounds.width / drawn.width : 1 }

    override func layout() {
        super.layout()
        guard drawn.width > 0, let layer else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if web.frame.size != drawn { web.frame = CGRect(origin: .zero, size: drawn) }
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
    private(set) static weak var current: CatWebView?
    /// Both in the window, from its top left. The cat looks at a file on stage first, then at the pointer.
    var prey: CGPoint? { didSet { if prey != nil || oldValue != nil { look(at: prey ?? pointer) } } }
    var pointer: CGPoint? { didSet { if prey == nil { look(at: pointer) } } }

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

    private func look(at point: CGPoint?) {
        guard let point, let box = superview as? CatBox, let height = window?.contentView?.bounds.height else { evaluateJavaScript("look()"); return }
        let frame = box.convert(box.bounds, to: nil)
        evaluateJavaScript("look(\((point.x - frame.minX) / box.scale), \((point.y - (height - frame.maxY)) / box.scale))")
    }
    /// One of the small moves in Avatar/cat.js.
    func play(_ move: String) { evaluateJavaScript("window.\(move)?.()") }

    override var acceptsFirstResponder: Bool { false }
}

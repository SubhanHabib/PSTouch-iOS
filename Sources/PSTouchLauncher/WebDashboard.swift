// No WebKit on tvOS: the launcher uses its native screen there.
#if !os(tvOS)
import GameController
import SwiftUI
import WebKit

#if os(iOS)
private typealias DashboardRepresentable = UIViewRepresentable
#else
private typealias DashboardRepresentable = NSViewRepresentable
#endif

@MainActor
struct WebDashboard: DashboardRepresentable {
    let screen: ConsoleLauncher
    @Environment(\.accessibilityReduceMotion) var reduced
    private static var shown = Set<ConsoleGeneration>()

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var screen: ConsoleLauncher
        var model: NSDictionary = [:]
        var boot = false
        var ready = false
        weak var web: WKWebView?
        var timer: Timer?
        var previous: Int?
        #if os(iOS)
        private let taps = UISelectionFeedbackGenerator()
        #endif

        init(screen: ConsoleLauncher) { self.screen = screen }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame else { return }
            if let state = message.body as? [String: Bool], state["ready"] == true {
                ready = true
                publish()
                return
            }
            // The cursor moved under a finger or a D-pad: a light tap, as in the system's pickers.
            if let state = message.body as? [String: Bool], state["tick"] == true {
                #if os(iOS)
                taps.selectionChanged()
                #endif
                return
            }
            guard !screen.busy else { return }
            // A setting picked from a list: {id, choose: index}.
            if let pick = message.body as? [String: Any], let id = pick["id"] as? String,
               let index = (pick["choose"] as? NSNumber)?.intValue,
               let item = screen.items.first(where: { $0.id == id }) {
                item.choose?(index)
                return
            }
            guard let id = message.body as? String,
                  let item = screen.items.first(where: { $0.id == id }) else { return }
            item.action?()
        }

        func publish() {
            guard ready else { return }
            web?.callAsyncJavaScript("window.launcherUpdate(model)", arguments: ["model":model],
                                     in: nil, in: .page, completionHandler: nil)
        }

        func pollController() {
            guard let pad = GCController.controllers().first?.extendedGamepad else { previous = nil; return }
            let buttons = [pad.dpad.left, pad.dpad.right, pad.dpad.up, pad.dpad.down, pad.buttonA, pad.buttonB, pad.buttonY]
            let keys = ["ArrowLeft","ArrowRight","ArrowUp","ArrowDown","Enter","Escape","t"]
            let mask = buttons.enumerated().reduce(0) { $1.element.isPressed ? $0 | (1 << $1.offset) : $0 }
            let pressed = mask & ~(previous ?? mask)
            previous = mask
            guard ready, !screen.busy, pressed != 0, web?.window != nil else { return }
            for (i,key) in keys.enumerated() where pressed & (1 << i) != 0 {
                web?.callAsyncJavaScript("window.launcherPad(key)", arguments: ["key":key],
                                         in: nil, in: .page, completionHandler: nil)
            }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            ready = false
            webView.reload()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(screen: screen) }

    private func makeWeb(_ context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        #if os(iOS)
        config.allowsInlineMediaPlayback = true
        #endif
        config.mediaTypesRequiringUserActionForPlayback = []
        let c = context.coordinator
        config.userContentController.add(c, name: "launcher")
        let web = WKWebView(frame: .zero, configuration: config)
        #if os(iOS)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        #endif
        c.web = web
        web.navigationDelegate = c
        c.boot = !screen.menu && Self.shown.insert(screen.generation).inserted && !reduced
        update(web, context)
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        let directory = screen.generation == .ps2 ? "PS2Dashboard" : "PS3Dashboard"
        if let file = bundle.url(forResource: "index", withExtension: "html", subdirectory: directory) {
            web.loadFileURL(file, allowingReadAccessTo: file.deletingLastPathComponent())
        } else {
            web.loadHTMLString("<body style='background:black;color:white'>Launcher resources are missing.</body>", baseURL: nil)
        }
        c.timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak c] _ in
            MainActor.assumeIsolated { c?.pollController() }
        }
        return web
    }

    private func update(_ web: WKWebView, _ context: Context) {
        let c = context.coordinator
        c.screen = screen
        let items: [[String:Any]] = screen.items.map {
            var row: [String:Any] = ["id":$0.id, "title":$0.title, "detail":$0.detail, "group":$0.group,
                                     "playable":$0.playable, "enabled":$0.action != nil]
            if !$0.choices.isEmpty {
                row["values"] = $0.choices
                row["value"] = $0.chosen
                row["choosable"] = $0.choose != nil
            }
            return row
        }
        let model: NSDictionary = [
            "items":items, "title":screen.title, "menu":screen.menu, "message":screen.message,
            "progress":screen.progress.map(NSNumber.init(value:)) as Any? ?? NSNull(),
            "busy":screen.busy, "reduced":reduced, "boot":c.boot,
            "build":Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") ?? "",
            "version":Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") ?? ""
        ]
        guard !model.isEqual(c.model) else { return }
        c.model = model
        c.publish()
    }

    private static func stop(_ web: WKWebView, _ coordinator: Coordinator) {
        coordinator.timer?.invalidate()
        web.configuration.userContentController.removeScriptMessageHandler(forName: "launcher")
        web.stopLoading()
    }
    #if os(iOS)
    func makeUIView(context: Context) -> WKWebView { makeWeb(context) }
    func updateUIView(_ web: WKWebView, context: Context) { update(web, context) }
    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) { stop(web, coordinator) }
    #else
    func makeNSView(context: Context) -> WKWebView { makeWeb(context) }
    func updateNSView(_ web: WKWebView, context: Context) { update(web, context) }
    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) { stop(web, coordinator) }
    #endif
}
#endif

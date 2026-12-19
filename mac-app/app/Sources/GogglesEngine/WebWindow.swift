import AppKit
import Foundation
import GogglesProtocol
import GogglesView
import WebKit

/// A window of the engine with a web page in it. A 360° film in the page fills the window and turns with the head
/// (`WebScript`); the goggles get the window without its bar.
@MainActor
final class WebWindow: NSObject {
    struct Found: Equatable {
        enum Mode: String { case none = "", youtube, deovr, simulator }
        var mode = Mode.none
        /// Why not: "layout", "unreadable", or "left" when the user went back to the page.
        var note = "", address = ""
    }

    let web: WKWebView
    private let window: NSWindow
    private let status = NSTextField(labelWithString: "")
    private let address = NSTextField()
    private let log: @Sendable (String) -> Void
    private let onClose: @Sendable () -> Void, onCommand: @Sendable (HeadCommand) -> Void, onFilm: @Sendable () -> Void
    private(set) var found = Found() { didSet { if found != oldValue { foundChanged(from: oldValue) } } }
    private static let barHeight: CGFloat = 40

    /// The page's id for the screen capture, and how much of the window's top is not the page.
    var id: UInt32 { UInt32(window.windowNumber) }
    var top: Double { window.frame.height - web.frame.height }

    /// - Parameters:
    ///   - onClose: the user closed the window or quit.
    ///   - onCommand: what the page's keys and the bar ask for, besides what concerns the page alone.
    ///   - onFilm: another film than before starts to follow the head.
    init(log: @escaping @Sendable (String) -> Void, onClose: @escaping @Sendable () -> Void,
         onCommand: @escaping @Sendable (HeadCommand) -> Void, onFilm: @escaping @Sendable () -> Void) {
        (self.log, self.onClose, self.onCommand, self.onFilm) = (log, onClose, onCommand, onFilm)
        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        // Without it sites take the web view for an unknown browser.
        configuration.applicationNameForUserAgent = "Version/19.0 Safari/605.1.15"
        configuration.userContentController.addUserScript(
            WKUserScript(source: WebScript.source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let size = Self.pageSize(on: NSScreen.main?.visibleFrame.size ?? NSSize(width: 1280, height: 800))
        web = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: configuration)
        // Not resizable: the capture keeps the size it started with.
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: size.width, height: size.height + Self.barHeight),
                          styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        configuration.userContentController.add(Listener(self), name: "head")
        (web.navigationDelegate, web.uiDelegate, window.delegate) = (self, self, self)
        web.allowsBackForwardNavigationGestures = true
        window.isReleasedWhenClosed = false
        window.title = "Shramko Goggles Link – 360°"
        let content = NSView(frame: NSRect(x: 0, y: 0, width: size.width, height: size.height + Self.barHeight))
        let bar = makeBar()
        bar.frame = NSRect(x: 8, y: size.height + 6, width: size.width - 16, height: Self.barHeight - 12)
        content.addSubview(web)
        content.addSubview(bar)
        window.contentView = content
        showStatus()
    }

    /// Exactly 16:9, as large as the screen has room for beside the two bars, at most the goggles' 1920x1080.
    static func pageSize(on screen: NSSize) -> NSSize {
        let unit = min(screen.width / 16, (screen.height - barHeight - 32) / 9, 120).rounded(.down)
        return NSSize(width: 16 * unit, height: 9 * unit)
    }

    func open(_ url: URL) {
        web.load(URLRequest(url: url))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()
    }

    // MARK: - The head

    /// `done` when the page has taken it.
    func turn(to view: HeadAngles, done: @escaping @MainActor () -> Void) {
        call("turn(\(view.yaw), \(view.pitch), \(view.roll))", done: done)
    }

    func take(_ command: HeadCommand) {
        switch command {
        case .play: call("play()")
        case .pause: call("pause()")
        case .skip(let seconds): call("skip(\(seconds))")
        case .angle(let degrees): setAngle(degrees)
        case .recenter, .size, .curve: break
        }
    }

    private func setAngle(_ degrees: Double) {
        angle = min(max(degrees, FilmProjection.angles.lowerBound), FilmProjection.angles.upperBound)
        call("wider(\(angle))")
    }

    private var angle = FilmProjection.usualAngle

    private func call(_ what: String, done: (@MainActor () -> Void)? = nil) {
        web.evaluateJavaScript("window.__head && __head.\(what), 1") { _, _ in done?() }
    }

    // MARK: - What the page says

    fileprivate func hear(_ message: [String: String]) {
        if message["key"] == "recenter" { return onCommand(.recenter) }
        guard let mode = message["mode"].flatMap(Found.Mode.init) else { return }
        found = Found(mode: mode, note: message["note"] ?? "", address: message["address"] ?? "")
    }

    private var lastFilm = ""
    /// Says why instead of what was found: the page did not load, or the window is closing.
    private var instead: String? { didSet { showStatus() } }

    private func foundChanged(from before: Found) {
        showStatus()
        guard found.mode != before.mode || found.note != before.note else { return }
        log("360° website: \(status.stringValue)")
        guard found.mode != .none, before.mode == .none else { return }
        call("wider(\(angle))")
        // The same film after an advertisement keeps its front.
        if found.address != lastFilm {
            lastFilm = found.address
            onFilm()
        }
    }

    private func showStatus() {
        status.stringValue = instead ?? text(found)
        status.toolTip = status.stringValue
        if window.firstResponder !== address.currentEditor() { address.stringValue = web.url?.absoluteString ?? "" }
    }

    private func text(_ found: Found) -> String {
        switch (found.mode, found.note) {
        case (.simulator, _): String(localized: "The simulator hears your head: switch its “Goggles gyro” on")
        case (.none, "layout"): String(localized: "This film is stored in a way that cannot be shown all around")
        case (.none, "unreadable"): String(localized: "This film cannot be read here")
        case (.none, "left"): String(localized: "Not following your head – click “Look around”")
        case (.none, _): String(localized: "Open a 360° film and play it")
        default: String(localized: "Follows your head – Esc: back to the page, R: front is where you look")
        }
    }

    // MARK: - The bar

    private func makeBar() -> NSView {
        func button(_ symbol: String, _ label: String, _ action: Selector) -> NSButton {
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label) ?? NSImage()
            let button = NSButton(image: image, target: self, action: action)
            (button.bezelStyle, button.toolTip) = (.accessoryBarAction, label)
            return button
        }
        (address.placeholderString, address.target, address.action) = ("youtube.com or deovr.com", self, #selector(go))
        address.cell?.isScrollable = true
        (status.textColor, status.lineBreakMode) = (.secondaryLabelColor, .byTruncatingTail)
        let look = NSButton(title: String(localized: "Look around"), target: self, action: #selector(lookAround))
        look.bezelStyle = .accessoryBarAction
        let bar = NSStackView(views: [
            button("chevron.left", String(localized: "Back"), #selector(back)), button("chevron.right", String(localized: "Forward"), #selector(forward)),
            button("arrow.clockwise", String(localized: "Load again"), #selector(reload)), address, look,
            button("scope", String(localized: "Front is where I look now"), #selector(recenter)),
            button("minus.magnifyingglass", String(localized: "See more of the film"), #selector(seeMore)),
            button("plus.magnifyingglass", String(localized: "See less, but larger"), #selector(seeLess)), status,
        ])
        (bar.orientation, bar.spacing) = (.horizontal, 6)
        address.widthAnchor.constraint(equalToConstant: 260).isActive = true
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return bar
    }

    @objc private func back() { web.goBack() }
    @objc private func forward() { web.goForward() }
    @objc private func reload() { web.reload() }
    @objc private func lookAround() { call("enter()") }
    @objc private func recenter() { onCommand(.recenter) }
    @objc private func seeMore() { setAngle(angle + 10) }
    @objc private func seeLess() { setAngle(angle - 10) }
    @objc private func go() {
        guard let url = WebAddress.start(address.stringValue) else { return NSSound.beep() }
        window.makeFirstResponder(web)
        web.load(URLRequest(url: url))
    }

    /// The page's messages, without the page keeping the window alive.
    private final class Listener: NSObject, WKScriptMessageHandler {
        private weak var window: WebWindow?
        init(_ window: WebWindow) { self.window = window }
        func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
            if let body = message.body as? [String: String] { window?.hear(body) }
        }
    }
}

extension WebWindow: WKNavigationDelegate, WKUIDelegate, NSWindowDelegate, NSApplicationDelegate {
    func webView(_: WKWebView, didCommit _: WKNavigation!) {
        found = Found()
        instead = nil
    }

    func webView(_: WKWebView, didFailProvisionalNavigation _: WKNavigation!, withError error: any Error) {
        guard (error as? URLError)?.code != .cancelled else { return }       // another page was asked for meanwhile
        log("360° website: not loaded: \(error.localizedDescription)")
        instead = error.localizedDescription
    }

    /// The page's program ended: without a new start the window would stay white.
    func webViewWebContentProcessDidTerminate(_ web: WKWebView) {
        log("360° website: the page stopped; loading it again.")
        web.reload()
    }

    /// Links that want a window of their own open in this one.
    func webView(_ web: WKWebView, createWebViewWith _: WKWebViewConfiguration, for action: WKNavigationAction,
                 windowFeatures _: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil { web.load(action.request) }
        return nil
    }

    /// Closing the window, or quitting, is Stop: the goggles get their own screen back first.
    func windowShouldClose(_: NSWindow) -> Bool {
        close()
        return false
    }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        close()
        return .terminateCancel
    }

    /// The window stays until the program ends: to the capture a missing window would be a failure.
    private func close() {
        instead = String(localized: "Stopping – the goggles get their own screen back…")
        web.setAllMediaPlaybackSuspended(true)
        onClose()
    }
}

/// From the goggles' poses to the page: the newest only, and never more than the page can take.
final class WebTurner: Sendable {
    private struct State {
        var view: HeadView
        var waiting: HeadAngles?
        var onTheWay = 0
    }
    /// Sent but not answered. With more, a slow page would show old poses.
    private static let most = 2

    private let state: Locked<State>
    private let send: @Sendable (HeadAngles, @escaping @Sendable () -> Void) -> Void

    init(predictMilliseconds: Double, send: @escaping @Sendable (HeadAngles, @escaping @Sendable () -> Void) -> Void) {
        (state, self.send) = (Locked(State(view: HeadView(predictMilliseconds: predictMilliseconds))), send)
    }

    func recenter() { state.with { $0.view.recenter() } }
    func startAgain() { state.with { $0.view.startAgain() } }

    /// - Parameter now: seconds on any steady clock.
    func turn(_ pose: Eyepiece.Pose, at now: Double) {
        state.with {
            $0.view.take(pose, at: now)
            $0.waiting = $0.view.view(at: now)
        }
        sendNext()
    }

    private func sendNext() {
        let next = state.with { state -> HeadAngles? in
            guard state.onTheWay < Self.most, let next = state.waiting else { return nil }
            (state.waiting, state.onTheWay) = (nil, state.onTheWay + 1)
            return next
        }
        guard let next else { return }
        send(next) { [weak self] in
            self?.state.with { $0.onTheWay -= 1 }
            self?.sendNext()
        }
    }
}

/// The web window as the engine uses it, from any thread.
final class WebHead: HeadFollower {
    let feed: ScreenFeed
    private let window: WebWindow
    private let turner: WebTurner
    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    /// Opens the window. Not for the main thread, which has to run the program's events meanwhile.
    init(_ website: Request.Website, predictMilliseconds: Double, log: @escaping @Sendable (String) -> Void,
         onClose: @escaping @Sendable () -> Void) {
        let turnerBox = Locked<WebTurner?>(nil)
        let (window, id, top) = DispatchQueue.main.sync {
            MainActor.assumeIsolated {
                let window = WebWindow(log: log, onClose: onClose, onCommand: { command in
                    if command == .recenter { turnerBox.value?.recenter() }
                }, onFilm: { turnerBox.value?.startAgain() })
                let app = NSApplication.shared
                (app.delegate, app.mainMenu) = (window, Self.menu())
                window.take(.angle(website.degreesAcross))
                window.open(website.start)
                return (window, window.id, window.top)
            }
        }
        self.window = window
        feed = ScreenFeed(target: .window(id), framing: .init(), showsFrameRate: false, cutTop: top)
        turner = WebTurner(predictMilliseconds: predictMilliseconds) { view, done in
            Task { @MainActor in window.turn(to: view) { done() } }
        }
        turnerBox.value = turner
    }

    func turn(_ pose: Eyepiece.Pose) { turner.turn(pose, at: Self.now) }

    func take(_ command: HeadCommand) {
        if command == .recenter { turner.recenter() }
        Task { @MainActor [window] in window.take(command) }
    }

    /// Copy and paste work through the menu only; Quit is the clean stop.
    @MainActor private static func menu() -> NSMenu {
        func submenu(_ title: String, _ items: [(String, Selector, String)]) -> NSMenuItem {
            let menu = NSMenu(title: title), item = NSMenuItem()
            for (name, action, key) in items { menu.addItem(withTitle: name, action: action, keyEquivalent: key) }
            item.submenu = menu
            return item
        }
        let menu = NSMenu()
        menu.addItem(submenu("Goggles Link", [(String(localized: "Stop"), #selector(NSApplication.terminate), "q")]))
        menu.addItem(submenu(String(localized: "Edit"), [(String(localized: "Cut"), #selector(NSText.cut), "x"), (String(localized: "Copy"), #selector(NSText.copy(_:)), "c"),
                                      (String(localized: "Paste"), #selector(NSText.paste), "v"), (String(localized: "Select All"), #selector(NSText.selectAll), "a")]))
        return menu
    }
}

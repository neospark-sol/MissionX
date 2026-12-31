import SwiftUI
import AppKit

struct WebBrowser: Equatable {
    let name: String
    let id: String
    let url: URL
}

enum WebBrowsers {
    private static let probe = URL(string: "https://example.com")!

    private static func entry(_ found: URL) -> WebBrowser? {
        let url = found.resolvingSymlinksInPath()
        guard let id = Bundle(url: url)?.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return nil }
        let shown = FileManager.default.displayName(atPath: url.path)
        let name = shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown
        guard !name.isEmpty, name.utf8.count <= 180 else { return nil }
        return WebBrowser(name: name, id: id, url: url)
    }
    /// The names of the apps macOS lists for a web address, for reading a request.
    static func names() -> [String] {
        NSWorkspace.shared.urlsForApplications(toOpen: probe).compactMap { entry($0)?.name }
    }
    private static func trusted(_ browser: WebBrowser) -> Bool {
        InstalledLibrary.trusted(InstalledApp(id: browser.id, name: browser.name, url: browser.url, version: ""))
    }
    /// The same apps, each with a verified signature, as for opening any app. The signature
    /// is checked first, so a copy that fails it never stands in the way of a good copy
    /// with the same bundle ID.
    static func installed() -> [WebBrowser] {
        var seen = Set<String>()
        return NSWorkspace.shared.urlsForApplications(toOpen: probe).compactMap(entry).filter { browser in
            // A second copy of a browser already taken is not checked at all.
            !seen.contains(browser.id) && trusted(browser) && seen.insert(browser.id).inserted
        }
    }
    /// True when this browser is still the same app at the same location, with a signature that checks.
    static func still(_ browser: WebBrowser) -> Bool { entry(browser.url) == browser && trusted(browser) }
    /// Who signed the app at this location: its developer team, or "apple" for Apple's own
    /// apps. Nil when it cannot be read. The panel keeps it, and Open asks for it again,
    /// so an app from another developer put in its place is never handed the address.
    static func signer(_ app: WebBrowser) -> String? {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(app.url as CFURL, SecCSFlags(rawValue: 0), &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let values = info as? [String: Any] else { return nil }
        if let team = values[kSecCodeInfoTeamIdentifier as String] as? String, !team.isEmpty { return team }
        return app.id.hasPrefix("com.apple.") ? "apple" : nil
    }
    /// The browser macOS opens a web address in when none is named.
    static var standard: WebBrowser? { NSWorkspace.shared.urlForApplication(toOpen: probe).flatMap(entry) }
    /// The same browser, only when its signature checks.
    static var checked: WebBrowser? { standard.flatMap { usual in installed().first { $0.id == usual.id } } }
}

enum AppLinkReceiver {
    /// The installed Mac app that takes this app's own scheme: one of the bundle
    /// identifiers written in the table, declaring the scheme itself, with a signature
    /// that checks. A link in an app's scheme is handed to that app and to nothing else.
    static func find(_ family: AppLinkApp, scheme: String) -> WebBrowser? {
        for id in family.bundles {
            guard let found = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { continue }
            let url = found.resolvingSymlinksInPath()
            guard let bundle = Bundle(url: url), bundle.bundleIdentifier == id,
                  let types = bundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]],
                  types.contains(where: { ($0["CFBundleURLSchemes"] as? [String])?.contains { $0.lowercased() == scheme } == true }) else { continue }
            let shown = FileManager.default.displayName(atPath: url.path)
            let name = shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown
            guard !name.isEmpty, name.utf8.count <= 180,
                  InstalledLibrary.trusted(InstalledApp(id: id, name: name, url: url, version: "")) else { continue }
            return WebBrowser(name: name, id: id, url: url)
        }
        return nil
    }
}

private final class WebPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { WebOpener.shared.cancel() }
    override func becomeKey() { super.becomeKey(); WebOpener.shared.readKeys() }
    override func resignKey() { super.resignKey(); WebOpener.shared.readKeys() }
    /// A click anywhere on the panel gives it the keyboard.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !isKeyWindow { NSApp.activate(); makeKey() }
        super.sendEvent(event)
    }
}

/// Shows one website request, or one saved place inside an app, for approval and, on
/// Open, hands the address to the browser or to that app. That is all it does: it never
/// types, presses, signs in or reads the page. A connected chat reaches this only
/// through `RemoteAdvanced`, while its advanced features are unlocked.
@MainActor final class WebOpener: ObservableObject {
    static let shared = WebOpener()
    @Published private(set) var target: WebPlan.Target?
    @Published private(set) var browser = ""
    @Published private(set) var problem = ""
    /// A checked spelling suggestion, as the words to show for it.
    @Published private(set) var offer = ""
    @Published private(set) var checking = false
    /// Who was asked about spelling, shown while a check is running or has run.
    @Published private(set) var asked = ""
    /// True while Return and Escape reach the panel. MissionX does not take the keyboard
    /// from another app, so a Return typed there can never approve an address.
    @Published private(set) var hasKeys = false
    /// True while the panel shows a saved place inside an app, not a website.
    @Published private(set) var placed = false
    /// Goes up only when macOS reports that the address on show was handed over.
    private(set) var handed = 0
    private var request: WebRequest?
    /// The app's own scheme, set only when the address on show is handed to that app.
    private var appScheme: String?
    /// The saved place on show. It is looked up again when Open is chosen.
    private var savedPlace: AppPlace?
    private var app: WebBrowser? { didSet { signer = app.flatMap(WebBrowsers.signer) } }
    /// Who signed the app on show, read when the panel was prepared.
    private var signer: String?
    /// True when the developer of the app on show could be read. A chat's step needs it.
    var signed: Bool { signer != nil }
    private var suggestion: WebAssist.Suggestion?
    private var site: String?
    private var assist: Task<Void, Never>?
    /// Changes each time the panel is cleared, so what is on show can be told from a later panel.
    private(set) var turn = UUID()
    private var opening = false
    private var panel: WebPanel?

    /// Reads typed text as a website request and shows it for approval. False when it is not one.
    @discardableResult func offer(_ text: String, in named: InstalledApp? = nil) -> Bool {
        guard var request = WebRequest.parse(text) else { return false }
        if let named {
            // In an app's own task field: a clear website request is shown for approval and
            // never becomes a screen task. A bare name stays that app's business.
            let isBrowser = WebBrowsers.installed().contains(where: { $0.id == named.id })
            guard isBrowser || request.marked else { return false }
            if isBrowser, request.browser == nil {
                request.browser = named.name
                request.marked = true
            }
        }
        // Turned off in the menu: a clear website request still stops here, and `begin` says why.
        guard WebRequest.enabled || request.marked else { return false }
        begin(request)
        return true
    }

    /// The apps a bare name in a request belongs to. They win over a site of the same name.
    static func apps(named request: WebRequest, in apps: [InstalledApp]) -> [InstalledApp] {
        let name = request.site.lowercased()
        return apps.filter { app in
            app.names.prefix(3).contains { $0.lowercased() == name } || app.guide?.aliases.first?.lowercased() == name
        }
    }

    func begin(_ request: WebRequest) {
        guard AppNavigator.available(false) else { return }
        cancel()
        // A bare name that is also an installed app opens the app, as it always has.
        if !request.marked {
            let apps = Self.apps(named: request, in: InstalledLibrary.scan())
            if apps.count == 1 { SoftwarePanel.shared.run(apps[0], fromAssistant: true); return }
        }
        self.request = request
        defer { show() }
        guard WebRequest.enabled else {
            problem = "Opening websites is turned off. Turn on Open Websites on Request in the MissionX menu."
            return
        }
        let browsers = WebBrowsers.installed()
        WebBrowserNames.current = browsers.map(\.name)
        if let written = request.browser {
            let words = written.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
            guard let name = WebRequest.browserName(words, among: browsers.map(\.name)),
                  let found = browsers.first(where: { $0.name == name }) else {
                problem = "Couldn’t find a browser called “\(written)” on this Mac. Nothing opened."
                return
            }
            app = found
            browser = found.name
        } else if let usual = WebBrowsers.standard, let found = browsers.first(where: { $0.id == usual.id }) {
            // Named to macOS, so the address opens in the browser on show and not in
            // another app that has claimed the site's links.
            app = found
            browser = found.name
        } else {
            // The address is only ever handed to a browser MissionX has checked and can name.
            problem = "MissionX could not check your default browser. Name a browser in the request, for example “in Safari”. Nothing opened."
            return
        }
        switch WebPlan.make(request) {
        case .refused(let why): problem = why
        case .open(let found):
            target = found
            check(request)
        }
    }

    /// Shows a saved place for approval. Its address is written from the pattern now. The
    /// app's own scheme is used only when that app is installed and its signature checks;
    /// otherwise the place's web address goes to the default browser. No model is asked.
    func begin(_ request: AppPlaceRequest) {
        guard AppNavigator.available(false) else { return }
        cancel()
        placed = true
        defer { show() }
        let place = request.place
        savedPlace = place
        let unbuilt = "MissionX could not build a safe address for that place. Nothing opened."
        guard let family = place.app else { problem = unbuilt; return }
        func offer(_ url: URL, to receiver: WebBrowser) {
            app = receiver
            browser = receiver.name
            asked = "It opens under your own sign-in there. No model is asked about a saved place."
            target = WebPlan.Target(url: url, name: place.name, kind: .place(place.kind), words: nil, written: request.written)
        }
        let native = place.address(native: true)
        if let native, let scheme = native.scheme, AppLink.schemes.contains(scheme),
           let receiver = AppLinkReceiver.find(family, scheme: scheme) {
            appScheme = scheme
            offer(native, to: receiver)
            return
        }
        guard let web = place.address(native: false) else {
            problem = native == nil ? unbuilt :
                "This place opens only in \(family.name), and MissionX could not find and check that app on this Mac. Nothing opened."
            return
        }
        guard let receiver = WebBrowsers.checked else {
            problem = "MissionX could not check your default browser. Nothing opened."
            return
        }
        offer(web, to: receiver)
    }

    /// Asks the model in use about spelling, in the background. The address on show stays
    /// as written. A checked answer is offered as a suggestion.
    private func check(_ request: WebRequest) {
        guard WebAssist.prompt(request) != nil else { return }
        // Read once, so the note on show and the request always name the same provider.
        let provider = ModelProvider.current
        guard ModelProvider.available(provider, appleReady: ModelProvider.appleReady) else { return }
        if provider == .jev && WebAssist.question(request) == nil { return }
        checking = true
        asked = ModelProvider.webNote(provider)
        let token = turn
        assist = Task { [weak self] in
            let found = await Task.detached {
                WebAssist.suggest(request) { prompt, typed in
                    try LunaGuide.ask(prompt, minimum: 8, typed: provider == .jev ? typed : nil, provider: provider)
                }
            }.value
            guard let self, !Task.isCancelled, self.turn == token else { return }
            self.checking = false
            guard let found else { return }
            var parts = [String]()
            if let id = found.site, let site = WebSite.table.first(where: { $0.id == id }) { parts.append(site.name) }
            if let words = found.words { parts.append("“\(words)”") }
            self.suggestion = found
            self.offer = parts.joined(separator: ", ")
            self.place()
        }
    }

    /// Swaps in the suggested spelling. The address on show changes with it.
    func useSuggestion() {
        guard var request, let suggestion else { return }
        if let words = suggestion.words { request.query = words }
        let chosen = suggestion.site ?? site
        guard case .open(let found) = WebPlan.make(request, site: chosen) else { return }
        self.request = request
        site = chosen
        target = found
        self.suggestion = nil
        offer = ""
        place()
    }

    func open() {
        guard !opening else { return }
        guard let target, let app, problem.isEmpty, placed || WebRequest.enabled, AppNavigator.available(false) else { cancel(); return }
        // A web address, or the one app scheme that was set for the app on show. Nothing else is opened.
        let scheme = target.url.scheme ?? ""
        guard ["http", "https"].contains(scheme) || (placed && appScheme != nil && scheme == appScheme) else { cancel(); return }
        if placed {
            // Checked again now, because the panel may have been open for a while: the place
            // is still in My Places and still writes this address, and the app that takes its
            // own scheme is still the same app at the same location with a signature that checks.
            guard let place = savedPlace, AppPlaces.current.contains(place), let family = place.app,
                  place.address(native: appScheme != nil) == target.url else {
                fail("That place has changed in My Places since this panel opened. Nothing opened.")
                return
            }
            if let appScheme {
                guard let found = AppLinkReceiver.find(family, scheme: appScheme), found == app else {
                    fail("\(browser) has changed on this Mac since this panel opened. Nothing opened.")
                    return
                }
            }
        }
        // The browser is checked again too, for a website and for a place that opens in one.
        // Either kind of app must still be signed by the developer it was signed by on show.
        guard appScheme != nil || WebBrowsers.still(app), WebBrowsers.signer(app) == signer else {
            fail("\(browser) has changed on this Mac since this panel opened. Nothing opened.")
            return
        }
        opening = true
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        let token = turn
        let done: @Sendable (NSRunningApplication?, Error?) -> Void = { _, error in
            Task { @MainActor in
                guard WebOpener.shared.turn == token else { return }
                if error == nil {
                    WebOpener.shared.handed += 1
                    WebOpener.shared.cancel()
                }
                else { WebOpener.shared.fail("\(WebOpener.shared.browser) could not open the address. Nothing else was done.") }
            }
        }
        assist?.cancel()
        checking = false
        NSWorkspace.shared.open([target.url], withApplicationAt: app.url, configuration: configuration, completionHandler: done)
    }

    private func fail(_ text: String) {
        problem = text
        target = nil
        opening = false
        place()
    }

    func cancel() {
        turn = UUID()
        opening = false
        assist?.cancel()
        assist = nil
        request = nil
        placed = false
        appScheme = nil
        savedPlace = nil
        app = nil
        suggestion = nil
        site = nil
        target = nil
        browser = ""
        problem = ""
        offer = ""
        asked = ""
        checking = false
        panel?.orderOut(nil)
        panel = nil
    }

    private func show() {
        let window = WebPanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.hidesOnDeactivate = false
        window.isMovableByWindowBackground = true
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = true
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.contentView = NSHostingView(rootView: WebApproval(model: self))
        panel = window
        place()
        // Shown over another app, the panel does not ask for the keyboard: a Return being
        // typed there must never choose Open. A click on the panel gives it the keys.
        if NSApp.isActive { window.makeKeyAndOrderFront(nil) } else { window.orderFrontRegardless() }
        readKeys()
    }

    func readKeys() {
        let now = NSApp.isActive && panel?.isKeyWindow == true
        if hasKeys != now { hasKeys = now }
    }

    /// The panel is as tall as its text, with its top edge kept where it is.
    private func place() {
        guard let panel, let view = panel.contentView else { return }
        let bounds = (panel.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let size = NSSize(width: 480, height: min(view.fittingSize.height, max(220, bounds.height - 60)))
        let top = panel.isVisible ? panel.frame.maxY : bounds.maxY - 90
        let left = panel.isVisible ? panel.frame.minX : bounds.midX - size.width / 2
        panel.setFrame(NSRect(x: left, y: top - size.height, width: size.width, height: size.height), display: true)
    }
}

private struct WebApproval: View {
    @ObservedObject var model: WebOpener
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: model.placed ? "link" : "globe").foregroundStyle(.cyan)
                Text(model.target == nil ? (model.placed ? "Place not opened" : "Website not opened") : "Open in \(model.browser)?").font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let target = model.target {
                Text(summary(target)).fixedSize(horizontal: false, vertical: true)
                if let written = target.written {
                    Text("You asked for “\(written)”. Check this is the \(model.placed ? "place" : "site") you meant.").font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.placed ? target.name : target.host).font(.title3.weight(.semibold)).textSelection(.enabled)
                    Text(target.url.absoluteString).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
                if model.checking {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Checking the spelling…").font(.callout).foregroundStyle(.secondary)
                    }
                } else if !model.offer.isEmpty {
                    HStack {
                        Text("Did you mean \(model.offer)?").fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("Use This") { model.useSuggestion() }
                    }
                }
                Text("MissionX opens this address and does nothing else. It does not type, press or sign in. " + model.asked)
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Cancel") { model.cancel() }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Open") { model.open() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }
            } else {
                Text(model.problem).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Dismiss") { model.cancel() }.keyboardShortcut(.defaultAction)
                }
            }
            // Hidden, not removed: the buttons must not move under a click that gives the panel the keyboard.
            Text("Click \(model.target == nil ? "Dismiss" : "Open"), or click this panel to use Return and Escape.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .opacity(model.hasKeys ? 0 : 1).accessibilityHidden(model.hasKeys)
        }.padding(18).frame(width: 480, alignment: .leading)
            .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16))
            .environment(\.colorScheme, .dark)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.readKeys() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in model.readKeys() }
    }

    private func summary(_ target: WebPlan.Target) -> String {
        let words = target.words ?? ""
        switch target.kind {
        case .home: return target.name == target.host ? "The address you gave." : "\(target.name), front page."
        case .siteSearch: return "Search \(target.name) for “\(words)”."
        case .webSearch: return "Search the web with \(target.name) for “\(words)”."
        case .within(let site): return "MissionX has no search address for \(site), so this searches the web with \(target.name), kept to that site."
        case .unknown(let site): return "MissionX has no address for “\(site)”, so this searches the web with \(target.name) for “\(words)”."
        case .place(let kind): return "\(kind), saved in My Places."
        }
    }
}

import AppKit
import SwiftUI

struct AppGroup: Identifiable {
    let app: NSRunningApplication
    let windows: [WindowRef]
    let locations: [UInt64: Int]
    let token = UUID().uuidString
    var id: pid_t { app.processIdentifier }
    var name: String { app.localizedName ?? "Application" }
    var icon: NSImage { app.icon ?? NSApp.applicationIconImage }
    var count: Int { max(windows.count, locations.values.reduce(0,+)) }
}

final class PaletteModel: ObservableObject {
    @Published var groups: [AppGroup] = []
    @Published var desktops: [Desktops.Desktop] = []
    @Published var drag: AppDrag?
    var dropFrames: [UInt64: CGRect] = [:]
    @Published var here: Desktops.Desktop?
    @Published var selected: pid_t?
    @Published var query = ""
    @Published var inspecting: pid_t?
    @Published var findingWork = false
    @Published var showingSpaces = false
    /// The set open in the Sets view. Nil shows the new set builder.
    @Published var selectedSet: UUID?
    var afterRefresh: (@MainActor () -> Void)?
    @Published var workQuery = ""
    @Published var voiceSearchID = UUID()
    @Published var message = ""
    @Published var loading = false
    @Published var busy = false
    @Published var trusted = false
    weak var window: NSWindow?
    private var generation = 0
    private let queue = DispatchQueue(label: "org.missionx.MissionX.windows", qos: .userInitiated)

    var filtered: [AppGroup] {
        groups.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }
    var group: AppGroup? { filtered.first { $0.id == selected } ?? filtered.first }

    func step(_ direction: Int) {
        guard !busy, drag == nil, let current = filtered.firstIndex(where: { $0.id == group?.id }),
              let next = CarouselIndex.next(current, by: direction, count: filtered.count) else { return }
        choose(filtered[next])
    }

    func layout(for group: AppGroup) -> WindowLayout {
        WindowLayout(listed: group.windows.count, locations: group.locations, hereID: here?.id,
                     activeIDs: Set(desktops.filter(\.current).map(\.id)))
    }

    func bringHere(_ group: AppGroup, destination: Desktops.Desktop) {
        guard self.group?.token == group.token,
              let live = Desktops.here(on: window?.screen, among: Desktops.list()),
              live.id == destination.id, live.name == destination.name else {
            message = "The desktop changed. Check the destination and try again."
            refresh()
            return
        }
        gather(group, to: live)
    }

    func clear() {
        generation += 1
        afterRefresh = nil
        showingSpaces = false
        groups = []
        inspecting = nil
        findingWork = false
        workQuery = ""
        drag = nil
        query = ""
        loading = false
        message = ""
    }

    func refresh() {
        drag = nil
        generation += 1
        let expected = generation
        trusted = AXIsProcessTrusted()
        guard trusted else { groups = []; loading = false; afterRefresh = nil; return }
        loading = true
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
        desktops = Desktops.list()
        here = Desktops.here(on: window?.screen, among: desktops)
        queue.async { [weak self] in
            let locations = Desktops.snapshot()
            let entries = apps.compactMap { app -> AppGroup? in
                let windows = WindowIndex.windows(of: app)
                let counts = locations[app.processIdentifier] ?? [:]
                guard !windows.isEmpty || !counts.isEmpty else { return nil }
                return AppGroup(app: app, windows: windows, locations: counts)
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            DispatchQueue.main.async {
                guard let self, expected == self.generation else { return }
                self.groups = entries
                self.loading = false
                self.selected = self.group?.id
                if self.selected != self.inspecting { self.inspecting = nil }
                let done = self.afterRefresh
                self.afterRefresh = nil
                done?()
            }
        }
    }

    func inspect(_ group: AppGroup) {
        guard !busy, groups.contains(where: { $0.token == group.token }) else { return }
        query = ""
        findingWork = false
        showingSpaces = false
        choose(group)
        inspecting = group.id
    }

    func choose(_ group: AppGroup) {
        selected = group.id
        message = ""
    }

    @MainActor func focus(_ ref: WindowRef) {
        guard ref.valid else { message = "That window is no longer available."; refresh(); return }
        SlideShow.shared.end()
        window?.orderOut(nil)
        ref.app.unhide()
        ref.app.activate()
        _ = ref.window.set(kAXMainAttribute, true)
        _ = AXUIElementPerformAction(ref.window, kAXRaiseAction as CFString)
        clear()
    }

    /// Speech and typed commands share a strict parser. Suggestions by the
    /// language model are never routed here.
    @discardableResult func handleCommand(_ phrase: String, spoken: Bool) -> Bool {
        guard let command = WindowCommand.parse(phrase) else { return false }
        let matches = groups.filter { command.matches(name: $0.name, bundleID: $0.app.bundleIdentifier) }
        guard !busy, !loading, window?.isVisible == true, window?.attachedSheet == nil else {
            message = "Wait for the window list to refresh and try again."
            return true
        }
        guard matches.count == 1, let target = matches.first else {
            if case .show = command { return false }
            message = matches.isEmpty ? "Couldn’t find “\(command.target)”. Nothing closed." :
                "More than one app matches. Choose one in the app list. Nothing closed."
            return true
        }
        query = ""
        workQuery = ""
        findingWork = false
        inspect(target)
        let echo = spoken ? "Heard “\(phrase)”. " : ""
        switch command {
        case .show:
            message = echo + "Showing \(target.name) windows."
        case .size(_, let all, let minimize):
            guard let window, !target.windows.isEmpty else {
                message = echo + "No listed windows to resize."
                return true
            }
            guard all || target.count == 1 else {
                message = echo + "Choose a window, or include “all” for the whole group."
                return true
            }
            let verb = minimize ? "Minimise" : "Maximise"
            let alert = NSAlert()
            alert.messageText = "\(verb) \(target.windows.count) listed \(target.name) \(target.windows.count == 1 ? "window" : "windows")?"
            alert.informativeText = "“\(phrase)”\n\n" + target.windows.prefix(5).map { String($0.displayName.prefix(80)) }.joined(separator: "\n")
            alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
            alert.addButton(withTitle: verb)
            alert.beginSheetModal(for: window) { [weak self] response in
                guard response == .alertSecondButtonReturn else { return }
                self?.resizeWindows(target.windows, in: target, minimize: minimize)
            }
        case .close(_, let all):
            guard !target.windows.isEmpty else {
                message = echo + "No listed windows to close. Check the other desktops."
                return true
            }
            guard all || target.count == 1 else {
                message = echo + "Choose the window to close, or say “Close all \(target.name) windows”."
                return true
            }
            close(target.windows, in: target, confirm: true, request: phrase)
        }
        return true
    }

    func close(_ refs: [WindowRef], in group: AppGroup, confirm: Bool, request: String? = nil) {
        guard AXIsProcessTrusted(), !busy, !loading, !refs.isEmpty, let window, window.attachedSheet == nil,
              (findingWork ? groups.contains { $0.token == group.token } : group.token == self.group?.token),
              refs.allSatisfy({ ref in ref.app == group.app && group.windows.contains { $0.windowKey == ref.windowKey } }) else { return }
        // Snapshot identities before asking. Never include windows opened after the confirmation.
        let run = { [weak self] in
            guard let self, !group.app.isTerminated else { return }
            self.busy = true
            self.closeNext(refs[...], app: group.app, sent: 0)
        }
        guard confirm else { run(); return }
        let alert = NSAlert()
        alert.messageText = "Close \(refs.count) \(group.name) \(refs.count == 1 ? "window" : "windows")?"
        let scope = refs.count < group.count ? "Other windows won’t be affected. " : ""
        let prompt = request.map { "“\($0)”\n\n" } ?? ""
        let titles = refs.prefix(4).map { "• " + String($0.displayName.prefix(80)) }.joined(separator: "\n")
        let more = refs.count > 4 ? "\n… and \(refs.count - 4) more" : ""
        alert.informativeText = prompt + titles + more + "\n\n" + scope + "Save prompts stay under the app’s control."
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
        alert.addButton(withTitle: refs.count == 1 ? "Close Window" : "Close All Listed").hasDestructiveAction = true
        alert.beginSheetModal(for: window) { result in
            if result == .alertSecondButtonReturn { run() }
        }
    }

    private func closeNext(_ pending: ArraySlice<WindowRef>, app: NSRunningApplication, sent: Int) {
        func finish(_ text: String) {
            message = text
            busy = false
            if window?.isVisible == true { refresh() }
        }
        guard let ref = pending.first else { finish("Asked \(app.localizedName ?? "the app") to close \(WindowLayout.count(sent))."); return }
        guard ref.app == app, ref.valid, ref.window.title ?? "" == ref.title,
              ref.window.value(kAXMinimizedAttribute) as? Bool != true,
              WindowIndex.windows(of: app).contains(where: { CFEqual($0.window, ref.window) }) else {
            finish("Stopped after \(sent) requests. Check for a changed window or save prompt.")
            return
        }
        // Some apps exit on their last window before Accessibility can acknowledge
        // the press. Report the observed exit and never retry a failed request.
        let acknowledged = ref.window.pressButton(kAXCloseButtonAttribute)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            if app.isTerminated {
                finish("\(app.localizedName ?? "The app") exited.")
            } else if !acknowledged {
                finish("Couldn’t confirm the close request. Check the window before trying again.")
            } else if ref.valid && WindowIndex.windows(of: app).contains(where: { CFEqual($0.window, ref.window) }) {
                finish("Window still open. Check \(app.localizedName ?? "the app") for a save prompt.")
            } else {
                self?.closeNext(pending.dropFirst(), app: app, sent: sent + 1)
            }
        }
    }

    func gather(_ group: AppGroup, to desk: Desktops.Desktop) {
        guard AXIsProcessTrusted(), !busy, !loading, groups.contains(where: { $0.token == group.token }) else { return }
        guard Desktops.list().contains(where: { $0.id == desk.id && $0.name == desk.name }) else {
            message = "Your desktop layout changed. Choose a destination again."
            refresh()
            return
        }
        choose(group)
        busy = true
        message = "Moving \(group.name) windows…"
        Desktops.gather(app: group.app, to: desk.id) { [weak self] result in
            guard let self else { return }
            self.busy = false
            self.message = result
            if self.window?.isVisible == true { self.refresh() }
        }
    }
}

extension PaletteModel {
    @MainActor func route(_ route: AssistantRoute) {
        guard !busy, window?.isVisible == true, window?.attachedSheet == nil else { return }
        message = ""
        inspecting = nil
        query = ""
        switch route {
        case .apps:
            showingSpaces = false
            findingWork = false
        case .workspaces:
            findingWork = false
            selectedSet = nil
            showingSpaces = true
        case .resume(let name):
            let matches = WorkspaceStore.shared.saved.filter { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
            guard matches.count == 1, let item = matches.first else {
                self.route(.search(name))
                message = "No unique set with that name. Showing search results."
                return
            }
            findingWork = false
            selectedSet = item.id
            showingSpaces = true
            WorkspaceStore.shared.review(item, model: self)
        case .command(let text):
            if !handleCommand(text, spoken: false) { self.route(.search(text)) }
        case .web(let request):
            WebOpener.shared.begin(request)
        case .place(let request):
            WebOpener.shared.begin(request)
        case .search(let text):
            showingSpaces = false
            voiceSearchID = UUID()
            workQuery = text
            findingWork = true
        }
    }
}

extension WindowRef {
    var windowKey: ElementKey { ElementKey(element: window) }
}

final class Palette: NSObject, NSWindowDelegate {
    static let shared = Palette()
    let model = PaletteModel()
    private lazy var panel: NSWindow = {
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 964, height: 790),
                             styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        panel.title = "MissionX: Apps"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace]
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: PaletteView(model: model).background(Color(nsColor: .windowBackgroundColor)))
        panel.center()
        model.window = panel
        activeSpaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, self.panel.isVisible, !self.model.busy else { return }
            self.model.refresh()
        }
        return panel
    }()

    private var activeSpaceObserver: NSObjectProtocol?
    private var opening = false
    private var request: AssistantRoute?
    func show(_ route: AssistantRoute? = nil) {
        guard !opening else { return }
        MainActor.assumeIsolated { SlideShow.shared.end() }
        if let route { request = route }
        opening = true
        leaveOverview(attempts: 3)
    }

    // A just-closed window or an expanded stack can consume the first Escape.
    // Check the live overview each time so no Escape is sent to a regular app.
    private func leaveOverview(attempts: Int) {
        guard AXIsProcessTrusted(), MissionControl.root() != nil else {
            opening = false
            present()
            return
        }
        guard attempts > 0 else { opening = false; request = nil; NSSound.beep(); return }
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)
            event?.flags = []
            event?.post(tap: .cghidEventTap)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.50) { [weak self] in
            self?.leaveOverview(attempts: attempts - 1)
        }
    }

    private func present() {
        let route = request
        request = nil
        guard panel.attachedSheet == nil else { panel.makeKeyAndOrderFront(nil); return }
        if let route, !model.busy {
            model.afterRefresh = { [weak self] in
                guard let self, self.panel.isVisible, self.panel.attachedSheet == nil else { return }
                self.model.route(route)
            }
        }
        let alreadyKey = panel.isKeyWindow
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        if !model.busy && (alreadyKey || !model.loading) { model.refresh() }
    }
    func windowDidBecomeKey(_ notification: Notification) {
        if !model.busy, !model.loading, panel.attachedSheet == nil { model.refresh() }
    }
    func windowDidChangeScreen(_ notification: Notification) {
        if model.window?.isVisible == true { model.here = Desktops.here(on: model.window?.screen, among: model.desktops) }
    }
    func windowWillClose(_ notification: Notification) { model.clear() }
}

import SwiftUI
import AppKit

enum ChainFailure: String, Error, LocalizedError {
    case unavailable = "That command is not available in the app right now. Stopped without pressing it."
    case changed = "The app, its window or a dialog changed. Stopped before the next step."
    case field = "There is no text box in front to type into. Click where the words should go, then ask again."
    case chat = "From a chat, a chain cannot press the Return or Space key, or a command that closes, clears, removes, posts, shares, accepts or submits something. Ask at the Mac instead."
    case language = "From a chat, chains work only when this Mac's language is English. Ask at the Mac instead."
    var errorDescription: String? { rawValue }
}

/// Carries out a chain of one app's own commands on this Mac: menu items and named
/// buttons are pressed through Accessibility, words are typed only into a text box,
/// and a few plain keys are pressed. The owner sees every step first and allows the
/// chain once. A connected chat reaches this only through `RemoteAdvanced`, while its
/// advanced features are unlocked, and may then allow the chain it was told about.
@MainActor final class ChainRunner: ObservableObject {
    static let shared = ChainRunner()
    static let key = "commandChains"
    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
    @Published private(set) var title = ""
    @Published private(set) var detail = ""
    @Published private(set) var steps = [String]()
    @Published private(set) var done = 0
    @Published private(set) var review = false
    @Published private(set) var working = false
    enum Ending { case completed, failed, cancelled }
    /// How the latest run ended. Nil while it runs, and when no chain fitted.
    private(set) var ending: Ending?
    /// Changes with every run, so a plan can be told from a later one with the same steps.
    private(set) var run = UUID()
    /// The run that is still going, or nil. A job that is no longer this run touches nothing.
    private var current: UUID?
    /// Set when a connected chat asked for this run: true while the unlock it was asked under is still open.
    private var chat: (() -> Bool)?
    private var remote: Bool { chat != nil }
    /// The language this Mac is used in. Replaced only in tests.
    static var language: () -> String? = { Locale.preferredLanguages.first }
    private var job: Task<Void, Never>?
    /// The step that was last attempted, counted from 1. Zero until something is pressed or typed.
    private var begun = 0
    private var approval: CheckedContinuation<Bool, Never>?
    private var panel: NSPanel?

    /// Tries a chain for this request. `otherwise` runs when chains are off, cannot
    /// start here or no chain fits, so the request still gets the screen route.
    /// A chat's run always comes with `chat`, which is asked again right before every press.
    func local(_ app: InstalledApp, goal: String, chat: (() -> Bool)? = nil, otherwise: @escaping () -> Void) {
        guard Self.enabled, !working, !ScreenTask.shared.working, !Palette.shared.model.busy,
              Palette.shared.model.window?.attachedSheet == nil, !OfficeStudio.shared.busy, !FloatingAssistant.shared.isVisible,
              ScreenPolicy.task(goal) != nil, !ScreenPolicy.protected(app.id), AppNavigator.available(chat != nil),
              AXIsProcessTrusted() else { otherwise(); return }
        self.chat = chat
        let id = UUID()
        run = id
        current = id
        ending = nil
        working = true
        review = false
        steps = []
        done = 0
        begun = 0
        title = app.name + (remote ? "  ·  Connected chat" : "  ·  Commands")
        detail = "Reading \(app.name)’s commands…"
        show()
        job = Task {
            do {
                let found = try await plan(app, goal: goal, id: id)
                try still(id)
                guard let found else {
                    current = nil
                    working = false
                    job = nil
                    panel?.orderOut(nil)
                    otherwise()
                    return
                }
                try await run(found, app: app, id: id)
                finish(id, "Done. Check \(app.name) for the result.", .completed)
            } catch is CancellationError {
                finish(id, begun == 0 ? "Stopped. Nothing was pressed or typed." : "Stopped at step \(begun). What was already pressed or typed stays as it is.", .cancelled)
            }
            catch { finish(id, error.localizedDescription, .failed) }
        }
    }

    /// Checked after every pause. Stop may have been pressed, and another run may have started since.
    private func still(_ id: UUID) throws {
        try Task.checkCancellation()
        guard current == id else { throw CancellationError() }
    }

    /// Checked right before anything is pressed or typed, and after every pause that comes before it.
    /// A chain asked for at this Mac has no unlock to check.
    private func clear(_ id: UUID) throws {
        try still(id)
        if let chat, !chat() { throw AppFailure.locked }
    }

    /// A chain with what was in front when its steps were worked out.
    private struct Plan {
        let chain: CommandChain
        let window: WindowRef
        /// The window's title and its named buttons, read together.
        let title: String
        let buttons: [String: AXUIElement]
    }

    private func plan(_ app: InstalledApp, goal: String, id: UUID) async throws -> Plan? {
        try clear(id)
        _ = try await AppNavigator.perform(app, actionID: nil, remote: remote)
        try still(id)
        var window: WindowRef?
        for _ in 0..<30 where window == nil {
            window = try? ScreenScanner.focused(app, remote: remote)
            if window == nil {
                try await Task.sleep(for: .milliseconds(100))
                try still(id)
            }
        }
        guard let window, let live = app.running else { return nil }
        let scanned = await CommandScanner.index(app, live: live)
        // Stop may be pressed while the app is read. Then nothing follows, not even the screen route.
        try still(id)
        guard let index = scanned else { return nil }
        let title = window.window.title ?? ""
        let found = CommandScanner.buttons(window.window)
        let buttons = found.map(\.command)
        let names = app.names
        detail = "Working out the steps…"
        let chain = await Task.detached { () -> CommandChain? in
            let onDevice = ModelProvider.onDevice
            return CommandPlan.plan(goal, appNames: names, index: index, buttons: buttons, onDevice: onDevice) { prompt in
                try LunaGuide.ask(prompt, minimum: 12, onDevice: onDevice)
            }
        }.value
        try still(id)
        return chain.map { chain in
            Plan(chain: chain, window: window, title: title,
                 buttons: Dictionary(found.map { ($0.command.id, $0.node) }, uniquingKeysWith: { first, _ in first }))
        }
    }

    private func run(_ plan: Plan, app: InstalledApp, id: UUID) async throws {
        let chain = plan.chain, original = plan.window
        try clear(id)
        guard !remote || CommandIndex.readable(Self.language()) else { throw ChainFailure.language }
        guard !remote || chain.allowedFromChat else { throw ChainFailure.chat }
        steps = chain.steps.map(\.label)
        place()
        // One menu item that MissionX already treats as plain navigation needs no question
        // at the Mac. A chain a chat asked for always waits for its yes.
        var plain = false
        if !remote, chain.steps.count == 1, case .press(let command) = chain.steps[0], command.kind == .menu {
            plain = ScreenPolicy.automatic(appID: app.id, path: command.path, buttonID: nil)
        }
        if !plain {
            review = true
            detail = chain.steps.count == 1 ? "Allow this step?" : "Allow these \(chain.steps.count) steps, in this order?"
            let allowed = await withCheckedContinuation { approval = $0 }
            review = false
            guard allowed else { throw CancellationError() }
            try still(id)
        }
        for (number, step) in chain.steps.enumerated() {
            try still(id)
            guard AppNavigator.available(remote) else { throw AppFailure.locked }
            try clear(id)
            detail = "Step \(number + 1) of \(chain.steps.count)"
            // The app must still be in front, with the window the steps were worked out for,
            // no dialog and no password box. The person at the Mac sees the window they allow. A
            // chat was only told the steps, so a window that shows something else by now stops its
            // chain before the next step.
            func front() throws -> (NSRunningApplication, WindowRef) {
                guard let live = app.running, let window = try? ScreenScanner.focused(app, remote: remote),
                      CFEqual(window.window, original.window), window.app == original.app,
                      !remote || window.window.title ?? "" == plan.title else { throw ChainFailure.changed }
                return (live, window)
            }
            var (live, window) = try front()
            // An app can take a moment to switch a command on after the step before it ("Zoom In",
            // then "Actual Size"). A later command that is still off is looked for again for a short
            // while. The window is checked again after every pause, so a dialog that is open at a
            // check stops the chain. One that opens and closes between two checks is not seen. The
            // last window check comes before the final menu lookup and the press, with no pause
            // between them.
            if number > 0, case .press(let command) = step, command.kind == .menu {
                let deadline = Date().addingTimeInterval(1.6)
                while AppNavigator.item(live, command.path) == nil, Date() < deadline {
                    try await Task.sleep(for: .milliseconds(200))
                    try clear(id)
                    (live, window) = try front()
                }
            }
            begun = number + 1
            switch step {
            case .press(let command) where command.kind == .menu:
                guard let item = AppNavigator.item(live, command.path) else { throw ChainFailure.unavailable }
                try clear(id)
                guard item.press() else { throw ChainFailure.unavailable }
            case .press(let command):
                let named = CommandScanner.buttons(window.window).filter { $0.command.id == command.id }
                guard named.count == 1 else { throw ChainFailure.unavailable }
                // From a chat, the same name on another button is not the button it was told about.
                if remote {
                    guard let shown = plan.buttons[command.id], CFEqual(shown, named[0].node) else { throw ChainFailure.changed }
                }
                try clear(id)
                guard named[0].node.press() else { throw ChainFailure.unavailable }
            case .type(let text): try await type(text, into: live, id: id)
            case .key(let key): try tap(key.code, in: live, id: id)
            }
            try still(id)
            done = number + 1
            try await Task.sleep(for: .milliseconds(400))
        }
    }

    /// Words go only into a text box that is in front, and never into a password box.
    private func type(_ text: String, into live: NSRunningApplication, id: UUID) async throws {
        let process = AXUIElementCreateApplication(live.processIdentifier)
        AXUIElementSetMessagingTimeout(process, 0.25)
        guard let focus = process.value(kAXFocusedUIElementAttribute), CFGetTypeID(focus) == AXUIElementGetTypeID() else { throw ChainFailure.field }
        let field = focus as! AXUIElement
        guard ["AXTextField", "AXTextArea", "AXComboBox"].contains(field.role ?? ""), field.subrole != kAXSecureTextFieldSubrole else { throw ChainFailure.field }
        // Most text boxes accept the words directly, at the insertion point.
        var settable = DarwinBoolean(false)
        if AXUIElementIsAttributeSettable(field, kAXSelectedTextAttribute as CFString, &settable) == .success, settable.boolValue {
            try clear(id)
            if AXUIElementSetAttributeValue(field, kAXSelectedTextAttribute as CFString, text as CFString) == .success { return }
        }
        // Otherwise the words are sent to this app alone as key presses, a few characters at a time.
        var piece = ""
        func send() throws {
            guard !piece.isEmpty else { return }
            // The same text box must still be in front for every piece.
            guard live.isActive, let now = process.value(kAXFocusedUIElementAttribute), CFGetTypeID(now) == AXUIElementGetTypeID(),
                  CFEqual(now, field), field.subrole != kAXSecureTextFieldSubrole else { throw ChainFailure.changed }
            let units = Array(piece.utf16)
            guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else { throw ChainFailure.unavailable }
            try clear(id)
            for event in [down, up] {
                event.flags = []
                event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                event.postToPid(live.processIdentifier)
            }
            piece = ""
        }
        for character in text {
            if piece.utf16.count + character.utf16.count > 16 {
                try send()
                try await Task.sleep(for: .milliseconds(12))
            }
            piece.append(character)
        }
        try send()
    }

    private func tap(_ code: UInt16, in live: NSRunningApplication, id: UUID) throws {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) else { throw ChainFailure.unavailable }
        try clear(id)
        for event in [down, up] {
            event.flags = []
            event.postToPid(live.processIdentifier)
        }
    }

    private func finish(_ id: UUID, _ text: String, _ how: Ending) {
        guard current == id else { return }
        current = nil
        detail = text
        ending = how
        working = false
        review = false
        job = nil
        guard how != .failed else { return }
        let shown = panel
        Task { [weak self, weak shown] in
            try? await Task.sleep(for: .seconds(3))
            if self?.panel === shown && self?.working == false { shown?.orderOut(nil) }
        }
    }
    func approve() {
        let waiting = approval
        approval = nil
        waiting?.resume(returning: true)
    }
    func stop() {
        job?.cancel()
        let waiting = approval
        approval = nil
        waiting?.resume(returning: false)
        if !working { panel?.orderOut(nil) }
        // While the steps are worked out nothing has been pressed, so nothing is waited for. What
        // still runs in the background finds that its run is over.
        else if steps.isEmpty, let current { finish(current, "Stopped. Nothing was pressed or typed.", .cancelled) }
    }

    private func show() {
        panel?.orderOut(nil)
        let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = .floating
        window.hidesOnDeactivate = false
        window.isMovableByWindowBackground = true
        window.backgroundColor = .clear
        window.isOpaque = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.contentView = NSHostingView(rootView: ChainHUD(model: self))
        panel = window
        place()
        window.orderFrontRegardless()
    }
    /// The panel grows with the number of steps it lists.
    private func place() {
        guard let panel else { return }
        let bounds = NSScreen.main?.visibleFrame ?? .zero
        // Each step is shown in full, on as many lines as it needs. A long list scrolls.
        let rows = steps.reduce(0) { $0 + 12 + 18 * max(1, ($1.count + 43) / 44) }
        let height = min(CGFloat(150 + rows), max(200, bounds.height - 32))
        panel.setFrame(NSRect(x: bounds.maxX - 400, y: bounds.maxY - 16 - height, width: 380, height: height), display: true)
    }
}

private struct ChainHUD: View {
    @ObservedObject var model: ChainRunner
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "list.bullet.rectangle").foregroundStyle(.cyan)
                Text(model.title).font(.headline).lineLimit(1)
                Spacer()
                if model.working && !model.review { ProgressView().controlSize(.small) }
            }
            Text(model.detail).lineLimit(3)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(model.steps.enumerated()), id: \.offset) { number, step in
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: number < model.done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(number < model.done ? .green : .secondary)
                            Text(step).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Button(model.working ? "Stop" : "Dismiss") { model.stop() }
                Spacer()
                if model.review {
                    Button(model.steps.count == 1 ? "Do This Step" : "Do These \(model.steps.count) Steps") { model.approve() }
                        .buttonStyle(.borderedProminent)
                }
            }
        }.padding(16).frame(width: 380).frame(maxHeight: .infinity, alignment: .top)
            .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16))
            .environment(\.colorScheme, .dark)
    }
}

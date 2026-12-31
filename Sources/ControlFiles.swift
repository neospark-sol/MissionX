import AppKit
import ApplicationServices
import Carbon

/// Picks a file that `missionx_find` found in the open panel of the controlled app. The chat gives the
/// result's id, never a path. The path is typed into the panel's own go-to box, and the panel's button
/// is pressed only once the panel itself shows that very file as selected.
@MainActor enum ControlFiles {
    struct Panel {
        let front: ControlEyes.Front
        let dialog: AXUIElement, button: AXUIElement
        let verdict: ControlPolicy.Verdict
        let what: String
        var area: CGRect? { button.frame }
        func same(_ other: Panel) -> Bool { CFEqual(dialog, other.dialog) && verdict == other.verdict && what == other.what }
    }
    private static let browsers: Set<String> = ["AXBrowser", "AXOutline", "AXTable", "AXList", "AXGrid"]
    private static let noPanel = ControlRefusal("No open or attach panel is showing. Open it first, then choose the file.")

    /// Whether an open or save panel is showing. macOS gives its own panels these names.
    static func panel(_ front: ControlEyes.Front) -> Bool {
        (front.dialogs + [front.ref.window]).contains { ["open-panel", "save-panel"].contains($0.identifier) }
    }

    /// Everything inside the panel, breadth first and bounded.
    private static func inside(_ dialog: AXUIElement, limit: Int = 400) -> [AXUIElement] {
        let deadline = Date().addingTimeInterval(1.5)
        var queue = [dialog], next = 0
        while next < queue.count, next < limit, Date() < deadline {
            let node = queue[next]
            next += 1
            if queue.count < limit { queue += node.children.prefix(40) }
        }
        return Array(queue.prefix(limit))
    }
    private static func name(_ button: AXUIElement) -> String { ControlEyes.facts(button)?.label ?? "" }

    /// The open panel in front and what choosing this file in it would mean. Nothing is pressed.
    static func prepare(_ file: URL, look: ControlEyes.Look?, app: InstalledApp) throws -> Panel {
        let front = try look.map { try ControlHands.verify($0, app: app) } ?? ControlEyes.front(app)
        guard let dialog = front.dialog else { throw noPanel }
        let nodes = inside(dialog)
        guard dialog.identifier != "save-panel", !nodes.contains(where: { node in
            guard ControlEyes.fields.contains(node.role ?? "") else { return false }
            return node.identifier == "saveAsNameTextField" || ControlEyes.facts(node)?.names.contains { CommandIndex.plain($0).hasPrefix("save as") } == true
        }) else { throw ControlRefusal("That is a save panel. A file can be chosen only in an open or attach panel.") }
        guard dialog.identifier == "open-panel", nodes.contains(where: { browsers.contains($0.role ?? "") }),
              let button = ControlEyes.element(dialog.value(kAXDefaultButtonAttribute)) ?? nodes.first(where: { $0.role == kAXButtonRole && $0.identifier == "OKButton" })
        else { throw noPanel }
        return Panel(front: front, dialog: dialog, button: button, verdict: ControlPolicy.chooseFile(name(button), family: ControlPolicy.family(app.id)),
                     what: "Choose the file “\(ControlHands.shown(file.lastPathComponent))” with the button “\(ControlHands.shown(name(button)))”")
    }

    private static func wait(_ seconds: Double, _ clear: () throws -> Void, _ done: () -> Bool) async throws -> Bool {
        let end = ContinuousClock.now.advanced(by: .milliseconds(Int(seconds * 1000)))
        while ContinuousClock.now < end {
            try? await Task.sleep(for: .milliseconds(80))
            try clear()
            if done() { return true }
        }
        return false
    }

    /// `file` is asked again right before the button is pressed, so a file that was replaced meanwhile is refused.
    static func perform(_ panel: Panel, app: InstalledApp, file: () throws -> URL, clear: () throws -> Void) async throws -> String {
        if case .refused(let why) = panel.verdict { throw ControlRefusal(why) }
        let path = try file().path, front = panel.front
        // Settled once, so that every key of this step goes to the same panel.
        let keys = ControlHands.recipient(front)
        guard ControlPolicy.typeable(path) else { throw ControlRefusal("That file's name cannot be typed into the panel. Choose it on the Mac.") }
        func focused() -> AXUIElement? { ControlEyes.element(front.process.value(kAXFocusedUIElementAttribute)) }
        /// `last` is for the panel's own button: the go-to box is gone, and no other sheet may have taken the panel's place.
        func inFront(last: Bool = false) -> Bool {
            guard front.ref.app.isActive, let window = ControlEyes.element(front.process.value(kAXFocusedWindowAttribute)) else { return false }
            return CFEqual(window, front.ref.window) || CFEqual(window, panel.dialog) ||
                (window.role == kAXSheetRole && (!last || window.identifier == "open-panel"))
        }
        guard let key = ControlHands.code("g") else { throw ControlRefusal("This Mac's keyboard layout has no such key.") }
        guard try ControlEyes.front(app).same(front) else { throw ControlEyes.changed }
        let before = focused()
        try ControlHands.press(key, [.maskCommand, .maskShift], front: front, to: keys, clear: clear)
        var box: AXUIElement?
        /// Closes the go-to box, and only that. Escape with the box gone would close the panel.
        func stop(_ why: String) -> ControlRefusal {
            if let box, let now = focused(), CFEqual(now, box), inFront() { try? ControlHands.press(CGKeyCode(kVK_Escape), front: front, to: keys, clear: clear) }
            return ControlRefusal(why + " The panel was left open.", pressed: true)
        }
        do {
            _ = try await wait(2, clear) {
                guard let now = focused(), before == nil || !CFEqual(now, before!), let facts = ControlEyes.facts(now), facts.editable, !facts.secure else { return false }
                box = now
                return true
            }
            guard let field = box, inFront() else { throw stop("The panel's go-to box did not open.") }
            try await ControlHands.type(path, into: field, front: front, to: keys, clear: clear)
            // The box completes what is typed, so it must say exactly this path before Return.
            guard try await wait(1, clear, { field.value(kAXValueAttribute) as? String == path }) else { throw stop("The go-to box did not take the file's place.") }
            guard let now = focused(), CFEqual(now, field), inFront() else { throw stop("The go-to box lost the focus.") }
            try ControlHands.press(CGKeyCode(kVK_Return), front: front, to: keys, clear: clear)
            guard try await wait(2.5, clear, { focused().map { !CFEqual($0, field) } ?? true }) else { throw stop("The go-to box did not find the file.") }
            box = nil
            let wanted = try file()
            guard wanted.path == path else { throw stop("The file changed.") }
            guard try await wait(2, clear, { selected(panel.dialog, wanted) }) else { throw stop("The panel did not show that file as selected.") }
            let family = ControlPolicy.family(front.ref.app.bundleIdentifier ?? "")
            guard ControlPolicy.chooseFile(name(panel.button), family: family) == panel.verdict, panel.button.value(kAXEnabledAttribute) as? Bool == true
            else { throw stop("The panel's button changed or is switched off.") }
            guard try file().path == path, selected(panel.dialog, wanted), inFront(last: true) else { throw stop("The panel changed.") }
            try clear()
            AXUIElementSetMessagingTimeout(panel.button, 1)
            switch AXUIElementPerformAction(panel.button, kAXPressAction as CFString) {
            case .success: return ""
            case .cannotComplete: return "The app did not confirm it. Check the new look."
            default: throw stop("The panel did not accept its button.")
            }
        } catch let refusal as ControlRefusal where refusal.pressed { throw refusal }
        catch { throw stop(error.localizedDescription) }
    }

    /// This file is selected in the panel, and no list in it has more than one thing selected.
    private static func selected(_ dialog: AXUIElement, _ file: URL) -> Bool {
        var found = false
        // The sidebar is a list of places with a selection of its own.
        for list in inside(dialog) where browsers.contains(list.role ?? "") && !sidebar(list) {
            let rows = list.value(kAXSelectedRowsAttribute) as? [AXUIElement] ?? list.value(kAXSelectedChildrenAttribute) as? [AXUIElement] ?? []
            // In columns, each folder on the way to the file is selected as well, one in each column.
            guard rows.count <= 1 else { return false }
            if let row = rows.first, shows(row, file) { found = true }
        }
        return found
    }
    private static func sidebar(_ list: AXUIElement) -> Bool {
        [list.identifier, list.value(kAXDescriptionAttribute) as? String].compactMap { $0?.lowercased() }.contains { $0.contains("sidebar") }
    }
    private static func shows(_ row: AXUIElement, _ file: URL) -> Bool {
        let nodes = inside(row, limit: 30)
        // An address, where the panel gives one, settles it. A name alone is the fallback.
        let addresses = nodes.compactMap { ($0.value(kAXURLAttribute) as? URL) ?? ($0.value(kAXURLAttribute) as? NSURL).map { $0 as URL } }.filter(\.isFileURL)
        if !addresses.isEmpty { return addresses.contains { $0.standardizedFileURL.path == file.standardizedFileURL.path } }
        let names = nodes.flatMap { [$0.value(kAXValueAttribute) as? String, $0.title, $0.value(kAXFilenameAttribute) as? String].compactMap { $0 } }
        return names.contains(file.lastPathComponent) || names.contains(file.deletingPathExtension().lastPathComponent)
    }
}

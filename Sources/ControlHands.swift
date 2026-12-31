import AppKit
import ApplicationServices
import Carbon

/// The only place where App Control presses, types or moves anything. A step is first prepared: every
/// check is made and the policy judges what the Mac itself reports about the target. Only a prepared
/// step can be performed, and `clear` is asked again right before each event.
@MainActor enum ControlHands {
    typealias Facts = ControlEyes.Facts
    fileprivate enum Act {
        case press(AXUIElement), focus(AXUIElement), menu(AXUIElement)
        case mouse(CGPoint, CGMouseButton, clicks: Int64), drag(CGPoint, CGPoint), scroll(CGPoint, dx: Int32, dy: Int32)
        case type(String, AXUIElement?), key(CGKeyCode, CGEventFlags, AXUIElement?)
    }
    /// One checked step. It can be made only here.
    struct Prepared {
        fileprivate let act: Act
        fileprivate let front: ControlEyes.Front
        /// The controls the step lands on, so an approved step can be told from one that lands elsewhere.
        fileprivate let nodes: [AXUIElement]
        let verdict: ControlPolicy.Verdict
        /// The step in plain words, for the person at the Mac.
        let what: String
        /// Where it lands on the screen, which the banner must not cover.
        let area: CGRect?
        /// Each place with nothing Accessibility can name, which is compared by its picture instead.
        let drawn: [CGRect]
        /// A menu was on the screen when this key or text was judged.
        fileprivate let menuShown: Bool
        /// The control whose context or pop-up menu this may open.
        var opens: AXUIElement? { switch act { case .mouse(_, .right, _), .press: return nodes.first; default: return nil } }
        func same(_ other: Prepared) -> Bool {
            what == other.what && verdict == other.verdict && menuShown == other.menuShown && area == other.area && drawn == other.drawn && nodes.count == other.nodes.count && zip(nodes, other.nodes).allSatisfy { CFEqual($0, $1) }
        }
    }

    private static let covered = ControlRefusal("Another window covers that place. Look again, or use a numbered item.")

    // MARK: Checks

    /// The app and window of the look are still exactly what is in front.
    static func verify(_ look: ControlEyes.Look, app: InstalledApp) throws -> ControlEyes.Front {
        let now = try ControlEyes.front(app)
        guard now.same(look.front) else { throw ControlEyes.changed }
        return now
    }

    /// The first window on screen at this point is the run's window or the sheet that belongs to it.
    static func owns(_ point: CGPoint, _ front: ControlEyes.Front) -> Bool {
        let own = Set([front.ref.window, front.dialog].compactMap { $0 }.compactMap { WindowPreview.windowID(of: $0) })
        guard !own.isEmpty, let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        for row in list {
            guard let bounds = row[kCGWindowBounds as String] as? [String: Any], let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.contains(point), (row[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { continue }
            return (row[kCGWindowNumber as String] as? CGWindowID).map(own.contains) == true
        }
        return false
    }

    private struct Place {
        let node: AXUIElement?
        let facts: Facts?
        let point: CGPoint
        let numbered: Bool
        /// The control a real mouse press at the point would reach, when it is not the numbered item itself.
        var under: (node: AXUIElement, facts: Facts)?
        var targets: [ControlStep.Target] { [facts?.target ?? .init(role: "AXUnknown", pressable: false), under?.facts.target].compactMap { $0 } }
        var nodes: [AXUIElement] { [node, under?.node].compactMap { $0 } }
        var area: CGRect { facts?.frame ?? CGRect(x: point.x - 12, y: point.y - 12, width: 24, height: 24) }
        var words: String {
            guard let facts else { return "a place with no readable name" }
            let name = ControlHands.shown(facts.label)
            return (facts.pressable || facts.editable ? "the " : "the plain ") + ControlEyes.roleName(facts) + (name.isEmpty ? " with no readable name" : " “\(name)”")
        }
    }

    /// The nearest control at or above an element that can be pressed or typed into, inside the same window.
    private static func control(at hit: AXUIElement, _ front: ControlEyes.Front) throws -> (AXUIElement, Facts)? {
        if let window = ControlEyes.element(hit.value(kAXWindowAttribute)), !CFEqual(window, front.ref.window),
           front.dialog.map({ CFEqual(window, $0) }) != true { throw covered }
        var node = hit
        for _ in 0..<14 {
            guard let facts = ControlEyes.facts(node) else { return nil }
            if facts.pressable || facts.editable || facts.secure { return (node, facts) }
            guard ![kAXWindowRole, kAXSheetRole, kAXApplicationRole].contains(facts.role), let parent = ControlEyes.element(node.value(kAXParentAttribute)) else { return nil }
            node = parent
        }
        return nil
    }
    private static func hit(_ point: CGPoint, _ front: ControlEyes.Front) -> AXUIElement? {
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(front.process, Float(point.x), Float(point.y), &found) == .success else { return nil }
        return found
    }

    /// Finds what `item` or `spot` names, and checks that it is still what the look showed. `mouse` is
    /// true when a real mouse press will follow, so whatever lies at the point is judged as well.
    private static func place(_ at: ControlRequest.Place, _ look: ControlEyes.Look, _ front: ControlEyes.Front, mouse: Bool) throws -> Place {
        switch at {
        case .item(let number):
            guard look.items.indices.contains(number - 1) else { throw ControlRefusal("There is no item \(number) in that look.") }
            let item = look.items[number - 1]
            guard let facts = ControlEyes.facts(item.node), facts.same(item.facts) else { throw ControlEyes.changed }
            let point = CGPoint(x: facts.frame.midX, y: facts.frame.midY)
            guard facts.enabled else { throw ControlRefusal("That control is switched off right now.") }
            // Words on a page are often part of a link or a row, which is what a press on them reaches.
            if facts.role == kAXStaticTextRole || facts.role == kAXImageRole, let (node, above) = try control(at: item.node, front) {
                return try place(node, above, point, front, mouse: true)
            }
            return try place(item.node, facts, point, front, mouse: mouse)
        case .spot(let x, let y):
            guard look.jpeg != nil else { throw ControlRefusal("There is no picture to give a spot from. Use a numbered item.") }
            guard !front.sheet else { throw ControlRefusal("A dialog is open. Use one of its numbered items.") }
            guard let point = look.point(x, y) else { throw ControlRefusal("That spot is outside the picture.") }
            guard owns(point, front) else { throw covered }
            guard let found = hit(point, front) else { return Place(node: nil, facts: nil, point: point, numbered: false) }
            guard let (node, facts) = try control(at: found, front) else {
                let text = ControlEyes.facts(found).flatMap { $0.label.isEmpty ? nil : $0 }
                return Place(node: text == nil ? nil : found, facts: text, point: point, numbered: false)
            }
            guard facts.enabled else { throw ControlRefusal("That control is switched off right now.") }
            return Place(node: node, facts: facts, point: point, numbered: false)
        }
    }
    private static func place(_ node: AXUIElement, _ facts: Facts, _ point: CGPoint, _ front: ControlEyes.Front, mouse: Bool) throws -> Place {
        var place = Place(node: node, facts: facts, point: point, numbered: true)
        if mouse {
            guard owns(point, front) else { throw covered }
            guard let found = hit(point, front) else { throw ControlEyes.changed }
            if let (under, seen) = try control(at: found, front), !CFEqual(under, node) { place.under = (under, seen) }
        }
        return place
    }

    private static func can(_ node: AXUIElement, _ action: String) -> Bool {
        var names: CFArray?
        return AXUIElementCopyActionNames(node, &names) == .success && (names as? [String])?.contains(action) == true
    }

    // MARK: Words

    /// A name as it is shown to the person at the Mac: one line, no invisible characters, not too long.
    nonisolated static func shown(_ text: String, _ limit: Int = 80) -> String {
        let plain = String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.properties.generalCategory != .format || $0.value == 0x200D }))
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        return plain.count > limit ? plain.prefix(limit) + "…" : plain
    }
    /// Where in the window a place without a name is, so the person at the Mac can find it.
    private static func part(_ point: CGPoint, _ frame: CGRect) -> String {
        let down = (point.y - frame.minY) / frame.height, across = (point.x - frame.minX) / frame.width
        return (down < 0.34 ? "top " : down < 0.67 ? "middle " : "bottom ") + (across < 0.34 ? "left" : across < 0.67 ? "centre" : "right") + " of the window"
    }

    // MARK: Preparing

    /// Makes every check and has the policy judge the step. Nothing is pressed.
    static func prepare(_ request: ControlRequest, look: ControlEyes.Look, app: InstalledApp) throws -> Prepared {
        let front = try verify(look, app: app)
        let focus = ControlEyes.focus(front.process)
        var step = ControlStep(action: request.action, family: ControlPolicy.family(app.id), text: request.text, key: request.key, modifiers: request.held,
                               focus: focus.kind, focused: focus.facts?.target, panel: ControlFiles.panel(front),
                               menuShown: [.type, .key].contains(request.action) && !ControlEyes.menuWindows(front).isEmpty)
        func done(_ act: Act, _ what: String, _ places: [Place] = [], nodes: [AXUIElement] = []) -> Prepared {
            Prepared(act: act, front: front, nodes: places.flatMap(\.nodes) + nodes, verdict: ControlPolicy.classify(step), what: what,
                     area: places.first?.area, drawn: places.filter { $0.facts == nil }.map(\.area), menuShown: step.menuShown)
        }
        func named(_ place: Place) -> String { place.words + (place.facts == nil ? " in the " + part(place.point, front.frame) : "") }
        switch request.action {
        case .click, .doubleClick, .rightClick:
            guard let at = request.at else { throw ControlRefusal(ControlRequest.invalid) }
            let action = request.action
            var place = try place(at, look, front, mouse: false)
            var act: Act?
            if place.numbered, let node = place.node, let facts = place.facts, !facts.secure {
                if action == .click, facts.editable {
                    var settable = DarwinBoolean(false)
                    if AXUIElementIsAttributeSettable(node, kAXFocusedAttribute as CFString, &settable) == .success, settable.boolValue { act = .focus(node) }
                } else if action == .click, facts.pressable, can(node, kAXPressAction) { act = .press(node) }
                // A real mouse press reaches whatever lies there, so that is judged too.
                if act == nil { place = try self.place(at, look, front, mouse: true) }
            }
            step.targets = place.targets
            step.dialog = ControlEyes.dialog(front)
            let verb = action == .click ? "Click " : action == .doubleClick ? "Double-click " : "Right-click "
            let what = verb + named(place)
            return done(act ?? .mouse(place.point, action == .rightClick ? .right : .left, clicks: action == .doubleClick ? 2 : 1), what, [place])
        case .drag:
            guard let at = request.at, let to = request.to else { throw ControlRefusal(ControlRequest.invalid) }
            let from = try place(at, look, front, mouse: true), end = try place(to, look, front, mouse: true)
            step.targets = from.targets
            step.end = end.targets
            step.dialog = ControlEyes.dialog(front)
            if let one = from.node.flatMap(area), let other = end.node.flatMap(area) { step.oneArea = CFEqual(one, other) }
            return done(.drag(from.point, end.point), "Drag " + named(from) + " to " + named(end), [from, end])
        case .scroll:
            // The middle of the window when no place is named. The wheel reaches what is under the pointer.
            var point = CGPoint(x: front.frame.midX, y: front.frame.midY), places = [Place]()
            if let at = request.at {
                let place = try place(at, look, front, mouse: false)
                point = place.point
                places = [place]
            }
            guard owns(point, front) else { throw covered }
            let lines = Int32(request.amount * 3)
            let act: Act
            switch request.direction {
            case "up": act = .scroll(point, dx: 0, dy: lines)
            case "down": act = .scroll(point, dx: 0, dy: -lines)
            case "left": act = .scroll(point, dx: lines, dy: 0)
            default: act = .scroll(point, dx: -lines, dy: 0)
            }
            return done(act, "Scroll " + request.direction, places)
        case .type:
            let box = focus.facts.flatMap { $0.editable ? " into the " + ControlEyes.roleName($0) + ($0.label.isEmpty ? "" : " “\(shown($0.label))”") : nil } ?? " with no text box in focus"
            return done(.type(request.text, focus.node), "Type “\(shown(request.text))”" + box, nodes: [focus.node].compactMap { $0 })
        case .key:
            guard let code = code(request.key) else { throw ControlRefusal("This Mac's keyboard layout has no such key.") }
            step.dialog = ControlEyes.dialog(front)
            let held = ControlRequest.modifiers.filter(request.held.contains)
            if !request.held.subtracting(["shift"]).isEmpty { step.shortcuts = shortcuts(front.process, key: request.key, code: code, held: request.held) }
            var flags = CGEventFlags()
            for (name, flag) in [("command", CGEventFlags.maskCommand), ("shift", .maskShift), ("option", .maskAlternate), ("control", .maskControl)] where request.held.contains(name) { flags.insert(flag) }
            var what = "Press " + (held + [request.key]).map(\.capitalized).joined(separator: "-")
            if let path = step.shortcuts.first { what += " (" + path.map { shown($0) }.joined(separator: " > ") + ")" }
            else if step.key == "return", let button = step.dialog?.button?.names.first { what += " (button “\(shown(button))”)" }
            else if let facts = focus.facts, facts.pressable, ["space", "return"].contains(step.key) { what += " on the \(ControlEyes.roleName(facts)) “\(shown(facts.label))”" }
            return done(.key(code, flags, focus.node), what, nodes: [focus.node].compactMap { $0 })
        case .menu:
            let (item, path) = try menuItem(front.process, request.menu)
            step.menu = path
            return done(.menu(item), "Choose “" + path.map { shown($0) }.joined(separator: " > ") + "” from the menus", nodes: [item])
        }
    }

    /// The list, table or scroll area an element is in.
    private static func area(_ node: AXUIElement) -> AXUIElement? {
        var now = node
        for _ in 0..<14 {
            guard let parent = ControlEyes.element(now.value(kAXParentAttribute)) else { return nil }
            if [kAXScrollAreaRole, kAXListRole, kAXTableRole, kAXOutlineRole].contains(parent.role ?? "") { return parent }
            now = parent
        }
        return nil
    }

    // MARK: Menus and keys

    private static func bar(_ process: AXUIElement) -> [AXUIElement] {
        ControlEyes.element(process.value(kAXMenuBarAttribute))?.children.filter { $0.role == kAXMenuBarItemRole } ?? []
    }
    private static func entries(_ item: AXUIElement) -> [AXUIElement] {
        item.children.filter { $0.role == kAXMenuRole }.flatMap(\.children).filter { $0.role == kAXMenuItemRole }
    }
    /// The one menu item at this path, with its real titles. The first menu is the Apple menu, which is never searched.
    private static func menuItem(_ process: AXUIElement, _ path: [String]) throws -> (AXUIElement, [String]) {
        let dots = CharacterSet(charactersIn: ".… ")
        func named(_ items: [AXUIElement], _ name: String) throws -> (AXUIElement, String) {
            let wanted = name.trimmingCharacters(in: dots)
            let hits = items.compactMap { item in item.title.map { (item, $0) } }
                .filter { $0.1.trimmingCharacters(in: dots).caseInsensitiveCompare(wanted) == .orderedSame }
            guard hits.count == 1, !wanted.isEmpty else { throw ControlRefusal("The app has no single menu item at that path.") }
            return hits[0]
        }
        var (node, title) = try named(Array(bar(process).dropFirst()), path[0])
        var titles = [title]
        for name in path.dropFirst() {
            (node, title) = try named(entries(node), name)
            titles.append(title)
        }
        guard !node.children.contains(where: { $0.role == kAXMenuRole }) else { throw ControlRefusal("That is a submenu. Name the item inside it as well.") }
        guard node.value(kAXEnabledAttribute) as? Bool == true else { throw ControlRefusal("That menu item is switched off right now.") }
        return (node, titles)
    }

    /// Every menu item that has this shortcut, switched on or not. Empty when none was found in time.
    private static func shortcuts(_ process: AXUIElement, key: String, code: CGKeyCode, held: Set<String>) -> [[String]] {
        let deadline = Date().addingTimeInterval(2)
        var found = [[String]]()
        // The bits an app reports: shift 1, option 2, control 4, and 8 for no Command.
        let wanted = (held.contains("shift") ? 1 : 0) | (held.contains("option") ? 2 : 0) | (held.contains("control") ? 4 : 0) | (held.contains("command") ? 0 : 8)
        func search(_ item: AXUIElement, _ path: [String]) {
            guard path.count <= 5 else { return }
            for entry in entries(item).prefix(200) where Date() < deadline {
                let path = path + [entry.title ?? ""]
                if entry.value(kAXMenuItemCmdModifiersAttribute) as? Int == wanted {
                    let letter = (entry.value(kAXMenuItemCmdCharAttribute) as? String)?.lowercased()
                    let virtual = entry.value(kAXMenuItemCmdVirtualKeyAttribute) as? Int
                    if (letter?.isEmpty == false && letter == key) || virtual == Int(code) { found.append(path) }
                }
                search(entry, path)
            }
        }
        for (index, top) in bar(process).enumerated() { search(top, [index == 0 ? "Apple" : top.title ?? ""]) }
        // Part of the menus is not enough to say what a shortcut does.
        return Date() < deadline ? found : []
    }

    private static let codes: [String: Int] = ["return": kVK_Return, "tab": kVK_Tab, "escape": kVK_Escape, "delete": kVK_Delete, "space": kVK_Space, "up": kVK_UpArrow,
        "down": kVK_DownArrow, "left": kVK_LeftArrow, "right": kVK_RightArrow, "home": kVK_Home, "end": kVK_End, "pageup": kVK_PageUp, "pagedown": kVK_PageDown,
        "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6, "f7": kVK_F7, "f8": kVK_F8, "f9": kVK_F9, "f10": kVK_F10, "f11": kVK_F11, "f12": kVK_F12]
    /// The key that gives this letter in the keyboard layout in use. A fixed table would press another key on, say, a French layout.
    static func code(_ key: String) -> CGKeyCode? {
        if let code = codes[key] { return CGKeyCode(code) }
        guard key.count == 1, let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        return data.withUnsafeBytes { bytes -> CGKeyCode? in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            for code in 0..<UInt16(51) {
                var dead: UInt32 = 0, length = 0, text = [UniChar](repeating: 0, count: 4)
                guard UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &text) == noErr,
                      length == 1, String(utf16CodeUnits: text, count: 1) == key else { continue }
                return code
            }
            return nil
        }
    }

    // MARK: Performing

    /// Carries out one prepared step. The result is a remark for the chat, or empty. `clear` throws once
    /// the run, its unlock or its app is no longer in order.
    static func perform(_ step: Prepared, app: InstalledApp, clear: () throws -> Void) async throws -> String {
        if case .refused(let why) = step.verdict { throw ControlRefusal(why) }
        // Looking up a shortcut takes a moment, and a password box or another window can come in front meanwhile.
        guard try ControlEyes.front(app).same(step.front) else { throw ControlEyes.changed }
        switch step.act {
        case .press(let node), .menu(let node):
            try clear()
            return try told(node, kAXPressAction)
        case .focus(let node):
            try clear()
            guard node.set(kAXFocusedAttribute, true) else { throw ControlRefusal("The app did not accept the click.") }
            return ""
        case .mouse(let point, let button, let clicks):
            let left = button == .left
            for click in 1...clicks {
                try event(at: point, step.front, clear, pressed: click > 1)
                guard let down = CGEvent(mouseEventSource: nil, mouseType: left ? .leftMouseDown : .rightMouseDown, mouseCursorPosition: point, mouseButton: button),
                      let up = CGEvent(mouseEventSource: nil, mouseType: left ? .leftMouseUp : .rightMouseUp, mouseCursorPosition: point, mouseButton: button)
                else { throw ControlRefusal("The Mac could not make the click.", pressed: click > 1) }
                for event in [down, up] {
                    event.flags = []
                    event.setIntegerValueField(.mouseEventClickState, value: click)
                    event.post(tap: .cghidEventTap)
                }
                if click < clicks { try await Task.sleep(for: .milliseconds(60)) }
            }
            guard !left else { return "" }
            // A right-click is a real one: asking a control for its menu through Accessibility often opens nothing.
            for _ in 0..<8 where ControlEyes.menuWindows(step.front).isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
            return ControlEyes.menuWindows(step.front).isEmpty ? "No menu opened. Check the new look." : ""
        case .drag(let from, let to):
            guard owns(to, step.front) else { throw covered }
            try event(at: from, step.front, clear, pressed: false)
            func mouse(_ type: CGEventType, _ point: CGPoint) {
                let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
                event?.flags = []
                event?.setIntegerValueField(.mouseEventClickState, value: 1)
                event?.post(tap: .cghidEventTap)
            }
            mouse(.leftMouseDown, from)
            for part in 1...12 {
                try? await Task.sleep(for: .milliseconds(25))
                do {
                    try clear()
                    guard step.front.ref.app.isActive, owns(to, step.front) else { throw ControlEyes.changed }
                } catch {
                    // The button must come up again. Back where it started, so that nothing is moved.
                    mouse(.leftMouseDragged, from)
                    mouse(.leftMouseUp, from)
                    throw ControlRefusal("The drag was stopped and let go where it began.", pressed: true)
                }
                let share = CGFloat(part) / 12
                mouse(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share))
            }
            mouse(.leftMouseUp, to)
            return ""
        case .scroll(let point, let dx, let dy):
            // The wheel goes to the window under the pointer, so the pointer is taken there first.
            try event(at: point, step.front, clear, pressed: false)
            CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
            try await Task.sleep(for: .milliseconds(40))
            try event(at: point, step.front, clear, pressed: false)
            guard let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0) else { throw ControlRefusal("The Mac could not scroll.") }
            wheel.location = point
            wheel.flags = []
            wheel.post(tap: .cghidEventTap)
            return ""
        case .type(let text, let node):
            // The policy has already refused a password box, so this value may be read.
            let before = node?.value(kAXValueAttribute) as? String
            // Before every piece, because a menu can open while the text is typed.
            try await type(text, into: node, front: step.front, to: recipient(step.front)) {
                try clear()
                try noNewMenu(step)
            }
            guard let node, let before else { return "" }
            // The app takes the keys in its own time.
            for _ in 0..<8 {
                guard node.value(kAXValueAttribute) as? String == before else { return "" }
                try? await Task.sleep(for: .milliseconds(100))
            }
            return node.value(kAXValueAttribute) as? String == before ? "The text did not arrive. Check the new look." : ""
        case .key(let code, let flags, let node):
            try press(code, flags, front: step.front, to: recipient(step.front)) {
                try clear()
                try noNewMenu(step)
                // The key was judged by what had the keyboard then.
                guard same(ControlEyes.element(step.front.process.value(kAXFocusedUIElementAttribute)), node) else { throw ControlEyes.changed }
            }
            return ""
        }
    }

    /// A menu that opened since the step was judged would take its keys.
    private static func noNewMenu(_ step: Prepared) throws {
        guard step.menuShown || ControlEyes.menuWindows(step.front).isEmpty else { throw ControlEyes.changed }
    }
    /// The same element, or none both times.
    private static func same(_ one: AXUIElement?, _ other: AXUIElement?) -> Bool {
        guard let one, let other else { return one == nil && other == nil }
        return CFEqual(one, other)
    }
    /// An Accessibility action. An app that opens a menu or a dialog often does not answer in time, although
    /// it did act, so such an action is never tried again.
    private static func told(_ node: AXUIElement, _ action: String) throws -> String {
        AXUIElementSetMessagingTimeout(node, 1)
        switch AXUIElementPerformAction(node, action as CFString) {
        case .success: return ""
        case .cannotComplete: return "The app did not confirm it. Check the new look."
        default: throw ControlRefusal("The app did not accept that press.")
        }
    }
    /// Right before a mouse event: the run is in order, the window is on top at the point and no button is held.
    private static func event(at point: CGPoint, _ front: ControlEyes.Front, _ clear: () throws -> Void, pressed: Bool) throws {
        do {
            try clear()
            guard front.ref.app.isActive, owns(point, front) else { throw covered }
            guard !CGEventSource.buttonState(.combinedSessionState, button: .left), !CGEventSource.buttonState(.combinedSessionState, button: .right)
            else { throw ControlRefusal("Someone is using the mouse on the Mac. Try again in a moment.") }
        } catch { throw ControlRefusal(error.localizedDescription, pressed: pressed) }
    }

    /// The process that takes the keys. macOS runs the content of an open or save panel in a service of its own, while
    /// Accessibility gives the app's number for it. The service is known by its place in the system folder and by a window
    /// with exactly the frame of the run's dialog. Without a file panel and exactly one such process the keys go to the app.
    static func recipient(_ front: ControlEyes.Front) -> pid_t {
        let app = front.ref.app.processIdentifier, frames = front.dialogs.compactMap(\.frame)
        guard ControlFiles.panel(front), !frames.isEmpty, let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { return app }
        func same(_ a: CGRect, _ b: CGRect) -> Bool {
            abs(a.minX - b.minX) < 1 && abs(a.minY - b.minY) < 1 && abs(a.width - b.width) < 1 && abs(a.height - b.height) < 1
        }
        var found = Set<pid_t>()
        for row in list {
            guard let owner = row[kCGWindowOwnerPID as String] as? pid_t, owner != app, !found.contains(owner),
                  let bounds = row[kCGWindowBounds as String] as? [String: Any], let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frames.contains(where: { same($0, frame) }) else { continue }
            var path = [CChar](repeating: 0, count: 4096)
            guard proc_pidpath(owner, &path, UInt32(path.count)) > 0 else { continue }
            let place = String(cString: path)
            if place.hasPrefix("/System/"), place.contains("/com.apple.appkit.xpc.openAndSavePanelService") { found.insert(owner) }
        }
        return found.count == 1 ? found.first! : app
    }

    /// Key presses for one process alone, a few characters at a time, while the same box keeps the focus. Never through the clipboard.
    static func type(_ text: String, into box: AXUIElement?, front: ControlEyes.Front, to process: pid_t, clear: () throws -> Void) async throws {
        var piece = "", sent = false
        func send() throws {
            guard !piece.isEmpty else { return }
            do {
                try clear()
                let now = ControlEyes.element(front.process.value(kAXFocusedUIElementAttribute))
                guard front.ref.app.isActive, same(now, box) else { throw ControlEyes.changed }
                guard now?.subrole != kAXSecureTextFieldSubrole else { throw ControlEyes.password }
                let units = Array(piece.utf16)
                guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
                      let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else { throw ControlRefusal("The Mac could not type.") }
                for event in [down, up] {
                    event.flags = []
                    event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                    event.postToPid(process)
                }
            } catch { throw ControlRefusal(sent ? "Typing stopped part of the way through. " + error.localizedDescription : error.localizedDescription, pressed: sent) }
            sent = true
            piece = ""
        }
        for character in text {
            if piece.utf16.count + character.utf16.count > 16 {
                try send()
                try? await Task.sleep(for: .milliseconds(12))
            }
            piece.append(character)
        }
        try send()
    }

    /// One key, down and up, for one process alone.
    static func press(_ code: CGKeyCode, _ flags: CGEventFlags = [], front: ControlEyes.Front, to process: pid_t, clear: () throws -> Void) throws {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) else { throw ControlRefusal("The Mac could not press that key.") }
        try clear()
        guard front.ref.app.isActive else { throw ControlEyes.changed }
        for event in [down, up] {
            event.flags = flags
            event.postToPid(process)
        }
    }
}

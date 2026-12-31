import AppKit
import ApplicationServices

/// Reads the front window of the one app a chat controls: a numbered list of what is in it and, when
/// Screen Recording is allowed, a picture of that window alone. It never presses anything.
/// Text in fields is read only here, and never from a password box.
@MainActor enum ControlEyes {
    /// What one control says about itself, read in one go.
    struct Facts {
        var role = "", subrole = ""
        /// The name to show, then every name it has, which is what the policy judges.
        var label = "", names = [String]()
        var value: String?
        var enabled = true, focused = false, secure = false
        /// A password box that shows its text, and has some.
        var revealed = false
        /// Whether a row or cell offers a press of its own. True when that could not be read.
        var acts = true
        var frame = CGRect.zero
        var editable: Bool { ControlEyes.fields.contains(role) }
        var pressable: Bool { ControlEyes.pressables.contains(role) }
        func same(_ other: Facts) -> Bool {
            role == other.role && subrole == other.subrole && names == other.names && frame == other.frame && secure == other.secure
        }
        var target: ControlStep.Target {
            .init(role: role, names: names, secure: secure, pressable: pressable, editable: editable, acts: acts)
        }
    }
    struct Item {
        let node: AXUIElement
        let facts: Facts
        /// A cell of a row that is listed itself. The first to go when the list is too long.
        var spare = false
    }
    /// The window in front, with the sheet or dialog that is open in it.
    struct Front {
        let ref: WindowRef
        let frame: CGRect
        let dialog: AXUIElement?
        /// Every open dialog from the window down to `dialog`. The go-to box of an open panel is one inside another.
        let dialogs: [AXUIElement]
        let process: AXUIElement
        func same(_ other: Front) -> Bool {
            ref.app == other.ref.app && CFEqual(ref.window, other.ref.window) && ref.title == other.ref.title && frame == other.frame &&
                (dialog == nil ? other.dialog == nil : other.dialog.map { CFEqual($0, dialog!) } == true)
        }
        var sheet: Bool { dialog.map { !CFEqual($0, ref.window) } ?? false }
    }
    struct Look {
        let id = UUID().uuidString.lowercased()
        let front: Front
        /// The size of the picture. Positions are given in it even when no picture could be taken.
        let size: CGSize
        let image: NSImage?, jpeg: Data?
        let items: [Item], menus: [String]
        let note: String
        func pixels(_ frame: CGRect) -> CGRect {
            let scale = size.width / front.frame.width
            return CGRect(x: (frame.minX - front.frame.minX) * scale, y: (frame.minY - front.frame.minY) * scale,
                          width: frame.width * scale, height: frame.height * scale)
        }
        func point(_ x: Int, _ y: Int) -> CGPoint? {
            guard x >= 0, y >= 0, CGFloat(x) < size.width, CGFloat(y) < size.height else { return nil }
            return CGPoint(x: front.frame.minX + (CGFloat(x) + 0.5) * front.frame.width / size.width,
                           y: front.frame.minY + (CGFloat(y) + 0.5) * front.frame.height / size.height)
        }
    }

    static let changed = ControlRefusal("The window changed. Look again.")
    static let password = ControlRefusal("A password box is in focus. Finish that on the Mac first.")

    nonisolated private static let kinds: [String: String] = ["AXButton": "button", "AXCheckBox": "checkbox", "AXRadioButton": "radio button", "AXTab": "tab",
        "AXPopUpButton": "pop-up button", "AXMenuButton": "menu button", "AXDisclosureTriangle": "disclosure triangle", "AXLink": "link",
        "AXTextField": "text field", "AXTextArea": "text area", "AXComboBox": "text field", "AXSearchField": "search field", "AXSlider": "slider",
        "AXIncrementor": "stepper", "AXRow": "row", "AXCell": "cell", "AXStaticText": "text", "AXImage": "image", "AXMenuItem": "menu item"]
    nonisolated static let fields: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
    nonisolated static let pressables: Set<String> = ["AXButton", "AXCheckBox", "AXRadioButton", "AXTab", "AXPopUpButton", "AXMenuButton", "AXDisclosureTriangle",
        "AXLink", "AXSlider", "AXIncrementor", "AXRow", "AXCell", "AXMenuItem"]
    nonisolated private static let groups: Set<String> = ["AXWindow", "AXGroup", "AXToolbar", "AXScrollArea", "AXTabGroup", "AXSplitGroup", "AXWebArea", "AXList",
        "AXRadioGroup", "AXLayoutArea", "AXTable", "AXOutline", "AXBrowser", "AXGrid", "AXRow", "AXCell", "AXSheet", "AXDialog", "AXPopover", "AXDrawer",
        "AXHeading", "AXMenu"]
    nonisolated private static let titleBar = [kAXCloseButtonSubrole, kAXMinimizeButtonSubrole, kAXZoomButtonSubrole, kAXFullScreenButtonSubrole]

    nonisolated static func roleName(_ facts: Facts) -> String {
        if facts.secure { return "secure field" }
        if facts.subrole == "AXSearchField" { return "search field" }
        return kinds[facts.role] ?? "area"
    }

    // MARK: The window

    nonisolated static func element(_ value: AnyObject?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    /// The window of this app that a step may act in, or why there is none. Unlike a screen task, an
    /// open sheet or dialog does not stop it. A password box in focus does.
    static func front(_ app: InstalledApp) throws -> Front {
        guard AppNavigator.available(true) else { throw AppFailure.locked }
        guard AXIsProcessTrusted() else { throw AppFailure.accessibility }
        guard let live = app.running, live.isActive else { throw ControlRefusal("\(app.name) is not the app in front. Call missionx_control_start again to bring it forward.") }
        guard MissionControl.root() == nil else { throw ControlRefusal("Leave Mission Control on the Mac first.") }
        let process = AXUIElementCreateApplication(live.processIdentifier)
        AXUIElementSetMessagingTimeout(process, 0.25)
        guard var window = element(process.value(kAXFocusedWindowAttribute)) else { throw ControlRefusal("\(app.name) has no window in front.") }
        // Some apps report the sheet itself as the window in focus.
        for _ in 0..<4 where window.role == kAXSheetRole {
            guard let parent = element(window.value(kAXParentAttribute)) else { throw changed }
            window = parent
        }
        var owner: pid_t = 0
        guard AXUIElementGetPid(window, &owner) == .success, owner == live.processIdentifier, window.role == kAXWindowRole,
              window.value(kAXMinimizedAttribute) as? Bool != true, let frame = window.frame, frame.width > 1, frame.height > 1
        else { throw ControlRefusal("\(app.name) has no window in front.") }
        if focus(process).kind == .secure { throw password }
        var dialog: AXUIElement?, dialogs = [AXUIElement]()
        if ["AXDialog", "AXSystemDialog"].contains(window.subrole ?? "") || window.value(kAXModalAttribute) as? Bool == true {
            dialog = window
            dialogs.append(window)
        }
        var above = window
        for _ in 0..<4 {
            guard let sheet = above.children.first(where: { [kAXSheetRole, "AXDialog"].contains($0.role ?? "") }) else { break }
            dialog = sheet
            dialogs.append(sheet)
            above = sheet
        }
        return Front(ref: WindowRef(app: live, window: window, title: window.title ?? "", size: frame.size), frame: frame, dialog: dialog,
                     dialogs: dialogs, process: process)
    }

    /// The context or pop-up menus this app has open now. Where such a menu hangs in the Accessibility tree differs
    /// from app to app, so the menus are found by their windows on screen and by the usual places. The menus of the
    /// menu bar are left out: those are chosen by path, never from the list. A pop-up button keeps its menu while that is
    /// closed, so without a menu on screen there is none.
    static func openMenus(_ front: Front, _ opened: AXUIElement?) -> [AXUIElement] {
        var found = [AXUIElement]()
        func add(_ start: AXUIElement) {
            var node = start, menu: AXUIElement?
            for _ in 0..<12 {
                let role = node.role ?? ""
                if [kAXMenuBarRole, kAXMenuBarItemRole].contains(role) { return }
                if role == kAXMenuRole { menu = node }
                guard ![kAXWindowRole, kAXApplicationRole].contains(role), let parent = element(node.value(kAXParentAttribute)) else { break }
                node = parent
            }
            if let menu, !found.contains(where: { CFEqual($0, menu) }) { found.append(menu) }
        }
        let boxes = menuWindows(front)
        guard !boxes.isEmpty else { return [] }
        for box in boxes {
            // The first point can be a separator or the edge, so a few are tried.
            for share in [0.5, 0.25, 0.75, 0.1] {
                var hit: AXUIElement?
                guard AXUIElementCopyElementAtPosition(front.process, Float(box.midX), Float(box.minY + box.height * share), &hit) == .success, let hit else { continue }
                let before = found.count
                add(hit)
                if found.count > before { break }
            }
        }
        guard found.isEmpty else { return found }
        for owner in [front.process, opened, element(front.process.value(kAXFocusedUIElementAttribute))].compactMap({ $0 }) {
            for child in owner.children where child.role == kAXMenuRole { add(child) }
        }
        return found
    }
    /// The frames of this app's windows at the level macOS draws open menus on.
    static func menuWindows(_ front: Front) -> [CGRect] {
        let level = Int(CGWindowLevelForKey(.popUpMenuWindow))
        return (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { row in
            guard row[kCGWindowLayer as String] as? Int == level, row[kCGWindowOwnerPID as String] as? pid_t == front.ref.app.processIdentifier,
                  let bounds = row[kCGWindowBounds as String] as? [String: Any] else { return nil }
            return CGRect(dictionaryRepresentation: bounds as CFDictionary)
        }
    }

    /// What has the keyboard. A box that is named as a password counts as one even when it shows its text.
    static func focus(_ process: AXUIElement) -> (node: AXUIElement?, facts: Facts?, kind: ControlStep.Focus) {
        guard let node = element(process.value(kAXFocusedUIElementAttribute)) else { return (nil, nil, .none) }
        guard let facts = facts(node) else { return (node, nil, .unread) }
        if facts.secure { return (node, facts, .secure) }
        if facts.role == "AXSearchField" || facts.subrole == "AXSearchField" { return (node, facts, .searchField) }
        if facts.role == "AXTextArea" { return (node, facts, .textArea) }
        return (node, facts, facts.editable ? .textField : .other)
    }

    /// The button Return would press in the open dialog, and what the dialog says.
    static func dialog(_ front: Front) -> ControlStep.Dialog? {
        guard let dialog = front.dialog else { return nil }
        let button = element(dialog.value(kAXDefaultButtonAttribute)).flatMap { facts($0) }?.target
        var text = words(in: dialog, limit: 160)
        // The dialog's own name is part of what it says.
        for own in [dialog.value(kAXDescriptionAttribute) as? String, dialog.title].compactMap({ $0 })
        where !own.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !text.contains(own) { text.insert(String(own.prefix(1000)), at: 0) }
        return .init(button: button, text: text)
    }

    // MARK: One control

    /// Whether an element gave both its position and its size.
    nonisolated private static func placed(_ position: AnyObject, _ extent: AnyObject) -> Bool {
        guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(extent) == AXValueGetTypeID() else { return false }
        return AXValueGetType(position as! AXValue) == .cgPoint && AXValueGetType(extent as! AXValue) == .cgSize
    }

    /// A frame from the position and size an element gave. Empty when it gave none.
    nonisolated private static func frame(_ position: AnyObject, _ extent: AnyObject) -> CGRect {
        var origin = CGPoint.zero, size = CGSize.zero
        if CFGetTypeID(position) == AXValueGetTypeID() { AXValueGetValue(position as! AXValue, .cgPoint, &origin) }
        if CFGetTypeID(extent) == AXValueGetTypeID() { AXValueGetValue(extent as! AXValue, .cgSize, &size) }
        return CGRect(origin: origin, size: size)
    }

    /// Every attribute but the value is read first, so that the value of a password box is never asked for.
    nonisolated static func facts(_ node: AXUIElement) -> Facts? {
        AXUIElementSetMessagingTimeout(node, 0.25)
        let names = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute, kAXPlaceholderValueAttribute,
                     kAXEnabledAttribute, kAXFocusedAttribute, kAXPositionAttribute, kAXSizeAttribute]
        var read: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(node, names as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &read) == .success,
              let values = read as? [AnyObject], values.count == names.count, let role = values[0] as? String else { return nil }
        var facts = Facts(role: role, subrole: values[1] as? String ?? "")
        facts.enabled = values[6] as? Bool ?? true
        facts.focused = values[7] as? Bool ?? false
        facts.frame = frame(values[8], values[9])
        let said = (2...5).map { (values[$0] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        facts.names = said.filter { !$0.isEmpty }
        // The title of a field is often another element beside it.
        if facts.editable, said[0].isEmpty, said[1].isEmpty, let title = element(node.value(kAXTitleUIElementAttribute)),
           let text = (title.value(kAXValueAttribute) as? String) ?? title.title, !text.isEmpty { facts.names.insert(text, at: 0) }
        facts.secure = facts.subrole == kAXSecureTextFieldSubrole || role == kAXSecureTextFieldSubrole ||
            (facts.editable && facts.names.contains { CommandIndex.plain(ControlPolicy.fold($0)).contains("password") || CommandIndex.plain(ControlPolicy.fold($0)).contains("passcode") })
        if facts.secure, ![role, facts.subrole].contains(kAXSecureTextFieldSubrole) {
            // Only how many characters it holds, never the text. When that cannot be told, it counts as showing.
            facts.revealed = (node.value(kAXNumberOfCharactersAttribute) as? Int).map { $0 > 0 } ?? true
        }
        if !facts.secure {
            let value = node.value(kAXValueAttribute)
            if role == kAXStaticTextRole { facts.names = [value as? String ?? ""].filter { !$0.isEmpty } + facts.names }
            else if facts.editable || role == kAXPopUpButtonRole {
                // What is in a box for a card number or a code stays on the Mac, though the box is not a password box.
                facts.value = ControlPolicy.words(facts.names) == ControlPolicy.never ? nil : value as? String
            }
            else if ["AXCheckBox", "AXRadioButton", "AXTab"].contains(role) { facts.value = (value as? NSNumber).map { $0.intValue == 0 ? "off" : "on" } }
            else if [kAXSliderRole, kAXIncrementorRole].contains(role) { facts.value = (value as? NSNumber).map { "\($0)" } }
        }
        if [kAXRowRole, kAXCellRole].contains(role) { facts.acts = acts(node) }
        // Rows, links and web buttons are named by the words inside them.
        if [kAXRowRole, kAXCellRole].contains(role) || (facts.names.isEmpty && facts.pressable) { facts.names += words(in: node, limit: 60) }
        facts.label = [kAXRowRole, kAXCellRole].contains(role) ? facts.names.joined(separator: ", ") : facts.names.first ?? ""
        return facts
    }

    /// A row or cell acts when it, a row or cell around it, or a plain part of it can be pressed directly.
    nonisolated private static func acts(_ node: AXUIElement) -> Bool {
        func offers(_ element: AXUIElement) -> Bool {
            var names: CFArray?
            guard AXUIElementCopyActionNames(element, &names) == .success, let actions = names as? [String] else { return true }
            return actions.contains(kAXPressAction)
        }
        if offers(node) { return true }
        var above = node
        for _ in 0..<3 {
            guard let parent = element(above.value(kAXParentAttribute)), [kAXRowRole, kAXCellRole].contains(parent.role ?? "") else { break }
            if offers(parent) { return true }
            above = parent
        }
        return node.children.prefix(20).contains { [kAXRowRole, kAXCellRole, kAXGroupRole].contains($0.role ?? "") && offers($0) }
    }

    /// The fixed words shown inside an element: text, and the names of buttons and pictures. Never what a field holds.
    nonisolated static func words(in node: AXUIElement, limit: Int) -> [String] {
        var queue = [node], next = 0, found = [String]()
        while next < queue.count, next < limit {
            let element = queue[next]
            next += 1
            if next > 1 {
                let role = element.role ?? ""
                guard !fields.contains(role) else { continue }
                let text = role == kAXStaticTextRole ? element.value(kAXValueAttribute) as? String ?? element.title
                    : element.title.flatMap { $0.isEmpty ? nil : $0 } ?? element.value(kAXDescriptionAttribute) as? String
                if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !found.contains(text) { found.append(String(text.prefix(1000))) }
            }
            if queue.count < limit { queue.append(contentsOf: element.children.prefix(30)) }
        }
        return found
    }

    // MARK: Looking

    /// What one walk through the window found.
    private struct Scan {
        let items: [Item], menus: [String]
        let complete: Bool, revealed: Bool
        /// The password boxes, which may start to show their text while the picture is taken.
        let boxes: [AXUIElement]
    }

    /// What is inside a container. A long list gives only the rows it shows, so a scrolled list is not read from its top.
    nonisolated private static func inside(_ node: AXUIElement, _ role: String) -> [AXUIElement] {
        var inside = [AXUIElement]()
        if ["AXTable", "AXOutline"].contains(role) { inside = node.value(kAXVisibleRowsAttribute) as? [AXUIElement] ?? [] }
        else if role == "AXList" { inside = node.value(kAXVisibleChildrenAttribute) as? [AXUIElement] ?? [] }
        return inside.isEmpty ? node.children : inside
    }

    /// Finds what is in the window, breadth first and within a time limit. `open` are the menus that are open over it.
    nonisolated private static func walk(_ window: AXUIElement, dialog: AXUIElement?, process: AXUIElement, open: [AXUIElement]) -> Scan {
        let deadline = Date().addingTimeInterval(2.5)
        let bounds = [window.frame, dialog?.frame].compactMap { $0 }
        // An open menu first, then the dialog, then the window.
        var queue: [(node: AXUIElement, row: Bool)] = open.map { ($0, false) }
        if let dialog, !CFEqual(dialog, window) { queue.append((dialog, false)) }
        queue.append((window, false))
        var found = [Item](), next = 0, revealed = false, boxes = [AXUIElement]()
        while next < queue.count, next < 480, Date() < deadline {
            let (node, row) = queue[next]
            next += 1
            guard let facts = facts(node) else { continue }
            if facts.revealed { revealed = true }
            if facts.secure { boxes.append(node) }
            if groups.contains(facts.role), queue.count < 500 {
                queue += inside(node, facts.role).prefix(50).filter { dialog == nil || !CFEqual($0, dialog) }.map { ($0, row || facts.role == kAXRowRole) }
            }
            guard kinds[facts.role] != nil, facts.frame.width > 1, facts.frame.height > 1, !titleBar.contains(facts.subrole) else { continue }
            let centre = CGPoint(x: facts.frame.midX, y: facts.frame.midY)
            guard facts.role == kAXMenuItemRole || bounds.contains(where: { $0.contains(centre) }) else { continue }
            switch facts.role {
            // A separator has no name.
            case kAXMenuItemRole: guard !facts.label.isEmpty, !found.contains(where: { CFEqual($0.node, node) }) else { continue }
            case kAXStaticTextRole: guard !row, !facts.label.isEmpty else { continue }
            case kAXImageRole: guard !row, !facts.label.isEmpty else { continue }
            case kAXRowRole: guard !facts.label.isEmpty else { continue }
            case kAXCellRole where row: guard !facts.label.isEmpty else { continue }
            default: break
            }
            found.append(Item(node: node, facts: facts, spare: row && facts.role == kAXCellRole))
        }
        // A row with one cell says the same thing twice.
        if found.count > ControlPolicy.items || found.filter(\.spare).count <= found.filter({ $0.facts.role == kAXRowRole }).count { found.removeAll(where: \.spare) }
        // An open menu first. Then reading order: down the window in bands of a line's height, then left to right.
        found.sort { a, b in
            let menu = a.facts.role == kAXMenuItemRole
            if menu != (b.facts.role == kAXMenuItemRole) { return menu }
            let one = Int(a.facts.frame.minY / 12), two = Int(b.facts.frame.minY / 12)
            return one != two ? one < two : a.facts.frame.minX < b.facts.frame.minX
        }
        var menus = [String]()
        if let bar = element(process.value(kAXMenuBarAttribute)) {
            menus = bar.children.dropFirst().filter { $0.role == kAXMenuBarItemRole }.compactMap(\.title).filter { !$0.isEmpty }
        }
        return Scan(items: found, menus: menus, complete: next >= queue.count, revealed: revealed, boxes: boxes)
    }

    /// What is inside a control, for the check below. Nil when the app did not answer, which is not the same as nothing inside.
    nonisolated private static func contents(_ node: AXUIElement, _ role: String) -> [AXUIElement]? {
        var names = [kAXChildrenAttribute]
        if ["AXTable", "AXOutline"].contains(role) { names.insert(kAXVisibleRowsAttribute, at: 0) }
        else if role == "AXList" { names.insert(kAXVisibleChildrenAttribute, at: 0) }
        for name in names {
            var raw: AnyObject?
            switch AXUIElementCopyAttributeValue(node, name as CFString, &raw) {
            case .success: if let list = raw as? [AXUIElement], !list.isEmpty { return list }
            case .cannotComplete: return nil
            default: continue
            }
        }
        return []
    }

    /// Whether a password shows its text anywhere in the picture. The walk reads a large window only in part, and only the
    /// containers it knows, so this goes through every control and reads little more than its role. `shows` is nil when it
    /// could not finish or a control did not answer, and then nobody knows. `boxes` are the password boxes it met.
    nonisolated static func showing(_ window: AXUIElement, dialog: AXUIElement?, within seconds: Double) -> (shows: Bool?, boxes: [AXUIElement]) {
        let deadline = Date().addingTimeInterval(seconds), bounds = [window.frame, dialog?.frame].compactMap { $0 }
        guard !bounds.isEmpty else { return (nil, []) }
        let names = [kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute] as CFArray
        var queue = [dialog, window].compactMap { $0 }, next = 0, sure = true, boxes = [AXUIElement]()
        if let dialog, CFEqual(dialog, window) { queue.removeFirst() }
        while next < queue.count {
            guard next < 6000, Date() < deadline else { return (nil, boxes) }
            let node = queue[next]
            next += 1
            AXUIElementSetMessagingTimeout(node, 0.25)
            var read: CFArray?
            let answer = AXUIElementCopyMultipleAttributeValues(node, names, AXCopyMultipleAttributeOptions(rawValue: 0), &read)
            guard answer == .success, let values = read as? [AnyObject], values.count == 3 else {
                // A control that is gone is not in the picture. One that does not answer may be.
                if answer != .invalidUIElement { sure = false }
                continue
            }
            let frame = frame(values[1], values[2])
            // What lies outside the window is not in the picture. A control that gave no position is not known to be outside.
            if placed(values[1], values[2]), !frame.isEmpty, !bounds.contains(where: frame.intersects) { continue }
            // A role that did not come back may be a password box, so nobody knows what this control is.
            guard let role = values[0] as? String else { sure = false; continue }
            if fields.contains(role) {
                guard let facts = facts(node) else { sure = false; continue }
                if facts.revealed { return (true, boxes) }
                if facts.secure { boxes.append(node) }
            } else if let inside = contents(node, role) {
                queue += inside.filter { dialog == nil || !CFEqual($0, dialog) }
            } else { sure = false }
        }
        return (sure ? false : nil, boxes)
    }

    /// One look at the window in front. What it found is kept in memory only, until the next look.
    /// `limit` is when the answer must be on its way, so that a slow window gives its list without a picture.
    static func look(_ app: InstalledApp, opened: AXUIElement? = nil, by limit: Date? = nil) async throws -> Look {
        let front = try front(app)
        let window = front.ref.window, dialog = front.dialog, process = front.process, open = openMenus(front, opened)
        let scan = await Task.detached { walk(window, dialog: dialog, process: process, open: open) }.value
        var image: NSImage?, data: Data?
        // Nil when it is not known.
        var revealed: Bool? = scan.revealed
        var boxes = scan.boxes
        if WindowPreview.authorized, !scan.revealed {
            // A second for the picture is kept back.
            let spare = min(1.5, limit.map { $0.timeIntervalSinceNow - 1 } ?? 1.5)
            if spare < 0.2 { revealed = nil } else {
                let check = await Task.detached { showing(window, dialog: dialog, within: spare) }.value
                revealed = check.shows
                boxes += check.boxes
            }
        }
        if WindowPreview.authorized, revealed == false {
            for side in [1280, 800] as [CGFloat] where data == nil {
                image = await WindowPreview.image(for: front.ref, maxDimension: side, dialogs: true)
                data = image.flatMap { RemoteTools.jpeg($0) }
            }
        }
        // A password can be made to show while the picture is taken, so each box is read again. One that cannot be read
        // counts as showing. More boxes than can be read in time, or an answer that is due first, count as not known.
        if data != nil {
            // Both passes can have met the same box.
            let list = boxes.reduce(into: [AXUIElement]()) { all, box in if !all.contains(where: { CFEqual($0, box) }) { all.append(box) } }
            let hidden: Bool? = list.count > 24 ? nil : await Task.detached(operation: { () -> Bool? in
                for box in list {
                    if let limit, Date() >= limit { return nil }
                    guard facts(box)?.revealed == false else { return false }
                }
                return true
            }).value
            if hidden != true {
                revealed = hidden == false ? true : nil
                image = nil
                data = nil
            }
        }
        // Nothing is sent for a window that moved, changed or came to hold a password box meanwhile.
        guard try Self.front(app).same(front) else { throw changed }
        let scale = min(1, 1280 / max(front.frame.width, front.frame.height))
        let size = data == nil ? CGSize(width: max(1, Int(front.frame.width * scale)), height: max(1, Int(front.frame.height * scale))) : image!.size
        var kept = [Item](), bytes = 0
        for item in scan.items.prefix(ControlPolicy.items) {
            bytes += min(800, item.facts.label.utf8.count) + min(800, item.facts.value?.utf8.count ?? 0) + 110
            guard bytes < 20_000 else { break }
            kept.append(item)
        }
        var notes = [String]()
        if revealed == true { notes.append("A password may be showing in this window, so no picture was sent.") }
        else if revealed == nil { notes.append("MissionX could not check this window for a password on show, so no picture was sent. Use the numbered items.") }
        else if data == nil { notes.append(WindowPreview.authorized ? "No picture could be taken." : "Allow Screen Recording for MissionX on the Mac to get a picture.") }
        if kept.count < scan.items.count || !scan.complete { notes.append("The list is cut short. Scroll or open a smaller part of the window to see more.") }
        if front.sheet { notes.append("A dialog is open and may be missing from the picture. Use its numbered items.") }
        return Look(front: front, size: size, image: data == nil ? nil : image, jpeg: data, items: kept, menus: scan.menus, note: notes.joined(separator: " "))
    }

    /// What the chat is given. A password box is listed by name only.
    static func reply(_ look: Look, app: String) -> [String: Any] {
        func cut(_ text: String) -> String { String(text.prefix(200)) }
        var result: [String: Any] = ["lookId": look.id, "app": app, "title": cut(look.front.ref.title), "width": Int(look.size.width),
                                     "height": Int(look.size.height), "picture": look.jpeg != nil, "dialog": look.front.dialog != nil,
                                     "menus": look.menus.prefix(40).map(cut)]
        if let jpeg = look.jpeg { result["image"] = jpeg.base64EncodedString(); result["mimeType"] = "image/jpeg" }
        result["items"] = look.items.enumerated().map { index, item -> [String: Any] in
            let box = look.pixels(item.facts.frame)
            var row: [String: Any] = ["n": index + 1, "role": roleName(item.facts), "label": cut(item.facts.label), "enabled": item.facts.enabled,
                                      "x": Int(box.minX), "y": Int(box.minY), "w": Int(box.width), "h": Int(box.height)]
            if let value = item.facts.value, !item.facts.secure, !value.isEmpty { row["value"] = cut(value) }
            if item.facts.focused { row["focused"] = true }
            return row
        }
        return result
    }
}

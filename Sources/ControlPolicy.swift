import Foundation

/// One step a chat asks for in the app it controls, as plain values. `ControlHands` fills it from
/// what the Mac itself reports, never from what the chat says a control is.
struct ControlStep {
    enum Action: String { case click, doubleClick = "double_click", rightClick = "right_click", drag, scroll, type, key, menu }
    /// `unread` is something that has the keyboard but does not say what it is.
    enum Focus { case none, textArea, textField, searchField, secure, unread, other }
    enum Family { case mail, messages, browser, files, other }
    struct Target: Equatable {
        var role = "AXButton"
        /// Every name the control has: title, description, help and the words inside it.
        var names = [String]()
        var secure = false, pressable = true, editable = false
        /// For a row or cell: it offers a press of its own, so it acts like a button. True unless the Mac said otherwise.
        var acts = true
    }
    /// An open sheet or dialog: the button Return would press, and the words it shows.
    struct Dialog {
        var button: Target?
        var text = [String]()
    }
    var action: Action
    var family = Family.other
    /// The control that was named and, for a real mouse press, whatever lies at that point as well.
    var targets = [Target]()
    /// Where a drag ends, and whether both ends are in one list, table or scroll area.
    var end = [Target](), oneArea = false
    var text = ""
    var key = "", modifiers = Set<String>()
    /// The app's own menu items that this key and its modifiers press.
    var shortcuts = [[String]]()
    var menu = [String]()
    var focus = Focus.none
    var focused: Target?
    var dialog: Dialog?
    /// An open or save panel is showing.
    var panel = false
    /// For a key or text: a menu is open on the screen, and it would take them.
    var menuShown = false
}

/// Decides what a chat may do in an app it controls: at once, after Press once at the Mac, or never.
/// Pure: nothing here reads a setting or touches the screen.
enum ControlPolicy {
    static let steps = 60, typed = 2000, items = 250
    static let approvalLifetime: TimeInterval = 120

    enum Verdict: Equatable {
        case routine, risky(String), refused(String)
        private var rank: Int { switch self { case .routine: return 0; case .risky: return 1; case .refused: return 2 } }
        /// The first of the strictest. Nothing to judge is never routine.
        static func strictest(_ all: [Verdict]) -> Verdict {
            guard var worst = all.first else { return ControlPolicy.unread }
            for next in all where next.rank > worst.rank { worst = next }
            return worst
        }
    }
    static let unread = Verdict.risky("MissionX cannot read what this does.")
    static let secure = Verdict.refused("That is a password box. Finish that on the Mac.")
    static let never = Verdict.refused("Payments, passwords and sign-in are never done from a chat. Do that step on the Mac.")
    private static let unknown = Verdict.refused("MissionX cannot read what has the keyboard. Click a text box first.")
    private static let menuOpen = Verdict.refused("A menu is open. Choose an item by its number, or press Escape to close it.")
    private static let apple = Verdict.refused("The Apple menu is never used from a chat.")

    // MARK: Apps

    /// Parts of a bundle id, in lowercase.
    private static let blockedParts = [
        // Terminals and shells
        "com.apple.terminal", "iterm", "warp", "kitty", "wezterm", "alacritty", "ghostty", "hyper", "tabby",
        // Script runners, and launchers that run scripts
        "com.apple.scripteditor", "com.apple.automator", "com.apple.shortcuts", "raycast", "alfred", "keyboardmaestro", "hammerspoon",
        "bettertouchtool",
        // Code editors with a terminal inside
        "com.microsoft.vscode", "vscodium", "visualstudio", "cursor", "com.todesktop.230313mzl4w4u92", "windsurf", "com.apple.dt.",
        "com.jetbrains", "com.google.android.studio", "dev.zed", "com.sublimetext", "emacs", "macvim", "com.panic.nova",
        // Apps in which another AI agent acts
        "com.anthropic", "com.openai",
        // Other computers, whose windows hold apps this list cannot see
        "screensharing", "teamviewer", "anydesk", "parallels", "vmware", "utmapp", "virtualbox", "com.microsoft.rdc", "rustdesk",
        "realvnc", "splashtop", "citrix",
        "com.apple.installer"]
    static func blocked(_ bundleID: String, own: String = Bundle.main.bundleIdentifier ?? "") -> Bool {
        let id = bundleID.lowercased(), own = own.lowercased()
        return id.isEmpty || ScreenPolicy.protected(id) || blockedParts.contains { id.contains($0) } ||
            id.hasPrefix("au.com.neospark.missionx") || id.hasPrefix("org.missionx") || (!own.isEmpty && id.hasPrefix(own))
    }

    private static let families: [(ControlStep.Family, [String])] = [
        (.files, ["com.apple.finder"]),
        (.mail, ["com.apple.mail", "outlook", "com.readdle.", "superhuman", "airmail", "thunderbird", "mailmate", "mimestream", "protonmail",
                 "gmail", "canarymail"]),
        (.messages, ["mobilesms", "com.apple.ichat", "com.microsoft.teams", "slack", "whatsapp", "telegram", "whispersystems", "discord",
                     "facebook", "messenger", "zoom.xos", "skype", "webex", "viber", "wechat", "jp.naver.line", "mattermost",
                     "rocket.chat", "element", "beeper"]),
        (.browser, ["com.apple.safari", "com.google.chrome", "chromium", "firefox", "mozilla", "edgemac", "brave", "opera", "vivaldi",
                    "thebrowser", "duckduckgo", "kagi", "zen-browser", "webkit"])]
    static func family(_ bundleID: String) -> ControlStep.Family {
        let id = bundleID.lowercased()
        return families.first { $0.1.contains { id.contains($0) } }?.0 ?? .other
    }

    // MARK: Words

    /// Look-alike forms are folded and invisible characters dropped, so a name cannot hide a word.
    static func fold(_ name: String) -> String {
        var visible = String.UnicodeScalarView()
        for scalar in name.precomposedStringWithCompatibilityMapping.unicodeScalars where scalar.properties.generalCategory != .format {
            visible.append(scalar)
        }
        return String(visible).folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
    /// The name as it is, and with "PayNow" read as two words.
    private static func forms(_ name: String) -> [String] {
        let text = fold(name)
        let split = text.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
        return split == text ? [text] : [text, split]
    }
    /// The word lists are English, so a name in another script is one MissionX cannot read.
    static func readable(_ name: String) -> Bool {
        let text = fold(name)
        return !CommandIndex.plain(text).isEmpty && text.unicodeScalars.allSatisfy { !$0.properties.isAlphabetic || $0.isASCII }
    }

    private struct Words {
        var exact = Set<String>(), starts = [String](), phrases = [String]()
        func found(in name: String) -> Bool {
            ControlPolicy.forms(name).contains { form in
                let words = CommandIndex.words(form), line = " " + words.joined(separator: " ") + " "
                return words.contains { word in exact.contains(word) || starts.contains { word.hasPrefix($0) } } ||
                    phrases.contains { line.contains(" " + $0 + " ") }
            }
        }
    }
    private static let refusedWords = Words(
        exact: ["pay", "pays", "paying", "paid", "paypal", "buy", "buys", "buying", "wire", "wires", "wiring", "login", "logins", "logon",
                "signin", "cvv", "cvc", "2fa"],
        starts: ["payment", "purchas", "checkout", "subscri", "donat", "transfer", "password", "passcode", "passkey", "passphrase",
                 "authoriz", "authoris"],
        phrases: ["order now", "place order", "place your order", "check out", "sign in", "log in", "log on", "two factor",
                  "verification code", "security code", "card number"])
    private static let riskyWords = Words(
        exact: ["call", "calls", "calling", "join", "joins", "joining"],
        starts: ["reply", "repli", "forward", "confirm", "agree", "allow", "grant", "approv", "install", "updat", "upgrad", "eras", "reset",
                 "format", "discard", "overwrit", "replac", "merg", "publish", "upload", "invit", "unsubscri"],
        phrases: ["move to bin", "move to trash", "don t save", "dont save"])

    /// The names of one control, or the titles of one menu path.
    static func words(_ names: [String]) -> Verdict {
        let names = names.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if names.contains(where: refusedWords.found) { return never }
        guard !names.isEmpty, names.allSatisfy(readable) else { return unread }
        if CommandIndex.blockedFromChat(names.flatMap(forms)) || names.contains(where: riskyWords.found) { return .risky(reason(names)) }
        // What was last copied may be a password, and the chat would see it once it is on screen.
        if names.contains(where: { CommandIndex.words(fold($0)).first == "paste" }) {
            return .risky("This puts in whatever was last copied on this Mac.")
        }
        return .routine
    }
    private static func reason(_ names: [String]) -> String {
        let text = " " + names.flatMap(forms).map(CommandIndex.plain).joined(separator: " ") + " "
        func any(_ parts: [String]) -> Bool { parts.contains { text.contains($0) } }
        if any(["send", "repl", "forward", "post", "publish", "shar", "submit", "upload", "invit"]) { return "This can send or share something." }
        if any(["delet", "eras", "trash", " bin ", "remov", "clear", "empty", "discard", " save ", "overwrit"]) { return "This can delete or lose something." }
        if any(["clos", "quit", "restart", "shut"]) { return "This can close something." }
        if any(["install", "updat", "upgrad"]) { return "This can change what is installed." }
        if any([" call", " join"]) { return "This can start a call." }
        return "This can be hard to undo."
    }

    // MARK: Steps

    /// Text a chat may type: within the limit, with nothing that acts as a key or reorders what is shown.
    static func typeable(_ text: String) -> Bool {
        (1...typed).contains(text.count) && !text.unicodeScalars.contains { scalar in
            [.control, .lineSeparator, .paragraphSeparator].contains(scalar.properties.generalCategory) ||
                (0x202A...0x202E).contains(scalar.value) || (0x2066...0x2069).contains(scalar.value)
        }
    }

    static func classify(_ step: ControlStep) -> Verdict {
        let verdict = judge(step)
        guard step.panel, !leaves(step) else { return verdict }
        return .strictest([verdict, .risky("This works in a file panel. It can pick or save a file.")])
    }
    /// The steps that pick nothing in a file panel: scrolling, Escape and its Cancel button.
    private static func leaves(_ step: ControlStep) -> Bool {
        switch step.action {
        case .scroll: return true
        case .key: return step.key == "escape" && step.modifiers.isEmpty
        case .click: return !step.targets.isEmpty && step.targets.allSatisfy { $0.role == "AXButton" && $0.pressable && !$0.names.isEmpty && $0.names.allSatisfy { $0 == "Cancel" } }
        default: return false
        }
    }
    private static func judge(_ step: ControlStep) -> Verdict {
        guard step.focus != .secure, step.focused?.secure != true else { return secure }
        guard !(step.targets + step.end).contains(where: \.secure) else { return secure }
        guard !menuTakes(step) else { return menuOpen }
        let editable = [.textArea, .textField, .searchField].contains(step.focus)
        switch step.action {
        case .scroll: return .routine
        case .rightClick:
            // It only opens a menu, and the item chosen there is judged on its own.
            if step.targets.contains(where: { words($0.names) == never }) { return never }
            // A place with no control says nothing about what its menu would be for.
            return step.targets.isEmpty || step.targets.contains { !$0.pressable && !$0.editable && $0.names.isEmpty } ? unread : .routine
        case .click: return .strictest(step.targets.map { press($0, step) })
        case .doubleClick:
            let verdict = Verdict.strictest(step.targets.map { press($0, step) })
            return verdict == .routine && step.family == .files ? opens : verdict
        case .drag:
            let verdict = Verdict.strictest((step.targets + step.end).map { $0.editable ? words($0.names) : press($0, step) })
            guard verdict == .routine else { return verdict }
            guard !step.end.isEmpty, step.oneArea, step.family != .files else { return .risky("This can move something.") }
            return .routine
        case .type:
            guard typeable(step.text) else { return .refused("Type 1 to \(typed) characters of plain text on one line.") }
            guard step.focused.map({ words($0.names) }) != never else { return never }
            guard step.focus != .unread else { return unknown }
            return editable ? .routine : .risky("No text box is in focus, so this could press something.")
        case .menu: return chosen(step.menu, step)
        case .key: return key(step, editable: editable)
        }
    }

    private static let menuRoles: Set<String> = ["AXMenuItem", "AXMenuBarItem", "AXMenu", "AXMenuBar"]
    /// Text or a key that an open menu would take, and that could choose the item it is on. The plain move keys choose nothing.
    private static func menuTakes(_ step: ControlStep) -> Bool {
        guard step.menuShown || step.focused.map({ menuRoles.contains($0.role) }) == true else { return false }
        return step.action == .type || (step.action == .key && !(moves.contains(step.key) && step.modifiers.isEmpty))
    }

    private static let opens = Verdict.risky("This can open a file or start an app.")
    /// A menu path. In Finder, Open can start anything that is on the disk.
    private static func chosen(_ path: [String], _ step: ControlStep) -> Verdict {
        guard path.first.map(fold)?.lowercased() != "apple" else { return apple }
        let verdict = words(path)
        return verdict == .routine && step.family == .files && path.last.map({ CommandIndex.words(fold($0)).first }) == "open" ? opens : verdict
    }

    /// Names that say yes without saying to what. In a dialog, its own words decide.
    private static let general: Set<String> = ["ok", "okay", "yes", "continue", "proceed", "next", "done", "sure"]
    /// Names that only leave a dialog.
    private static let leaving: Set<String> = ["cancel", "close", "no", "not now", "later", "dismiss", "back", "don t allow", "dont allow"]
    private static func press(_ target: ControlStep.Target, _ step: ControlStep) -> Verdict {
        let named = words(target.names)
        if content(target, step) {
            // One class lighter: a refused word waits, a risky one does not. A name that cannot be read still waits.
            if named == never { return .risky("This row mentions a payment, a password or sign-in.") }
            return named == unread ? unread : .routine
        }
        if named == never { return never }
        if target.editable { return .routine }
        guard target.pressable else { return unread }
        if target.role == "AXMenuItem" { return chosen(target.names, step) }
        guard let dialog = step.dialog else { return named }
        let names = target.names.map { CommandIndex.plain(fold($0)) }, said = words(dialog.text)
        if names.contains(where: general.contains) { return .strictest([named, said]) }
        // In a dialog about a payment or a password, any other button can be the yes as well.
        guard target.role == "AXButton", said == never, names.isEmpty || !names.allSatisfy(leaving.contains) else { return named }
        // Without a default button that can be read, this one may be it.
        guard let main = dialog.button, main != target else { return never }
        return .strictest([named, .risky("This dialog mentions a payment, a password or sign-in.")])
    }

    /// A row or cell that is clicked holds content, such as the subject of a mail, and is not a command.
    /// One that offers a press of its own can be a command, such as Sign Out in a list of settings, so it is judged like any control.
    /// In a browser the page decides what a row does, and in Finder a row can be an app, so there it is judged like any control.
    private static func content(_ target: ControlStep.Target, _ step: ControlStep) -> Bool {
        !target.acts && ["AXRow", "AXCell"].contains(target.role) && [.click, .doubleClick].contains(step.action) && ![.browser, .files].contains(step.family)
    }

    private static let moves: Set<String> = ["tab", "escape", "up", "down", "left", "right", "home", "end", "pageup", "pagedown"]
    private static func key(_ step: ControlStep, editable: Bool) -> Verdict {
        if step.focused.map({ words($0.names) }) == never, !moves.contains(step.key) { return never }
        if step.focus == .unread, !moves.contains(step.key) { return unknown }
        if !step.modifiers.subtracting(["shift"]).isEmpty {
            guard !step.shortcuts.isEmpty else { return .risky("MissionX cannot tell what this shortcut does.") }
            return .strictest(step.shortcuts.map { chosen($0, step) })
        }
        switch step.key {
        case _ where moves.contains(step.key): return .routine
        case "return", "enter":
            // With a dialog open, Return presses its default button, whatever has the focus.
            if let button = step.dialog?.button { return press(button, step) }
            // Return presses a button that cannot be read, in a dialog about a payment or a password.
            if let dialog = step.dialog, words(dialog.text) == never { return never }
            if step.focus == .searchField || (step.focus == .textArea && step.family == .other) { return .routine }
            return .risky("Return can send or confirm something.")
        case "space":
            if editable { return .routine }
            return step.focused.map { press($0, step) } ?? unread
        case "delete": return editable ? .routine : .risky("This can delete something.")
        case let one where one.count == 1:
            return editable ? .routine : .risky("No text box is in focus, so this key could be a shortcut.")
        default: return .risky("MissionX cannot tell what this key does here.")
        }
    }

    /// The buttons that finish choosing a file.
    private static let choosing: Set<String> = ["open", "choose", "attach", "choose file", "insert", "add", "import", "select", "upload"]
    /// Pressing the button of an open panel once the file is selected. A web page can send a file on
    /// its way the moment it is chosen, so in a browser this waits for approval.
    static func chooseFile(_ button: String, family: ControlStep.Family) -> Verdict {
        let name = CommandIndex.plain(fold(button))
        guard choosing.contains(name) else { return .refused("The button of that panel does not choose a file. Nothing was chosen.") }
        if family == .browser || name == "upload" { return .risky("This can send the file to a website.") }
        return .routine
    }
}

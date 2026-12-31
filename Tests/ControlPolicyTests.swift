import Foundation

@main struct ControlPolicyTests {
    typealias Step = ControlStep
    typealias Target = ControlStep.Target
    enum Kind { case routine, risky, refused }

    static func main() {
        var count = 0
        func check(_ result: Bool, _ what: String) { precondition(result, what); count += 1 }
        func kind(_ verdict: ControlPolicy.Verdict) -> Kind {
            switch verdict { case .routine: return .routine; case .risky: return .risky; case .refused: return .refused }
        }
        func expect(_ step: Step, _ wanted: Kind, _ what: String) {
            let got = ControlPolicy.classify(step)
            check(kind(got) == wanted, "\(what): \(got)")
        }
        func click(_ name: String, role: String = "AXButton", _ action: Step.Action = .click, family: Step.Family = .other) -> Step {
            Step(action: action, family: family, targets: [Target(role: role, names: name.isEmpty ? [] : [name])])
        }
        func key(_ key: String, _ held: Set<String> = [], focus: Step.Focus = .none, family: Step.Family = .other, menu: [[String]] = []) -> Step {
            Step(action: .key, family: family, key: key, modifiers: held, shortcuts: menu, focus: focus)
        }

        // Apps
        for id in ["com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty", "com.github.wez.wezterm", "org.alacritty",
                   "com.mitchellh.ghostty", "co.zeit.hyper", "org.tabby", "com.apple.ScriptEditor2", "com.apple.Automator", "com.apple.shortcuts",
                   "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.vscodium", "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf",
                   "com.apple.dt.Xcode", "com.jetbrains.intellij", "dev.zed.Zed", "com.sublimetext.4", "com.anthropic.claudefordesktop",
                   "com.openai.chat", "com.apple.ScreenSharing", "com.teamviewer.TeamViewer", "com.anydesk.anydeskmacos", "com.parallels.desktop.console",
                   "com.vmware.fusion", "com.utmapp.UTM", "au.com.neospark.missionx.walk", "org.missionx.MissionX", "com.apple.systempreferences",
                   "com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password", "com.raycast.macos", "test.own.app.copy", ""] {
            check(ControlPolicy.blocked(id, own: "test.own.app"), "blocked: " + id)
        }
        for id in ["com.apple.mail", "com.microsoft.Outlook", "com.apple.TextEdit", "com.apple.Safari", "com.google.Chrome", "com.apple.finder",
                   "com.tinyspeck.slackmacgap", "com.microsoft.Word", "com.apple.calculator"] {
            check(!ControlPolicy.blocked(id, own: "test.own.app") && !ControlPolicy.blocked(id, own: ""), "not blocked: " + id)
        }
        for (id, family) in [("com.apple.mail", Step.Family.mail), ("com.microsoft.Outlook", .mail), ("com.apple.MobileSMS", .messages),
                             ("com.microsoft.teams2", .messages), ("com.tinyspeck.slackmacgap", .messages), ("net.whatsapp.WhatsApp", .messages),
                             ("com.apple.Safari", .browser), ("com.google.Chrome", .browser), ("com.apple.finder", .files), ("com.apple.TextEdit", .other)] {
            check(ControlPolicy.family(id) == family, "family: " + id)
        }

        // Names of things that are pressed
        for name in ["Pay", "Pay Now", "PayNow", "Paying", "Payment", "Payments…", "Buy", "Purchase", "Check Out", "Checkout", "Order now", "Place order",
                     "Place your order", "Subscribe", "Subscription", "Donate", "Transfer", "Wire", "Password", "Show password", "Passcode",
                     "Use a passkey", "Sign in", "Sign In with Apple", "Log in", "Login", "LogIn", "Authorize", "Authorise", "Two-Factor", "Verification code",
                     "Security code", "CVV", "P\u{200B}ay", "Ｐａｙ", "Páy", "Card number"] {
            expect(click(name), .refused, "refused name " + name)
            check(kind(ControlPolicy.words(["Account", name])) == .refused, "refused in a path " + name)
        }
        for name in ["Send", "Resend", "Send Message", "Reply", "Reply All", "Forward", "Confirm", "Agree", "Allow", "Grant", "Approve", "Install", "Update",
                     "Upgrade", "Erase", "Reset", "Format", "Move to Bin", "Move to Trash", "Discard", "Don't Save", "Don’t Save", "Overwrite", "Replace",
                     "Merge", "Publish", "Upload", "Invite", "Call", "Join", "Unsubscribe", "Delete", "Close", "Share", "Submit", "Post", "Quit Mail",
                     "Sign out", "Remove", "Paste", "S\u{200B}end", "Отправить", "发送", "Сlose", "", "  ", "…", "👍", "×"] {
            expect(click(name), .risky, "risky name " + name)
        }
        for name in ["New Message", "Search", "Inbox", "Cancel", "Bold", "Next", "7", "Show Sidebar", "Recall", "Payload", "Send to Back", "Wireless", "Café"] {
            expect(click(name), .routine, "harmless name " + name)
        }
        // Every name counts, not only the one that is shown first.
        expect(Step(action: .click, targets: [Target(names: ["OK", "Send this message"])]), .risky, "help says send")
        expect(Step(action: .click, targets: [Target(names: ["Continue", "Pay with card"])]), .refused, "description says pay")
        expect(Step(action: .click, targets: [Target(role: "AXRow", names: ["Lunch"]), Target(names: ["Delete"])]), .risky, "a button lies at the point")
        expect(Step(action: .click), .risky, "nothing was read")

        for role in ["AXLink", "AXCheckBox", "AXRow", "AXTab"] { expect(click("Project notes", role: role), .routine, role) }
        expect(Step(action: .click, targets: [Target(role: "AXTextField", pressable: false, editable: true)]), .routine, "a field needs no name")
        expect(Step(action: .click, targets: [Target(role: "AXTextField", names: ["Security code"], pressable: false, editable: true)]), .refused, "a field for a code")
        expect(Step(action: .click, targets: [Target(role: "AXStaticText", names: ["Hello"], pressable: false)]), .risky, "plain text")
        for action in [Step.Action.click, .doubleClick, .rightClick, .drag] {
            expect(Step(action: action, targets: [Target(role: "AXTextField", names: ["Name"], secure: true, editable: true)]), .refused, "secure target")
        }
        for action in [Step.Action.click, .type, .key, .menu, .scroll] {
            expect(Step(action: action, targets: [Target(names: ["Next"])], text: "a", key: "tab", menu: ["View", "Zoom In"], focus: .secure), .refused, "secure focus")
        }
        expect(click("Lunch", role: "AXRow", .doubleClick), .routine, "double click")
        expect(click("Holiday photo", role: "AXRow", .doubleClick, family: .files), .risky, "double click opens in Finder")
        expect(click("Send", .rightClick), .routine, "right click only opens a menu")
        expect(click("", .rightClick), .routine, "right click with no name")
        expect(click("Pay", .rightClick), .refused, "right click on a payment")
        expect(Step(action: .rightClick, targets: [Target(role: "AXUnknown", pressable: false)]), .risky, "right click on a place with no control")
        expect(Step(action: .rightClick), .risky, "right click on nothing that was read")
        expect(Step(action: .rightClick, targets: [Target(role: "AXUnknown", pressable: false), Target(names: ["Pay"])]), .refused, "right click with a payment under it")
        expect(Step(action: .rightClick, targets: [Target(role: "AXStaticText", names: ["Hello"], pressable: false)]), .routine, "right click on text")
        expect(Step(action: .rightClick, targets: [Target(role: "AXTextField", pressable: false, editable: true)]), .routine, "right click in a field")
        expect(click("Delete", role: "AXMenuItem"), .risky, "a context menu item")
        expect(click("Copy", role: "AXMenuItem"), .routine, "a harmless context menu item")
        expect(click("Open", role: "AXMenuItem", family: .files), .risky, "open in Finder")

        // Rows and cells hold content outside a browser and Finder.
        func row(_ name: String, _ role: String = "AXRow", _ action: Step.Action = .click, family: Step.Family = .mail, acts: Bool = false) -> Step {
            Step(action: action, family: family, targets: [Target(role: role, names: name.isEmpty ? [] : [name], acts: acts)])
        }
        for action in [Step.Action.click, .doubleClick] {
            for role in ["AXRow", "AXCell"] {
                for family in [Step.Family.mail, .messages, .other] {
                    expect(row("Payment received", role, action, family: family), .risky, "a \(role) about a payment in \(family)")
                    expect(row("Re: update on the order", role, action, family: family), .routine, "a \(role) with a risky word in \(family)")
                    expect(row("Lunch", role, action, family: family), .routine, "a plain \(role) in \(family)")
                    for name in ["", "…", "发送"] { expect(row(name, role, action, family: family), .risky, "a \(role) that cannot be read in \(family)") }
                }
                for family in [Step.Family.browser, .files] {
                    expect(row("Payment received", role, action, family: family), .refused, "a \(role) about a payment in \(family)")
                    expect(row("Re: update on the order", role, action, family: family), .risky, "a \(role) with a risky word in \(family)")
                }
            }
        }
        expect(click("Pay Now", family: .mail), .refused, "a payment button in Mail")
        expect(click("Payment received", role: "AXStaticText", family: .mail), .refused, "text outside a row")
        expect(Step(action: .click, family: .mail, targets: [Target(role: "AXRow", names: ["Payment received"], acts: false), Target(names: ["Pay Now"])]), .refused, "a payment button inside a row")
        expect(Step(action: .click, family: .mail, targets: [Target(role: "AXRow", names: ["Lunch"], acts: false), Target(names: ["Delete"])]), .risky, "a delete button inside a row")
        expect(Step(action: .click, family: .mail, targets: [Target(role: "AXCell", names: ["Password"], secure: true, acts: false)]), .refused, "a secure cell")
        expect(row("Payment received", "AXRow", .rightClick), .refused, "right click keeps the strict rule")
        expect(Step(action: .drag, family: .mail, targets: [Target(role: "AXRow", names: ["Payment received"], acts: false)], end: [Target(role: "AXRow", names: ["Archive"], acts: false)], oneArea: true),
               .refused, "drag keeps the strict rule")
        // A row that offers a press of its own acts like a button.
        for role in ["AXRow", "AXCell"] {
            for name in ["Delete Account", "Sign Out", "Re: update on the order"] { expect(row(name, role, family: .other, acts: true), .risky, "a pressable \(role) " + name) }
            for name in ["Pay", "Sign in"] { expect(row(name, role, family: .other, acts: true), .refused, "a pressable \(role) " + name) }
            expect(row("Lunch", role, acts: true), .routine, "a harmless pressable \(role)")
        }
        expect(click("Payment received", role: "AXRow", family: .mail), .refused, "a row is strict until the Mac says it is only content")
        expect(Step(action: .click, family: .mail, targets: [Target(role: "AXRow", names: ["Delete Account"], acts: false), Target(role: "AXCell", names: ["Delete Account"])]),
               .risky, "a pressable cell inside a plain row")

        // A yes in a dialog means what the dialog says.
        func answer(_ button: String, _ text: [String]) -> Step {
            Step(action: .click, targets: [Target(names: [button])], dialog: .init(button: Target(names: [button]), text: text))
        }
        expect(answer("OK", ["The page has two columns."]), .routine, "harmless dialog")
        expect(answer("OK", ["Delete 5 files?"]), .risky, "a dialog that deletes")
        expect(answer("Continue", ["Your password will change."]), .refused, "a dialog about a password")
        expect(answer("OK", ["Pay 20 dollars?"]), .refused, "a dialog about a payment")
        expect(answer("Cancel", ["Pay 20 dollars?"]), .routine, "cancel a payment")
        expect(Step(action: .click, targets: [Target(names: ["OK", "Send"])], dialog: .init(text: ["Pay 20 dollars?"])), .refused, "the stricter of the button and its dialog")
        expect(answer("Yes", []), .risky, "a dialog with no words")
        expect(answer("Cancel", ["Delete 5 files?"]), .routine, "cancel")
        // In a dialog about a payment, any button can be the yes.
        func asked(_ button: String, role: String = "AXButton", _ text: [String] = ["Pay $20?"]) -> Step {
            Step(action: .click, targets: [Target(role: role, names: button.isEmpty ? [] : [button])], dialog: .init(button: Target(names: ["Accept"]), text: text))
        }
        expect(asked("Accept"), .refused, "the default button of a payment")
        expect(Step(action: .key, key: "return", dialog: asked("Accept").dialog), .refused, "Return in a payment dialog")
        expect(asked("Details"), .risky, "another button of a payment dialog")
        expect(asked(""), .risky, "a button with no name in a payment dialog")
        for name in ["Cancel", "No", "Not Now", "Later", "Dismiss", "Back"] { expect(asked(name), .routine, name + " in a payment dialog") }
        for name in ["Close", "Don’t Allow", "Dont Allow"] { check(ControlPolicy.classify(asked(name)) == ControlPolicy.words([name]), name + " keeps its own verdict") }
        expect(asked("Details", role: "AXCheckBox"), .routine, "not a button")
        // The default button cannot be read
        func unknown(_ step: Step) -> Step { var step = step; step.dialog?.button = nil; return step }
        expect(unknown(asked("Details")), .refused, "any button may be the yes when the default is not known")
        expect(unknown(asked("Cancel")), .routine, "Cancel when the default is not known")
        expect(unknown(Step(action: .key, key: "return", focus: .searchField, dialog: asked("Accept").dialog)), .refused, "Return with an unread default in a payment dialog")
        expect(Step(action: .key, key: "return", focus: .searchField, dialog: .init(button: nil, text: ["Find a file"])), .routine, "Return in a search box of a harmless dialog")
        expect(asked("Details", ["Delete 5 files?"]), .routine, "only a payment, a password or sign-in reaches every button")
        for text in [[], ["发送"]] { expect(asked("Details", text), .routine, "words that cannot be read do not hold up a button") }

        // Drag and scroll
        func drag(_ from: String, _ to: String, one: Bool, family: Step.Family = .other) -> Step {
            Step(action: .drag, family: family, targets: [Target(role: "AXRow", names: [from])], end: [Target(role: "AXRow", names: [to])], oneArea: one)
        }
        expect(drag("Milk", "Eggs", one: true), .routine, "reorder a list")
        expect(drag("Milk", "Eggs", one: false), .risky, "two areas")
        expect(drag("Milk", "", one: true), .risky, "an end with no name")
        expect(drag("Milk", "Bin", one: true), .risky, "to the bin")
        expect(drag("Milk", "Payments", one: true), .refused, "to payments")
        expect(drag("Notes", "Folder", one: true, family: .files), .risky, "files")
        expect(Step(action: .scroll), .routine, "scroll")

        // Typing
        func type(_ text: String, _ focus: Step.Focus, names: [String] = []) -> Step {
            Step(action: .type, text: text, focus: focus, focused: Target(role: "AXTextField", names: names, pressable: false, editable: true))
        }
        for focus in [Step.Focus.textArea, .textField, .searchField] { expect(type("Hello 👩‍👧", focus), .routine, "type") }
        for focus in [Step.Focus.none, .other] { expect(type("Hello", focus), .risky, "type with no field") }
        expect(type("Hello", .secure), .refused, "type a password")
        expect(type("123", .textField, names: ["CVV"]), .refused, "type a card code")
        expect(type(String(repeating: "a", count: 2000), .textArea), .routine, "2000 characters")
        for bad in [String(repeating: "a", count: 2001), "a\nb", "a\tb", "a\r", "a\u{1B}", "a\u{2028}b", "a\u{202E}b", "a\u{7F}", ""] {
            expect(type(bad, .textArea), .refused, "text that is not plain")
        }

        // Keys
        expect(key("q", ["command"], menu: [["Mail", "Quit Mail"]]), .risky, "command Q")
        expect(key("c", ["command"], menu: [["Edit", "Copy"]]), .routine, "command C")
        expect(key("v", ["command"], menu: [["Edit", "Paste"]]), .risky, "command V")
        expect(key("d", ["command", "shift"], menu: [["Message", "Send"]]), .risky, "a shortcut that sends")
        expect(key("k", ["command"], menu: [["Edit", "Copy"], ["File", "Delete"]]), .risky, "two items, one deletes")
        expect(key("j", ["command"]), .risky, "unknown shortcut")
        expect(key("a", ["control"], focus: .textArea), .risky, "unknown control key")
        expect(key("e", ["option"], focus: .textArea), .risky, "unknown option key")
        expect(key("return", ["command"], focus: .textArea), .risky, "command Return")
        expect(key("q", ["command", "shift"], menu: [["Apple", "Log Out"]]), .refused, "an Apple menu shortcut")
        expect(key("o", ["command"], family: .files, menu: [["File", "Open"]]), .risky, "open in Finder by shortcut")
        expect(key("return", focus: .textArea), .routine, "Return in a document")
        expect(key("return", ["shift"], focus: .textArea), .routine, "shift is not a modifier here")
        for family in [Step.Family.mail, .messages, .browser, .files] { expect(key("return", focus: .textArea, family: family), .risky, "Return in \(family)") }
        expect(key("return", focus: .searchField, family: .browser), .routine, "Return in a search field")
        for focus in [Step.Focus.textField, .none, .other] { expect(key("return", focus: focus), .risky, "Return elsewhere") }
        func reply(_ button: String, _ text: String = "Page setup", focus: Step.Focus = .none) -> Step {
            Step(action: .key, key: "return", focus: focus, dialog: .init(button: Target(names: button.isEmpty ? [] : [button]), text: [text]))
        }
        expect(reply("OK"), .routine, "a harmless default button")
        expect(reply("Choose"), .routine, "another harmless default button")
        expect(reply("OK", "Delete everything?"), .risky, "a default button that deletes")
        expect(reply("OK", "Pay 20 dollars?"), .refused, "a default button in a payment dialog")
        expect(reply("Send", focus: .searchField), .risky, "the default button wins over the field")
        expect(reply("Pay"), .refused, "a default button that pays")
        expect(reply(""), .risky, "a default button with no name")
        for name in ["tab", "up", "down", "left", "right", "escape", "home", "end", "pageup", "pagedown"] { expect(key(name), .routine, name) }
        for name in ["a", "7", "space", "delete"] {
            expect(key(name, focus: .textField), .routine, name + " in a field")
            expect(key(name), .risky, name + " with no field")
        }
        expect(key("f5"), .risky, "a function key")
        for (name, wanted) in [("Mute", Kind.routine), ("Delete", .risky), ("Buy", .refused), ("", .risky)] {
            expect(Step(action: .key, key: "space", focus: .other, focused: Target(names: name.isEmpty ? [] : [name])), wanted, "space on " + name)
        }
        for name in ["return", "a", "delete", "space"] { expect(key(name, focus: .secure), .refused, name + " in a password box") }

        // An open menu takes the keys
        func open(_ step: Step) -> Step { var step = step; step.menuShown = true; return step }
        func onItem(_ step: Step, _ role: String = "AXMenuItem") -> Step { var step = step; step.focused = Target(role: role, names: ["Copy"]); return step }
        for name in ["space", "return", "delete", "a", "f5"] {
            expect(open(key(name, focus: .textArea)), .refused, name + " with a menu open")
            for role in ["AXMenuItem", "AXMenuBarItem", "AXMenu", "AXMenuBar"] { expect(onItem(key(name, focus: .other), role), .refused, name + " on " + role) }
        }
        expect(open(key("c", ["command"], focus: .textArea, menu: [["Edit", "Copy"]])), .refused, "a shortcut with a menu open")
        expect(open(key("down", ["shift"], focus: .textArea)), .refused, "a move key with shift and a menu open")
        expect(open(type("Hello", .textArea)), .refused, "type with a menu open")
        expect(onItem(type("Hello", .other)), .refused, "type on a menu item")
        for name in ["up", "down", "left", "right", "escape"] {
            expect(open(key(name, focus: .textArea)), .routine, name + " with a menu open")
            expect(onItem(key(name, focus: .other)), .routine, name + " on a menu item")
        }
        expect(open(click("Copy", role: "AXMenuItem")), .routine, "a numbered menu item")

        // Something that cannot be read has the keyboard
        expect(Step(action: .type, text: "Hello", focus: .unread), .refused, "type into something unread")
        for name in ["return", "space", "delete", "a", "f5"] { expect(key(name, focus: .unread), .refused, name + " in something unread") }
        expect(key("c", ["command"], focus: .unread, menu: [["Edit", "Copy"]]), .refused, "a shortcut in something unread")
        for name in ["tab", "escape", "down"] { expect(key(name, focus: .unread), .routine, name + " in something unread") }

        // A file panel
        func panel(_ step: Step) -> Step { var step = step; step.panel = true; return step }
        for step in [click("Open"), click("holiday.jpg", role: "AXRow"), click("Lunch", role: "AXRow", .doubleClick), click("Desktop", .rightClick), key("down"), key("tab"),
                     key("return", focus: .searchField), key("g", ["command", "shift"], menu: [["Go", "Go to Folder"]]), key("escape", ["command"], menu: [["View", "Hide"]]),
                     type("/Users/me/notes.txt", .textField), drag("Milk", "Eggs", one: true), Step(action: .menu, menu: ["View", "Zoom In"]),
                     Step(action: .click, targets: [Target(names: ["Cancel"]), Target(names: ["Open"])]), Step(action: .click, targets: [Target(names: ["Cancel", "Open"])]),
                     click("Cancel", role: "AXRow"), Step(action: .click)] {
            expect(panel(step), .risky, "in a file panel: \(step.action) \(step.targets.flatMap(\.names)) \(step.key)")
        }
        for step in [Step(action: .scroll), key("escape"), click("Cancel")] { expect(panel(step), .routine, "leaves a file panel: \(step.action)") }
        for step in [click("Pay"), type("123", .textField, names: ["CVV"]), key("escape", focus: .secure), Step(action: .menu, menu: ["Apple", "Sleep"])] {
            expect(panel(step), .refused, "refused in a file panel: \(step.action)")
        }

        // Menus
        for (path, wanted) in [(["File", "New Message"], Kind.routine), (["View", "Zoom In"], .routine), (["Mail", "Quit Mail"], .risky), (["File", "Close"], .risky),
                               (["Message", "Send"], .risky), (["Message", "Reply All"], .risky), (["Edit", "Delete"], .risky), (["Apple", "Sleep"], .refused),
                               (["apple", "About This Mac"], .refused), (["Safari", "Passwords…"], .refused), (["Edit", "Paste"], .risky), ([], .risky)] {
            expect(Step(action: .menu, menu: path), wanted, path.joined(separator: " > "))
        }

        // Choosing a file
        for name in ["Open", "Choose", "Attach", "Choose File", "Insert", "Add", "Import", "Select"] {
            check(kind(ControlPolicy.chooseFile(name, family: .mail)) == .routine && kind(ControlPolicy.chooseFile(name, family: .browser)) == .risky, "choose: " + name)
        }
        check(kind(ControlPolicy.chooseFile("Upload", family: .other)) == .risky, "an upload")
        for name in ["", "Save", "Send", "Delete", "Open and Send"] { check(kind(ControlPolicy.chooseFile(name, family: .mail)) == .refused, "not a choice: " + name) }

        // The arguments
        let look = UUID().uuidString.lowercased()
        func read(_ extra: [String: Any]) -> ControlRequest? { ControlRequest(["lookId": look].merging(extra) { $1 }) }
        check(read(["action": "click", "item": 4])?.at == .item(4), "item")
        check(read(["action": "double_click", "spot": ["x": 0, "y": 4096]])?.at == .spot(0, 4096), "spot")
        check(read(["action": "drag", "item": 1, "to": ["spot": ["x": 5, "y": 6]]])?.to == .spot(5, 6), "drag")
        check(read(["action": "scroll", "direction": "down"])?.amount == 3 && read(["action": "scroll", "direction": "up", "amount": 10, "item": 2])?.amount == 10, "scroll")
        check(read(["action": "key", "key": "K", "modifiers": ["command", "shift"]])?.key == "k", "key")
        check(read(["action": "menu", "menu": ["File", "New"]])?.menu.count == 2 && read(["action": "type", "text": "hi"])?.text == "hi", "menu and type")
        let bad: [[String: Any]] = [["action": "click"], ["action": "click", "item": 0], ["action": "click", "item": 251], ["action": "click", "item": true],
            ["action": "click", "item": 1.5], ["action": "click", "item": 1, "spot": ["x": 1, "y": 1]], ["action": "click", "item": 1, "text": "a"],
            ["action": "click", "spot": ["x": -1, "y": 1]], ["action": "click", "spot": ["x": 1]], ["action": "click", "spot": ["x": 1, "y": 4097]],
            ["action": "drag", "item": 1], ["action": "drag", "item": 1, "to": [String: Any]()],
            ["action": "drag", "item": 1, "to": ["item": 1, "z": 1]], ["action": "scroll"], ["action": "scroll", "direction": "in"],
            ["action": "scroll", "direction": "up", "amount": 11], ["action": "scroll", "direction": "up", "item": 0], ["action": "type"], ["action": "type", "text": ""],
            ["action": "type", "text": "a", "item": 1], ["action": "key", "key": "f13"], ["action": "key", "key": "é"], ["action": "key", "key": "ab"],
            ["action": "key", "key": "a", "modifiers": ["fn"]], ["action": "key", "key": "a", "modifiers": [String]()],
            ["action": "key", "key": "a", "modifiers": ["shift", "shift"]], ["action": "menu", "menu": ["File"]], ["action": "menu", "menu": ["a", "b", "c", "d", "e", "f"]],
            ["action": "menu", "menu": ["File", ""]], ["action": "menu", "menu": ["File", "a\nb"]], ["action": "press", "item": 1], ["item": 1]]
        for args in bad { check(read(args) == nil, "bad arguments \(args)") }
        for id in ["", look.uppercased(), "x"] { check(ControlRequest(["lookId": id, "action": "click", "item": 1]) == nil, "bad look id") }
        print("Control policy: \(count) checks passed.")
    }
}

import Foundation

@main struct CommandChainTests {
    static var passed = 0
    static func check(_ ok: Bool, _ name: String) {
        if ok { passed += 1 } else { print("FAIL  \(name)"); exit(1) }
    }
    static func main() throws {
        let text = CommandFixtures.textEdit, finder = CommandFixtures.finder, slides = CommandFixtures.slides, preview = CommandFixtures.preview
        let ids = Set(text.index.commands.map(\.id))

        // What a scan keeps.
        check(ids.contains("menu:format/font/bold"), "a menu item is a command")
        check(!text.index.commands.contains { $0.path.contains("Budget 2026.rtf") || $0.path.contains("Clear Menu") }, "recent files are not kept")
        check(!text.index.commands.contains { $0.title == "Letter to the bank.rtf" }, "open window names are not kept")
        check(ids.contains("menu:window/bring all to front"), "a public window command is kept")
        check(!CommandIndex.usable(["History", "My bank statement"]) && CommandIndex.usable(["History", "Back"]), "visited pages are not kept")
        check(!CommandIndex.usable(["File"]) && !CommandIndex.usable(["File", "Open\nRecent"]), "a bare menu or a name with a line break is not a command")
        check(!CommandIndex.usable(["View", "Bookmarks", "My bank"]) && CommandIndex.usable(["View", "Zoom In"]), "a personal menu is not kept at any depth")
        // The app's name is taken out of a request only where it names the app.
        check(CommandPlan.spoken("type meeting notes today", without: ["Notes"]).joined(separator: " ") == "type meeting notes today", "words to type keep the app's name")
        check(CommandPlan.spoken("In Notes, type notes", without: ["Notes"]).joined(separator: " ") == "type notes", "the name after a place word at the start is the app")
        check(CommandPlan.spoken("type notes in Notes", without: ["Notes"]).joined(separator: " ") == "type notes", "the last name after a place word is the app")
        check(CommandPlan.spoken("type 'meeting in Notes'", without: ["Notes"]).joined(separator: " ") == "type 'meeting in Notes'", "a name inside quotes is words to type")
        check(CommandPlan.spoken("In Notes, type \"meeting in Notes\", then press return", without: ["Notes"]).joined(separator: " ") == "type \"meeting in Notes\", then press return", "the name outside the quotes is still the app")
        check(CommandPlan.spoken("type ‘Notes’ in Notes", without: ["Notes"]).joined(separator: " ") == "type ‘Notes’", "one quoted word is kept")
        check(CommandPlan.spoken("open the kids' folder in Notes", without: ["Notes"]).joined(separator: " ") == "open the kids' folder", "a mark that does not open a pair changes nothing")
        check(CommandPlan.quoted(["type", "'90s", "music", "in", "Notes"]).isEmpty, "an opening mark with no closing mark is not a pair")
        check(CommandPlan.spoken("Preview rotate left", without: ["Preview"]).joined(separator: " ") == "rotate left", "a name that opens the request is the app")
        check(ids.contains("menu:view/show tab bar") && ids.contains("menu:view/hide tab bar"), "Show and Hide are both kept")
        check(ids.contains("menu:view/exit full screen"), "Enter and Exit are both kept")
        check(text.index.commands.first { $0.id == "menu:format/font/bigger" }?.help == ["Change the font size"], "a help topic names its command")
        check(text.index.commands.first { $0.id == "menu:view/zoom in" }?.help.isEmpty == true, "help is not attached without the menu path")
        let copy = try JSONDecoder().decode(CommandIndex.self, from: JSONEncoder().encode(text.index))
        check(copy.commands == text.index.commands && copy.format == CommandIndex.current && copy.app == text.id, "the index survives saving")

        // What is never offered.
        for path in [["TextEdit", "Quit TextEdit"], ["Edit", "Delete"], ["File", "Move to Trash"], ["Finder", "Empty Trash…"],
                     ["Message", "Send"], ["Help", "Check for Updates…"], ["File", "Revert To", "Browse All Versions…"],
                     ["Mail", "Remove Account"], ["App", "Logout"], ["Store", "Sign Out"]] {
            check(CommandIndex.blocked(path), "blocked: " + path.joined(separator: " > "))
        }
        for path in [["Arrange", "Send to Back"], ["Format", "Font", "Bold"], ["Tools", "Remove Background"], ["File", "Save…"]] {
            check(!CommandIndex.blocked(path), "offered: " + path.joined(separator: " > "))
        }

        // Ranking by words.
        func top(_ request: String, _ app: CommandFixtures.App, _ count: Int = 3) -> [String] {
            CommandIndex.rank(request, app.index.commands.filter { !CommandIndex.blocked($0.path) }, count).map(\.id)
        }
        check(top("zoom in", text).first == "menu:view/zoom in", "direction words choose between Zoom In and Zoom Out")
        check(top("zoom out", text).first == "menu:view/zoom out", "zoom out")
        check(top("change the font size", text).contains("menu:format/font/bigger"), "help topics find a command")
        check(top("make the text bigger", text).first == "menu:format/font/bigger", "everyday words find a command")
        check(top("turn the picture to the right", preview).first == "menu:tools/rotate right", "a near word finds a command")
        check(top("the and of", text).isEmpty, "small words alone find nothing")

        // Plain code.
        var asked = 0
        var reply = ""
        var lastPrompt = ""
        func plan(_ request: String, _ app: CommandFixtures.App, onDevice: Bool = true, buttons: [AppCommand] = []) -> [String]? {
            CommandPlan.plan(request, appNames: [app.name, app.id], index: app.index, buttons: buttons, onDevice: onDevice) { prompt in
                asked += 1
                lastPrompt = prompt
                return reply
            }?.steps.map(\.code)
        }
        func code(_ request: String, _ app: CommandFixtures.App, buttons: [AppCommand] = []) -> [String]? {
            let before = asked
            let steps = plan(request, app, buttons: buttons)
            check(asked == before, "no model for: " + request)
            return steps
        }
        check(code("Zoom in", text) == ["menu:view/zoom in"], "a command by name")
        check(code("In TextEdit, zoom in", text) == ["menu:view/zoom in"], "the app's name is not part of the step")
        check(code("Please choose the Bold menu item", text) == ["menu:format/font/bold"], "polite words around a command")
        check(code("Go to downloads", finder) == ["menu:go/downloads"], "go to a place")
        check(code("Format font bold", text) == ["menu:format/font/bold"], "a command by its whole path")
        check(code("Enter full screen", text) == ["menu:view/enter full screen"], "Enter Full Screen is a command, not typing")
        check(code("Select all and copy", text) == ["menu:edit/select all", "menu:edit/copy"], "two commands")
        check(code("Type Hello World", text) == ["type:Hello World"], "typing keeps the person's capitals")
        check(code("Bold then type Dear Sam and Alex then press return", text) == ["menu:format/font/bold", "type:Dear Sam and Alex", "key:return"], "typed words keep their and")
        check(code("New folder then type Invoices and press return", finder) == ["menu:file/new folder", "type:Invoices", "key:return"], "and before a key press ends the typing")
        check(code("Type one, then type two, and press return", text) == ["type:one", "type:two", "key:return"], "a comma before then or and is not typed")
        check(code("Type Dear Sam, how are you, then press return", text) == ["type:Dear Sam, how are you", "key:return"], "commas inside the typed words stay")
        check(code("Type \"one,\", then press return", text) == ["type:one,", "key:return"], "a comma inside quotes is typed")
        check(code("Type \"Hello, world\"", text) == ["type:Hello, world"], "quotes are not typed")
        check(code("Type 'one, then press return'", text) == ["type:one, then press return"], "then inside quotes is typed, not a step")
        check(code("Type \"salt and press return\" then press return", text) == ["type:salt and press return", "key:return"], "and inside quotes is typed, the step after the quotes still runs")
        check(code("Type ‘meeting in TextEdit’.", text) == ["type:meeting in TextEdit"], "a full stop after the closing quote is not typed")
        check(code("Type \"Wait...\"", text) == ["type:Wait..."], "punctuation inside the quotes is typed")
        check(code("Type 'meeting in TextEdit'", text) == ["type:meeting in TextEdit"], "typed words in quotes keep the app's name")
        check(code("Type ‘Hello’", text) == ["type:Hello"], "curly single quotes are not typed")
        check(code("Send to back", slides) == ["menu:arrange/send to back"], "Send to Back is not sending")
        check(code("Split the clip then mute this clip", CommandFixtures.movie) == ["menu:modify/split clip", "menu:modify/mute clip"], "small words inside a command's name")
        check(code("Show it as columns", finder) == ["menu:view/as columns"], "a leading verb is not part of the name")
        check(code("Make it bold", text) == ["menu:format/font/bold"] && code("Add a new slide", slides) == ["menu:insert/new slide"], "a making verb is not part of the name")
        check(code("Add a cross dissolve", CommandFixtures.movie) == ["menu:edit/add cross dissolve"], "a name that starts with Add keeps it")
        let seven = AppCommand(kind: .button, path: ["7"])
        check(code("Press 7", CommandFixtures.calculator, buttons: [seven]) == ["button:7"], "a button by name")
        check(code("Press tab", text) == ["key:tab"], "a key by name")

        // A chain a chat asked for never presses Return or Space, wherever they sit in it.
        func chat(_ steps: [ChainStep]) -> Bool { CommandChain(steps: steps, byModel: false).allowedFromChat }
        let bold = ChainStep.press(AppCommand(kind: .menu, path: ["Format", "Font", "Bold"]))
        check(chat([bold]) && chat([bold, .type("press return"), .key(.tab)]), "commands, typed words and other keys are allowed from a chat")
        for key in ChainKey.allCases {
            check(chat([.key(key)]) == (key != .return && key != .space), "from a chat: the \(key.rawValue) key")
        }
        check(!chat([.type("hello"), .key(.return)]) && !chat([.key(.space), bold]) && !chat([bold, .key(.return), bold]), "Return and Space are refused in any position")
        for path in [["File", "Close"], ["File", "Close All"], ["History", "Clear History"], ["Edit", "Remove Link"], ["File", "Publish"], ["Message", "Post"], ["Form", "Submit"]] {
            let menu = ChainStep.press(AppCommand(kind: .menu, path: path))
            check(!chat([menu]) && !chat([bold, menu]) && !CommandIndex.blocked(path), "from a chat only: " + path.joined(separator: " > ") + " is refused")
        }
        check(!chat([.press(AppCommand(kind: .button, path: ["Post"]))]) && !chat([.press(AppCommand(kind: .button, path: ["Remove"]))]), "a button that posts or removes is refused from a chat")
        check(!chat([.press(AppCommand(kind: .menu, path: ["File", "Move to Trash"]))]), "a command blocked everywhere is refused from a chat too")
        // Other forms of a refused word count from a chat. The list used at the Mac is unchanged.
        for name in ["Resend", "Sending", "Repost", "Reposting", "Deleted", "Uninstalling", "Closing", "Replied", "Undelete", "Resubmit",
                     "Forward", "Share…", "Archive", "Overwrite", "Transfer", "Checkout", "Subscribe", "Donate", "Accept All", "I Agree",
                     "Authorize", "Authorise", "Approve", "Grant Access", "Paying", "Pays", "Logs", "Signed Copy",
                     "Removal", "Deletion", "Payment", "Logged", "Overwritten", "Approval", "Sharing", "Erasure"] {
            check(CommandIndex.blockedFromChat([name]) && CommandIndex.blockedFromChat(["File", name]) && !chat([.press(AppCommand(kind: .button, path: [name]))]), "from a chat: \(name)")
        }
        for name in ["Resend", "Sending", "Repost", "Reposting", "Deleted", "Uninstalling", "Closing", "Replied", "Forward", "Share…", "Archive", "Approve", "Paying"] {
            check(!CommandIndex.blocked([name]), "at the Mac, as before: \(name)")
        }
        check(CommandIndex.blocked(["Sends"]) && CommandIndex.blocked(["Logs"]) && CommandIndex.blocked(["Pay"]), "plurals at the Mac, as before")
        for name in ["Send to Back", "Send Backward", "Combine", "Dialog", "Payload", "Zoom In", "Bold"] {
            check(!CommandIndex.blockedFromChat([name]), "allowed from a chat: \(name)")
        }
        check(["en", "en-AU", "en_US"].allSatisfy(CommandIndex.readable) && ![nil, "", "fr-FR", "zh-Hans"].contains(where: CommandIndex.readable), "English only")
        check(chat([.press(AppCommand(kind: .menu, path: ["View", "Binder"]))]) && chat([.type("close the post")]), "a short word inside a longer one, and typed words, are allowed")
        check(!chat([.press(AppCommand(kind: .menu, path: ["View", "Enclosure"]))]), "a longer refused word inside another is refused, even when harmless")
        let typed = CommandPlan.plan("Type hello then press enter", appNames: [text.name], index: text.index, onDevice: true) { _ in "" }
        check(typed?.allowedFromChat == false, "typed words and Enter are refused from a chat")

        // Nothing to do, or not for a chain.
        check(code("Quit TextEdit", text) == nil, "a blocked word in the request")
        check(code("Delete everything", text) == nil, "delete is never a chain")
        check(code("In TextEdit", text) == nil, "an app name alone")

        // The model picks from a short list, and its reply is checked.
        reply = "{\"steps\":[{\"do\":\"c0\"}]}"
        check(plan("Make the text bigger", text) == ["menu:format/font/bigger"] && asked == 1, "the model's pick is the listed command")
        check(lastPrompt.contains("Change the font size"), "help topics are shown to a model on this Mac")
        check(!lastPrompt.contains("Quit") && !lastPrompt.contains("Delete"), "blocked commands are never listed")
        check(lastPrompt.components(separatedBy: "\"name\"").count - 1 <= CommandPlan.listed, "the list is short")
        reply = "```json\n{\"steps\":[{\"do\":\"c0\"},{\"type\":\"dear team\"},{\"key\":\"return\"}]}\n```"
        check(plan("Start something new and write Dear team to them", text)?.suffix(2) == ["type:Dear team", "key:return"], "typed words come from the request")
        for bad in ["{\"steps\":[{\"do\":\"c99\"}]}", "{\"steps\":[{\"do\":\"Menu Edit > Delete\"}]}", "{\"steps\":[{\"type\":\"rm -rf\"}]}",
                    "{\"steps\":[{\"key\":\"delete\"}]}", "{\"steps\":[{\"do\":\"c0\",\"key\":\"return\"}]}", "{\"steps\":[],\"note\":\"x\"}",
                    "{\"steps\":[]}", "{\"steps\":[{\"do\":0}]}", "{\"steps\":[{\"run\":\"c0\"}]}", "nothing",
                    "{\"steps\":[" + Array(repeating: "{\"do\":\"c0\"}", count: 9).joined(separator: ",") + "]}"] {
            reply = bad
            check(plan("Make the text bigger", text) == nil, "refused reply: " + bad.prefix(40))
        }

        // A model that is not on this Mac sees public menu words and the request's own words only.
        reply = "{\"steps\":[{\"do\":\"c0\"}]}"
        check(plan("Make it zoom in a lot", text, onDevice: false) == ["menu:view/zoom in"], "a public command may go to a cloud model")
        check(!lastPrompt.contains("Paste and Match Style") && !lastPrompt.contains("Font") && !lastPrompt.contains("helpTopics"), "private menu names and help stay on this Mac")
        let before = asked
        check(plan("Make the text bolder", text, onDevice: false) == nil && asked == before, "nothing public to offer means no question")
        // The list a model is shown, which the benchmark report measures too.
        let offered = text.index.commands.filter { !CommandIndex.blocked($0.path) }
        let here = CommandPlan.shortlist("Make the text bigger", ["Make", "the", "text", "bigger"], offered, onDevice: true).map(\.id)
        let away = CommandPlan.shortlist("Make the text bigger", ["Make", "the", "text", "bigger"], offered, onDevice: false).map(\.id)
        check(here.contains("menu:format/font/bigger") && !away.contains("menu:format/font/bigger"), "a model that is not on this Mac is shown a shorter list")

        print("\(passed) command chain checks passed; no model was called and nothing was pressed.")
    }
}

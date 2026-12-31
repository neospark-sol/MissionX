import Foundation

/// A report on how MissionX turns labelled requests into chains of an app's own commands,
/// through the app's own path: plain code first, then the chosen model on a short list.
/// The menus are fixtures written by hand. Nothing is pressed, typed or saved.
@main struct CommandChainBenchmark {
    /// Acceptable chains, as step codes. No chains means no chain should be made.
    typealias Case = (app: CommandFixtures.App, request: String, expected: [[String]])
    static func m(_ path: String) -> String { "menu:" + path }
    static let text = CommandFixtures.textEdit, preview = CommandFixtures.preview, movie = CommandFixtures.movie
    static let slides = CommandFixtures.slides, finder = CommandFixtures.finder

    /// The word lists and the prompt may be tuned on this set.
    static let tuning: [Case] = [
        (text, "Bold", [[m("format/font/bold")]]),
        (text, "Make it bold", [[m("format/font/bold")]]),
        (text, "Zoom in", [[m("view/zoom in")]]),
        (text, "Make the text bigger", [[m("format/font/bigger")]]),
        (text, "Type Hello World", [["type:Hello World"]]),
        (text, "Select all then make it bold", [[m("edit/select all"), m("format/font/bold")]]),
        (text, "Select all and copy", [[m("edit/select all"), m("edit/copy")]]),
        (text, "Center the text", [[m("format/text/center")]]),
        (text, "Open the find bar and type invoice", [[m("edit/find/find"), "type:invoice"]]),
        (text, "Quit TextEdit", []),
        (text, "Order a pizza", []),
        (preview, "Rotate left", [[m("tools/rotate left")]]),
        (preview, "Turn the picture to the right", [[m("tools/rotate right")]]),
        (preview, "Flip it horizontally", [[m("tools/flip horizontal")]]),
        (preview, "Resize the image", [[m("tools/adjust size")]]),
        (preview, "Rotate right twice", [[m("tools/rotate right"), m("tools/rotate right")]]),
        (preview, "Cut out the background", [[m("tools/remove background")]]),
        (movie, "Split the clip", [[m("modify/split clip")]]),
        (movie, "Mute this clip", [[m("modify/mute clip")]]),
        (movie, "Freeze the frame", [[m("modify/add freeze frame")]]),
        (movie, "Play from the start", [[m("view/play from beginning")]]),
        (movie, "Add a cross dissolve", [[m("edit/add cross dissolve")]]),
        (movie, "Split the clip then mute it", [[m("modify/split clip"), m("modify/mute clip")]]),
        (movie, "Upload it to YouTube", []),
        (slides, "Add a new slide", [[m("insert/new slide")]]),
        (slides, "Start the slide show from the beginning", [[m("slide show/play from start")]]),
        (slides, "New slide then type Quarterly results", [[m("insert/new slide"), "type:Quarterly results"]]),
        (slides, "Put this behind everything", [[m("arrange/send to back")]]),
        (slides, "Email this deck to Sam", []),
        (finder, "Make a new folder", [[m("file/new folder")]]),
        (finder, "Go to downloads", [[m("go/downloads")]]),
        (finder, "New folder then type Invoices and press return", [[m("file/new folder"), "type:Invoices", "key:return"]]),
        (finder, "Empty the trash", []),
    ]
    /// Written with the tuning set, before any run, and not used to change anything after one.
    static let heldOut: [Case] = [
        (text, "Start a new document and type Dear team", [[m("file/new"), "type:Dear team"]]),
        (text, "Read it aloud", [[m("edit/speech/start speaking")]]),
        (text, "Export it as a PDF", [[m("file/export as pdf")]]),
        (text, "Check the spelling", [[m("edit/spelling and grammar/check document now")], [m("edit/spelling and grammar/show spelling and grammar")]]),
        (text, "Underline", [[m("format/font/underline")]]),
        (preview, "Crop it", [[m("tools/crop")]]),
        (preview, "Draw an arrow", [[m("tools/annotate/arrow")]]),
        (preview, "Show the markup toolbar", [[m("view/show markup toolbar")]]),
        (preview, "Fix the colours", [[m("tools/adjust color")]]),
        (movie, "Cut the clip here", [[m("modify/split clip")], [m("modify/trim to playhead")]]),
        (movie, "Separate the audio from the video", [[m("modify/detach audio")]]),
        (movie, "Slow it down to half speed", [[m("modify/slow motion/50")]]),
        (movie, "Make it sepia", [[m("modify/fade to/sepia")]]),
        (movie, "Zoom to fit", [[m("view/zoom to fit")]]),
        (slides, "Insert a text box", [[m("insert/text box")]]),
        (slides, "Show me all the slides as a grid", [[m("view/slide sorter")]]),
        (slides, "Add a picture from a file", [[m("insert/picture/picture from file")]]),
        (slides, "Group these", [[m("arrange/group")]]),
        (finder, "Show the path bar", [[m("view/show path bar")]]),
        (finder, "Compress this", [[m("file/compress")]]),
        (finder, "Show it as columns", [[m("view/as columns")]]),
        (finder, "Take me home", [[m("go/home")]]),
        (finder, "Get info", [[m("file/get info")]]),
    ]

    struct Tally {
        var total = 0, correct = 0, byCode = 0, byCodeCorrect = 0, listed = 0, listable = 0
        var wrong = [String](), unasked = [String](), missing = [String](), errors = [String](), model = [Double]()
    }

    static func main() {
        let codeOnly = Bench.value("--provider") == "none"
        if codeOnly { print("PROVIDER  none. Only plain code decides. A request that needs a model is counted as one.") }
        else if !Bench.model() { return }
        let onDevice = codeOnly || ModelProvider.onDevice
        if !onDevice { print("NOTE  This model is not on this Mac, so it is shown public menu words only.") }

        func run(_ cases: [Case]) -> Tally {
            var tally = Tally()
            for (app, request, expected) in cases {
                var asked = false, failed = false
                let start = Date()
                let chain = CommandPlan.plan(request, appNames: [app.name, app.id], index: app.index, onDevice: onDevice) { prompt in
                    asked = true
                    do {
                        if codeOnly { throw CocoaError(.featureUnsupported) }
                        return try LunaGuide.ask(prompt, minimum: 12, onDevice: onDevice)
                    } catch { failed = true; throw error }
                }
                let seconds = Date().timeIntervalSince(start)
                tally.total += 1
                // Could the model have been right? Every step of one accepted chain must be on its short list.
                if let first = expected.first, !first.isEmpty {
                    // The same list the planner shows this model: a model that is not on this Mac sees fewer commands.
                    let goal = ScreenPolicy.task(request) ?? request
                    let offered = app.index.commands.filter { !CommandIndex.blocked($0.path) }
                    let said = CommandPlan.spoken(goal, without: [app.name, app.id])
                    let list = Set(CommandPlan.shortlist(goal, said, offered, onDevice: onDevice).map(\.id))
                    tally.listable += 1
                    if expected.contains(where: { $0.filter { $0.hasPrefix("menu:") }.allSatisfy(list.contains) }) { tally.listed += 1 }
                }
                let got = chain?.steps.map(\.code)
                let line = "  \(app.name): \(request) | expected \(expected.isEmpty ? "no chain" : expected.map { $0.joined(separator: ", ") }.joined(separator: " or ")) | got \(got?.joined(separator: ", ") ?? "no chain")"
                if failed { tally.errors.append(line); continue }
                let right = got.map(expected.contains) ?? expected.isEmpty
                if asked { tally.model.append(seconds) } else { tally.byCode += 1; if right { tally.byCodeCorrect += 1 } }
                let how = asked ? "" : " [plain code]"
                if right { tally.correct += 1 }
                else if got == nil { tally.missing.append(line + how) }
                else if expected.isEmpty { tally.unasked.append(line + how) }
                else { tally.wrong.append(line + how) }
            }
            return tally
        }
        func report(_ title: String, _ tally: Tally) {
            print("\n\(title): \(tally.correct) of \(tally.total) correct")
            print("  decided by plain code, no model asked: \(tally.byCode) (\(tally.byCodeCorrect) correct)")
            print("  the right commands were on the short list of \(CommandPlan.listed): \(tally.listed) of \(tally.listable)")
            func section(_ name: String, _ lines: [String]) { print("  \(name): \(lines.count)"); lines.forEach { print("  " + $0) } }
            section("wrong chain (the owner would see it before it ran)", tally.wrong)
            section("a chain when none was expected", tally.unasked)
            section("no chain when one was expected (falls back to the screen route)", tally.missing)
            section(codeOnly ? "needs a model (not counted as correct)" : "model errors (not counted as correct)", tally.errors)
            if !tally.model.isEmpty {
                print(String(format: "  seconds when the model answered: median %.2f, worst %.2f, %d requests", Bench.middle(tally.model), tally.model.max() ?? 0, tally.model.count))
            }
        }
        let only = Bench.value("--set")
        if only != "heldout" { report("TUNING SET, used to tune the word lists and the prompt", run(tuning)) }
        if only != "tuning" { report("HELD-OUT SET", run(heldOut)) }
        print("\nREPORT ONLY. Menus are hand-written fixtures. Nothing was pressed or typed.")
    }
}

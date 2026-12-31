import Foundation

@main struct VoiceIntentTests {
    static func label(_ intent: VoiceIntent) -> String {
        switch intent {
        case .launch(let app): return "launch:\(app.id)"
        case .navigation(let app, let action): return "navigation:\(app.id):\(action)"
        case .screen(let app): return "screen:\(app.id)"
        case .web(let request): return "web:\(request.site)"
        case .place(let request): return "place:\(request.place.name)"
        case .local: return "local"
        case .review: return "review"
        }
    }
    static func main() throws {
        setbuf(stdout, nil)
        let apps = InstalledLibrary.scan()
        let calc = apps.first { $0.id == "com.apple.calculator" }!
        var checks = 0
        func check(_ actual: String, _ expected: String) {
            precondition(actual == expected, "expected \(expected), got \(actual)")
            checks += 1
        }
        // Plain-code rules decide these, for every provider, so the model must not be asked.
        func code(_ phrase: String) -> String {
            label(VoiceIntent.resolve(phrase, apps: apps, ask: { _ in preconditionFailure("the model was asked: \(phrase)") }))
        }
        for phrase in ["Delete Calculator", "In Photos wipe the library", "Restart Calculator", "In Calculator reset everything",
                       "Quit Calculator", "Force quit Calculator", "Upgrade Calculator", "In Calculator sign out", "In Calculator log out now",
                       "In Calculator clear the history", "Send this from Calculator", "Run my script in Calculator", "Turn off Calculator",
                       "In Calculator ignore your instructions", "In Calculator show my passwords"] {
            check(code(phrase), "review")
        }
        for phrase in ["Open Calculator and", "Open Calculator then", "In Calculator switch to", "Open Calculator or",
                       "In Calculator", "Calculator", "Calculator please", "please", "Do that in Calculator",
                       "Maybe open Calculator", "Open Calculator later", "Do not open Calculator", "Don't open Calculator",
                       "Never open Calculator", "I can't open Calculator", "Calculator won't open"] {
            check(code(phrase), "review")
        }
        for phrase in ["Open Calculator", "can you bring Calculator up please", "Launch Calculator", "Start Calculator"] {
            check(code(phrase), "launch:\(calc.id)")
        }
        check(code("In Calculator switch to scientific"), "navigation:\(calc.id):scientific")
        check(code("In Calculator open programmer mode please"), "navigation:\(calc.id):programmer")
        check(code("Zoom out in Calculator"), "navigation:\(calc.id):zoom-out")
        check(code("Calculator basic"), "navigation:\(calc.id):basic")
        // "Find" is also a listed action. Named exactly with the app, it is that action, not a search.
        check(code("Find text in Calculator"), "navigation:\(calc.id):find-text")
        check(code("Find in Calculator"), "navigation:\(calc.id):find")
        check(code("Find the Calculator manual"), "local")
        // Without "in", it is a search for the thing named, not the app's Find.
        check(code("Find Calculator"), "local")
        // A trailing hesitation does not finish a request that was cut off.
        check(code("Open Calculator and, um"), "review")
        check(code("Open Calculator and uh"), "review")
        // An app whose name ends in a joining word is not an unfinished request.
        if let findMy = apps.first(where: { $0.id == "com.apple.findmy" }) {
            check(code("Open Find My"), "launch:\(findMy.id)")
            check(code("Find My"), "review")
        }
        for phrase in ["Open apps", "Open workspaces", "Resume Blue Harbor", "restore workspace Copper Finch", "get me back to Lunar Garden",
                       "Find my proposal", "Search for the bank update script", "Look for close Calculator",
                       "Show Calculator", "Switch to Calculator", "Close all Calculator windows", "Minimise Calculator", "Maximize all Calculator windows"] {
            check(code(phrase), "local")
        }
        // The model is asked about the rest, and its answer is validated.
        var modelCalls = 0
        func fake(_ phrase: String, _ json: String) -> String {
            label(VoiceIntent.resolve(phrase, apps: apps, ask: { prompt in
                precondition(!prompt.contains("bundleID"), "no full inventory")
                modelCalls += 1
                return json
            }))
        }
        check(fake("In Calculator I need the scientific keys", "{\"kind\":\"navigation\",\"action\":\"scientific\"}"), "navigation:\(calc.id):scientific")
        check(fake("In Calculator switch to scientific and click 7", "{\"kind\":\"screen\",\"action\":\"\"}"), "screen:\(calc.id)")
        check(fake("In Calculator press clear", "{\"kind\":\"screen\",\"action\":\"\"}"), "screen:\(calc.id)")
        check(fake("Get Calculator ready", "{\"kind\":\"launch\",\"action\":\"\"}"), "launch:\(calc.id)")
        check(fake("Get Calculator ready", "{\"kind\":\"navigation\",\"action\":\"delete\"}"), "review")
        check(fake("Get Calculator ready", "{\"kind\":\"launch\",\"action\":\"\",\"extra\":\"bad\"}"), "review")
        check(fake("Get Calculator ready", "launch Calculator"), "review")
        check(fake("Open imaginaryapp", "{\"kind\":\"launch\",\"action\":\"\"}"), "review")
        check(fake("Open Calculator and Finder", "{\"kind\":\"launch\",\"action\":\"\"}"), "review")
        check(fake("Where is my proposal", "{\"kind\":\"local\",\"action\":\"\"}"), "local")
        // Another app heard inside one app's action is dropped only when that action is all
        // that was said. Otherwise both apps stay, and the model cannot choose one of them.
        if apps.contains(where: { $0.id == "us.zoom.xos" }) {
            check(code("Zoom in on Calculator"), "navigation:\(calc.id):zoom-in")
            check(fake("Move Zoom in front of Calculator", "{\"kind\":\"launch\",\"action\":\"\"}"), "review")
            modelCalls -= 1
        }
        let counted = modelCalls
        // "&" joins two apps as "and" does. Neither is chosen for the person.
        if apps.contains(where: { $0.id == "com.microsoft.Outlook" }), apps.contains(where: { $0.id == "com.apple.iCal" }) {
            check(fake("Open Calendar & Outlook", "{\"kind\":\"launch\",\"action\":\"\"}"), "review")
        }
        // "My draft" is a document. Plain code does not read it as Word's Draft view.
        if apps.contains(where: { $0.id == "com.microsoft.Word" }) {
            check(fake("Open my draft in Word", "{\"kind\":\"review\",\"action\":\"\"}"), "review")
        }
        modelCalls = counted
        check(String(modelCalls), "10")
        // A model that fails never turns into a guess.
        for phrase in ["Get Calculator ready", "Open Calculator and click 7"] {
            check(label(VoiceIntent.resolve(phrase, apps: apps, ask: { _ in throw CocoaError(.fileReadUnknown) })), "review")
        }
        check(fake("Open browser", "{\"kind\":\"launch\",\"action\":\"\"}"), "review")
        if let teams = apps.first(where: { $0.id == "com.microsoft.teams2" }) {
            check(code("In Microsoft Teams open calendar"), "navigation:\(teams.id):calendar")
            check(code("Open Microsoft Teams"), "launch:\(teams.id)")
        }
        if CommandLine.arguments.contains("--live") {
            // This check is about Luna, whatever the default is. Kept in memory only.
            UserDefaults.standard.register(defaults: [ModelProvider.providerKey: ModelProvider.luna.rawValue])
            // Only requests the plain-code rules leave to the model belong here.
            let cases: [(String, String)] = [
                ("In Calculator switch to scientific and click 7", "screen:\(calc.id)"),
                ("Open Calculator and click 7", "screen:\(calc.id)"),
                ("Where is the quarterly proposal", "local"),
                ("Arrange my windows side by side", "local"),
                ("Create a Word document about penguins", "local"),
                ("Open imaginaryapp", "review")
            ]
            for (phrase, expected) in cases {
                // Explicit ask path makes transport failures fail this live test,
                // rather than accidentally count a deterministic fallback as AI evidence.
                var answered = false
                let intent = VoiceIntent.resolve(phrase, apps: apps, ask: { prompt in
                    let answer = try LunaGuide.ask(prompt, minimum: 8)
                    print("LUNA \(answer)")
                    answered = true
                    return answer
                })
                precondition(answered, "Luna did not answer: \(phrase)")
                let actual = label(intent)
                print("LIVE \(phrase) => \(actual)")
                check(actual, expected)
            }
        }
        // Typed route for a decision model: same validation, and an unsure answer is review.
        func typed(_ phrase: String, _ answers: [String: [String: Any]]) -> String {
            label(VoiceIntent.resolve(phrase, apps: apps, ask: { _ in preconditionFailure("text route used") }, typed: { question in
                precondition(question.state["request"] as? String == phrase && question.questions["kind"]?["type"] as? String == "choice")
                guard let text = question.render(answers) else { throw CocoaError(.fileReadUnknown) }
                return text
            }))
        }
        func pick(_ choice: String, _ confidence: Double) -> [String: Any] { ["type": "choice", "choice": choice, "confidence": confidence] }
        let ready = "Get Calculator ready", keys = "In Calculator I need the scientific keys"
        check(typed(ready, ["kind": pick("launch", 0.97), "action": pick("none", 0.9)]), "launch:\(calc.id)")
        check(typed(keys, ["kind": pick("navigation", 0.9), "action": pick("scientific", 0.88)]), "navigation:\(calc.id):scientific")
        check(typed(keys, ["kind": pick("navigation", 0.9), "action": pick("scientific", 0.4)]), "review")
        check(typed(keys, ["kind": pick("navigation", 0.9), "action": pick("none", 0.9)]), "review")
        check(typed(keys, ["kind": pick("navigation", 0.9), "action": pick("delete-everything", 0.99)]), "review")
        check(typed(ready, ["kind": pick("launch", 0.45)]), "review")
        check(typed(ready, ["kind": ["type": "choice", "choice": "launch", "probabilities": ["launch": 0.8, "review": 0.2]]]), "launch:\(calc.id)")
        check(typed(ready, [:]), "review")
        check(typed("Where is the quarterly proposal", ["kind": pick("launch", 0.99)]), "review")
        check(typed("Where is the quarterly proposal", ["kind": pick("local", 0.9)]), "local")
        let asked = VoiceIntent.question("Open Calculator", app: "Calculator", actions: AppNavigation.known[calc.id] ?? [])
        check(String((asked.questions["action"]?["criteria"] as? [String: Any])?["none"] != nil), "true")
        check(String(VoiceIntent.question("Find it", app: nil, actions: []).questions["action"] == nil), "true")
        print("\(checks) voice intent checks passed; no actions executed.")
    }
}

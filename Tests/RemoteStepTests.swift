import AppKit

extension RemoteGate {
    func open(for client: String) -> Bool { pass?.client == client }
}

/// The real gate, step and chain code, with the Mac itself replaced by stand-ins.
@main @MainActor struct RemoteStepTests {
    static var passed = 0
    static func check(_ ok: Bool, _ name: String) {
        if ok { passed += 1 } else { print("FAIL  \(name)"); exit(1) }
    }
    static func pause(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }
    static func until(_ name: String, _ ready: () -> Bool) async {
        for _ in 0..<500 where !ready() { await pause(20) }
        check(ready(), name)
    }
    static let a = UUID().uuidString.lowercased(), b = UUID().uuidString.lowercased()
    nonisolated static let word = "Bramble"
    static let gate = RemoteGate.shared, steps = RemoteAdvanced.shared, runner = ChainRunner.shared, web = WebOpener.shared

    static func call(_ name: String, _ args: [String: Any] = [:], from client: String?) async -> (result: [String: Any], error: String) {
        do {
            let pass = try gate.admit("missionx_" + name, client: client)
            return (try await steps.run("missionx_" + name, args, pass: pass) { true }, "")
        }
        catch { return ([:], error.localizedDescription) }
    }
    static func unlock(_ client: String, _ first: String = word) -> Bool { attempt(client, first) == "unlocked" }
    /// The new state, or the refusal.
    static func attempt(_ client: String?, _ first: String = word) -> String {
        let form = DateFormatter()
        form.locale = Locale(identifier: "en_US_POSIX")
        form.timeZone = UnlockGate.zone
        form.dateFormat = "yyyy-MM-dd"
        do { return text(try gate.handle("missionx_unlock", ["first": first, "second": form.string(from: Date())], client: client)["state"]) }
        catch { return error.localizedDescription }
    }
    static func state(_ id: String) -> String { steps.snapshot(id)?["state"] as? String ?? "" }
    static func text(_ value: Any?) -> String { value as? String ?? "" }

    static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        UserDefaults.standard.register(defaults: [ChainRunner.key: true])
        let folder = RemoteBridge.keyFile.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("unlock.word")
        try Data(word.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        Fake.buttons = [Fake.button("Highlight", 201)]
        let site: [String: Any] = ["request": "open example.com", "browser": "Safari"]
        let press: [String: Any] = ["app": "Notes", "steps": "press highlight"]

        ChainRunner.language = { "en-AU" }

        // A call that does not say which app it is from never reaches the gate.
        for _ in 0..<5 { check(attempt(nil, "Thistle") == UnlockGate.unnamed && attempt(nil) == UnlockGate.unnamed && !gate.open, "no unlock without a client") }
        for name in ["open_website", "open_place", "chain", "step_status", "approve_step", "cancel_step", "list_places"] {
            check(await call(name, from: nil).error == UnlockGate.unnamed, "no client: " + name)
        }
        check(unlock(a), "none of those counted as a wrong try")
        check(await call("list_places", from: nil).error == UnlockGate.unnamed && gate.open(for: a), "nor is the open unlock shared")
        check(attempt(nil, "Thistle") == UnlockGate.unnamed && gate.open(for: a), "nor ended by a call without a client")
        let ended = AppControl.shared.ended
        check(try gate.handle("missionx_lock", [:], client: nil)["state"] as? String == "locked" && !gate.open, "a lock needs no client")
        check(AppControl.shared.ended == ended + 1, "a lock ends an App Control run")

        // One connected app at a time.
        check(await call("list_places", from: a).error == RemoteGate.locked, "locked at first")
        check(unlock(a) && gate.open && gate.open(for: a) && !gate.open(for: b) && !gate.open(for: ""), "only the app that unlocked")
        check(await call("list_places", from: a).result["places"] is [[String: String]], "no places is an empty list")
        check(await call("list_places", ["app": "Teams"], from: a).error == "This tool takes no arguments.", "list_places takes nothing")
        guard case .success(let finance) = AppPlaces.make(name: "Finance", link: "https://contoso.sharepoint.com/sites/Finance", among: []) else { return check(false, "a place") }
        AppPlaces.current = [finance]
        let places = await call("list_places", from: a).result
        check(places["places"] as? [[String: String]] == [["place": "Finance", "kind": "SharePoint site", "app": "SharePoint"]] && !"\(places)".contains("contoso"), "a place's name, kind and app, never its address")
        check(await call("list_places", from: b).error == RemoteGate.locked, "not for another app")
        var step = await call("open_website", site, from: a)
        var id = text(step.result["stepId"])
        check(step.result["state"] as? String == "awaiting_approval" && web.target != nil, "a website waits for a yes")
        for name in ["approve_step", "step_status", "cancel_step"] {
            check(await call(name, ["stepId": id], from: b).error == RemoteGate.locked, "another app cannot use \(name)")
        }
        check(await call("open_website", site, from: b).error == RemoteGate.locked && web.target != nil && gate.open(for: a), "a refused app changes nothing")
        check(unlock(b) && !gate.open(for: a) && gate.open(for: b) && web.target == nil && state(id) == "cancelled", "the unlock moves and the earlier step is dropped")
        check(await call("approve_step", ["stepId": id], from: b).error.contains("no longer available"), "the dropped step cannot be approved")
        check(!unlock(a, "Thistle") && !gate.open, "a wrong attempt by any app ends it")

        // Opened only when the address was handed over.
        check(unlock(a), "unlocks again")
        func opening() async -> Task<(result: [String: Any], error: String), Never> {
            step = await call("open_website", site, from: a)
            id = text(step.result["stepId"])
            let id = id
            let reply = Task { await call("approve_step", ["stepId": id], from: a) }
            await until("the open was asked for") { state(id) == "running" }
            return reply
        }
        var reply = await opening()
        web.finish()
        check(await reply.value.result["state"] as? String == "opened" && state(id) == "opened", "handed over")
        reply = await opening()
        web.cancel()
        let closed = await reply.value.result
        check(closed["state"] as? String == "open_requested" && state(id) == "open_requested" &&
              closed["detail"] as? String == "The panel on the Mac closed before the open was confirmed. It may still have opened.", "closed on the Mac before macOS answered")
        check(await call("cancel_step", ["stepId": id], from: a).error == "The Mac was already asked to open it.", "which is not called cancelled later")
        step = await call("open_website", site, from: a)
        id = text(step.result["stepId"])
        web.cancel()
        check(state(id) == "cancelled", "closed on the Mac before a yes")
        reply = await opening()
        web.finish("Safari could not open the address.")
        check(await reply.value.error == "Safari could not open the address." && state(id) == "failed", "a failed open")
        await until("its own message is closed") { web.problem.isEmpty }
        reply = await opening()
        web.finish("Safari could not open the address.")
        web.local("Safari could not open the address.")
        check(await reply.value.error == "Safari could not open the address.", "a failed open, with a new panel at once")
        await pause(50)
        check(!web.problem.isEmpty, "the same message, opened at the Mac before the first was closed, is left alone")
        web.cancel()
        web.local("Safari could not open the address.")
        await pause(50)
        steps.drop()
        check(!web.problem.isEmpty, "the same message, opened at the Mac, is left alone by a drop")
        check(await call("open_website", site, from: a).error.contains("Finish the current review") && !web.problem.isEmpty, "and by a new request")
        web.cancel()

        // A chain presses the button it named.
        func chain() async {
            step = await call("chain", press, from: a)
            id = text(step.result["stepId"])
            check(step.result["state"] as? String == "awaiting_approval" && step.result["steps"] as? [String] == ["Button Highlight"], "a chain waits for a yes")
        }
        func approved(_ wanted: String, _ name: String) async {
            check(await call("approve_step", ["stepId": id], from: a).result["state"] as? String == "running", "approved")
            await until(name) { state(id) == wanted }
        }
        await chain()
        await approved("completed", "the button is pressed")
        check(Fake.pressed == ["201"], "once")
        Fake.pressed = []
        await chain()
        Fake.buttons = [Fake.button("Highlight", 202)]
        await approved("failed", "another button with the same name")
        check(Fake.pressed.isEmpty && steps.snapshot(id)?["detail"] as? String == ChainFailure.changed.rawValue, "is not pressed")
        await chain()
        Fake.title = "Second"
        await approved("failed", "another document in the same window")
        check(Fake.pressed.isEmpty && steps.snapshot(id)?["detail"] as? String == ChainFailure.changed.rawValue, "stops the chain")
        await chain()
        check(await call("cancel_step", ["stepId": id], from: a).result["state"] as? String == "cancelled", "a chain that waits is cancelled")
        await until("and frees the runner") { !runner.working }

        // The title is checked before every step, not only the first.
        let two: [String: Any] = ["app": "Notes", "steps": "zoom in then zoom out"]
        func pair() async {
            step = await call("chain", two, from: a)
            id = text(step.result["stepId"])
            check((step.result["steps"] as? [String])?.count == 2, "two steps wait for a yes")
        }
        await pair()
        await approved("completed", "both steps run under one title")
        check(Fake.pressed == ["900", "900"], "both are pressed")
        Fake.pressed = []
        await pair()
        Fake.onPress = { Fake.title = "Moved" }
        await approved("failed", "another document after the first step")
        check(Fake.pressed == ["900"] && steps.snapshot(id)?["detail"] as? String == ChainFailure.changed.rawValue, "stops before the second")
        Fake.pressed = []
        Fake.onPress = {}
        await pair()
        Fake.onPress = {
            Fake.menusOff = true
            Task { @MainActor in
                await pause(700)
                Fake.title = "Moved again"
                Fake.menusOff = false
            }
        }
        await approved("failed", "another document while a menu item is waited for")
        check(Fake.pressed == ["900"] && !Fake.menusOff && steps.snapshot(id)?["detail"] as? String == ChainFailure.changed.rawValue, "stops there too")
        Fake.pressed = []
        Fake.onPress = { Fake.title += "+" }
        runner.local(Fake.app, goal: "zoom in then zoom out") {}
        await until("a local chain of two asks") { runner.review }
        runner.approve()
        await until("a local chain of two runs") { runner.ending == .completed }
        check(Fake.pressed == ["900", "900"], "and is not stopped by a new title")
        Fake.pressed = []
        Fake.onPress = {}

        // The same changes at the Mac stop nothing, as before.
        runner.local(Fake.app, goal: "press highlight") {}
        await until("a local chain asks") { runner.review }
        Fake.title = "Third"
        Fake.buttons = [Fake.button("Highlight", 203)]
        runner.approve()
        await until("a local chain runs") { runner.ending == .completed }
        check(Fake.pressed == ["203"], "a local chain goes by the button's name")
        Fake.pressed = []

        // Stop while the steps are worked out. The old job comes back during a new run.
        var fell = 0
        Fake.slowIndex = true
        runner.local(Fake.app, goal: "press highlight") { fell += 1 }
        await pause(60)
        let old = runner.run
        runner.stop()
        check(!runner.working && runner.ending == .cancelled && runner.detail == "Stopped. Nothing was pressed or typed.", "free at once")
        runner.local(Fake.app, goal: "zoom in then zoom out") { fell += 1 }
        check(runner.working && runner.run != old && runner.ending == nil, "a new run starts")
        await pause(60)
        Fake.slowIndex = false
        await until("the new run gets its steps") { runner.review }
        await pause(100)
        check(runner.steps == ["Menu View > Zoom In", "Menu View > Zoom Out"] && runner.working && runner.ending == nil && fell == 0, "the old job touches nothing")
        runner.stop()
        await until("stopped") { !runner.working }
        // A run that ended with no chain after Stop never takes the screen route.
        Fake.slowIndex = true
        runner.local(Fake.app, goal: "sing a song") { fell += 1 }
        await pause(60)
        runner.stop()
        Fake.slowIndex = false
        await pause(150)
        check(fell == 0 && runner.ending == .cancelled, "nothing follows Stop")
        runner.local(Fake.app, goal: "sing a song") { fell += 1 }
        await until("no chain fits") { fell == 1 }
        check(!runner.working && runner.ending == nil, "and the screen route follows")

        // A lock while a chat's chain is worked out.
        Fake.slowIndex = true
        let waiting = Task { await call("chain", press, from: a) }
        await until("being worked out") { runner.working }
        gate.lock()
        check(!runner.working, "a lock frees the runner")
        check(await waiting.value.error == RemoteGate.locked, "and the call says so")
        Fake.slowIndex = false

        // The activity list follows a step whose end no reply reported.
        check(unlock(a), "unlocks once more")
        var log = ActivityLog()
        step = await call("open_website", site, from: a)
        id = text(step.result["stepId"])
        log.record(tool: "missionx_open_website", args: site, result: step.result, error: nil)
        web.cancel()
        steps.drop()
        check(log.recent { steps.snapshot($0) }[0]["state"] as? String == "cancelled", "closed at the Mac, read from the list")

        // Every name the list gives can be opened: the longest one, and one that reads like part of the request.
        let long = String(repeating: "\u{20000}", count: 60)
        for name in [long, String(repeating: "项", count: 50), "Up Next"] {
            guard case .success(let place) = AppPlaces.make(name: name, link: "https://contoso.sharepoint.com/sites/Finance", among: []) else { return check(false, "a long name") }
            AppPlaces.current = [place]
            let row = (await call("list_places", from: a).result["places"] as? [[String: String]])?.first ?? [:]
            let opened = await call("open_place", ["app": row["app"] ?? "", "place": row["place"] ?? ""], from: a)
            check(opened.result["place"] as? String == name && opened.result["state"] as? String == "awaiting_approval", "opened by its listed name")
        }
        check(long.utf8.count == 240, "the longest name")
        steps.drop()

        // Every connected app can read the activity list. It never says what a step was about.
        guard case .success(let glen) = AppPlaces.make(name: "Wombatglen", link: "https://platypusco.sharepoint.com/sites/Echidnabay", among: []) else { return check(false, "a made-up place") }
        AppPlaces.current = [glen]
        var orders = ActivityLog()
        func quiet(_ wanted: String, _ name: String) {
            let list = orders.recent { steps.snapshot($0) }
            let said = "\(list)" + (Spoken.line("missionx_activity", ["orders": list]) ?? "")
            for word in ["quokkafern", "wombatglen", "platypusco", "echidnabay", "numbatquill", "safari", "sharepoint", "notes", id] {
                check(!said.localizedCaseInsensitiveContains(word), "\(name): the list does not say \(word)")
            }
            check(list.first?["state"] as? String == wanted, "\(name): the list says \(wanted)")
        }
        func order(_ name: String, _ args: [String: Any]) async {
            var result = await call(name, args, from: a).result
            result["spoken"] = Spoken.line("missionx_" + name, result)
            id = text(result["stepId"])
            check(!id.isEmpty, name + " is prepared")
            orders.record(tool: "missionx_" + name, args: args, result: result, error: nil)
            quiet("awaiting_approval", name)
        }
        for (name, args) in [("open_website", ["request": "open quokkafern.com", "browser": "Safari"]), ("open_place", ["app": "SharePoint", "place": "Wombatglen"])] {
            for (how, wanted) in [("opened", "opened"), ("closed", "open_requested"), ("failed", "failed")] {
                await order(name, args)
                let id = id
                let reply = Task { await call("approve_step", ["stepId": id], from: a) }
                await until("asked to open") { state(id) == "running" }
                quiet("running", name)
                if how == "opened" { web.finish() } else if how == "closed" { web.cancel() } else { web.finish("Quokkafern failed.") }
                _ = await reply.value
                quiet(wanted, name)
            }
            await order(name, args)
            _ = await call("cancel_step", ["stepId": id], from: a)
            quiet("cancelled", name)
        }
        await order("chain", ["app": "Notes", "steps": "type numbatquill"])
        check(runner.steps.joined().contains("numbatquill"), "the chain holds the typed words")
        await approved("failed", "there is no text box to type into")
        quiet("failed", "chain")
        await order("chain", ["app": "Notes", "steps": "zoom in"])
        await approved("completed", "a chain ends")
        quiet("completed", "chain")

        // A lock and a fresh unlock by the same app carry nothing across.
        step = await call("open_website", site, from: a)
        id = text(step.result["stepId"])
        gate.lock()
        check(unlock(a) && web.target == nil, "locked and unlocked again")
        check(await call("approve_step", ["stepId": id], from: a).error.contains("no longer available") && state(id) == "cancelled", "a prepared step is dead under the next unlock")
        step = await call("open_website", site, from: a)
        id = text(step.result["stepId"])
        check(unlock(a) && web.target == nil && state(id) == "cancelled", "and under a second unlock with no lock between")
        for (name, args) in [("open_website", ["request": "open ozbargain"]), ("chain", press)] {
            Fake.scan = 0.4
            let pending = Task { await call(name, args, from: a) }
            await pause(100)
            gate.lock()
            check(unlock(a), "unlocked again during the scan")
            let run = runner.run
            check(await pending.value.error == RemoteGate.locked, "a pending \(name) does not cross over")
            check(web.target == nil && !runner.working && runner.run == run, "and shows and starts nothing")
            Fake.scan = 0
        }
        Fake.slowIndex = true
        let crossing = Task { await call("chain", press, from: a) }
        await until("the steps are being worked out") { runner.working }
        gate.lock()
        check(unlock(a), "unlocked again meanwhile")
        Fake.slowIndex = false
        check(await crossing.value.error == RemoteGate.locked && !runner.working && !runner.review, "a chain being worked out does not cross over")

        // The gate is looked at right before each press, whatever closed it.
        Fake.pressed = []
        var open = true
        func shut(_ goal: String, _ pressed: [String], _ name: String) async {
            open = true
            runner.local(Fake.app, goal: goal, chat: { open }) {}
            await until(name + ": asks") { runner.review }
            runner.approve()
            await until(name + ": ends") { !runner.working }
            check(runner.ending == .failed && runner.detail == AppFailure.locked.rawValue && Fake.pressed == pressed, name)
            Fake.pressed = []
            Fake.onPress = {}; Fake.onItem = {}; Fake.onScan = {}
        }
        Fake.onPress = { open = false }
        await shut("zoom in then zoom out", ["900"], "closed between two steps")
        Fake.onItem = { open = false }
        await shut("zoom in", [], "closed while the menu item is looked for")
        Fake.onPress = { Fake.onItem = { Fake.menusOff = true; open = false; Task { @MainActor in Fake.menusOff = false; Fake.onItem = {} } } }
        await shut("zoom in then zoom out", ["900"], "closed while a menu item is waited for")
        Fake.onPress = {}
        open = true
        runner.local(Fake.app, goal: "press highlight", chat: { open }) {}
        await until("a button chain asks") { runner.review }
        Fake.onScan = { open = false }
        runner.approve()
        await until("a button chain ends") { !runner.working }
        check(runner.ending == .failed && runner.detail == AppFailure.locked.rawValue && Fake.pressed.isEmpty, "closed while the buttons are read")
        Fake.onScan = {}
        // The real unlock, moved on between two steps by the same app.
        await pair()
        Fake.onPress = { gate.lock(); check(unlock(a), "unlocked again between two steps") }
        _ = await call("approve_step", ["stepId": id], from: a)
        await until("the chain ends") { !runner.working }
        check(Fake.pressed == ["900"], "nothing is pressed under the next unlock")
        Fake.pressed = []
        Fake.onPress = {}

        // Refused words in other forms, and a Mac that is not used in English.
        Fake.buttons.append(Fake.button("Resend", 204))
        check(await call("chain", ["app": "Notes", "steps": "press resend"], from: a).error == ChainFailure.chat.rawValue && Fake.pressed.isEmpty, "Resend is refused from a chat")
        runner.local(Fake.app, goal: "press resend") {}
        await until("Resend is still offered at the Mac") { runner.review }
        runner.stop()
        await until("stopped again") { !runner.working }
        for language in ["fr-FR", nil] {
            ChainRunner.language = { language }
            let run = runner.run
            check(await call("chain", press, from: a).error == ChainFailure.language.rawValue && runner.run == run, "no chain from a chat in another language")
            runner.local(Fake.app, goal: "press highlight") {}
            await until("a local chain in any language") { runner.review }
            runner.stop()
            await until("and stopped") { !runner.working }
        }
        ChainRunner.language = { "en-AU" }

        // An app whose developer could not be read.
        let unsigned = "That app's developer could not be confirmed. Open it at the Mac instead."
        let spot: [String: Any] = ["app": "SharePoint", "place": "Wombatglen"]
        for (name, args) in [("open_website", site), ("open_place", spot)] {
            web.signed = false
            check(await call(name, args, from: a).error == unsigned && web.target == nil, "not prepared: " + name)
            web.signed = true
            step = await call(name, args, from: a)
            id = text(step.result["stepId"])
            web.signed = false
            check(await call("approve_step", ["stepId": id], from: a).error == unsigned && web.target == nil && state(id) == "cancelled", "not approved: " + name)
            web.signed = true
        }

        // A slow scan of the apps.
        Fake.scan = 11
        let start = ContinuousClock.now
        async let slowSite = call("open_website", ["request": "open ozbargain"], from: a)
        async let slowChain = call("chain", press, from: a)
        let errors = await [slowSite.error, slowChain.error]
        let took = start.duration(to: .now)
        check(errors.allSatisfy { $0 == "The Mac is still reading its apps. Try again in a moment." }, "a slow scan is answered, for a website and a chain")
        check(took < .seconds(10), "in time")
        check(!runner.working, "and starts nothing")

        print("\(passed) remote step checks passed; nothing was shown, pressed or opened.")
    }
}

import AppKit
import Combine

/// The tools an unlocked chat may use: open a website, open a saved place and run a
/// command chain. Each one first shows its plan on the Mac, in the same panel a request
/// made here uses, and tells the chat that plan with a one-use id. A second call runs it,
/// only while the panel still shows exactly what the chat was told. No call waits on a person.
/// A step belongs to the connected app that prepared it and to the unlock it was prepared under.
@MainActor final class RemoteAdvanced {
    static let shared = RemoteAdvanced()
    static let lifetime: TimeInterval = 120
    /// How long preparing a step may hold its reply.
    private static let patience = Duration.seconds(8)
    private static let busy = "Finish the current review on the Mac first."
    private static let changed = "The plan changed on the Mac. Prepare it again."
    private static let partly = "What was already pressed or typed stays as it is."
    private static let unsigned = "That app's developer could not be confirmed. Open it at the Mac instead."
    private static let noChain = "No chain of that app's own commands fits that request. Nothing was pressed."

    private enum State: String {
        case preparing, waiting = "awaiting_approval", running, completed, opened, unconfirmed = "open_requested", failed, cancelled, expired
        var ended: Bool { ![.preparing, .waiting, .running].contains(self) }
    }
    private enum Plan {
        case link(WebPlan.Target, browser: String)
        case chain(run: UUID, app: String)
    }
    private struct Step {
        let id = UUID().uuidString.lowercased()
        /// The unlock it was made under. It is dead under any other.
        let pass: UnlockGate.Pass
        let plan: Plan
        var state: State
        var detail = ""
        /// When the plan was ready for approval. The time allowed for a yes is counted from here.
        var since = Date()
        /// What a website or place step opens, as the chat was told it. Repeated in every receipt.
        var facts = [String: Any]()
        /// The labels of a chain, once the chat has been given them.
        var told: [String]?
        var approved = false
        /// The web panel's count of addresses handed over, read just before this one was.
        var handed = 0
    }
    /// The one step a chat has prepared, kept after it ends so its result can be read.
    private var step: Step?
    /// How earlier steps ended, for the activity list, which holds no more entries than this.
    private var past = [(id: String, result: [String: Any])]()
    /// Ends at the first change of the web panel's address, so an identical plan
    /// opened later by the person at the Mac is never taken for this one.
    private var link: AnyCancellable?
    private var watch: Task<Void, Never>?

    func run(_ name: String, _ args: [String: Any], pass: UnlockGate.Pass, ready: @escaping @MainActor () -> Bool) async throws -> [String: Any] {
        try same(pass)
        sync()
        switch name {
        case "missionx_open_website": return try await website(args, pass, ready)
        case "missionx_open_place": return try place(args, pass, ready)
        case "missionx_chain": return try await chain(args, pass, ready)
        case "missionx_step_status":
            // The same optional wait as a screen task's status.
            var plain = args
            plain["id"] = plain.removeValue(forKey: "stepId")
            guard let id = args["stepId"] as? String, let wait = ScreenTask.statusArguments(plain) else {
                throw RemoteRefusal("Supply the step ID, and a wait of 0 to 10 seconds.")
            }
            return try await settle(id, pass, until: .now.advanced(by: .seconds(wait)))
        case "missionx_approve_step": return try await approve(try named(args, pass))
        case "missionx_cancel_step": return try cancel(try named(args, pass))
        case "missionx_list_places":
            guard args.isEmpty else { throw RemoteRefusal("This tool takes no arguments.") }
            // Names only. An address can hold tenant and thread ids.
            return ["places": AppPlaces.current.prefix(200).compactMap { place in
                place.app.map { ["place": place.name, "kind": place.kind, "app": $0.name] }
            }]
        default: throw RemoteRefusal("Unknown MissionX tool.")
        }
    }

    /// Forgets the step, closing its panel or stopping its chain when they are still its own.
    func drop() {
        sync()
        dismiss()
        if let step {
            // An address macOS was already asked to open stays unconfirmed. Anything else stops here.
            if case .link = step.plan, step.state == .running { keep(step, ["state": "open_requested"]) }
            else {
                if !step.state.ended { end(.cancelled, step.state == .running ? Self.partly : "It was dropped before it was approved. Nothing was opened or run.") }
                self.step.map { keep($0, describe($0)) }
            }
        }
        watch?.cancel()
        watch = nil
        step = nil
    }
    private func keep(_ step: Step, _ result: [String: Any]) {
        past.append((step.id, result))
        if past.count > ActivityLog.limit { past.removeFirst() }
    }

    /// Where a step has got to, for the activity list. Reading it is not telling a chat the steps.
    func snapshot(_ id: String) -> [String: Any]? {
        sync()
        if let step, step.id == id { return describe(step) }
        return past.last { $0.id == id }?.result
    }

    // MARK: Preparing

    /// After every pause, and right before anything is shown, kept or pressed: the unlock this
    /// call was admitted under is still the one that is open.
    private func same(_ pass: UnlockGate.Pass) throws {
        guard RemoteGate.shared.open(for: pass) else { throw RemoteRefusal(RemoteGate.locked) }
    }
    /// Checked in the same breath as the panel is shown, with no pause in between.
    private func clear(_ pass: UnlockGate.Pass, _ ready: () -> Bool) throws {
        try same(pass)
        sync()
        guard AppNavigator.available(true), ready(), !FloatingAssistant.shared.isVisible, !OfficeStudio.shared.visible, !OfficeStudio.shared.busy,
              !ScreenTask.shared.working, !ChainRunner.shared.working, ownPanel || (WebOpener.shared.target == nil && WebOpener.shared.problem.isEmpty)
        else { throw RemoteRefusal(Self.busy) }
    }

    /// The installed apps. A read that is not done in time is left to finish unused, so the reply never waits for it.
    private static func apps(by end: ContinuousClock.Instant) async throws -> [InstalledApp] {
        let found = await withCheckedContinuation { (reply: CheckedContinuation<[InstalledApp]?, Never>) in
            var waiting: CheckedContinuation<[InstalledApp]?, Never>? = reply
            @MainActor func answer(_ apps: [InstalledApp]?) {
                waiting?.resume(returning: apps)
                waiting = nil
            }
            Task { @MainActor in answer(await Task.detached { InstalledLibrary.scan() }.value) }
            Task { @MainActor in
                try? await Task.sleep(until: end, clock: .continuous)
                answer(nil)
            }
        }
        guard let found else { throw RemoteRefusal("The Mac is still reading its apps. Try again in a moment.") }
        return found
    }

    private func website(_ args: [String: Any], _ pass: UnlockGate.Pass, _ ready: @escaping @MainActor () -> Bool) async throws -> [String: Any] {
        let end = ContinuousClock.now.advanced(by: Self.patience)
        guard WebRequest.enabled else { throw RemoteRefusal("Turn on Open Websites on Request in the MissionX menu on this Mac first.") }
        guard Set(args.keys).union(["browser"]) == ["request", "browser"], let text = args["request"] as? String,
              args["browser"] == nil || (args["browser"] as? String).flatMap(AwayRequest.clean) != nil,
              var request = WebRequest.parse(text) ?? WebRequest.parse("open " + text) else {
            throw RemoteRefusal("I could not read that as a website request.")
        }
        if let browser = args["browser"] as? String {
            request.browser = browser
            request.marked = true
        }
        if !request.marked {
            let apps = try await Self.apps(by: end)
            try same(pass)
            guard WebOpener.apps(named: request, in: apps).isEmpty else {
                throw RemoteRefusal("That name is an app on this Mac. Use missionx_do to open it.")
            }
            request.marked = true
        }
        try clear(pass, ready)
        drop()
        WebOpener.shared.begin(request)
        try shown(pass) { target, browser in
            var facts: [String: Any] = ["address": target.url.absoluteString, "host": target.host, "browser": browser]
            if let words = target.words { facts["search"] = words }
            return facts
        }
        return receipt()
    }

    /// A name just as `missionx_list_places` gives it. Such a name is never read as part of a sentence.
    private static func listed(_ name: String, in app: String) -> AppPlaceRequest? {
        AppPlaces.current.first { $0.name == name && $0.app?.aliases.contains(app.lowercased()) == true }
            .map { AppPlaceRequest(place: $0, written: nil) }
    }
    private func place(_ args: [String: Any], _ pass: UnlockGate.Pass, _ ready: @escaping @MainActor () -> Bool) throws -> [String: Any] {
        guard Set(args.keys) == ["app", "place"], let app = (args["app"] as? String).flatMap(AwayRequest.clean),
              let place = args["place"] as? String,
              let request = Self.listed(place, in: app) ?? AppPlaceRequest.parse("open \(place) in \(app)") else {
            throw RemoteRefusal("No saved place matches that. Places are saved in My Places on the Mac.")
        }
        try clear(pass, ready)
        drop()
        WebOpener.shared.begin(request)
        try shown(pass) { target, browser in
            // The host only. The full address can hold tenant and thread ids.
            let web = ["http", "https"].contains(target.url.scheme ?? "")
            return ["place": request.place.name, "kind": request.place.kind, "opensIn": browser, "host": web ? target.host : ""]
        }
        return receipt()
    }

    /// Keeps what the web panel shows now as the step, or returns the panel's own refusal.
    private func shown(_ pass: UnlockGate.Pass, _ facts: (WebPlan.Target, String) -> [String: Any]) throws {
        let opener = WebOpener.shared
        guard let target = opener.target else {
            let why = opener.problem
            opener.cancel()
            throw RemoteRefusal(why.isEmpty ? "The Mac could not prepare that. Try again." : why)
        }
        // Open compares the app's developer with the one read here, which proves nothing if it was not read.
        guard opener.signed else {
            opener.cancel()
            throw RemoteRefusal(Self.unsigned)
        }
        // Reading the signatures can take a while.
        guard RemoteGate.shared.open(for: pass) else {
            opener.cancel()
            throw RemoteRefusal(RemoteGate.locked)
        }
        var new = Step(pass: pass, plan: .link(target, browser: opener.browser), state: .waiting)
        new.facts = facts(target, opener.browser)
        let id = new.id
        step = new
        link = opener.$target.dropFirst().sink { [weak self] next in self?.moved(id, to: next) }
        follow(id)
    }

    private func chain(_ args: [String: Any], _ pass: UnlockGate.Pass, _ ready: @escaping @MainActor () -> Bool) async throws -> [String: Any] {
        // Finding the app counts too, so the reply is always in time.
        let end = ContinuousClock.now.advanced(by: Self.patience)
        guard ChainRunner.enabled else { throw RemoteRefusal("Turn on Command Chains (Experimental) in the MissionX menu on this Mac first.") }
        guard Set(args.keys) == ["app", "steps"], let spoken = args["app"] as? String, AwayRequest.clean(spoken) != nil,
              let goal = (args["steps"] as? String).flatMap(ScreenPolicy.task) else {
            throw RemoteRefusal("Name one app and say its steps in one short line.")
        }
        // The refused commands are known by their English names.
        guard CommandIndex.readable(ChainRunner.language()) else { throw ChainFailure.language }
        guard AXIsProcessTrusted() else { throw AppFailure.accessibility }
        // Refused here so the app is not even brought to the front. The plan checks it again.
        guard !CommandIndex.blocked([goal]) else { throw RemoteRefusal(Self.noChain) }
        let apps = try await Self.apps(by: end)
        try same(pass)
        let match = AppHelp.named(apps, spoken)
        guard let app = match.app else { throw AppTool.unclear(match.choices) }
        guard !ScreenPolicy.protected(app.id) else { throw ScreenFailure.protectedApp }
        try clear(pass, ready)
        drop()
        let runner = ChainRunner.shared, earlier = runner.run
        var id = ""
        // Runs later, when the app has been read and no chain fits. The screen route is never taken.
        runner.local(app, goal: goal, chat: { RemoteGate.shared.open(for: pass) }) { [weak self] in
            guard let self, self.step?.id == id else { return }
            self.end(.failed, Self.noChain)
        }
        guard runner.run != earlier else { throw RemoteRefusal(Self.busy) }
        guard RemoteGate.shared.open(for: pass) else {
            runner.stop()
            throw RemoteRefusal(RemoteGate.locked)
        }
        let new = Step(pass: pass, plan: .chain(run: runner.run, app: app.name), state: .preparing)
        id = new.id
        step = new
        follow(id)
        let result = try await settle(id, pass, until: end)
        if result["state"] as? String == State.failed.rawValue {
            throw RemoteRefusal(result["detail"] as? String ?? Self.noChain)
        }
        return result
    }

    // MARK: Following

    /// Brings the step up to date with the panel or the chain it stands for.
    private func sync() {
        guard let now = step, !now.state.ended else { return }
        if case .chain(let run, _) = now.plan {
            let runner = ChainRunner.shared
            guard runner.run == run else { end(.failed, "The Mac started something else, so the result was not recorded."); return }
            if let ending = runner.ending {
                switch ending {
                case .completed: end(.completed, runner.detail)
                case .failed: end(.failed, runner.detail)
                case .cancelled: end(.cancelled, runner.detail)
                }
                return
            }
            if runner.review && !now.approved {
                if now.state == .preparing { step?.since = Date() }
                step?.state = .waiting
            } else { step?.state = runner.steps.isEmpty ? .preparing : .running }
        }
        if let current = step, current.state == .waiting, Date().timeIntervalSince(current.since) >= Self.lifetime {
            dismiss()
            end(.expired, "Nobody approved it in time. Nothing was opened or run.")
        }
    }
    private func end(_ state: State, _ detail: String) {
        step?.state = state
        step?.detail = detail
    }

    /// The web panel's address changed for the first time since this step was prepared.
    private func moved(_ id: String, to target: WebPlan.Target?) {
        guard let step, step.id == id, !step.state.ended else { return }
        link = nil
        let problem = WebOpener.shared.problem
        if target != nil { end(.cancelled, "The plan was changed on the Mac.") }
        else if !problem.isEmpty {
            end(.failed, problem)
            // Its own message is closed once the panel has finished changing. A panel that shows
            // anything else by then belongs to the person at the Mac.
            let turn = WebOpener.shared.turn
            Task { @MainActor in
                let opener = WebOpener.shared
                if opener.turn == turn, opener.target == nil, opener.problem == problem { opener.cancel() }
            }
        }
        else if step.state == .running {
            if WebOpener.shared.handed > step.handed { end(.opened, "") }
            // macOS was already asked to open it, and may still do so.
            else { end(.unconfirmed, "The panel on the Mac closed before the open was confirmed. It may still have opened.") }
        }
        else { end(.cancelled, "It was opened or closed on the Mac.") }
    }

    /// Watches one step until it ends: its two minutes, and the unlock it depends on.
    private func follow(_ id: String) {
        watch?.cancel()
        watch = Task { [weak self] in
            while true {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, !Task.isCancelled, let step = self.step, step.id == id, !step.state.ended else { return }
                guard RemoteGate.shared.open(for: step.pass) else { self.drop(); return }
                self.sync()
            }
        }
    }

    /// True while the web panel is the one this step opened. A step that has ended owns no panel.
    private var ownPanel: Bool {
        guard let step, !step.state.ended, case .link(let target, let browser) = step.plan else { return false }
        return WebOpener.shared.target == target && WebOpener.shared.browser == browser
    }
    /// Closes what this step has on screen. A panel opened at the Mac is left alone.
    private func dismiss() {
        let own = ownPanel
        link = nil
        if own { WebOpener.shared.cancel() }
        if let step, case .chain(let run, _) = step.plan, ChainRunner.shared.run == run, ChainRunner.shared.working { ChainRunner.shared.stop() }
    }

    // MARK: Answering

    private func named(_ args: [String: Any], _ pass: UnlockGate.Pass) throws -> Step {
        guard Set(args.keys) == ["stepId"], let id = args["stepId"] as? String else { throw RemoteRefusal("Supply only the step ID.") }
        guard let step, step.id == id, step.pass == pass else { throw RemoteRefusal("That step is no longer available. Prepare it again.") }
        return step
    }

    /// What the chat is told. A chain can be approved only after this has given its steps.
    private func receipt() -> [String: Any] {
        guard let step else { return ["state": State.cancelled.rawValue] }
        let result = describe(step)
        if step.state == .waiting, case .chain = step.plan { self.step?.told = result["steps"] as? [String] }
        return result
    }
    private func describe(_ step: Step) -> [String: Any] {
        var result: [String: Any] = step.facts
        result["state"] = step.state.rawValue
        result["stepId"] = step.id
        if !step.detail.isEmpty { result["detail"] = step.detail }
        if case .chain(let run, let app) = step.plan {
            let steps = ChainRunner.shared.run == run ? ChainRunner.shared.steps : step.told ?? []
            result["app"] = app
            result["steps"] = steps
        }
        if step.state == .waiting { result["expiresInSeconds"] = max(0, Int(Self.lifetime - Date().timeIntervalSince(step.since))) }
        return result
    }

    /// Holds the reply while the step is being prepared or is running, for a few seconds at most.
    private func settle(_ id: String, _ pass: UnlockGate.Pass, until end: ContinuousClock.Instant) async throws -> [String: Any] {
        while true {
            try same(pass)
            sync()
            guard let step, step.id == id, step.pass == pass else { throw RemoteRefusal("That step is no longer available. Prepare it again.") }
            if ![.preparing, .running].contains(step.state) || ContinuousClock.now >= end { return receipt() }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private func approve(_ asked: Step) async throws -> [String: Any] {
        guard RemoteGate.shared.open(for: asked.pass), AppNavigator.available(true) else { throw RemoteRefusal(RemoteGate.locked) }
        func stale() -> RemoteRefusal {
            drop()
            return RemoteRefusal(Self.changed)
        }
        switch asked.state {
        case .waiting: break
        case .preparing: throw RemoteRefusal("The plan is not ready yet. Check the step first.")
        case .running, .completed, .opened, .unconfirmed: throw RemoteRefusal("That step was already used. Prepare it again.")
        case .expired: throw RemoteRefusal("That step expired. Prepare it again.")
        case .failed, .cancelled: throw stale()
        }
        switch asked.plan {
        case .chain(let run, _):
            let runner = ChainRunner.shared
            guard let told = asked.told else { throw RemoteRefusal("The plan is not ready yet. Check the step first.") }
            guard ChainRunner.enabled, runner.run == run, runner.review, runner.steps == told else { throw stale() }
            try same(asked.pass)
            step?.approved = true
            step?.state = .running
            runner.approve()
            return receipt()
        case .link:
            let opener = WebOpener.shared
            guard ownPanel, opener.problem.isEmpty, opener.placed || WebRequest.enabled else { throw stale() }
            guard opener.signed else {
                drop()
                throw RemoteRefusal(Self.unsigned)
            }
            try same(asked.pass)
            step?.handed = opener.handed
            opener.open()
            // The address is handed over later. Anything that ended the panel already is a refusal.
            guard let now = step, now.id == asked.id else { throw stale() }
            guard now.state == .waiting else {
                let why = now.state == .failed ? now.detail : Self.changed
                drop()
                throw RemoteRefusal(why)
            }
            step?.state = .running
            let end = ContinuousClock.now.advanced(by: .seconds(3))
            while step?.id == asked.id, step?.state == .running, ContinuousClock.now < end {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard let after = step, after.id == asked.id else { return ["state": "open_requested", "stepId": asked.id] }
            if after.state == .failed {
                drop()
                throw RemoteRefusal(after.detail)
            }
            if [.cancelled, .unconfirmed].contains(after.state) { return receipt() }
            return ["state": after.state == .opened ? "opened" : "open_requested", "stepId": asked.id]
        }
    }

    private func cancel(_ asked: Step) throws -> [String: Any] {
        switch asked.state {
        case .completed, .opened: throw RemoteRefusal("That step has already finished.")
        case .unconfirmed: throw RemoteRefusal("The Mac was already asked to open it.")
        case .running:
            if case .link = asked.plan { throw RemoteRefusal("The Mac was already asked to open it.") }
        // It ended on its own, and how it ended stays on record.
        case .failed, .cancelled, .expired: return receipt()
        case .preparing, .waiting: break
        }
        dismiss()
        end(.cancelled, asked.state == .running ? Self.partly : "")
        return receipt()
    }
}

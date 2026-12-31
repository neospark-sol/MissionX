import SwiftUI
import AppKit

@MainActor final class ScreenTask: ObservableObject {
    static let shared = ScreenTask()
    private struct Receipt {
        let id: String
        let app: String
        var state = "running"
        var message = "Starting"
        var sources: [String] = []
        var steps: [[String:String]] = []
        var scans = 0
        var expires = Date().addingTimeInterval(600)
        var result: [String:Any] {
            ["id":id,"appId":app,"state":state,"message":message,"helpSources":sources,"steps":steps,
             "windowScans":scans,"requiresLocalConfirmation":state == "needs_review"]
        }
    }
    private var receipts = [String:Receipt]()
    private var job: Task<Void,Never>?
    private var watch: Task<Void,Never>?
    private var panel: NSPanel?
    private var approval: CheckedContinuation<Bool,Never>?
    private var current: String?
    @Published private(set) var title = ""
    @Published private(set) var detail = ""
    @Published private(set) var review = ""
    @Published private(set) var working = false

    func handle(_ name: String, _ args: [String:Any]) throws -> [String:Any] {
        guard AppNavigator.available(true) else { throw AppFailure.locked }
        guard name == "missionx_screen_task", Set(args.keys) == ["appId","task"],
              let id = args["appId"] as? String, InstalledLibrary.validID(id),
              let goal = args["task"] as? String else { throw ScreenFailure.invalid }
        return try start(id,goal:goal,remote:true)
    }
    /// `waitSeconds` is optional, 0 to 10. Anything else is rejected.
    static func statusArguments(_ args: [String:Any]) -> Int? {
        if Set(args.keys) == ["id"] { return 0 }
        guard Set(args.keys) == ["id","waitSeconds"], let number = args["waitSeconds"] as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue == Double(number.intValue),
              (0...10).contains(number.intValue) else { return nil }
        return number.intValue
    }
    /// The current receipt of a task that has not expired.
    func snapshot(_ id: String) -> [String:Any]? {
        guard let r = receipts[id], r.expires > Date() else { return nil }
        return r.result
    }
    /// Holds the reply until the task leaves `running` or the wait ends, so a voice
    /// client usually gets the outcome from one call. It never presses anything.
    func status(_ args: [String:Any]) async throws -> [String:Any] {
        guard let wait = Self.statusArguments(args), args["id"] is String else { throw ScreenFailure.invalid }
        return try await settle(args["id"] as? String ?? "", wait: wait)
    }
    func settle(_ id: String, wait: Int) async throws -> [String:Any] {
        let end = ContinuousClock.now.advanced(by:.seconds(wait))
        while true {
            guard AppNavigator.available(true) else { throw AppFailure.locked }
            guard let result = snapshot(id) else { throw ScreenFailure.expired }
            if result["state"] as? String != "running" || ContinuousClock.now >= end { return result }
            try? await Task.sleep(for:.milliseconds(250))
        }
    }
    func local(_ app: InstalledApp, goal: String) {
        do { _ = try start(app.id,goal:goal,remote:false) }
        catch {
            if working { panel?.orderFrontRegardless(); NSSound.beep(); return }
            title = app.name
            detail = error.localizedDescription
            show()
        }
    }
    private func start(_ appID: String, goal: String, remote: Bool) throws -> [String:Any] {
        // A command chain and a screen task never press things at the same time.
        guard !working, !ChainRunner.shared.working, !Palette.shared.model.busy, Palette.shared.model.window?.attachedSheet == nil,
              !OfficeStudio.shared.busy, !FloatingAssistant.shared.isVisible else { throw AppFailure.busy }
        guard let task = ScreenPolicy.task(goal) else { throw ScreenFailure.invalid }
        guard !ScreenPolicy.protected(appID) else { throw ScreenFailure.protectedApp }
        guard AppNavigator.available(remote) else { throw AppFailure.locked }
        guard AXIsProcessTrusted() else { throw AppFailure.accessibility }
        guard WindowPreview.authorized else { throw ScreenFailure.capture }
        guard ModelProvider.available else { throw ScreenFailure.model }
        let id = UUID().uuidString.lowercased()
        receipts = receipts.filter { $0.value.expires > Date() }
        if receipts.count >= 40, let first = receipts.values.min(by:{ $0.expires < $1.expires }) { receipts[first.id] = nil }
        receipts[id] = Receipt(id:id,app:appID)
        current = id
        working = true
        review = ""
        title = remote ? "MissionX  ·  Connected chat" : "MissionX  ·  Screen task"
        detail = "Checking the selected app…"
        show()
        job = Task {
            do {
                let apps = await Task.detached { InstalledLibrary.scan() }.value
                try Task.checkCancellation()
                guard let app = apps.first(where:{ $0.id == appID }) else { throw AppFailure.missing }
                title = app.name + (remote ? "  ·  Connected chat" : "  ·  Screen task")
                try await run(app,goal:task,id:id,remote:remote)
                finish(id,"completed","Requested controls pressed. Check the app for the result.")
            } catch is CancellationError { finish(id,"cancelled","Stopped.") }
            catch { finish(id,"failed",error.localizedDescription) }
        }
        watch = Task {
            let start = ContinuousClock.now
            while !Task.isCancelled && current == id {
                try? await Task.sleep(for:.milliseconds(200))
                guard !Task.isCancelled, current == id else { return }
                if !AppNavigator.available(remote) || start.duration(to:.now) > .seconds(150) {
                    stop(); return
                }
            }
        }
        return ["id":id,"state":"running"]
    }
    private func run(_ app: InstalledApp, goal: String, id: String, remote: Bool) async throws {
        update(id,"Opening \(app.name) and looking up help…")
        _ = try await AppNavigator.perform(app,actionID:nil,remote:remote)
        for _ in 0..<30 {
            if (try? ScreenScanner.focused(app,remote:remote)) != nil { break }
            try await Task.sleep(for:.milliseconds(100))
        }
        try await Task.sleep(for:.milliseconds(300))
        let original = try ScreenScanner.focused(app,remote:remote)
        let topics = await Task.detached { AppHelp.find(app,query:goal) }.value
        try Task.checkCancellation()
        var help = topics.prefix(3).map { $0.title + " " + $0.detail }
        var sources = Set(topics.prefix(3).map(\.source))
        if let guide = app.guide {
            help.append(contentsOf:guide.steps.prefix(2)); sources.insert("Quick guide")
        }
        receipts[id]?.sources = sources.sorted()
        let context = ([goal, app.name] + help).joined(separator:" ")
        var previous = [String]()
        for step in 1...ScreenPolicy.limit {
            try Task.checkCancellation()
            update(id,"Step \(step)  ·  Reading the window and menus…")
            let shot = try await ScreenScanner.capture(app,remote:remote,context:context)
            guard CFEqual(shot.ref.window,original.window), shot.ref.app == original.app else { throw ScreenFailure.changed }
            receipts[id]?.scans += 1
            guard !shot.controls.isEmpty else { throw ScreenFailure.missing }
            update(id,"Step \(step)  ·  \(ModelProvider.label) is matching the controls to your request…")
            let options = shot.controls.map(\.label)
            let choice = try await Task.detached { [help,previous] in
                try ScreenPolicy.choose(app:app.id,goal:goal,help:help,options:options,previous:previous)
            }.value
            try Task.checkCancellation()
            try ScreenScanner.verify(shot.ref,app:app,remote:remote,frame:shot.frame)
            let selected = shot.controls[choice.index]
            let auto = !selected.visual && ScreenPolicy.automatic(appID:app.id,path:selected.path,buttonID:selected.identifier)
            if !auto {
                receipts[id]?.state = "needs_review"
                update(id,"Review this step on your Mac.")
                review = selected.label
                let allow = await withCheckedContinuation { approval = $0 }
                guard allow, current == id else { throw CancellationError() }
                receipts[id]?.state = "running"
            }
            try Task.checkCancellation()
            update(id,"Checking \(selected.label) again…")
            let result = try await ScreenScanner.press(selected,before:shot,app:app,remote:remote,context:context)
            receipts[id]?.steps.append(["control":selected.label,"result":result,
                "source":selected.visual ? "OCR + Accessibility" : "Accessibility","approval":auto ? "navigation" : "local"])
            previous.append(selected.label)
            if choice.last { return }
        }
        throw ScreenFailure.limit
    }
    private func update(_ id: String, _ text: String) {
        guard current == id else { return }
        detail = text
        receipts[id]?.message = text
    }
    private func finish(_ id: String, _ state: String, _ text: String) {
        guard current == id else { return }
        receipts[id]?.state = state
        update(id,text)
        current = nil
        working = false
        review = ""
        watch?.cancel(); watch = nil; job = nil
        let old = panel
        if state != "failed" {
            Task { [weak self,weak old] in
                try? await Task.sleep(for:.seconds(3))
                if self?.panel === old && self?.working == false { old?.orderOut(nil) }
            }
        }
    }
    func approve() {
        let pending = approval
        approval = nil; review = ""
        pending?.resume(returning:true)
    }
    func stop() {
        if let id = current {
            job?.cancel()
            let pending = approval
            approval = nil
            pending?.resume(returning:false)
            finish(id,"cancelled","Stopped. Earlier presses may have taken effect.")
        }
        panel?.orderOut(nil)
    }
    private func show() {
        panel?.orderOut(nil)
        let win = NSPanel(contentRect:NSRect(x:0,y:0,width:370,height:158),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        win.level = .floating
        win.hidesOnDeactivate = false
        win.isMovableByWindowBackground = true
        win.backgroundColor = .clear
        win.isOpaque = false
        win.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        win.contentView = NSHostingView(rootView:ScreenHUD(model:self))
        let bounds = NSScreen.main?.visibleFrame ?? .zero
        win.setFrameTopLeftPoint(NSPoint(x:bounds.maxX-390,y:bounds.maxY-16))
        panel = win
        win.orderFrontRegardless()
    }
}

private struct ScreenHUD: View {
    @ObservedObject var model: ScreenTask
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Image(systemName:"viewfinder").foregroundStyle(.cyan)
                Text(model.title).font(.headline).lineLimit(1)
                Spacer()
                if model.working && model.review.isEmpty { ProgressView().controlSize(.small) }
            }
            Text(model.review.isEmpty ? model.detail : "Allow this single press?").lineLimit(3)
            if !model.review.isEmpty { Text(model.review).fontWeight(.semibold).foregroundStyle(.orange).lineLimit(2).truncationMode(.middle).help(model.review) }
            Spacer(minLength:0)
            HStack {
                Button(model.working ? "Stop" : "Dismiss") { model.stop() }
                Spacer()
                if !model.review.isEmpty {
                    Button("Press once") { model.approve() }.buttonStyle(.borderedProminent)
                } else { Text("Screen stays on this Mac").font(.caption).foregroundStyle(.secondary) }
            }
        }.padding(16).frame(width:370,height:158).background(.ultraThickMaterial,in:RoundedRectangle(cornerRadius:16))
            .environment(\.colorScheme,.dark)
    }
}

import AppKit
import ApplicationServices

enum AppFailure: String, Error, LocalizedError {
    case locked = "Unlock this Mac and keep Remote Control enabled for chat requests."
    case missing = "No unique installed app matches this ID. Refresh the app library."
    case signature = "This app’s signature could not be verified. Open it yourself in Finder."
    case busy = "Wait for the current app action to finish."
    case unsupported = "That action is unavailable in this app. Search its help for other options."
    case accessibility = "Allow MissionX in Accessibility settings to operate app menus."
    case focus = "The app is not active or has an open dialog. Check the app on your Mac."
    case launch = "macOS could not open this app. Check it in Finder."
    var errorDescription: String? { rawValue }
}

@MainActor enum AppNavigator {
    private static var busy = false
    static func available(_ remote: Bool) -> Bool {
        !Task.isCancelled && AwayMode.shared.console == .unlocked && (!remote || RemoteAvailability.shared.listening)
    }
    /// The one enabled menu item at this path of titles, or nil. Used by fixed actions and by command chains.
    static func item(_ app: NSRunningApplication, _ path: [String]) -> AXUIElement? {
        guard let first = path.first, path.count >= 2 else { return nil }
        let process = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(process,0.15)
        guard let bar = process.value(kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        let heads = (bar as! AXUIElement).children.filter { $0.role == kAXMenuBarItemRole && $0.title == first }
        guard heads.count == 1, var node = heads.first else { return nil }
        let dots = CharacterSet(charactersIn:".… ")
        for label in path.dropFirst() {
            // "Open…" and "Open" name the same item, whichever way the path was written.
            let wanted = label.trimmingCharacters(in:dots)
            let entries = node.children.filter { $0.role == kAXMenuRole }.flatMap(\.children).filter {
                guard $0.role == kAXMenuItemRole, let title = $0.title else { return false }
                return title.trimmingCharacters(in:dots).caseInsensitiveCompare(wanted) == .orderedSame
            }
            guard entries.count == 1, let next = entries.first else { return nil }
            node = next
        }
        guard node.value(kAXEnabledAttribute) as? Bool == true,
              !node.children.contains(where: { $0.role == kAXMenuRole }) else { return nil }
        return node
    }

    static func actions(_ app: InstalledApp, inspect: Bool = true) -> [AppNavigation] {
        var list = AppNavigation.known[app.id] ?? []
        if inspect, available(false), AXIsProcessTrusted(), let active = app.running {
            list += AppNavigation.standard.filter { item(active,$0.menu) != nil }
        }
        return list
    }

    private static func check(_ live: NSRunningApplication, _ app: InstalledApp, remote: Bool) -> Bool {
        guard available(remote), live.isActive, !live.isTerminated, live.bundleIdentifier == app.id,
              live.bundleURL?.resolvingSymlinksInPath().path == app.url.path else { return false }
        let ax = AXUIElementCreateApplication(live.processIdentifier)
        AXUIElementSetMessagingTimeout(ax,0.25)
        guard let value = ax.value(kAXFocusedWindowAttribute), CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return app.id == "com.apple.finder"
        }
        let window = value as! AXUIElement
        return window.role == kAXWindowRole && window.subrole != kAXDialogSubrole &&
            window.value(kAXModalAttribute) as? Bool != true && !window.children.contains { $0.role == kAXSheetRole }
    }

    // Teams tabs can be reordered. Match a named control inside the app bar
    // only, never a message, search result, channel name or web link.
    private static func teamsTab(_ live: NSRunningApplication, label: String) -> AXUIElement? {
        let ax = AXUIElementCreateApplication(live.processIdentifier)
        AXUIElementSetMessagingTimeout(ax,0.15)
        guard let value = ax.value(kAXFocusedWindowAttribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        func named(_ el: AXUIElement, _ label: String) -> Bool {
            el.title == label || el.value(kAXDescriptionAttribute) as? String == label
        }
        var nodes = [value as! AXUIElement]
        let deadline = Date().addingTimeInterval(2)
        for _ in 0..<28 {
            var next: [AXUIElement] = []
            for el in nodes.prefix(90) {
                guard Date() < deadline else { return nil }
                let role = el.role ?? ""
                if role == kAXGroupRole && el.subrole == "AXLandmarkNavigation" && named(el,"Apps") {
                    var tabs = [AXUIElement]()
                    for group in el.children where named(group,label) {
                        for button in group.children {
                            guard button.role == "AXCheckBox", button.subrole == "AXToggleButton",
                                  named(button,label), button.value(kAXEnabledAttribute) as? Bool != false else { continue }
                            tabs.append(button)
                        }
                    }
                    return tabs.count == 1 ? tabs.first : nil
                }
                if ["AXWindow","AXGroup","AXSplitGroup","AXScrollArea","AXWebArea","AXToolbar","AXTabGroup"].contains(role),
                   next.count < 90 { next.append(contentsOf:el.children.prefix(24)) }
            }
            if next.isEmpty { break }
            nodes = next
        }
        return nil
    }

    static func perform(_ app: InstalledApp, actionID: String?, remote: Bool) async throws -> String {
        guard available(remote) else { throw AppFailure.locked }
        guard !busy else { throw AppFailure.busy }
        busy = true
        defer { busy = false }
        let action = actionID.flatMap { id in actions(app).first { $0.id == id } }
        if actionID != nil && action == nil { throw AppFailure.unsupported }
        if action != nil && !AXIsProcessTrusted() { throw AppFailure.accessibility }
        let valid = await Task.detached { InstalledLibrary.trusted(app) }.value
        guard valid else { throw AppFailure.signature }
        guard available(remote) else { throw AppFailure.locked }
        let live: NSRunningApplication
        if let running = app.running,
           !AXIsProcessTrusted() || !AXUIElementCreateApplication(running.processIdentifier).windows.isEmpty {
            live = running
            if !running.isActive { _ = running.activate() }
        } else {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            configuration.promptsUserIfNeeded = !remote
            do { live = try await NSWorkspace.shared.openApplication(at:app.url,configuration:configuration) }
            catch { throw AppFailure.launch }
        }
        guard available(remote), live.bundleIdentifier == app.id,
              live.bundleURL?.resolvingSymlinksInPath().path == app.url.path, !live.isTerminated else { throw AppFailure.launch }
        guard let action else { return live.isActive ? "active" : "running" }
        for _ in 0..<25 {
            if live.isActive && live.isFinishedLaunching { break }
            guard available(remote) else { throw AppFailure.locked }
            try await Task.sleep(for:.milliseconds(100))
        }
        try await Task.sleep(for:.milliseconds(180))
        guard check(live,app,remote:remote) else { throw AppFailure.focus }
        if action.teamsTab {
            guard app.id == "com.microsoft.teams2", let tab = teamsTab(live,label:action.label),
                  check(live,app,remote:remote), tab.press() else { throw AppFailure.unsupported }
            try await Task.sleep(for:.milliseconds(300))
            if let current = teamsTab(live,label:action.label), current.value(kAXValueAttribute) as? Bool == true { return "tab_selected" }
            return "tab_pressed"
        }
        if let key = action.key {
            // Only fixed, app-specific Microsoft navigation shortcuts, never chat input.
            guard let down = CGEvent(keyboardEventSource:nil,virtualKey:key,keyDown:true),
                  let up = CGEvent(keyboardEventSource:nil,virtualKey:key,keyDown:false) else { throw AppFailure.unsupported }
            for event in [down,up] { event.flags = .maskCommand }
            guard check(live,app,remote:remote) else { throw AppFailure.focus }
            down.postToPid(live.processIdentifier)
            up.postToPid(live.processIdentifier)
            return "shortcut_sent"
        }
        guard let target = item(live,action.menu), check(live,app,remote:remote),
              target.press() else { throw AppFailure.unsupported }
        return "menu_pressed"
    }
}

@MainActor enum AppTool {
    static let names: Set<String> = ["missionx_app_catalog","missionx_app_help","missionx_launch_app","missionx_app_action","missionx_do"]
    struct Unclear: Error, LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
    static func unclear(_ choices: [String]) -> Unclear {
        Unclear(message:choices.isEmpty ? "No installed app matches that name. Ask for the app catalogue."
            : "Several apps match: " + choices.joined(separator:", ") + ". Say the exact name.")
    }
    static func run(_ name: String, _ args: [String:Any]) async throws -> [String:Any] {
        guard AppNavigator.available(true) else { throw AppFailure.locked }
        let query = (args["query"] as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
        let keys = Set(args.keys)
        let apps = await Task.detached { InstalledLibrary.scan() }.value
        guard AppNavigator.available(true) else { throw AppFailure.locked }
        func describe(_ action: AppNavigation) -> [String:String] { ["actionId":action.id,"label":action.label] }
        switch name {
        case "missionx_app_catalog":
            guard keys.isEmpty || (keys == ["query"] && args["query"] is String && query.utf8.count <= 128) else { throw AppFailure.unsupported }
            let found = InstalledLibrary.search(apps,query)
            let rows = found.prefix(300).enumerated().map { i, app -> [String:Any] in
                let detailed = !query.isEmpty && i < 5
                var row: [String:Any] = ["appId":app.id,"name":app.name,"hasGuide":app.guide != nil]
                if detailed {
                    row["running"] = app.running != nil
                    row["signatureVerified"] = InstalledLibrary.trusted(app)
                    row["actions"] = AppNavigator.actions(app,inspect:i == 0).map(describe)
                    if let guide = app.guide {
                        row["summary"] = guide.summary
                        row["steps"] = guide.steps
                        row["source"] = guide.source
                    }
                }
                return row
            }
            guard AppNavigator.available(true) else { throw AppFailure.locked }
            return ["apps":rows,"total":found.count,"hint":"Query by exact appId for actions and guide details. Use app_help for a task."]
        case "missionx_do":
            // One spoken order: an app by name and, optionally, what to do there.
            let request = (args["request"] as? String ?? "").trimmingCharacters(in:.whitespaces)
            guard keys == ["app"] || (keys == ["app","request"] && args["request"] is String),
                  let spoken = args["app"] as? String, AwayRequest.clean(spoken) != nil,
                  request.isEmpty || ScreenPolicy.task(request) != nil else { throw AppFailure.unsupported }
            let match = AppHelp.named(apps,spoken)
            guard let app = match.app else {
                throw unclear(match.choices)
            }
            var result: [String:Any] = ["appId":app.id,"name":app.name]
            // Product names only. Nicknames such as "calendar" for Outlook are also its actions.
            let product = [app.name,app.url.deletingPathExtension().lastPathComponent] + (app.guide?.aliases.prefix(1) ?? [])
            switch AppHelp.order(AppNavigator.actions(app,inspect:false),request:request,appNames:product) {
            case .launch:
                // "running" is kept for screen tasks, which have an id to follow up.
                result["kind"] = "launch"
                result["state"] = try await AppNavigator.perform(app,actionID:nil,remote:true) == "active" ? "active" : "opened"
            case .action(let action):
                result["kind"] = "navigation"
                result["actionId"] = action
                result["state"] = try await AppNavigator.perform(app,actionID:action,remote:true)
            case .screen:
                let started = try ScreenTask.shared.handle("missionx_screen_task",["appId":app.id,"task":request])
                guard let id = started["id"] as? String else { throw AppFailure.unsupported }
                result.merge(try await ScreenTask.shared.settle(id,wait:8)) { _,new in new }
                result["kind"] = "screen"
            }
            return result
        default: break
        }
        guard let id = args["appId"] as? String, let app = apps.first(where: { $0.id == id }) else { throw AppFailure.missing }
        if name == "missionx_app_help" {
            guard keys == ["query","appId"], AwayRequest.clean(query) != nil else { throw AppFailure.unsupported }
            let topics = await Task.detached { AppHelp.find(app,query:query) }.value
            guard AppNavigator.available(true) else { throw AppFailure.locked }
            let actions = AppNavigator.actions(app)
            let matches = AppHelp.candidates(actions,query:query,topics:topics)
            return ["appId":id,"topics":topics.map { ["title":$0.title,"excerpt":$0.detail,"source":$0.source] },
                    "candidates":matches.map(describe),"supportedActions":actions.map(describe),
                    "sourceURL":app.guide?.source ?? "", "running":app.running != nil]
        }
        let actionID = args["actionId"] as? String
        guard (name == "missionx_launch_app" && keys == ["appId"]) ||
              (name == "missionx_app_action" && keys == ["appId","actionId"] && actionID != nil) else { throw AppFailure.unsupported }
        let state = try await AppNavigator.perform(app,actionID:actionID,remote:true)
        var result = ["appId":id,"name":app.name,"state":state]
        if let actionID { result["actionId"] = actionID }
        return result
    }
}

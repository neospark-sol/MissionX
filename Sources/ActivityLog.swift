import Foundation

/// A short in-memory record of what connected chats asked this Mac to do, so a
/// voice client can answer "what happened?" without keeping IDs. Nothing is
/// written to disk and the list is lost when MissionX quits.
struct ActivityEntry {
    let time: Date
    let tool: String
    let order: String
    var state: String
    var detail: String
    let task: String?
    /// The prepared step this order is about, so the entry can follow it. Never returned.
    let step: String?
}

struct ActivityLog {
    static let limit = 30
    static let lifetime: TimeInterval = 24 * 60 * 60
    /// Reads never appear in the list. Only orders that ask the Mac to do something.
    static let recorded = Set(["missionx_do", "missionx_launch_app", "missionx_app_action", "missionx_screen_task",
        "missionx_focus", "missionx_minimize", "missionx_maximize", "missionx_request_close", "missionx_review_workspace",
        "missionx_review_office", "missionx_save_office", "missionx_queue", "missionx_cancel_queued", "missionx_open_found",
        "missionx_warp", "missionx_window_image", "missionx_unlock", "missionx_lock", "missionx_open_website", "missionx_open_place",
        "missionx_chain", "missionx_approve_step", "missionx_cancel_step"]).union(control)
    /// App Control. A look counts as an order, because it sends what a window shows.
    private static let control: Set<String> = ["missionx_control_start", "missionx_look", "missionx_act", "missionx_choose_file", "missionx_control_stop"]
    private static let controlWaits = "Waiting for Press once on the Mac."
    /// Orders that prepare or approve an advanced step, and how such a step can still be on its way.
    private static let steps: Set<String> = ["missionx_open_website", "missionx_open_place", "missionx_chain", "missionx_approve_step"]
    private static let moving: Set<String> = ["preparing", "awaiting_approval", "running", "open_requested"]
    /// Every connected app can read the list, and these orders belong to the one that unlocked.
    /// So an entry about one of them holds fixed words only, never what was sent, planned or refused.
    private static let sealed = steps.union(["missionx_cancel_step"]).union(control)
    private static func progress(_ state: String) -> String {
        switch state {
        case "preparing": return "Working out the steps."
        case "awaiting_approval": return "Waiting for approval in the chat."
        case "running": return "Running."
        case "completed", "done": return "Done."
        case "started": return "The run started."
        case "active": return "What the window shows was sent."
        case "ended": return "The run ended."
        case "refused": return "It was refused."
        case "opened": return "Opened on the Mac."
        case "open_requested": return "The Mac was asked to open it. That is not confirmed."
        case "failed": return "It did not finish."
        case "cancelled": return "Stopped."
        case "expired": return "It ran out of time."
        default: return "How it ended is not known."
        }
    }
    private(set) var entries: [ActivityEntry] = []

    /// One plain line describing the order. Draft bodies and window IDs are left out.
    static func order(_ tool: String, _ args: [String: Any]) -> String {
        func text(_ key: String) -> String { String((args[key] as? String ?? "").prefix(120)) }
        switch tool {
        case "missionx_do": return text("request").isEmpty ? "Open " + text("app") : text("app") + ": " + text("request")
        case "missionx_launch_app": return "Open " + text("appId")
        case "missionx_app_action": return text("appId") + ": " + text("actionId")
        case "missionx_screen_task": return text("appId") + ": " + text("task")
        case "missionx_save_office", "missionx_review_office": return text("guideId") + (text("title").isEmpty ? "" : " “" + text("title") + "”")
        case "missionx_queue": return "Queue " + text("operation") + " " + text("target")
        case "missionx_review_workspace": return "Review workspace " + text("workspace")
        case "missionx_cancel_queued": return "Cancel a queued request"
        case "missionx_open_found": return "Open a found file"
        case "missionx_warp": return "Cloudflare WARP: " + text("action")
        case "missionx_window_image": return "Send a picture of a window"
        // Fixed words. What was sent with these two is never read here.
        case "missionx_unlock": return "Unlock advanced features"
        case "missionx_lock": return "Lock advanced features"
        case "missionx_open_website": return "Open a website"
        case "missionx_open_place": return "Open a saved place"
        case "missionx_chain": return "Run a command chain"
        case "missionx_approve_step": return "Run the prepared step"
        case "missionx_cancel_step": return "Cancel the prepared step"
        case "missionx_control_start": return "Start controlling an app"
        case "missionx_look": return "Look at the controlled window"
        case "missionx_act": return "Take one step in the controlled app"
        case "missionx_choose_file": return "Choose a found file in the controlled app"
        case "missionx_control_stop": return "Stop controlling the app"
        default: return tool.replacingOccurrences(of: "missionx_", with: "").replacingOccurrences(of: "_", with: " ") + " a window"
        }
    }

    /// The order as the notice on the Mac words it. Only the owner's own screen shows it, so it
    /// names what was asked for. It is never kept.
    static func notice(_ tool: String, _ args: [String: Any]) -> String {
        func text(_ key: String) -> String { String((args[key] as? String ?? "").prefix(120)) }
        switch tool {
        case "missionx_open_website": return "Website: " + text("request")
        case "missionx_open_place": return text("place") + " in " + text("app")
        case "missionx_chain": return text("app") + ": " + text("steps")
        case "missionx_control_start": return "Control " + text("app")
        default: return order(tool, args)
        }
    }

    mutating func record(tool: String, args: [String: Any], result: [String: Any]?, error: String?, now: Date = Date()) {
        guard Self.recorded.contains(tool) else { return }
        prune(now)
        let state = error != nil ? "failed" : (result?["state"] as? String ?? "done")
        let waits = Self.control.contains(tool) && state == "awaiting_approval"
        // Looks come one after another. Only the latest is kept, so that they do not push out the rest.
        if tool == "missionx_look", entries.last?.tool == tool { entries.removeLast() }
        let detail = waits ? Self.controlWaits : Self.sealed.contains(tool) ? Self.progress(state) : error ?? (result?["spoken"] as? String ?? "")
        // A started screen task keeps reporting through its receipt.
        let screen = tool == "missionx_screen_task" || (tool == "missionx_do" && result?["kind"] as? String == "screen")
        entries.append(ActivityEntry(time: now, tool: tool, order: Self.order(tool, args), state: state,
                                     detail: String(detail.prefix(300)), task: screen ? result?["id"] as? String : nil,
                                     step: Self.steps.contains(tool) ? result?["stepId"] as? String : nil))
        if entries.count > Self.limit { entries.removeFirst(entries.count - Self.limit) }
    }

    /// Record how the latest order of one kind ended, when that is known only after its reply.
    mutating func conclude(_ tool: String, state: String, detail: String) {
        guard let index = entries.lastIndex(where: { $0.tool == tool && $0.state.hasSuffix("_requested") }) else { return }
        entries[index].state = state
        entries[index].detail = String(detail.prefix(300))
    }

    /// Keep the final state of a screen task once any reply reports it, because the
    /// task's own receipt expires long before this list does.
    mutating func settle(_ result: [String: Any]) {
        guard let id = result["id"] as? String, let state = result["state"] as? String,
              ["completed", "failed", "cancelled"].contains(state),
              let index = entries.lastIndex(where: { $0.task == id }) else { return }
        entries[index].state = state
        entries[index].detail = String((Spoken.line("missionx_screen_status", result) ?? "").prefix(300))
    }

    /// Bring the orders about one advanced step up to date with what a reply says of it.
    /// How a step ended is never replaced by an earlier state.
    mutating func follow(_ result: [String: Any]) {
        guard let id = result["stepId"] as? String, let state = result["state"] as? String else { return }
        for index in entries.indices where entries[index].step == id && Self.moving.contains(entries[index].state) {
            entries[index].state = state
            entries[index].detail = Self.progress(state)
        }
    }

    /// App Control's waiting step was settled at the Mac. `outcome` is one fixed word.
    mutating func control(_ outcome: String) {
        for index in entries.indices where Self.control.contains(entries[index].tool) && entries[index].state == "awaiting_approval" {
            entries[index].state = outcome
            entries[index].detail = Self.progress(outcome)
        }
    }

    mutating func prune(_ now: Date = Date()) {
        entries.removeAll { now.timeIntervalSince($0.time) > Self.lifetime }
    }

    /// Newest first. `live` supplies the current receipt of a screen task or an advanced step that is still known.
    /// With `details` false (a locked Mac) only the chat's own order text and the last state are returned.
    func recent(now: Date = Date(), details: Bool = true, live: (String) -> [String: Any]?) -> [[String: Any]] {
        entries.reversed().filter { now.timeIntervalSince($0.time) <= Self.lifetime }.map { entry in
            var state = entry.state, detail = entry.detail
            var row: [String: Any] = ["order": entry.order, "tool": entry.tool,
                                      "minutesAgo": max(0, Int(now.timeIntervalSince(entry.time) / 60))]
            if let id = entry.task {
                row["id"] = id
                if let receipt = live(id) {
                    state = receipt["state"] as? String ?? state
                    detail = Spoken.line("missionx_screen_status", receipt) ?? detail
                } else if state == "running" || state == "needs_review" {
                    state = "unknown"
                    detail = details ? "The task record expired before its result was read." : ""
                }
            }
            if let id = entry.step, Self.moving.contains(state) {
                // The state word only. The rest of the receipt is the plan.
                if let receipt = live(id) { state = receipt["state"] as? String ?? state }
                else if state != "open_requested" { state = "unknown" }
                detail = Self.progress(state)
            }
            row["state"] = state
            row["detail"] = details ? detail : (state == "unknown" ? "Unlock the Mac to read this task's result." : "")
            return row
        }
    }
}

/// One short sentence a voice client can read aloud. It restates the returned
/// fields only. It never claims more than the Mac reported.
enum Spoken {
    /// One clause on connectivity and WARP, from what macOS and warp-cli report.
    static func network(_ info: [String: Any]) -> String? {
        var parts = [String]()
        switch (info["online"] as? Bool, info["interface"] as? String ?? "") {
        case (true?, "wifi"): parts.append("online over Wi-Fi")
        case (true?, "ethernet"): parts.append("online over Ethernet")
        case (true?, _): parts.append("online")
        case (false?, _): parts.append("no usable network connection")
        default: break
        }
        if let warp = info["warp"] as? [String: Any], warp["installed"] as? Bool == true, let state = warp["state"] as? String {
            parts.append("Cloudflare WARP " + (state == "unknown" ? "state unknown" : state))
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
    /// What a prepared website or place step would open, said in full before a yes is asked for.
    private static func destination(_ result: [String: Any]) -> String? {
        if let place = result["place"] as? String { return "\(place) in \(result["opensIn"] as? String ?? "its app")" }
        guard let address = result["address"] as? String else { return nil }
        let browser = result["browser"] as? String ?? "your browser"
        // The address is never shortened, so two different addresses never sound the same.
        if let search = result["search"] as? String, !search.isEmpty { return "a search for “\(search)” at \(address) in \(browser)" }
        return "\(address) in \(browser)"
    }

    /// Where a prepared step has got to. A website, a place and a chain each name their plan before they ask for a yes.
    private static func step(_ state: String, _ result: [String: Any]) -> String? {
        let steps = result["steps"] as? [String] ?? [], detail = result["detail"] as? String ?? ""
        let more = detail.isEmpty ? "" : " " + detail
        switch state {
        case "preparing": return "I am still working out the steps. Ask me again in a moment."
        case "awaiting_approval":
            guard !steps.isEmpty else {
                return destination(result).map { "Ready to open \($0). Say yes and I will open it." } ?? "Ready to open it. Say yes and I will."
            }
            return "Ready with \(steps.count) step\(steps.count == 1 ? "" : "s") in \(result["app"] as? String ?? "the app"): "
                + steps.joined(separator: ", then ") + ". Say yes and I will run \(steps.count == 1 ? "it" : "them")."
        case "running": return steps.isEmpty ? "The Mac is opening it now." : "I am running the steps now."
        case "completed": return detail.isEmpty ? "Done." : detail
        case "opened": return "I opened it on the Mac."
        case "open_requested": return "I asked the Mac to open it." + (detail.isEmpty ? " I could not confirm it yet." : more)
        case "failed": return "That did not finish." + more
        case "cancelled": return detail.isEmpty ? "That step is cancelled." : "That step has ended." + more
        case "expired": return "That step ran out of time." + more
        default: return nil
        }
    }
    static func line(_ tool: String, _ result: [String: Any]) -> String? {
        let state = result["state"] as? String ?? ""
        let name = result["name"] as? String ?? result["appId"] as? String ?? "the app"
        switch tool {
        case "missionx_status":
            let version = result["version"] as? String ?? ""
            let pending = result["pending"] as? Int ?? 0
            let waiting = pending > 0 ? " \(pending) queued request\(pending == 1 ? "" : "s") waiting." : ""
            if result["locked"] as? Bool == true {
                var can = [String]()
                if result["healthEnabled"] as? Bool == true { can.append("check its health") }
                if result["queueEnabled"] as? Bool == true { can.append("queue requests") }
                if result["unattendedOfficeSaving"] as? Bool == true { can.append("save new Office files") }
                return "Your Mac is reachable but locked." + (can.isEmpty ? " Nothing else is available until it is unlocked."
                    : " I can " + can.joined(separator: ", ") + ".") + waiting
            }
            var gaps = [String]()
            if result["accessibility"] as? Bool == false { gaps.append("Accessibility is off") }
            if result["screenCapture"] as? Bool == false { gaps.append("Screen Recording is off") }
            return "Your Mac is reachable and unlocked, MissionX \(version)." + (gaps.isEmpty ? "" : " " + gaps.joined(separator: " and ") + ".") + waiting
        case "missionx_health":
            guard let health = result["health"] as? [String: Any] else { return nil }
            var parts = [String]()
            if let percent = health["batteryPercent"] as? Int {
                parts.append("battery \(percent) per cent" + (health["charging"] as? Bool == true ? " and charging" : ""))
            } else if health["powerSource"] as? String == "ac" { parts.append("on mains power") }
            if let free = health["freeGB"] as? Int { parts.append("\(free) gigabytes free") }
            if let thermal = health["thermalState"] as? String { parts.append(thermal == "nominal" ? "running cool" : "thermal state \(thermal)") }
            if let minutes = health["uptimeMinutes"] as? Int {
                parts.append(minutes < 120 ? "up for \(minutes) minutes" : "up for \(minutes / 60) hours")
            }
            if let system = result["system"] as? [String: Any] {
                if let cpu = system["cpuPercent"] as? Int { parts.append("processor \(cpu) per cent busy") }
                if let memory = system["memory"] as? [String: Any], let used = memory["usedPercent"] as? Int {
                    let pressure = memory["pressure"] as? String ?? "normal"
                    parts.append("memory \(used) per cent used" + (pressure == "warning" || pressure == "critical" ? " with \(pressure) pressure" : ""))
                }
                if let top = (system["busiestByCpu"] as? [[String: Any]])?.first, let name = top["name"] as? String,
                   let share = top["cpuPercent"] as? Double, share >= 50 { parts.append("\(name) is using the most processor") }
            }
            if let link = result["network"] as? [String: Any], let line = network(link) { parts.append(line) }
            return parts.isEmpty ? nil : "Mac health: " + parts.joined(separator: ", ") + "."
        case "missionx_network":
            return network(result).map { "Network: " + $0 + "." }
        case "missionx_warp":
            return "I am asking Cloudflare WARP to \(state.hasPrefix("dis") ? "disconnect" : "connect"). The link to your Mac may drop for a few seconds, so check the network status next."
        case "missionx_window_image":
            let app = result["app"] as? String ?? ""
            return "Here is \(app.isEmpty ? "that" : "the " + app) window as it looks now."
        case "missionx_launch_app", "missionx_app_action", "missionx_do", "missionx_screen_task", "missionx_screen_status":
            switch state {
            case "active": return "\(name) is open and in front."
            case "opened": return "\(name) is open, but it may not be in front."
            case "running" where result["steps"] == nil && tool != "missionx_screen_task":
                return "\(name) is open, but it may not be in front."
            case "tab_selected": return "Done. The \(result["actionId"] as? String ?? "requested") tab is selected in \(name)."
            case "tab_pressed", "menu_pressed":
                return "\(name) accepted \(result["actionId"] as? String ?? "that"), but I could not confirm the result."
            case "shortcut_sent":
                return "I sent the shortcut for \(result["actionId"] as? String ?? "that") to \(name). I could not confirm the result."
            case "running": return "Still working on it."
            case "needs_review": return "This needs your approval on the Mac before I can press the next control."
            case "completed", "cancelled", "failed":
                let steps = (result["steps"] as? [[String: String]] ?? []).compactMap { $0["control"] }
                let pressed = steps.isEmpty ? (state == "completed" ? "No controls were pressed." : "No press was confirmed.") : "Pressed " + steps.joined(separator: ", then ") + "."
                if state == "completed" { return "Done. " + pressed + " Check the app for the final result." }
                if state == "cancelled" { return "Stopped. " + pressed }
                return "That did not finish. " + (result["message"] as? String ?? "") + " " + pressed
            default: return nil
            }
        case "missionx_save_office":
            guard state == "saved", let path = result["path"] as? String else { return nil }
            return "Saved " + (path as NSString).lastPathComponent + " in your MissionX Inbox."
        case "missionx_queue": return "Queued. It will wait for your review on the Mac for up to 24 hours."
        case "missionx_cancel_queued": return "That queued request is cancelled."
        case "missionx_request_close", "missionx_review_workspace", "missionx_review_office":
            return "I asked for a review on the Mac. Nothing changes until it is confirmed there."
        case "missionx_focus": return "I asked that window to come to the front."
        case "missionx_minimize", "missionx_maximize": return "I sent the resize request for that window."
        case "missionx_activity":
            let orders = result["orders"] as? [[String: Any]] ?? []
            let queued = (result["queued"] as? [[String: Any]] ?? []).count
            let tail = queued > 0 ? " \(queued) request\(queued == 1 ? " is" : "s are") waiting in the queue." : ""
            guard let latest = orders.first else { return "I have no recent orders recorded." + tail }
            let word = (latest["state"] as? String ?? "").replacingOccurrences(of: "_", with: " ")
            return "\(orders.count) recent order\(orders.count == 1 ? "" : "s"). Latest: \(latest["order"] as? String ?? ""), \(word)." + tail
        case "missionx_find":
            let files = result["files"] as? [[String: Any]] ?? [], windows = result["windows"] as? [[String: Any]] ?? []
            if files.isEmpty && windows.isEmpty {
                return result["complete"] as? Bool == false ? "The search did not finish, so I cannot say whether it exists. " + (result["note"] as? String ?? "")
                    : result["filesSearched"] as? Bool == false ? "I found nothing matching that in open windows. File search from chats is switched off on the Mac."
                    : "I found nothing matching that in the places I searched."
            }
            var parts = [String]()
            if let window = windows.first { parts.append("\(windows.count) open window\(windows.count == 1 ? "" : "s"), first \(window["title"] as? String ?? "") in \(window["app"] as? String ?? "")") }
            if let file = files.first { parts.append("\(files.count) file\(files.count == 1 ? "" : "s"), newest \(file["name"] as? String ?? "") in \(file["folder"] as? String ?? "")") }
            return "Found " + parts.joined(separator: " and ") + "."
        case "missionx_open_found":
            return state == "opened" ? "I asked macOS to open \(result["name"] as? String ?? "the file")." : "I showed \(result["name"] as? String ?? "the file") in Finder."
        case "missionx_unlock": return state == "unlocked" ? "Advanced features are unlocked." : nil
        case "missionx_lock": return "Advanced features are locked."
        case "missionx_list_places":
            let places = result["places"] as? [[String: String]] ?? []
            guard !places.isEmpty else { return "No places are saved on the Mac." }
            let named = places.prefix(8).map { "\($0["place"] ?? "") in \($0["app"] ?? "")" }.joined(separator: ", ")
            return "\(places.count) saved place\(places.count == 1 ? "" : "s"): \(named)" + (places.count > 8 ? ", and \(places.count - 8) more." : ".")
        case "missionx_control_start":
            return "I can now work in \(result["app"] as? String ?? "the app"). The Mac shows a banner with a Stop button until I am done."
        case "missionx_look":
            if state == "ended" { return "The App Control run has ended." }
            if state == "awaiting_approval" { return "A step is still waiting for Press once on the Mac." }
            let count = (result["items"] as? [Any])?.count ?? 0
            return "Here is the \(result["app"] as? String ?? "") window, with \(count) item\(count == 1 ? "" : "s") I can name."
        case "missionx_act", "missionx_choose_file":
            let what = result["what"] as? String ?? "that step"
            if state == "awaiting_approval" { return "This needs Press once on the Mac: \(what)." }
            // A note means the Mac could not see the step take effect.
            if let note = result["note"] as? String, !note.isEmpty { return "Sent: \(what). \(note)" }
            return "Done: \(what)."
        case "missionx_control_stop": return "I have stopped controlling the app."
        case "missionx_open_website", "missionx_open_place", "missionx_chain", "missionx_step_status", "missionx_approve_step", "missionx_cancel_step":
            return step(state, result)
        default: return nil
        }
    }
}

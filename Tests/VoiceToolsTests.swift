import Foundation

/// Pure checks for the voice-first remote tools. No app is launched and no model is called.
@main struct VoiceToolsTests {
    static func main() throws {
        setbuf(stdout, nil)
        var checks = 0
        func check(_ condition: Bool, _ label: String) {
            precondition(condition, label)
            checks += 1
        }
        func app(_ id: String, _ name: String) -> InstalledApp {
            InstalledApp(id: id, name: name, url: URL(fileURLWithPath: "/Applications/\(name).app"), version: "1")
        }

        // Routing one spoken order.
        let calculator = AppNavigation.known["com.apple.calculator"]!, teams = AppNavigation.known["com.microsoft.teams2"]!
        let finder = AppNavigation.known["com.apple.finder"]!, safari = AppNavigation.known["com.apple.Safari"]!
        for phrase in ["", "open", "Open it.", "launch", "bring it up", "show"] {
            check(AppHelp.order(calculator, request: phrase) == .launch, "launch: \(phrase)")
        }
        check(AppHelp.order(calculator, request: "scientific") == .action("scientific"), "exact label")
        check(AppHelp.order(calculator, request: "switch to scientific mode") == .action("scientific"), "filler words")
        check(AppHelp.order(teams, request: "open calendar") == .action("calendar"), "teams calendar")
        check(AppHelp.order(teams, request: "show me my chat") == .action("chat"), "teams chat")
        check(AppHelp.order(teams, request: "Search Teams") == .action("search"), "teams search label")
        check(AppHelp.order(finder, request: "go to downloads") == .action("downloads"), "finder downloads")
        check(AppHelp.order(finder, request: "list view") == .action("list"), "finder list")
        check(AppHelp.order(safari, request: "new tab") == .action("new-tab"), "safari new tab")
        check(AppHelp.order(AppNavigation.standard, request: "zoom in") == .action("zoom-in"), "exact beats partial")
        check(AppHelp.order(AppNavigation.standard, request: "zoom") == .screen, "ambiguous goes to review route")
        // A second clause must never be dropped to reach a fixed action.
        check(AppHelp.order(calculator, request: "scientific mode and show the sidebar") == .screen, "two clauses")
        check(AppHelp.order(teams, request: "open calendar and message Sam") == .screen, "extra clause")
        check(AppHelp.order(calculator, request: "clear the display") == .screen, "unknown control")
        check(AppHelp.order([], request: "calendar") == .screen, "no actions")
        // The app's own name is never an action, and one shared word is not a match.
        check(AppHelp.order(teams, request: "open Teams", appNames: ["Microsoft Teams", "Teams"]) == .launch, "open Teams is a launch")
        check(AppHelp.order(teams, request: "Teams calendar", appNames: ["Microsoft Teams"]) == .action("calendar"), "app name plus action")
        check(AppHelp.order(AppNavigation.known["com.apple.iCal"]!, request: "open calendar", appNames: ["Calendar"]) == .launch, "open Calendar is a launch")
        check(AppHelp.order(AppNavigation.known["com.apple.iCal"]!, request: "calendar week", appNames: ["Calendar"]) == .action("week"), "calendar week")
        check(AppHelp.order(AppNavigation.known["com.microsoft.Word"]!, request: "print it now") == .screen, "print is not Print Layout")
        check(AppHelp.order(AppNavigation.known["com.microsoft.Word"]!, request: "print layout") == .action("print-layout"), "print layout")
        check(AppHelp.order(AppNavigation.known["com.microsoft.Powerpoint"]!, request: "go to the slide") == .screen, "slide is not Slide Sorter")
        check(AppHelp.order(AppNavigation.known["com.microsoft.Excel"]!, request: "page") == .screen, "page is not Page Layout")
        check(AppHelp.order(teams, request: "teams") == .screen, "unknown single word without names")
        let outlook = AppNavigation.known["com.microsoft.Outlook"]!
        check(AppHelp.order(outlook, request: "open calendar", appNames: ["Microsoft Outlook", "Microsoft Outlook", "Outlook"]) == .action("calendar"), "Outlook calendar is an action")
        check(AppHelp.order(outlook, request: "open Outlook", appNames: ["Microsoft Outlook", "Outlook"]) == .launch, "open Outlook is a launch")
        check(AppHelp.order(teams, request: "show my chat in Teams", appNames: ["Microsoft Teams", "Teams"]) == .action("chat"), "Teams chat with app name")

        // Resolving an app from a spoken name.
        let apps = [app("com.apple.calculator", "Calculator"), app("com.apple.iCal", "Calendar"),
                    app("com.example.calendarpro", "Calendar Pro"), app("com.microsoft.teams2", "Microsoft Teams")]
        check(AppHelp.named(apps, "Calculator").app?.id == "com.apple.calculator", "exact name")
        check(AppHelp.named(apps, "calendar").app?.id == "com.apple.iCal", "exact wins over partial")
        check(AppHelp.named(apps, "com.microsoft.teams2").app?.id == "com.microsoft.teams2", "bundle id")
        let partial = AppHelp.named(apps, "cal")
        check(partial.app == nil && partial.choices.count == 3, "ambiguous partial lists choices")
        check(AppHelp.named(apps, "teams").app?.id == "com.microsoft.teams2", "unique partial")
        check(AppHelp.named(apps, "Photoshop").app == nil && AppHelp.named(apps, "Photoshop").choices.isEmpty, "unknown")
        check(AppHelp.named(apps, "   ").app == nil, "blank")

        // Activity list.
        var log = ActivityLog()
        let start = Date(timeIntervalSince1970: 1_000_000)
        log.record(tool: "missionx_status", args: [:], result: ["version": "1"], error: nil, now: start)
        check(log.entries.isEmpty, "reads are not recorded")
        log.record(tool: "missionx_do", args: ["app": "Teams", "request": "open calendar"],
                   result: ["state": "tab_selected", "kind": "navigation", "spoken": "Done."], error: nil, now: start)
        log.record(tool: "missionx_do", args: ["app": "Calculator", "request": "clear"],
                   result: ["state": "running", "kind": "screen", "id": "task-1"], error: nil, now: start.addingTimeInterval(60))
        log.record(tool: "missionx_launch_app", args: ["appId": "com.example.none"], result: nil, error: "No unique installed app matches this ID.", now: start.addingTimeInterval(120))
        log.record(tool: "missionx_save_office", args: ["guideId": "word.create", "title": "Maple Yard Brief", "content": "private body"],
                   result: ["state": "saved", "path": "~/MissionX Inbox/Maple Yard Brief.docx"], error: nil, now: start.addingTimeInterval(180))
        log.record(tool: "missionx_queue", args: ["operation": "show", "target": "Safari"], result: ["state": "queued", "id": "queue-1"], error: nil, now: start.addingTimeInterval(200))
        check(log.entries.count == 5, "orders recorded")
        check(log.entries[4].task == nil, "queue ids are not task ids")
        check(!log.entries.contains { $0.order.contains("private body") || $0.detail.contains("private body") }, "draft bodies are not kept")
        let later = start.addingTimeInterval(600)
        var rows = log.recent(now: later) { $0 == "task-1" ? ["state": "completed", "steps": [["control": "Button All Clear"]], "message": ""] : nil }
        check(rows.count == 5 && rows[0]["order"] as? String == "Queue show Safari", "newest first")
        check(rows[3]["state"] as? String == "completed" && (rows[3]["detail"] as? String ?? "").contains("All Clear"), "live receipt wins")
        check(rows[2]["state"] as? String == "failed", "failure kept")
        check(rows[4]["minutesAgo"] as? Int == 10, "age in minutes")
        let quiet = log.recent(now: later, details: false) { _ in nil }
        check(quiet.allSatisfy { ($0["detail"] as? String ?? "").isEmpty || $0["state"] as? String == "unknown" }, "no result details while locked")
        check(quiet[2]["state"] as? String == "failed" && quiet[1]["order"] as? String == "word.create “Maple Yard Brief”", "order and state remain while locked")
        var kept = log
        kept.settle(["id": "task-1", "state": "completed", "steps": [["control": "Button All Clear"]]])
        check(kept.recent(now: later) { _ in nil }[3]["state"] as? String == "completed", "final state outlives the receipt")
        kept.settle(["id": "task-1", "state": "running"])
        check(kept.entries[1].state == "completed", "running never overwrites a final state")
        rows = log.recent(now: later) { _ in nil }
        check(rows[3]["state"] as? String == "unknown", "an expired running task is not reported as running")
        check(log.recent(now: start.addingTimeInterval(ActivityLog.lifetime + 250)) { _ in nil }.isEmpty, "24 hour lifetime")
        for i in 0..<40 { log.record(tool: "missionx_focus", args: ["windowId": "w\(i)"], result: ["state": "focus_requested"], error: nil, now: later) }
        check(log.entries.count == ActivityLog.limit, "bounded")
        check(ActivityLog.order("missionx_focus", ["windowId": "abc"]) == "focus a window", "window ids are left out")

        // Spoken lines restate the result only.
        func say(_ tool: String, _ result: [String: Any]) -> String { Spoken.line(tool, result) ?? "" }
        check(say("missionx_status", ["version": "0.10.0", "locked": false, "accessibility": true, "screenCapture": true]).contains("unlocked"), "status unlocked")
        check(say("missionx_status", ["locked": false, "accessibility": false, "screenCapture": true]).contains("Accessibility is off"), "status gap")
        let locked = say("missionx_status", ["locked": true, "unattendedOfficeSaving": true, "pending": 2])
        check(locked.contains("locked") && locked.contains("Office") && !locked.contains("queue requests") && locked.contains("2 queued requests"), "status locked lists only enabled features")
        let deep = say("missionx_health", ["health": ["powerSource": "ac", "freeGB": 84], "system": ["cpuPercent": 37, "memory": ["usedPercent": 78, "pressure": "warning"],
            "busiestByCpu": [["name": "Yard Planner", "cpuPercent": 88.5]]], "network": ["online": true, "interface": "wifi", "warp": ["installed": true, "state": "disconnected"]]])
        check(deep.contains("processor 37 per cent busy") && deep.contains("memory 78 per cent used with warning pressure") && deep.contains("Yard Planner is using the most processor")
            && deep.contains("online over Wi-Fi") && deep.contains("Cloudflare WARP disconnected"), "deep health")
        check(!say("missionx_health", ["health": ["freeGB": 84], "system": ["cpuPercent": 5, "busiestByCpu": [["name": "Quiet", "cpuPercent": 3.0]]]]).contains("Quiet"), "a quiet app is not named")
        check(say("missionx_network", ["online": false, "interface": "none", "warp": ["installed": false, "state": "not_installed"]]) == "Network: no usable network connection.", "offline, no WARP")
        check(say("missionx_warp", ["state": "disconnect_requested"]).contains("disconnect") && say("missionx_warp", ["state": "connect_requested"]).contains("to connect"), "warp request is not called done")
        check(say("missionx_window_image", ["app": "Calculator", "state": "sent"]).contains("Calculator window"), "picture line")
        check(ConsoleState.unlocked.permits("missionx_network", away: false, health: false, queue: false), "network works unlocked without Away Mode")
        check(!ConsoleState.locked.permits("missionx_network", away: true, health: false, queue: false) && ConsoleState.locked.permits("missionx_network", away: true, health: true, queue: false), "locked network follows the health setting")
        check(!ConsoleState.locked.permits("missionx_warp", away: true, health: true, queue: true) && !ConsoleState.locked.permits("missionx_window_image", away: true, health: true, queue: true), "no WARP change or picture while locked")
        var net = ActivityLog()
        net.record(tool: "missionx_warp", args: ["action": "connect"], result: ["state": "connect_requested"], error: nil)
        net.record(tool: "missionx_window_image", args: ["windowId": "x"], result: ["state": "sent", "image": "AAAA"], error: nil)
        net.conclude("missionx_warp", state: "connected", detail: "Cloudflare WARP is now connected.")
        check(net.entries[0].state == "connected" && net.entries[0].order == "Cloudflare WARP: connect", "warp outcome recorded")
        check(net.entries[1].order == "Send a picture of a window" && !net.entries[1].detail.contains("AAAA"), "picture data is never kept")
        check(say("missionx_health", ["health": ["batteryPercent": 81, "charging": true, "freeGB": 84, "thermalState": "nominal", "uptimeMinutes": 180]]).contains("81 per cent and charging"), "health")
        check(Spoken.line("missionx_health", [:]) == nil, "no health, no line")
        check(say("missionx_do", ["name": "Calculator", "state": "active"]) == "Calculator is open and in front.", "launch")
        let shortcut = say("missionx_do", ["name": "Outlook", "state": "shortcut_sent", "actionId": "calendar"])
        check(shortcut.contains("could not confirm") && !shortcut.contains("accepted"), "a sent shortcut is not called accepted")
        check(say("missionx_do", ["name": "Teams", "state": "opened"]).contains("may not be in front"), "opened but not in front")
        check(say("missionx_do", ["name": "Teams", "state": "tab_selected", "actionId": "calendar"]).hasPrefix("Done."), "verified tab")
        check(say("missionx_screen_status", ["state": "needs_review", "steps": [[String: String]]()]).contains("approval on the Mac"), "review")
        check(say("missionx_screen_status", ["state": "running", "steps": [[String: String]](), "message": "Step 1"]).hasPrefix("Still working"), "running")
        check(say("missionx_screen_task", ["state": "running", "id": "x"]).hasPrefix("Still working"), "task started")
        let finished = say("missionx_screen_status", ["state": "completed", "steps": [["control": "Menu View > Scientific"], ["control": "Button Show Sidebar"]]])
        check(finished.contains("Menu View > Scientific, then Button Show Sidebar") && finished.contains("Check the app"), "completed lists presses")
        check(say("missionx_screen_status", ["state": "cancelled", "steps": [[String: String]]()]).contains("No press was confirmed"), "cancelled")
        check(say("missionx_save_office", ["state": "saved", "path": "~/MissionX Inbox/Maple Yard Brief.docx"]).contains("Maple Yard Brief.docx"), "saved file")
        check(say("missionx_activity", ["orders": [[String: Any]]()]) == "I have no recent orders recorded.", "empty activity")
        check(say("missionx_find", ["files": [[String: Any]](), "windows": [[String: Any]](), "complete": true, "filesSearched": false]).contains("switched off"), "empty find with file search off")
        check(say("missionx_activity", ["orders": [["order": "Open Teams", "state": "active"]], "queued": [["id": "1"]]]).contains("1 request is waiting"), "activity")
        check(say("missionx_find", ["files": [[String: Any]](), "windows": [[String: Any]]()]).contains("nothing"), "find empty")
        check(say("missionx_find", ["files": [["name": "Maple Yard Budget.xlsx", "folder": "~/Documents"]], "windows": [[String: Any]]()]).contains("1 file, newest Maple Yard Budget.xlsx"), "find file")
        check(Spoken.line("missionx_list_apps", ["apps": []]) == nil, "lists have no line")

        // Local model settings.
        for good in ["http://127.0.0.1:11434/v1", "http://localhost:1234/v1", " http://[::1]:8080/v1 "] {
            check(ModelProvider.loopback(good) != nil, "loopback \(good)")
        }
        for bad in ["https://127.0.0.1:11434/v1", "http://192.168.1.5:11434/v1", "http://example.com:11434/v1", "http://127.0.0.1/v1",
                    "http://user:pass@127.0.0.1:11434/v1", "http://127.0.0.1:11434/v1?x=1", "http://127.0.0.1.example.com:11434/v1",
                    "http://127.0.0.1:80/v1", "file:///tmp/x", ""] {
            check(ModelProvider.loopback(bad) == nil, "rejected \(bad)")
        }
        check(ModelProvider.validModel("llama3.2:3b") && ModelProvider.validModel("qwen/qwen3-4b@q4"), "model names")
        check(!ModelProvider.validModel("") && !ModelProvider.validModel("a b") && !ModelProvider.validModel("x\"y") && !ModelProvider.validModel(String(repeating: "a", count: 121)), "bad model names")
        check(ModelProvider.unwrap("<think>hmm</think>\n{\"kind\":\"local\",\"action\":\"\"}") == "{\"kind\":\"local\",\"action\":\"\"}", "think block removed")
        check(ModelProvider.unwrap("```json\n{\"index\":0,\"last\":true}\n```") == "{\"index\":0,\"last\":true}", "code fence removed")
        check(ModelProvider.unwrap("  plain  ") == "plain", "plain text kept")
        check(!ModelProvider.pinned && [.local, .luna].contains(ModelProvider.current), "nothing saved uses a local server or Luna, never Apple")

        // Locked-Mac policy for the new tools.
        let lockedState = ConsoleState.locked, open = ConsoleState.unlocked
        check(lockedState.permits("missionx_activity", away: true, health: false, queue: false), "activity while away and locked")
        check(!lockedState.permits("missionx_activity", away: false, health: true, queue: true), "activity needs Away Mode when locked")
        check(open.permits("missionx_activity", away: false, health: false, queue: false), "activity unlocked")
        for tool in ["missionx_do", "missionx_find", "missionx_open_found"] {
            check(!lockedState.permits(tool, away: true, health: true, queue: true, officeSaving: true), "\(tool) blocked while locked")
            check(open.permits(tool, away: false, health: false, queue: false), "\(tool) unlocked")
            check(!ConsoleState.unavailable.permits(tool, away: true, health: true, queue: true), "\(tool) unavailable")
        }
        print("\(checks) voice tool checks passed; no actions executed.")
    }
}

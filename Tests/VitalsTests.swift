import Foundation

@main struct VitalsTests {
    static func main() async throws {
        var checks = 0
        func check(_ name: String, _ ok: Bool) { precondition(ok, name); checks += 1 }
        check("cpu half busy", MacVitals.cpuPercent(from: [0, 0, 0, 0], to: [30, 20, 50, 0]) == 50)
        check("cpu idle", MacVitals.cpuPercent(from: [5, 5, 5, 5], to: [5, 5, 105, 5]) == 0)
        check("cpu no change", MacVitals.cpuPercent(from: [1, 1, 1, 1], to: [1, 1, 1, 1]) == nil)
        check("a counter that steps back counts as no change", MacVitals.cpuPercent(from: [9, 9, 9, 9], to: [8, 9, 19, 9]) == 0)
        check("a wrapped counter is unwound", MacVitals.cpuPercent(from: [UInt64(UInt32.max) - 4, 0, 0, 0], to: [5, 0, 10, 0]) == 50)
        check("cpu wrong shape", MacVitals.cpuPercent(from: [1], to: [2]) == nil)
        check("pressure names", [1, 2, 4, 9].map { MacVitals.pressureName($0) } == ["normal", "warning", "critical", "unknown"])
        let listing = " 12.5  1048576 Maple Notes\n  3.0   524288 Maple Notes Helper (Renderer)\n 40.0  2097152 Yard Planner\n  0.0        0 idle\nnot a row\n -1.0 5 Bad\n"
        let busiest = MacVitals.parseProcesses(listing)
        check("cpu ranking", busiest.cpu.map { $0["name"] as? String } == ["Yard Planner", "Maple Notes"])
        check("helpers are added to their app", busiest.cpu[1]["cpuPercent"] as? Double == 15.5)
        check("memory in gigabytes", busiest.memory.first?["memoryGB"] as? Double == 2.0 && busiest.memory[1]["memoryGB"] as? Double == 1.5)
        check("zero rows dropped", !busiest.cpu.contains { $0["name"] as? String == "idle" })
        check("top limit", MacVitals.parseProcesses((1...20).map { "1.0 1024 App\($0)" }.joined(separator: "\n")).cpu.count == 5)
        check("warp connected", MacVitals.parseWarp("Status update: Connected\nNetwork: healthy") == "connected")
        check("warp disconnected", MacVitals.parseWarp("Status update: Disconnected\nReason: Settings Changed") == "disconnected")
        check("warp connecting", MacVitals.parseWarp("Status update: Connecting") == "connecting")
        check("only the status line is read", MacVitals.parseWarp("warning: status daemon connected slowly\nStatus update: Disconnected") == "disconnected")
        check("a stuck tool is stopped", MacVitals.run("/bin/sleep", ["30"], seconds: 1) == nil)
        check("a failing tool gives nothing", MacVitals.run("/usr/bin/false", []) == nil)
        check("output is returned", MacVitals.run("/bin/echo", ["Status update: Connected"]).map(MacVitals.parseWarp) == "connected")
        check("warp unknown", MacVitals.parseWarp("") == "unknown" && MacVitals.parseWarp("Status update: Paused") == "unknown")
        let memory = MacVitals.memory()
        check("memory fields", (memory["totalGB"] as? Double ?? 0) > 0 && (memory["usedPercent"] as? Int).map { (0...100).contains($0) } == true)
        let system = await MacVitals.system(includeApps: false)
        check("no app names unless asked", system["busiestByCpu"] == nil && system["busiestByMemory"] == nil)
        check("live cpu in range", system["cpuPercent"] == nil || (system["cpuPercent"] as? Int).map { (0...100).contains($0) } == true)
        let withApps = await MacVitals.system(includeApps: true)
        check("app names when asked", withApps["busiestByMemory"] == nil || (withApps["busiestByMemory"] as? [[String: Any]])?.isEmpty == false)
        let path = await MacVitals.path()
        check("path fields", path["interface"] is String && JSONSerialization.isValidJSONObject(path))
        check("system is JSON", JSONSerialization.isValidJSONObject(withApps))
        let warp = MacVitals.warpStatus()
        check("warp status shape", warp["installed"] is Bool && warp["state"] is String)
        print("\(checks) vitals checks passed, including live readings on this Mac. cpu \(withApps["cpuPercent"] ?? "?")%, memory \(memory["usedPercent"] ?? "?")%, interface \(path["interface"] ?? "?"), warp \(warp["state"] ?? "?")")
    }
}

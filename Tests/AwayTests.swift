import Foundation

@main struct AwayTests {
    @MainActor static func main() throws {
        var checks = 0
        func check(_ condition: Bool, _ label: String) {
            precondition(condition, label)
            checks += 1
        }
        func rejects(_ label: String, _ run: () throws -> Void) {
            do { try run(); preconditionFailure(label) } catch { checks += 1 }
        }
        check(ConsoleState.resolve(onConsole:true, loggedIn:true, correctUser:true, screenLocked:true, observedLock:false) == .locked,"OS locked")
        check(ConsoleState.resolve(onConsole:true, loggedIn:true, correctUser:true, screenLocked:nil, observedLock:true) == .locked,"notification")
        check(ConsoleState.resolve(onConsole:true, loggedIn:true, correctUser:true, screenLocked:nil, observedLock:false) == .unlocked,"active")
        for input in [(false,true,true),(true,false,true),(true,true,false)] {
            check(ConsoleState.resolve(onConsole:input.0, loggedIn:input.1, correctUser:input.2, screenLocked:false, observedLock:false) == .unavailable,"inactive")
        }
        let safe = ["status","health","queue","cancel_queued","phone_approve","phone_status"]
        let interactive = ["screen_task","screen_status","app_catalog","app_help","launch_app","app_action","list_apps","list_windows","list_workspaces","review_workspace","focus","minimize","maximize","request_close","unknown",
            "unlock","lock","open_website","open_place","chain","step_status","approve_step","cancel_step","list_places"]
        for name in safe + interactive {
            let tool = "missionx_" + name
            check(!ConsoleState.unavailable.permits(tool,away:true,health:true,queue:true),"no console "+name)
            check(!ConsoleState.locked.permits(tool,away:false,health:true,queue:true),"off "+name)
            check(ConsoleState.locked.permits(tool,away:true,health:true,queue:true) == safe.contains(name),"locked "+name)
        }
        for name in ["queue","cancel_queued","phone_approve","health"] {
            check(!ConsoleState.locked.permits("missionx_"+name,away:true,health:false,queue:false),"permission "+name)
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:dir) }
        let file = dir.appendingPathComponent("inbox.bin")
        let key = String(repeating:"a",count:64)
        var tick = 10_000
        let inbox = AwayQueue(file:file,secret:key,clock:{tick})
        for input in ["", "  ", "A\nB", "a\u{202e}b", "x\u{0000}y", String(repeating:"🌸",count:33)] {
            rejects("target validation") { _ = try inbox.enqueue(action:"show",target:input) }
        }
        rejects("arbitrary verb") { _ = try inbox.enqueue(action:"launch",target:"Demo") }
        let first = try inbox.enqueue(action:"workspace",target:"  Cobalt Notes  ")
        check(first.target == "Cobalt Notes" && !first.approved,"clean")
        check(try inbox.enqueue(action:"workspace",target:"Cobalt Notes") == first,"deduplication")
        let data = try Data(contentsOf:file)
        check(data.range(of:Data(first.target.utf8)) == nil,"target encrypted")
        check(try FileManager.default.attributesOfItem(atPath:file.path)[.posixPermissions] as? Int == 0o600,"owner only")
        check(AwayQueue(file:file,secret:"another").storageError,"wrong key")
        try inbox.update(first.id,approve:true)
        let next = AwayQueue(file:file,secret:key,clock:{tick})
        check(next.items.first?.approved == true,"survives restart")
        try next.update(first.id,approve:false)
        rejects("already consumed") { try next.update(first.id,approve:true) }
        check(!FileManager.default.fileExists(atPath:file.path),"empty removes ciphertext")
        for i in 0..<12 { _ = try next.enqueue(action:"show",target:"Demo \(i)") }
        rejects("capacity") { _ = try next.enqueue(action:"show",target:"Overflow") }
        tick += 86399
        next.prune()
        check(next.items.count == 12,"before deadline")
        tick += 1
        next.prune()
        check(next.items.isEmpty,"deadline")
        try Data([0,1]).write(to:file)
        let bad = AwayQueue(file:file,secret:key)
        check(bad.storageError && bad.items.isEmpty,"tampering")
        rejects("corrupt without overwrite") { _ = try bad.enqueue(action:"show",target:"Demo") }
        try bad.clear()
        check(!bad.storageError,"local reset")
        print("\(checks) Away Mode policy and inbox checks passed")
    }
}

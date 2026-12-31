import Foundation

@main struct ControlRunTests {
    static func main() throws {
        var count = 0
        func check(_ result: Bool, _ what: String) { precondition(result, what); count += 1 }
        func refusal(_ body: () throws -> Void) -> String? { do { try body(); return nil } catch { return error.localizedDescription } }
        let pass = UnlockGate.Pass(client: "a", generation: 1), now = Date(timeIntervalSince1970: 1_800_000_000)
        func started() -> ControlRun {
            var run = ControlRun(app: "com.example.notes", pass: pass)
            run.looked("one")
            return run
        }

        // Looks
        var run = ControlRun(app: "com.example.notes", pass: pass)
        check(run.state == .active && run.left == 60, "starts active")
        check(refusal { try run.ready("one", now: now) } == "Look again first.", "no look yet")
        run.looked("one")
        run.looked("two")
        check(refusal { _ = try run.propose("Click", look: "one", verdict: .routine, now: now) } == "Look again first.", "an older look")
        check(try run.propose("Click", look: "two", verdict: .routine, now: now) == .perform && run.acting, "the newest look")
        check(refusal { try run.ready("two", now: now) } == ControlRun.Refusal.busy.rawValue, "one step at a time")
        run.performed("Click", .done)
        check(run.steps == 1 && run.left == 59 && run.last?.outcome == .done && !run.acting, "counted")
        check(refusal { try run.ready("two", now: now) } == "Look again first.", "a used look is spent")

        // Refused by the policy
        run = started()
        check(refusal { _ = try run.propose("Click", look: "one", verdict: .refused("Never."), now: now) } == "Never.", "says why")
        check(run.steps == 0 && run.last?.outcome == .refused && run.state == .active, "nothing counted")

        // Approval
        run = started()
        check(try run.propose("Click Send", look: "one", verdict: .risky("It sends."), now: now) == .wait, "waits")
        check(run.state == .awaiting && run.pending?.reason == "It sends." && !run.acting, "parked")
        check(refusal { _ = try run.propose("Click", look: "one", verdict: .routine, now: now) } == ControlRun.Refusal.waiting.rawValue, "no step while one waits")
        run.looked("later")
        check(refusal { try run.ready("later", now: now) } == ControlRun.Refusal.waiting.rawValue, "a new look changes nothing")
        check(!run.approve(UUID(), now: now) && run.state == .awaiting, "another step's approval")
        var other = run
        check(run.approve(run.pending!.id, now: now + 119) && run.acting && run.state == .active && run.pending == nil, "approved in time")
        run.performed("Click Send", .failed, detail: "The window changed.", counted: false)
        check(run.steps == 0 && run.last?.outcome == .failed && !run.acting, "a stopped step is not counted")
        let waiting = other.pending!.id
        check(!other.approve(waiting, now: now + 120) && other.last?.outcome == .expired && other.state == .active && !other.acting, "too late")
        check(!other.approve(waiting, now: now), "never twice")
        run = started()
        _ = try run.propose("Click Send", look: "one", verdict: .risky(""), now: now)
        check(!run.approve(run.pending!.id, now: now - 3600) && run.last?.outcome == .expired, "a clock set back")
        run = started()
        _ = try run.propose("Click Send", look: "one", verdict: .risky(""), now: now)
        let refused = run.pending!.id
        run.refuse()
        check(run.last?.outcome == .refused && run.state == .active && !run.approve(refused, now: now), "refused at the Mac")
        run.performed("x", .done)
        check(run.steps == 0, "nothing to count")

        // The limit
        run = started()
        for step in 1...60 {
            check(run.state == .active, "still going before step \(step)")
            run.looked("\(step)")
            check(try run.propose("Step", look: "\(step)", verdict: .routine, now: now) == .perform, "step \(step)")
            run.performed("Step", .done)
        }
        check(run.state == .ended && run.left == 0 && run.steps == 60 && run.last?.outcome == .done, "the last step ends the run")
        run.looked("61")
        check(run.look == nil && refusal { _ = try run.propose("Step", look: "61", verdict: .routine, now: now) } == ControlRun.Refusal.ended.rawValue, "step 61")

        // Endings
        run = started()
        run.check(pass)
        check(run.state == .active, "the same unlock")
        run.check(UnlockGate.Pass(client: "a", generation: 2))
        check(run.state == .ended, "a later unlock by the same app")
        run = started()
        run.check(nil)
        check(run.state == .ended && refusal { try run.ready("one", now: now) } == ControlRun.Refusal.ended.rawValue, "locked")
        run = started()
        _ = try run.propose("Click Send", look: "one", verdict: .risky(""), now: now)
        let dropped = run.pending!.id
        run.stop()
        check(run.state == .ended && run.pending == nil && !run.approve(dropped, now: now) && run.last?.outcome == .refused, "stop drops the step")
        run.looked("again")
        check(run.look == nil, "an ended run takes no look")
        run = started()
        _ = try run.propose("Click", look: "one", verdict: .routine, now: now)
        run.stop()
        run.performed("Click", .done)
        check(run.steps == 0 && !run.acting, "stopped in the middle")

        // The record
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("missionx-control-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let record = ControlRecord(folder: folder)
        func mode(_ url: URL) -> Int? { (try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int }
        record.add(app: "Notes", what: "Old", verdict: "routine", outcome: "done", picture: Data([1]), now: Date() - 9 * 86400)
        record.add(app: "Notes", what: "Recent", verdict: "routine", outcome: "done", now: Date() - 5 * 86400)
        record.add(app: "Notes", what: "Type", verdict: "routine", outcome: "done", typed: String(repeating: "a", count: 300), picture: Data([1]))
        record.add(app: "Notes", what: "Click", verdict: "risky", outcome: "refused")
        try Data("mine".utf8).write(to: folder.appendingPathComponent("2001-01-01.txt"))
        var names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        check(names.count == 6 && mode(folder) == 0o700, "written to a private folder")
        check(names.filter { $0 != "2001-01-01.txt" }.allSatisfy { mode(folder.appendingPathComponent($0)) == 0o600 }, "private files")
        record.prune()
        names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        check(names.count == 4 && names.contains("2001-01-01.txt"), "old entries go, other files stay")
        let today = try String(contentsOf: folder.appendingPathComponent(names.filter { $0.hasSuffix(".jsonl") }.max()!), encoding: .utf8).split(separator: "\n")
        let line = try JSONSerialization.jsonObject(with: Data(today[0].utf8)) as? [String: String]
        check(today.count == 2 && line?["typed"]?.count == 200 && line?["picture"]?.hasSuffix(".jpg") == true, "one line for each step")
        try Data().write(to: folder.appendingPathComponent("file"))
        check(record.prepare() && !ControlRecord(folder: folder.appendingPathComponent("file")).prepare(), "a record that cannot be written")
        let day = record.folder.appendingPathComponent(names.filter { $0.hasSuffix(".jsonl") }.max()!)
        check(record.add(app: "Notes", what: "Click", verdict: "routine", outcome: "done"), "a line that was written")
        try FileManager.default.removeItem(at: day)
        try FileManager.default.createDirectory(at: day, withIntermediateDirectories: false)
        check(!record.add(app: "Notes", what: "Click", verdict: "routine", outcome: "done", picture: Data([1])), "a line that could not be written")
        print("Control run: \(count) checks passed.")
    }
}

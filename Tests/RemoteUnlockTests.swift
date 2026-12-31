import Foundation

/// Calls from one and the same connected app, for the checks where it does not matter which.
extension UnlockGate {
    static let one = "33333333-cccc-4ccc-8ccc-333333333333"
    mutating func attempt(first: String, second: String, word: String?, enabled: Bool, now: Date) -> Outcome {
        attempt(first: first, second: second, word: word, client: Self.one, enabled: enabled, now: now)
    }
    mutating func admit(_ tool: String, enabled: Bool, now: Date) -> Bool { admit(tool, client: Self.one, enabled: enabled, now: now) }
    mutating func settle(now: Date) -> Bool { settle(for: Self.one, now: now) }
    func open(now: Date) -> Bool { open(for: Self.one, now: now) }
}

@main struct RemoteUnlockTests {
    static var passed = 0
    static func check(_ ok: Bool, _ name: String) {
        if ok { passed += 1 } else { print("FAIL  \(name)"); exit(1) }
    }
    static let iso = ISO8601DateFormatter()
    static func at(_ text: String) -> Date { iso.date(from: text)! }

    static func main() throws {
        let word = "Bramble"
        // Sunday 27 December 2026, 10:00 in Sydney.
        let now = at("2026-12-27T10:00:00+11:00"), good = "27 December"
        func fresh() -> UnlockGate { UnlockGate() }
        func opened(_ when: Date = now, _ second: String = good) -> UnlockGate {
            var gate = fresh()
            check(gate.attempt(first: word, second: second, word: word, enabled: true, now: when) == .unlocked, "unlocks")
            return gate
        }
        func wrong(_ gate: inout UnlockGate, _ when: Date) -> UnlockGate.Outcome {
            gate.attempt(first: "nothing", second: good, word: word, enabled: true, now: when)
        }

        // The pair.
        check(opened().open(now: now), "open after the right pair")
        for (first, second) in [("Thistle", good), (word, "26 December"), ("Thistle", "26 December"), ("", good), (word, ""), (word + "s", good), ("Brambl", good), (good, word)] {
            var gate = fresh()
            check(gate.attempt(first: first, second: second, word: word, enabled: true, now: now) == .refused && !gate.open(now: now), "one refusal for every wrong pair")
        }
        for first in ["bramble", "BRAMBLE", "  Bramble ", "brAmble\n", "Bramble.", "\"Bramble\"", "“bramble”, "] {
            var gate = fresh()
            check(gate.attempt(first: first, second: " 27  december ", word: " Bramble ", enabled: true, now: now) == .unlocked, "case and outer spaces")
        }
        var gate = fresh()
        check(gate.attempt(first: "Bram ble", second: good, word: word, enabled: true, now: now) == .refused, "an inner space matters")

        // An unlock that ran out stays ended, even when the clock is set back afterwards.
        gate = opened()
        check(gate.settle(now: now + 899) && !gate.settle(now: now + 900) && !gate.open(now: now + 10) && !gate.settle(now: now + 10), "a run-out unlock is not revived by an earlier time")
        gate = opened()
        check(gate.admit("missionx_chain", enabled: true, now: now + 600) && !gate.open(now: now) && gate.open(now: now + 590), "a clock set back to before the last use counts as run out")
        gate = opened()
        check(!gate.admit("missionx_chain", enabled: true, now: now + 900) && !gate.admit("missionx_chain", enabled: true, now: now + 1), "a refused call ends the unlock for good")

        // Accepted and refused forms.
        for form in ["27 December", "December 27", "27 Dec", "dec 27", "27th of December 2026", "the 27th of December", "Sunday 27 December", "Sun, 27 Dec 2026",
                     "Sunday, December 27, 2026", "December 27th, 2026", "27/12/2026", "27/12", "27/12/26", "27-12-2026", "27-12", "27.12.2026", "27.12", "2026-12-27", "2026/12/27",
                     "Sunday 27/12/2026", "27 December Sunday", "twenty seventh of December", "twenty-seventh of December", "twenty seven December",
                     "December twenty seventh", "Sunday the twenty-seventh of December", "  27   DECEMBER  ",
                     "Sunday the twenty-seventh of December, 2026", "27 December.", "27/12/2026.", "\"27 December\"", "December 27, 2026."] {
            check(UnlockGate.today(form, now: now), "accepted: " + form)
        }
        for form in ["12/27", "12/27/2026", "12-27", "2026-27-12", "27/12/2025", "27/12/25", "27/12/202", "27/12/02026", "27 December 2025", "27 December 26", "Monday 27 December", "Sunday Sunday 27 December",
                     "Sunday", "December", "27", "2026", "27 December please", "27 December 2026 2026", "27 December December", "27 27 December",
                     "26 December", "28 December", "27 November", "twenty eighth of December", "twenty December seventh", "seventh of December",
                     "27/12/2026/1", "27//12", "27/", "/27/12", "27/12-2026", "27-12/2026", "+27/12", "027/12", "-27/12", "27 12", "27 12 2026", "today", "", "   ", "27th", "th December",
                     "\u{0662}\u{0667} December", "\u{FF12}\u{FF17}/12", "27 D\u{00E9}cember",
                     "Sunday the twenty-seventh of December in the year 2026 and nothing more than that", "27. December", "27 Dec.ember"] {
            check(!UnlockGate.today(form, now: now), "refused: " + form)
        }
        let nine = at("2026-09-01T09:00:00+10:00")
        for form in ["1 Sept", "1 Sep", "1st of September", "first September", "one September", "01/09", "1/9/26", "Tue 1 Sept"] { check(UnlockGate.today(form, now: nine), "September: " + form) }
        let calendar = { () -> Calendar in var c = Calendar(identifier: .gregorian); c.timeZone = UnlockGate.zone; return c }()
        let ordinals = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh", "twelfth", "thirteenth",
                        "fourteenth", "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth", "twentieth", "twenty first", "twenty second",
                        "twenty third", "twenty fourth", "twenty fifth", "twenty sixth", "twenty seventh", "twenty eighth", "twenty ninth", "thirtieth", "thirty first"]
        for day in 1...31 {
            let date = calendar.date(from: DateComponents(year: 2026, month: 1, day: day, hour: 12))!
            for (i, name) in ordinals.enumerated() {
                check(UnlockGate.today(name + " of January", now: date) == (i + 1 == day), "day \(day): " + name)
            }
        }

        // The day is Sydney's.
        check(UnlockGate.today("27 December", now: at("2026-12-27T23:59:59+11:00")) && !UnlockGate.today("28 December", now: at("2026-12-27T23:59:59+11:00")), "last second")
        check(UnlockGate.today("28 December", now: at("2026-12-28T00:00:00+11:00")) && !UnlockGate.today("27 December", now: at("2026-12-28T00:00:00+11:00")), "first second")
        check(UnlockGate.today("27 December", now: at("2026-12-26T13:30:00Z")) && !UnlockGate.today("26 December", now: at("2026-12-26T13:30:00Z")), "another day in UTC")
        let year = at("2027-01-01T00:00:01+11:00")
        check(UnlockGate.today("1 January 2027", now: year) && !UnlockGate.today("1 January 2026", now: year) && !UnlockGate.today("31 December 2026", now: year), "new year")
        for (text, form, before) in [("2026-04-05T00:30:00+11:00", "5 April", "4 April"), ("2026-04-05T23:30:00+10:00", "5 April", "6 April"),
                                     ("2026-10-04T00:30:00+10:00", "4 October", "3 October"), ("2026-10-04T23:30:00+11:00", "4 October", "5 October")] {
            check(UnlockGate.today(form, now: at(text)) && !UnlockGate.today(before, now: at(text)), "clock change " + text)
        }
        let leap = at("2028-02-29T12:00:00+11:00")
        check(UnlockGate.today("29 February 2028", now: leap) && UnlockGate.today("29/2/28", now: leap) && !UnlockGate.today("1 March", now: leap), "leap day")

        // How an unlock ends.
        gate = opened()
        check(gate.open(now: now + 899) && !gate.open(now: now + 900), "idle end")
        check(!gate.admit("missionx_chain", enabled: true, now: now + 900), "not admitted after the idle end")
        gate = opened()
        check(gate.admit("missionx_chain", enabled: true, now: now + 800) && gate.open(now: now + 1699) && !gate.open(now: now + 1700), "a call restarts the idle clock")
        let late = at("2026-12-27T23:55:00+11:00")
        gate = opened(late)
        check(gate.admit("missionx_chain", enabled: true, now: late + 299) && !gate.open(now: late + 300), "ends at midnight in Sydney")
        let long = at("2026-04-05T23:50:00+10:00")
        gate = opened(long, "5 April")
        check(gate.open(now: long + 599) && !gate.open(now: long + 600), "midnight on a 25 hour day")
        gate = opened()
        gate.lock()
        check(!gate.open(now: now) && !gate.admit("missionx_chain", enabled: true, now: now), "lock")
        gate = opened()
        check(wrong(&gate, now + 1) == .refused && !gate.open(now: now + 1), "a wrong attempt ends an unlock")

        // Lock-outs.
        gate = fresh()
        check(wrong(&gate, now) == .refused && wrong(&gate, now) == .refused, "two wrong")
        check(gate.attempt(first: word, second: good, word: word, enabled: true, now: now) == .unlocked, "still allowed after two")
        check(wrong(&gate, now) == .refused && wrong(&gate, now) == .refused, "the count starts again")
        check(gate.attempt(first: word, second: good, word: word, enabled: true, now: now) == .unlocked, "a right pair resets the count")
        gate = fresh()
        for _ in 0..<3 { check(wrong(&gate, now) == .refused, "third wrong reads the same") }
        check(gate.attempt(first: word, second: good, word: word, enabled: true, now: now + 1) == .barred && !gate.open(now: now + 1), "not even checked while barred")
        for i in 0..<20 { check(wrong(&gate, now + 2 + Double(i)) == .barred, "not counted while barred") }
        check(gate.attempt(first: word, second: good, word: word, enabled: true, now: now + 899) == .barred, "barred to the end")
        check(gate.attempt(first: word, second: good, word: word, enabled: true, now: now + 900) == .unlocked, "bar expiry")
        func bar(_ gate: inout UnlockGate, _ when: Date) -> UnlockGate.Outcome {
            _ = wrong(&gate, when)
            _ = wrong(&gate, when)
            return wrong(&gate, when)
        }
        gate = fresh()
        check(bar(&gate, now) == .refused && bar(&gate, now + 1000) == .refused && bar(&gate, now + 2000) == .switchedOff, "third bar of a day")
        gate = fresh()
        check(bar(&gate, now) == .refused && bar(&gate, now + 1000) == .refused && bar(&gate, now + 86400) == .refused &&
              bar(&gate, now + 87400) == .refused && bar(&gate, now + 88400) == .switchedOff, "a new day counts bars again")

        // Switch off, or no word.
        gate = fresh()
        for _ in 0..<5 {
            check(gate.attempt(first: word, second: good, word: word, enabled: false, now: now) == .unavailable, "switch off")
            check(gate.attempt(first: "", second: good, word: nil, enabled: true, now: now) == .unavailable, "no word")
            check(gate.attempt(first: "", second: good, word: "  ", enabled: true, now: now) == .unavailable, "blank word")
        }
        check(gate.attempt(first: word, second: good, word: word, enabled: true, now: now) == .unlocked, "those were not counted")
        check(UnlockGate.advanced.count == 12 && UnlockGate.names.count == 14 && UnlockGate.advanced.contains("missionx_list_places"), "the gated tools")
        for name in UnlockGate.advanced {
            var shut = fresh(), wide = opened()
            check(!shut.admit(name, enabled: true, now: now), "locked: " + name)
            check(!wide.admit(name, enabled: false, now: now), "switch off: " + name)
            check(wide.admit(name, enabled: true, now: now), "unlocked: " + name)
        }
        check(!gate.admit("missionx_unlock", enabled: true, now: now) && !gate.admit("missionx_do", enabled: true, now: now), "only gated tools are admitted")

        // One connected app at a time.
        let a = "11111111-aaaa-4aaa-8aaa-111111111111", b = "22222222-bbbb-4bbb-8bbb-222222222222"
        func unlock(_ gate: inout UnlockGate, _ client: String, _ when: Date, first: String = word) -> UnlockGate.Outcome {
            gate.attempt(first: first, second: good, word: word, client: client, enabled: true, now: when)
        }
        gate = fresh()
        check(!gate.open(for: "", now: now) && !gate.held(now: now), "a locked gate is open to nobody")
        check(unlock(&gate, a, now) == .unlocked && gate.holder == a && gate.held(now: now), "held by the app that unlocked")
        for other in [b, ""] {
            check(!gate.open(for: other, now: now) && !gate.settle(for: other, now: now), "not open to another app")
            for name in UnlockGate.advanced { check(!gate.admit(name, client: other, enabled: true, now: now + 600), "another app is refused: " + name) }
        }
        check(gate.open(for: a, now: now + 899) && !gate.open(for: a, now: now + 900), "a refused app neither ends the unlock nor restarts its idle clock")
        check(gate.admit("missionx_chain", client: a, enabled: true, now: now + 10), "the holder is still admitted")
        check(unlock(&gate, b, now + 20) == .unlocked && gate.holder == b, "a right pair from another app moves it")
        check(!gate.admit("missionx_chain", client: a, enabled: true, now: now + 21) && gate.admit("missionx_chain", client: b, enabled: true, now: now + 21), "to that app only")
        check(unlock(&gate, a, now + 22, first: "nothing") == .refused && !gate.held(now: now + 22) && gate.holder == nil, "a wrong pair from any app ends it")
        check(unlock(&gate, b, now + 23, first: "nothing") == .refused && unlock(&gate, a, now + 24, first: "nothing") == .refused &&
              unlock(&gate, b, now + 25) == .barred, "wrong pairs are counted across apps")
        gate = fresh()
        check(unlock(&gate, a, now) == .unlocked, "unlocked again")
        gate.lock()
        check(!gate.held(now: now) && !gate.open(for: a, now: now) && !gate.open(for: "", now: now), "a lock ends it for everyone")
        gate = fresh()
        check(unlock(&gate, a, now) == .unlocked && !gate.settle(for: b, now: now + 900) && !gate.open(for: a, now: now + 1), "a run-out unlock is ended by any app's call")
        // Nobody holds an unlock without a real id, and trying to is not an attempt.
        gate = fresh()
        for bad in ["", "x", a.uppercased()] {
            for _ in 0..<4 {
                check(unlock(&gate, bad, now) == .unavailable && unlock(&gate, bad, now, first: "nothing") == .unavailable && !gate.held(now: now), "no unlock without a real id")
            }
        }
        check(unlock(&gate, a, now) == .unlocked && !gate.admit("missionx_chain", client: "", enabled: true, now: now), "none of those were counted")
        check(UnlockGate.sender([:]) == .unnamed && UnlockGate.sender([:]).client == nil, "a missing client is no client")
        check(UnlockGate.sender(["client": a]) == .named(a) && UnlockGate.sender(["client": a]).client == a, "a client")

        // Every unlock is its own.
        gate = fresh()
        check(gate.pass(now: now) == nil && unlock(&gate, a, now) == .unlocked, "no pass while locked")
        let first = gate.pass(now: now)
        check(first?.client == a && gate.admit("missionx_chain", client: a, enabled: true, now: now + 1) && gate.pass(now: now + 1) == first, "a call keeps the pass")
        check(unlock(&gate, a, now + 2) == .unlocked && gate.pass(now: now + 2) != first, "a second unlock is another pass")
        let second = gate.pass(now: now + 2), reached = gate.generation
        gate.lock()
        check(gate.generation > reached && gate.pass(now: now + 3) == nil, "a lock counts too")
        check(unlock(&gate, a, now + 4) == .unlocked && ![first, second].contains(gate.pass(now: now + 4)), "a lock and a fresh unlock by the same app is another pass")
        let third = gate.generation
        gate.reset()
        check(gate.generation > third && !gate.held(now: now + 4) && unlock(&gate, a, now + 5) == .unlocked && gate.generation > third + 1, "turning the switch on again never reuses a number")
        for bad: Any in [a.uppercased(), "", "x", a + " ", a + "\n", a.replacingOccurrences(of: "-", with: ""), 7, NSNull(), [a]] {
            check(UnlockGate.sender(["client": bad]) == .invalid, "not a client: \(bad)")
        }

        // The private file.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("sample")
        func write(_ data: Data, mode: Int = 0o600) throws -> String? {
            try? FileManager.default.removeItem(at: file)
            try data.write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path)
            return UnlockGate.readWord(file.path)
        }
        check(UnlockGate.readWord(file.path) == nil, "no file")
        check(try write(Data("Bramble\n".utf8)) == word, "a valid file")
        let link = folder.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        check(UnlockGate.readWord(link.path) == nil, "a link")
        check(UnlockGate.readWord(folder.path) == nil, "a folder")
        for mode in [0o644, 0o640, 0o400, 0o700] { check(try write(Data(word.utf8), mode: mode) == nil, "mode \(mode)") }
        for bad in ["", "abc", " abc \n", "Bram\nble", "Bram\u{0}ble", String(repeating: "a", count: 65), String(repeating: "a", count: 129)] {
            check(try write(Data(bad.utf8)) == nil, "unusable content")
        }
        check(try write(Data([0xFF, 0xFE, 0x41, 0x42, 0x43, 0x44])) == nil, "not text")
        check(try write(Data(String(repeating: "a", count: 64).utf8))?.count == 64, "longest")

        // Nothing that was sent is kept or said.
        let sent = ["first": word, "second": good]
        var log = ActivityLog()
        for name in ["missionx_unlock", "missionx_lock"] {
            check(ActivityLog.recorded.contains(name), "recorded: " + name)
            log.record(tool: name, args: sent, result: ["state": "unlocked", "spoken": Spoken.line(name, ["state": "unlocked"]) ?? ""], error: nil)
            log.record(tool: name, args: sent, result: nil, error: "That did not unlock advanced features.")
        }
        let kept = log.entries.map { [$0.order, $0.detail, $0.state, $0.tool].joined(separator: " ") }.joined(separator: " ") + "\(log.recent { _ in nil })"
        check(log.entries.count == 4 && log.entries[0].order == "Unlock advanced features" && log.entries[2].order == "Lock advanced features", "fixed words")
        for secret in [word, good, "27", "December"] { check(!kept.localizedCaseInsensitiveContains(secret), "nothing that was sent is kept") }
        check(log.entries.allSatisfy { $0.step == nil && $0.task == nil }, "no id is kept either")
        check(!ActivityLog.recorded.contains("missionx_step_status") && !ActivityLog.recorded.contains("missionx_list_places"), "a read is not an order")

        // An order that prepared a step follows it to its end.
        func prepared(_ tool: String = "missionx_chain") -> ActivityLog {
            var log = ActivityLog()
            log.record(tool: "missionx_unlock", args: sent, result: ["state": "unlocked", "stepId": "s1"], error: nil)
            log.record(tool: tool, args: ["app": "Notes", "steps": "zoom in"], result: ["state": "awaiting_approval", "stepId": "s1", "app": "Notes", "steps": ["A"]], error: nil)
            return log
        }
        for (end, line) in [("completed", "Done."), ("cancelled", "Stopped."), ("expired", "It ran out of time."), ("failed", "It did not finish.")] {
            let detail = "Quokkafern stopped it"
            var log = prepared()
            log.follow(["state": "running", "stepId": "s2"])
            check(log.entries[1].state == "awaiting_approval", "another step changes nothing")
            log.record(tool: "missionx_approve_step", args: ["stepId": "s1"], result: ["state": "running", "stepId": "s1"], error: nil)
            log.follow(["state": "running", "stepId": "s1", "steps": ["A"]])
            check(log.entries[1].state == "running" && log.entries[1].order == "Run a command chain" && log.entries[1].detail == "Running.", "running")
            log.follow(["state": end, "stepId": "s1", "steps": ["A"], "detail": detail])
            check(log.entries[1].state == end && log.entries[2].state == end && log.entries[1].detail == line && log.entries[2].detail == line, "followed to " + end)
            log.follow(["state": "running", "stepId": "s1"])
            check(log.entries[1].state == end && log.recent { _ in ["state": "running"] }[1]["state"] as? String == end, "an end is kept: " + end)
            check(log.entries[0].state == "unlocked" && log.entries[0].step == nil && log.entries[0].order == "Unlock advanced features", "an unlock follows nothing")
            // Read from the list when no reply reported it.
            let read = prepared().recent { $0 == "s1" ? ["state": end, "detail": detail, "steps": ["A"]] : nil }[0]
            check(read["state"] as? String == end && read["detail"] as? String == line && read["order"] as? String == "Run a command chain", "read as " + end)
            check(!"\(read)".contains("s1"), "a step id is not listed")
        }
        check(prepared().recent { _ in nil }[0]["state"] as? String == "unknown", "a lost step is not reported as waiting")
        let hidden = prepared().recent(details: false) { _ in nil }[0]
        check(hidden["order"] as? String == "Run a command chain" && !"\(hidden)".contains("Say yes"), "a locked Mac lists no plan")
        var site1 = ActivityLog()
        site1.record(tool: "missionx_open_website", args: ["request": "example.com"], result: ["state": "awaiting_approval", "stepId": "w"], error: nil)
        site1.follow(["state": "open_requested", "stepId": "w"])
        check(site1.recent { _ in nil }[0]["state"] as? String == "open_requested", "an unconfirmed open stays unconfirmed")
        site1.follow(["state": "opened", "stepId": "w"])
        check(site1.entries[0].state == "opened", "then opened")
        check(Spoken.line("missionx_list_places", ["places": [["place": "Marketing", "kind": "Teams channel", "app": "Microsoft Teams"]]]) == "1 saved place: Marketing in Microsoft Teams." &&
              Spoken.line("missionx_list_places", ["places": [[String: String]]()]) == "No places are saved on the Mac.", "spoken places")
        for (tool, args, kept, shown) in [("missionx_open_website", ["request": "example.com"], "Open a website", "Website: example.com"),
                                          ("missionx_open_place", ["app": "Teams", "place": "Marketing"], "Open a saved place", "Marketing in Teams"),
                                          ("missionx_chain", ["app": "Notes", "steps": "zoom in"], "Run a command chain", "Notes: zoom in"),
                                          ("missionx_do", ["app": "Notes", "request": "zoom in"], "Notes: zoom in", "Notes: zoom in")] {
            check(ActivityLog.order(tool, args) == kept && ActivityLog.notice(tool, args) == shown, "kept and shown: " + tool)
        }

        // Every connected app can read the list, so it never holds what an advanced step was about.
        let plan: [String: Any] = ["stepId": "quokka-id", "address": "https://quokka.example.com/fern", "host": "quokka.example.com", "search": "quokka fern",
                                   "browser": "Quokka Browser", "place": "Quokka Glen", "kind": "quokka site", "opensIn": "Quokka App", "app": "Quokka Notes",
                                   "steps": ["Type “quokka”", "Menu Quokka > Fern"], "detail": "Quokka closed.", "spoken": "Ready to open quokka."]
        let asked = ["request": "open quokka.example.com", "browser": "Quokka Browser", "app": "Quokka Notes", "place": "Quokka Glen", "steps": "type quokka", "stepId": "quokka-id"]
        for tool in ["missionx_open_website", "missionx_open_place", "missionx_chain", "missionx_approve_step", "missionx_cancel_step"] {
            for state in ["preparing", "awaiting_approval", "running", "completed", "opened", "open_requested", "failed", "cancelled", "expired"] {
                let result = plan.merging(["state": state]) { $1 }
                var log = ActivityLog()
                log.record(tool: tool, args: asked, result: result, error: nil)
                log.record(tool: tool, args: asked, result: nil, error: "Couldn’t find a browser called “Quokka Browser”.")
                log.record(tool: tool, args: asked, result: plan.merging(["state": "awaiting_approval"]) { $1 }, error: nil)
                for details in [true, false] {
                    let lists = [log.recent(details: details) { _ in result }, log.recent(details: details) { _ in nil }]
                    check(!"\(lists)".localizedCaseInsensitiveContains("quokka"), "nothing of the plan is listed: \(tool), \(state)")
                }
                log.follow(result)
                check(!"\(log.recent { _ in nil })\(log.entries.map(\.detail))".localizedCaseInsensitiveContains("quokka"), "nor once followed: \(tool), \(state)")
            }
        }
        // App Control: every tool is gated and listed, and nothing it saw, typed or was refused for is kept.
        for tool in ["missionx_control_start", "missionx_look", "missionx_act", "missionx_choose_file", "missionx_control_stop"] {
            check(UnlockGate.advanced.contains(tool) && ActivityLog.recorded.contains(tool), "gated and recorded: " + tool)
            let saw: [String: Any] = ["what": "Type “quokka”", "app": "Quokka Notes", "title": "Quokka", "image": "quokka", "items": [["label": "Quokka"]], "note": "quokka"]
            for state in ["started", "active", "done", "awaiting_approval", "ended"] {
                var log = ActivityLog()
                log.record(tool: tool, args: ["app": "Quokka Notes", "text": "quokka"], result: saw.merging(["state": state]) { $1 }, error: nil)
                log.record(tool: tool, args: ["app": "Quokka Notes"], result: nil, error: "Quokka Notes is not on the list.")
                check(!"\(log.entries)\(log.recent { _ in nil })".localizedCaseInsensitiveContains("quokka"), "nothing of the window is kept: \(tool), \(state)")
            }
        }
        var control = ActivityLog()
        control.record(tool: "missionx_act", args: [:], result: ["state": "awaiting_approval"], error: nil)
        check(control.entries[0].detail == "Waiting for Press once on the Mac.", "says where it waits")
        control.control("refused")
        check(control.entries[0].state == "refused" && control.entries[0].detail == "It was refused.", "follows how it was settled")
        for _ in 0..<5 { control.record(tool: "missionx_look", args: [:], result: ["state": "active"], error: nil) }
        check(control.entries.count == 2, "looks do not push out the rest")
        check(Spoken.line("missionx_act", ["state": "awaiting_approval", "what": "Click Send"]) == "This needs Press once on the Mac: Click Send.", "spoken wait")
        check(Spoken.line("missionx_act", ["state": "done", "what": "Click Next"]) == "Done: Click Next.", "spoken step")
        for tool in ["missionx_act", "missionx_choose_file"] {
            check(Spoken.line(tool, ["state": "done", "what": "Click Next", "note": "No menu opened."]) == "Sent: Click Next. No menu opened.", "spoken unconfirmed step")
        }
        check(Spoken.line("missionx_step_status", ["state": "open_requested", "detail": "It may still have opened."]) == "I asked the Mac to open it. It may still have opened.", "spoken unconfirmed open")
        // The spoken plan names where it goes: a deep address in full, a search by its site and words, a place by its name.
        let site: [String: Any] = ["state": "awaiting_approval", "address": "https://example.com/docs/start/", "host": "example.com", "browser": "Safari"]
        for tool in ["missionx_open_website", "missionx_step_status"] {
            check(Spoken.line(tool, site) == "Ready to open https://example.com/docs/start/ in Safari. Say yes and I will open it.", "spoken website: " + tool)
        }
        for (one, other) in [("https://example.com/a", "http://example.com/a"), ("https://example.com/a", "https://example.com/a/")] {
            let lines = [one, other].map { Spoken.line("missionx_open_website", site.merging(["address": $0]) { $1 }) ?? "" }
            check(lines[0] != lines[1] && lines[0].contains(one) && lines[1].contains(other), "different addresses sound different")
        }
        var search = site
        search["address"] = "https://example.com/search?q=red+kettle"
        search["search"] = "red kettle"
        check(Spoken.line("missionx_step_status", search) == "Ready to open a search for “red kettle” at https://example.com/search?q=red+kettle in Safari. Say yes and I will open it.", "spoken search")
        let spot: [String: Any] = ["state": "awaiting_approval", "place": "Marketing", "kind": "channel", "opensIn": "Microsoft Teams", "host": ""]
        for tool in ["missionx_open_place", "missionx_step_status"] {
            check(Spoken.line(tool, spot) == "Ready to open Marketing in Microsoft Teams. Say yes and I will open it.", "spoken place: " + tool)
        }
        check(Spoken.line("missionx_chain", ["state": "awaiting_approval", "app": "Notes", "steps": ["A", "B"]]) ==
              "Ready with 2 steps in Notes: A, then B. Say yes and I will run them.", "spoken chain")
        for state in ["preparing", "awaiting_approval", "running", "completed", "opened", "open_requested", "failed", "cancelled", "expired"] {
            check(Spoken.line("missionx_step_status", ["state": state]) != nil, "spoken: " + state)
        }

        print("\(passed) remote unlock checks passed; the real word was not read.")
    }
}

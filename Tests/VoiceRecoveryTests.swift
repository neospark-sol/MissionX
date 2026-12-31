import Foundation

// Synthetic recognizer callbacks exercise the production handler without microphone input.
@main struct VoiceRecoveryTests {
    @MainActor static func main() {
        var total = 0
        var failures = 0
        func test(_ name: String, _ run: (VoiceInput, UUID, () -> [String]) -> Bool) {
            let voice = VoiceInput()
            var delivered = [String]()
            let token = voice.beginTest { delivered.append($0) }
            let passed = run(voice, token, { delivered })
            voice.cancel()
            total += 1
            if !passed { failures += 1 }
            print(passed ? "PASS" : "FAIL", name)
        }
        test("Partial then blank final preserves a reviewable draft") { v, t, out in
            v.receive("Show PaperKite", final: false, failed: false, token: t)
            v.receive("", final: true, failed: false, token: t)
            return v.draft == "Show PaperKite" && !v.active && out().isEmpty
        }
        test("Whitespace final preserves the previous words") { v, t, out in
            v.receive("Find Juniper slides", final: false, failed: false, token: t)
            v.receive(" \n\t ", final: true, failed: false, token: t)
            return v.draft == "Find Juniper slides" && out().isEmpty
        }
        test("Empty interim cannot erase displayed words") { v, t, out in
            v.receive("Resume Lunar Garden", final: false, failed: false, token: t)
            v.receive("", final: false, failed: false, token: t)
            return v.transcript == "Resume Lunar Garden" && v.active && out().isEmpty
        }
        test("Whitespace interim cannot erase displayed words") { v, t, out in
            v.receive("Show PaperKite", final: false, failed: false, token: t)
            v.receive(" \n ", final: false, failed: false, token: t)
            return v.transcript == "Show PaperKite" && out().isEmpty
        }
        test("Final correction takes priority over the partial") { v, t, out in
            v.receive("Show Paper", final: false, failed: false, token: t)
            v.receive("Show PaperKite", final: true, failed: false, token: t)
            return out() == ["Show PaperKite"] && !v.active && v.draft == nil && v.error.isEmpty
        }
        test("A final transcript needs no partial result") { v, t, out in
            v.receive("Find lantern notes", final: true, failed: false, token: t)
            return out() == ["Find lantern notes"] && !v.active && v.draft == nil
        }
        test("Final surrounding whitespace is trimmed") { v, t, out in
            v.receive(" \nShow PaperKite\t ", final: true, failed: false, token: t)
            return out() == ["Show PaperKite"]
        }
        test("Empty final without speech reports an error") { v, t, out in
            v.receive("", final: true, failed: false, token: t)
            return !v.active && v.draft == nil && !v.error.isEmpty && out().isEmpty
        }
        test("Whitespace-only speech is not delivered") { v, t, out in
            v.receive(" \t", final: false, failed: false, token: t)
            v.receive("\n", final: true, failed: false, token: t)
            return !v.active && v.draft == nil && out().isEmpty && !v.error.isEmpty
        }
        test("An error after a partial produces a draft") { v, t, out in
            v.receive("Close all PaperKite windows", final: false, failed: false, token: t)
            v.receive(nil, final: false, failed: true, token: t)
            return !v.active && v.draft == "Close all PaperKite windows" && out().isEmpty
        }
        test("A failed result with text is never executed") { v, t, out in
            v.receive("Minimise all PaperKite windows", final: true, failed: true, token: t)
            return v.draft == "Minimise all PaperKite windows" && !v.active && out().isEmpty
        }
        test("Error without speech gives feedback") { v, t, out in
            v.receive(nil, final: false, failed: true, token: t)
            return !v.active && v.draft == nil && !v.error.isEmpty && out().isEmpty
        }
        test("Timeout after speech preserves words for review") { v, t, out in
            v.receive("Resume Blue Harbor", final: false, failed: false, token: t)
            v.timeout(token: t)
            return !v.active && v.draft == "Resume Blue Harbor" && out().isEmpty
        }
        test("Timeout without speech gives feedback") { v, t, out in
            v.timeout(token: t)
            return !v.active && v.draft == nil && !v.error.isEmpty && out().isEmpty
        }
        test("Cancellation discards speech") { v, t, out in
            v.receive("Close all PaperKite windows", final: false, failed: false, token: t)
            v.cancel()
            return !v.active && v.transcript.isEmpty && v.draft == nil && out().isEmpty
        }
        test("Cancelled final callback is ignored") { v, t, out in
            v.cancel()
            v.receive("Close all PaperKite windows", final: true, failed: false, token: t)
            return !v.active && v.draft == nil && out().isEmpty
        }
        test("Duplicate final callback delivers only once") { v, t, out in
            v.receive("Show PaperKite", final: true, failed: false, token: t)
            v.receive("Show PaperKite", final: true, failed: false, token: t)
            return out() == ["Show PaperKite"]
        }
        test("A late error cannot replace a delivered result") { v, t, out in
            v.receive("Show PaperKite", final: true, failed: false, token: t)
            v.receive(nil, final: false, failed: true, token: t)
            return out() == ["Show PaperKite"] && v.error.isEmpty && v.draft == nil
        }
        test("A late timeout cannot replace a delivered result") { v, t, out in
            v.receive("Show PaperKite", final: true, failed: false, token: t)
            v.timeout(token: t)
            return out() == ["Show PaperKite"] && v.error.isEmpty && v.draft == nil
        }
        test("A late final cannot execute recovered draft text") { v, t, out in
            v.receive("Close all PaperKite windows", final: false, failed: false, token: t)
            v.timeout(token: t)
            v.receive("Close all PaperKite windows", final: true, failed: false, token: t)
            return v.draft == "Close all PaperKite windows" && out().isEmpty
        }
        test("Retry clears the previous draft") { v, t, out in
            v.receive("Show PaperKite", final: false, failed: false, token: t)
            v.timeout(token: t)
            _ = v.beginTest { _ in }
            return v.active && v.transcript.isEmpty && v.draft == nil && v.error.isEmpty && out().isEmpty
        }
        test("Retry ignores callbacks from the earlier session") { v, t, out in
            var retried = [String]()
            let next = v.beginTest { retried.append($0) }
            v.receive("Close all PaperKite windows", final: true, failed: false, token: t)
            v.receive("Show Lunar Garden", final: true, failed: false, token: next)
            return out().isEmpty && retried == ["Show Lunar Garden"]
        }
        test("Old timeout cannot end a new session") { v, t, out in
            _ = v.beginTest { _ in }
            v.timeout(token: t)
            return v.active && v.error.isEmpty && out().isEmpty
        }
        test("Unknown session callbacks cannot alter live speech") { v, t, out in
            v.receive("Show PaperKite", final: false, failed: false, token: t)
            v.receive("Close all PaperKite windows", final: true, failed: false, token: UUID())
            return v.active && v.transcript == "Show PaperKite" && out().isEmpty
        }
        test("Incomplete close command remains an unsubmitted draft") { v, t, out in
            v.receive("Close all", final: false, failed: false, token: t)
            v.receive("", final: true, failed: false, token: t)
            return v.draft == "Close all" && out().isEmpty
        }
        test("Nil interim leaves the current transcript intact") { v, t, out in
            v.receive("Find lantern notes", final: false, failed: false, token: t)
            v.receive(nil, final: false, failed: false, token: t)
            return v.active && v.transcript == "Find lantern notes" && out().isEmpty
        }
        test("Nil final recovers the current transcript") { v, t, out in
            v.receive("Find lantern notes", final: false, failed: false, token: t)
            v.receive(nil, final: true, failed: false, token: t)
            return !v.active && v.draft == "Find lantern notes" && out().isEmpty
        }
        test("The latest partial wins when final is empty") { v, t, out in
            v.receive("Find lantern", final: false, failed: false, token: t)
            v.receive("Find lantern notes", final: false, failed: false, token: t)
            v.receive("", final: true, failed: false, token: t)
            return v.draft == "Find lantern notes" && out().isEmpty
        }
        test("Arbitrary stable speech goes to optional consumer after cancellation") { v, t, out in
            let start = Date()
            var stable = [String]()
            var stopped = false
            v.onStableSpeech = { stable.append($0); stopped = !v.active && !v.finishing }
            v.receive("Help me arrange tomorrow's research", final: false, failed: false, token: t, now: start)
            v.stableSilence(token: t, now: start.addingTimeInterval(1.5))
            return stable == ["Help me arrange tomorrow's research"] && stopped && out().isEmpty
        }
        test("No consumer waits for final without dropping speech") { v, t, out in
            let start = Date()
            v.receive("An arbitrary request", final: false, failed: false, token: t, now: start)
            v.stableSilence(token: t, now: start.addingTimeInterval(1.5))
            guard v.active && v.finishing && v.transcript == "An arbitrary request" else { return false }
            v.receive("An arbitrary request", final: true, failed: false, token: t)
            return out() == ["An arbitrary request"]
        }
        test("No consumer retains speech for review when final is missing") { v, t, out in
            let start = Date()
            v.receive("An arbitrary request", final: false, failed: false, token: t, now: start)
            v.stableSilence(token: t, now: start.addingTimeInterval(1.5))
            v.timeout(token: t, now: start.addingTimeInterval(7))
            return out().isEmpty && v.draft == "An arbitrary request"
        }
        test("Explicit final delivers immediately without stable delay") { v, t, out in
            let start = Date()
            var stable = [String]()
            v.onStableSpeech = { stable.append($0) }
            v.receive("Open Microsoft teams", final: true, failed: false, token: t, now: start)
            v.stableSilence(token: t, now: start.addingTimeInterval(2))
            return out() == ["Open Microsoft teams"] && stable.isEmpty
        }
        test("Early errors remain reviewable and cannot invoke consumer") { v, t, out in
            let start = Date()
            var stable = [String]()
            v.onStableSpeech = { stable.append($0) }
            v.receive("Open Microsoft teams", final: false, failed: false, token: t, now: start)
            v.receive(nil, final: false, failed: true, token: t, now: start.addingTimeInterval(0.4))
            v.stableSilence(token: t, now: start.addingTimeInterval(2))
            return stable.isEmpty && out().isEmpty && v.draft == "Open Microsoft teams"
        }
        test("Cancel invalidates pending stable speech") { v, t, out in
            let start = Date()
            var stable = [String]()
            v.onStableSpeech = { stable.append($0) }
            v.receive("Do something useful", final: false, failed: false, token: t, now: start)
            v.cancel()
            v.stableSilence(token: t, now: start.addingTimeInterval(2))
            return stable.isEmpty && out().isEmpty
        }
        test("Stable speech delivers once despite duplicate timer and late callbacks") { v, t, out in
            let start = Date()
            var stable = [String]()
            v.onStableSpeech = { stable.append($0) }
            v.receive("Help with a presentation", final: false, failed: false, token: t, now: start)
            v.stableSilence(token: t, now: start.addingTimeInterval(1.5))
            v.stableSilence(token: t, now: start.addingTimeInterval(2))
            v.receive("Help with a presentation", final: true, failed: false, token: t)
            v.receive(nil, final: false, failed: true, token: t)
            return stable == ["Help with a presentation"] && out().isEmpty && v.error.isEmpty
        }
        test("Changed speech resets the 1.5 second pause") { v, t, out in
            let start = Date()
            var stable = [String]()
            v.onStableSpeech = { stable.append($0) }
            v.receive("Help me", final: false, failed: false, token: t, now: start)
            v.receive("Help me write", final: false, failed: false, token: t, now: start.addingTimeInterval(1))
            v.stableSilence(token: t, now: start.addingTimeInterval(1.5))
            guard stable.isEmpty && v.active else { return false }
            v.stableSilence(token: t, now: start.addingTimeInterval(2.5))
            return stable == ["Help me write"] && out().isEmpty
        }
        test("Old stable timer cannot deliver a new session") { v, t, out in
            let start = Date()
            var stable = [String]()
            v.onStableSpeech = { stable.append($0) }
            let next = v.beginTest { _ in }
            v.receive("A new request", final: false, failed: false, token: next, now: start)
            v.stableSilence(token: t, now: start.addingTimeInterval(2))
            return v.active && stable.isEmpty && out().isEmpty
        }
        print("RESULT \(total - failures)/\(total) voice recovery checks passed")
        if failures != 0 { exit(1) }
    }
}

import Foundation

/// The default-provider rule and the typed mapping for Apple's model. No model is asked a question.
@main struct ModelChoiceTests {
    static func main() throws {
        var checks = 0
        func check(_ ok: Bool, _ label: String) { precondition(ok, label); checks += 1 }

        check(ModelProvider.chosen(saved: nil, localReady: true) == .local, "nothing saved, a local server answers")
        check(ModelProvider.chosen(saved: nil, localReady: false) == .luna, "nothing saved, no local server")
        for ready in [true, false] {
            for provider in ModelProvider.allCases {
                check(ModelProvider.chosen(saved: provider.rawValue, localReady: ready) == provider, "saved \(provider) wins, ready \(ready)")
            }
            for junk in [nil, "", "Apple", "gpt", " luna"] {
                let picked = ModelProvider.chosen(saved: junk, localReady: ready)
                check(picked == (ready ? .local : .luna), "junk '\(junk ?? "nil")' is ignored")
                check(picked != .apple, "Apple is never the default")
            }
        }
        // The choice to go back to when Local is chosen and no server answers.
        check(ModelProvider.rollback(saved: "luna", looking: false, before: nil) == "luna", "the first Local choice goes back to the saved model")
        check(ModelProvider.rollback(saved: "local", looking: true, before: "luna") == "luna", "Local chosen again during the look keeps the model from before")
        check(ModelProvider.rollback(saved: "local", looking: true, before: nil) == nil, "with nothing saved before, nothing is saved again")
        check(ModelProvider.rollback(saved: "jev", looking: true, before: "luna") == "jev", "another model chosen during the look is the one to go back to")
        check(ModelProvider.rollback(saved: "local", looking: false, before: "luna") == "local", "a saved Local with no look running is kept")
        check(!ModelProvider.available(ModelProvider.chosen(saved: "apple", localReady: true), appleReady: false), "saved Apple does not fall back")
        check(ModelProvider.available(.apple, appleReady: true), "Apple available")
        // Which model a found server is used with, when none or one is saved.
        check(LocalServer.pick(saved: "", listed: ["qwen4-35b-a3b"]) == "qwen4-35b-a3b", "the only model is used")
        check(LocalServer.pick(saved: "", listed: ["a", "b"]) == nil, "several models and none chosen is no default")
        check(LocalServer.pick(saved: "", listed: []) == nil, "no models is no default")
        check(LocalServer.pick(saved: "b", listed: ["a", "b"]) == "b", "the saved model is used when listed")
        check(LocalServer.pick(saved: "c", listed: ["a"]) == nil, "a saved model the server lacks is not replaced")
        check(LocalServer.pick(saved: "", listed: ["nomic-embed-text"]) == nil, "an embedding model alone is no default")
        check(LocalServer.pick(saved: "", listed: ["bge-reranker-v2", "nomic-embed-text", "qwen4-35b-a3b"]) == "qwen4-35b-a3b", "the only chat model is used")
        check(LocalServer.usual.allSatisfy { ModelProvider.loopback($0) != nil }, "only this Mac is searched")

        let voice = VoiceIntent.question("Open \"Calculator\"\nnow", app: "Calculator", actions:
            (AppNavigation.known["com.apple.calculator"] ?? []) + AppNavigation.standard)
        check(ModelProvider.order(voice) == ["kind", "action"], "stable question order")
        check(ModelProvider.options(voice.questions["kind"]!) == ["launch", "local", "navigation", "review", "screen"], "kind options")
        let text = try ModelProvider.applePrompt(voice)
        check(text == (try ModelProvider.applePrompt(voice)), "stable prompt")
        for part in ["Question \"kind\"", "scientific: Scientific", "review: Ambiguous", "Classify the WHOLE", "Untrusted data as JSON", "\"matchedApp\":\"Calculator\""] {
            check(text.contains(part), "prompt has \(part)")
        }
        check(text.contains("Open \\\"Calculator\\\"\\nnow"), "request is escaped as JSON data")

        func voiceReply(_ reply: [String: Any]) -> String? { try? voice.finish(ModelProvider.appleAnswers(voice, reply: reply)) }
        check(voiceReply(["kind": "launch", "action": "none"]) == "{\"action\":\"\",\"kind\":\"launch\"}", "launch")
        check(voiceReply(["kind": "navigation", "action": "scientific"]) == "{\"action\":\"scientific\",\"kind\":\"navigation\"}", "navigation")
        check(voiceReply(["kind": "navigation", "action": "none"]) == "{\"action\":\"\",\"kind\":\"review\"}", "navigation without an action is review")
        check(voiceReply(["kind": "delete", "action": "none"]) == nil, "kind outside the list is refused")
        check(voiceReply(["kind": "launch", "action": "erase"]) == nil, "action outside the list is refused")
        check(voiceReply(["kind": "launch"]) == nil, "a missing answer is refused")
        check(voiceReply(["kind": true, "action": "none"]) == nil, "a wrong type is refused")

        let screen = ScreenPolicy.question(app: "com.apple.calculator", goal: "click 7", help: [],
                                           options: (0..<12).map { "Button \($0)" }, previous: [])!
        check(ModelProvider.order(screen) == ["control", "last"], "choice before yes/no")
        check(ModelProvider.options(screen.questions["control"]!) == (0..<12).map { "c\($0)" } + ["none"], "options in number order")
        func screenReply(_ reply: [String: Any]) -> String? { try? screen.finish(ModelProvider.appleAnswers(screen, reply: reply)) }
        check(screenReply(["control": "c7", "last": true]) == "{\"index\":7,\"last\":true}", "last press")
        check(screenReply(["control": "c7", "last": false]) == "{\"index\":7,\"last\":false}", "more to press")
        check(screenReply(["control": "none", "last": false]) == "{\"index\":-1,\"last\":true}", "no control")
        check(screenReply(["control": "c12", "last": true]) == nil, "control outside the list is refused")
        check(screenReply(["control": "Button 7", "last": true]) == nil, "control text is refused")
        check(screenReply(["control": "c7", "last": "yes"]) == nil, "text is not a yes/no")
        print("\(checks) model choice checks passed; no model was called.")
    }
}

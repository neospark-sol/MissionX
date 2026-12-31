import Foundation

// Stand-ins for the few names `ScreenPolicy` mentions, so the App Control rules compile without the
// app library or any AI model. Nothing here is ever called by these tests.

struct AppNavigation {
    let menu: [String]
    static let known = [String: [AppNavigation]](), standard = [AppNavigation]()
}
struct ModelQuestion {
    init(state: [String: Any], questions: [String: [String: Any]], examples: [String], answer: @escaping ([String: [String: Any]]) -> String?) {}
    static func sure(_ value: [String: Any]?, atLeast: Double) -> String? { nil }
    static func unit(_ value: Any?) -> Double? { nil }
}
enum LunaGuide {
    static func ask(_ prompt: String, minimum: Int, typed: ModelQuestion? = nil) throws -> String { throw CocoaError(.featureUnsupported) }
}

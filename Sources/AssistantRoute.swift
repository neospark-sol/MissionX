import Foundation

/// Only a complete user utterance can become an action. Search results, document
/// text and model output never pass through the command parser.
enum AssistantRoute: Equatable {
    case apps
    case workspaces
    case resume(String)
    case search(String)
    case command(String)
    /// Open a website, after one approval that shows the address. See WebRequest.
    case web(WebRequest)
    /// Go to a place the person saved in My Places, after one approval. See AppLink.
    case place(AppPlaceRequest)

    static func parse(_ input: String) -> Self { parse(input, web: WebRequest.enabled) }

    /// `web` says whether opening websites is turned on.
    static func parse(_ input: String, web: Bool) -> Self {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let plain = text.trimmingCharacters(in: CharacterSet(charactersIn: ".!? ")).lowercased()
        if ["apps","show apps","show all apps","open app","open apps"].contains(plain) { return .apps }
        if ["workspaces","show workspaces","my workspaces","open workspaces","save workspace","new workspace",
            "sets","show sets","my sets","window sets","open sets","new set"].contains(plain) { return .workspaces }
        for prefix in ["resume set ", "restore set ", "resume workspace ", "restore workspace ", "open workspace ", "get me back to ", "resume ", "restore "] {
            if plain.hasPrefix(prefix) {
                let name = String(text.dropFirst(prefix.count)).trimmingCharacters(in: CharacterSet(charactersIn: ".!? "))
                if !name.isEmpty { return .resume(name) }
            }
        }
        // A saved place is named together with its app, so it is read before a website.
        if let request = AppPlaceRequest.parse(text) { return .place(request) }
        // Before the search words below, because "search <site> for <words>" starts with one.
        if web, let request = WebRequest.parse(text) { return .web(request) }
        for prefix in ["search for ", "look for ", "find me ", "find ", "search "] where plain.hasPrefix(prefix) {
            return .search(String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces))
        }
        if WindowCommand.parse(text) != nil { return .command(text) }
        return .search(text)
    }
}

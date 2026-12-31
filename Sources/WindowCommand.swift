import Foundation

/// Commands only act on the live catalogue. No free-form scripts, model tools,
/// fuzzy app selection, or implicit global target.
enum WindowCommand: Equatable {
    case show(String)
    case close(String, all: Bool)
    case size(String, all: Bool, minimize: Bool)

    static func parse(_ phrase: String) -> WindowCommand? {
        var parts = phrase.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            .split(whereSeparator: \.isWhitespace).map(String.init)
        if parts.first == "please" { parts.removeFirst() }
        if parts.last == "please" { parts.removeLast() }
        guard let verb = parts.first, ["show","close","switch","minimise","minimize","maximise","maximize"].contains(verb) else { return nil }
        parts.removeFirst()
        if verb == "switch" && parts.first == "to" { parts.removeFirst() }
        var all = false
        if parts.first == "all" { all = true; parts.removeFirst() }
        if parts.first == "the" { parts.removeFirst() }
        if parts.last == "windows" || parts.last == "window" { parts.removeLast() }
        else if parts.starts(with: ["windows","for"]) || parts.starts(with: ["windows","in"]) { parts.removeFirst(2) }
        guard !parts.isEmpty else { return nil }
        let app = parts.joined(separator: " ")
        if verb.hasPrefix("min") || verb.hasPrefix("max") {
            return .size(app, all: all, minimize: verb.hasPrefix("min"))
        }
        return verb == "close" ? .close(app, all: all) : .show(app)
    }

    var target: String {
        switch self { case .show(let name), .close(let name, _), .size(let name, _, _): return name }
    }

    func matches(name: String, bundleID: String?) -> Bool {

        let aliases = ["chrome":"com.google.Chrome", "word":"com.microsoft.Word", "excel":"com.microsoft.Excel",
                       "teams":"com.microsoft.teams2", "vs code":"com.microsoft.VSCode", "visual studio code":"com.microsoft.VSCode",
                       "text edit":"com.apple.TextEdit", "x code":"com.apple.dt.Xcode"]
        if let expected = aliases[target] { return bundleID == expected }
        return name.lowercased() == target
    }
}

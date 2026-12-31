import Foundation

/// One thing an app can be told to do, as found by one scan of that app. A command is
/// data. It names a menu item or a button that exists in the app, never a path, a
/// script, a shortcut or a URL, so MissionX can only ever press what the app itself offers.
struct AppCommand: Codable, Equatable {
    enum Kind: String, Codable { case menu, button }
    let kind: Kind
    /// Menu titles from the menu bar down ("View", "Zoom In"), or one button name.
    let path: [String]
    /// The keyboard shortcut shown beside a menu item. For display only.
    var shortcut = ""
    /// Titles of the app's help topics that name this command.
    var help = [String]()

    var id: String { kind.rawValue + ":" + path.map(CommandIndex.plain).joined(separator: "/") }
    var title: String { path.last ?? "" }
    var label: String { (kind == .menu ? "Menu " : "Button ") + path.joined(separator: " > ") }
}

/// Orders the commands that suit a request, best first, and keeps at most `limit`.
/// The default compares words. A sentence-embedding or Neural Engine ranker can be
/// passed in its place without changing anything else.
typealias CommandRanker = (_ request: String, _ commands: [AppCommand], _ limit: Int) -> [AppCommand]

/// Every command of one app at one version. Built once from a scan of the app's menus
/// and, where the app ships one, its help book, then kept on this Mac.
struct CommandIndex: Codable {
    static let current = 1
    var format = CommandIndex.current
    let app: String
    let version: String
    var commands: [AppCommand]

    init(app: String, version: String, menus: [(path: [String], shortcut: String)], help: [(title: String, text: String)] = []) {
        self.app = app
        self.version = version
        var seen = Set<String>(), list = [AppCommand]()
        for (path, shortcut) in menus where Self.usable(path) {
            var both = [AppCommand(kind: .menu, path: path, shortcut: shortcut)]
            // A menu shows "Show Sidebar" or "Hide Sidebar", whichever applies when it is
            // scanned. Keep both, so either can be asked for later.
            if let other = Self.counterpart(path[path.count - 1]) { both.append(AppCommand(kind: .menu, path: path.dropLast() + [other])) }
            for command in both where seen.insert(command.id).inserted { list.append(command) }
        }
        commands = Array(list.prefix(2500))
        attach(help)
    }

    /// Lowercase words and numbers only, so "Zoom In…" and "zoom in" compare equal.
    static func plain(_ text: String) -> String {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
    static func words(_ text: String) -> [String] { plain(text).split(separator: " ").map(String.init) }

    /// Menus an app fills with the owner's own things: pages visited, bookmarks, open
    /// windows, recent files, people to share with. Only their fixed, public command
    /// names are kept, so none of that is stored or shown to a model.
    private static let personalMenus: Set<String> = ["history", "bookmarks", "window", "favorites", "favourites"]
    private static let personalWords: Set<String> = ["recent", "recents", "recently", "services", "share", "reopen"]
    /// A submenu that lists the owner's own things, such as Open Recent.
    static func personal(_ title: String) -> Bool { !Set(words(title)).isDisjoint(with: personalWords) }
    static func usable(_ path: [String]) -> Bool {
        guard (2...5).contains(path.count),
              path.allSatisfy({ $0.utf8.count <= 64 && ScreenPolicy.task($0) != nil && !plain($0).isEmpty }) else { return false }
        if path.dropLast().contains(where: personal) { return false }
        // At any depth: "View > Bookmarks > …" is as personal as a Bookmarks menu.
        if let at = path.dropLast().firstIndex(where: { personalMenus.contains(plain($0)) }) {
            return path.count == at + 2 && ScreenPolicy.vocabulary.contains(ScreenPolicy.plain(path[at + 1]))
        }
        return true
    }

    /// Commands that lose work, send something, spend money or change who is signed in
    /// are never offered to a model and never run in a chain. The owner does those by hand.
    private static let blockedWords: Set<String> = ["delete", "erase", "trash", "bin", "empty", "quit", "restart", "shut", "reboot", "log",
        "sign", "send", "reply", "purchase", "buy", "pay", "reset", "revert", "uninstall", "install", "update", "upgrade",
        "password", "keychain", "terminal", "script", "lock", "unlock", "permanently", "discard", "eject",
        "logout", "logoff", "signout", "account", "unsubscribe"]
    private static let harmless: Set<String> = ["send to back", "send backward", "send backwards"]
    /// Refused as well in a chain a connected chat asked for, where no one at the Mac reads
    /// the steps first: commands that close, clear or remove something, or put it in front of others.
    private static let chatWords: Set<String> = ["close", "clear", "remove", "post", "submit", "publish",
        "forward", "share", "archive", "overwrite", "transfer", "checkout", "subscribe", "donate",
        "accept", "agree", "authorize", "authorise", "approve", "grant", "payment"]
    static func blocked(_ path: [String]) -> Bool {
        blocked(path) { blockedWords.contains($0) || ($0.hasSuffix("s") && blockedWords.contains(String($0.dropLast()))) }
    }
    /// Wider than `blocked`: other forms of a refused word count too ("Resend", "Deleted", "Closing").
    static func blockedFromChat(_ path: [String]) -> Bool {
        blocked(path) { word in chatShort.contains(word) || chatParts.contains { word.contains($0) } }
    }
    private static func blocked(_ path: [String], _ refused: (String) -> Bool) -> Bool {
        path.contains { name in !harmless.contains(plain(name)) && words(name).contains(where: refused) }
    }
    /// Refused wherever they sit inside a word: each longer refused word, cut before a last "e" so
    /// that every form counts ("closing", "deletion", "removal"), and before "ied" ("replied").
    private static let chatParts: [String] = blockedWords.union(chatWords).filter { $0.count > 3 }.flatMap { word -> [String] in
        let start = String(word.dropLast())
        return word.hasSuffix("e") ? [start] : word.hasSuffix("y") ? [word, start + "ie"] : [word]
    }
    /// The short ones sit inside too many harmless words ("Combine", "Dialog"), so only their own forms count.
    private static let chatShort = Set(blockedWords.union(chatWords).filter { $0.count < 4 }
        .flatMap { word in ["", "s", "es", "ed", "ing"].flatMap { [word + $0, word + String(word.suffix(1)) + $0] } })
    /// The refused words are English, so a chat's chain needs a Mac that is used in English.
    static func readable(_ language: String?) -> Bool { language?.lowercased().hasPrefix("en") == true }

    static func counterpart(_ title: String) -> String? {
        for (one, other) in [("Show", "Hide"), ("Hide", "Show"), ("Enter", "Exit"), ("Exit", "Enter")] where title.hasPrefix(one + " ") {
            return other + title.dropFirst(one.count)
        }
        return nil
    }

    /// Help topics say where a command lives ("Choose Format > Font > Bigger"). A topic that
    /// names a command's whole menu path lends the command its title, which is how a
    /// request in everyday words ("change the font size") finds the right menu item.
    mutating func attach(_ topics: [(title: String, text: String)]) {
        let pages: [(String, String)] = topics.prefix(600).compactMap { topic in
            let title = topic.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...80).contains(title.count), ScreenPolicy.task(title) != nil else { return nil }
            let lines = topic.text.prefix(40000).split(whereSeparator: \.isNewline).filter { $0.contains(">") }.prefix(60)
            guard !lines.isEmpty else { return nil }
            let text = lines.joined(separator: "\n").lowercased()
                .replacingOccurrences(of: "\\s*>\\s*", with: " > ", options: .regularExpression)
            return (title, text)
        }
        guard !pages.isEmpty else { return }
        for i in commands.indices where commands[i].kind == .menu {
            let needle = commands[i].path.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " .…")).lowercased() }.joined(separator: " > ")
            for (title, text) in pages where commands[i].help.count < 3 && !commands[i].help.contains(title) {
                guard let hit = text.range(of: needle) else { continue }
                // "View > Zoom" is not named by "View > Zoomed".
                if hit.upperBound < text.endIndex, text[hit.upperBound].isLetter || text[hit.upperBound].isNumber { continue }
                commands[i].help.append(title)
            }
        }
    }

    // MARK: Ranking by words

    private static let small: Set<String> = ["a", "an", "the", "to", "of", "for", "my", "me", "i", "it", "its", "this", "that", "these", "those",
        "please", "can", "could", "would", "you", "with", "and", "then", "app", "do", "make", "get", "want", "need", "how", "is", "be",
        "at", "into", "from", "some", "now", "as", "by", "them", "here", "there", "so", "just", "also", "us", "our"]
    /// Direction words. They never find a command alone, but they choose between two
    /// commands that are otherwise alike ("Zoom In", "Zoom Out").
    private static let weak: Set<String> = ["in", "out", "up", "down", "on", "off"]
    private static let alike: [String: [String]] = [
        "bigger": ["larger", "increase", "zoom", "enlarge"], "larger": ["bigger", "increase"], "enlarge": ["bigger", "larger", "zoom"],
        "smaller": ["decrease", "reduce", "zoom"], "shrink": ["smaller", "decrease", "reduce"],
        "copy": ["duplicate"], "duplicate": ["copy"], "create": ["new"], "add": ["new", "insert"], "insert": ["add", "new"],
        "start": ["play", "new", "begin", "beginning"], "beginning": ["start"], "play": ["start"], "begin": ["start", "play"],
        "picture": ["image", "photo"], "image": ["picture", "photo"], "photo": ["image", "picture"],
        "turn": ["rotate", "flip"], "rotate": ["turn"], "resize": ["size", "adjust"], "size": ["resize"],
        "colour": ["color"], "text": ["font"], "font": ["text"], "letters": ["font", "text"],
        "cut": ["split", "trim", "crop"], "split": ["cut"], "trim": ["cut"], "crop": ["cut", "trim"],
        "movie": ["video", "clip"], "video": ["movie", "clip"], "clip": ["video", "movie"], "sound": ["audio", "mute"], "audio": ["sound"],
        "silence": ["mute"], "quiet": ["mute"], "presentation": ["slide", "show"], "deck": ["slide", "presentation"],
        "search": ["find"], "find": ["search"], "look": ["find", "search"], "save": ["export"], "export": ["save"],
        "read": ["speak", "speech"], "speak": ["speech", "read"], "say": ["speak", "speech"], "aloud": ["speak", "speech"],
        "middle": ["center"], "centre": ["center"], "back": ["behind", "backward"], "behind": ["back", "backward"], "front": ["forward"],
        "folder": ["directory"], "zip": ["compress"], "details": ["info", "inspector"], "information": ["info"],
        "grid": ["sorter", "icons", "gallery", "contact"], "spelling": ["spell", "grammar"], "spell": ["spelling"],
        "slow": ["slower", "slow"], "fast": ["faster", "forward"], "freeze": ["still"], "separate": ["detach", "split"], "detach": ["separate"],
        "arrow": ["annotate"], "draw": ["annotate", "shape"], "background": ["background"], "home": ["home"]]

    static func stem(_ word: String) -> String {
        for ending in ["ing", "ed", "es", "s"] where word.count > ending.count + 2 && word.hasSuffix(ending) {
            return String(word.dropLast(ending.count))
        }
        return word
    }

    /// The default ranker. Words of the request are matched to a command's own name
    /// first, then to the menus above it and to the help topics that name it.
    static func rank(_ request: String, _ commands: [AppCommand], _ limit: Int) -> [AppCommand] {
        let said = words(request)
        let strong = Set(said.filter { !small.contains($0) && !weak.contains($0) }.map(stem))
        let near = Set(said.flatMap { alike[$0] ?? alike[stem($0)] ?? [] }.map(stem)).subtracting(strong)
        let direction = Set(said.filter(weak.contains))
        guard !strong.isEmpty else { return [] }
        var scored = [(Int, Int, AppCommand)]()
        for (order, command) in commands.enumerated() {
            let title = words(command.title)
            let name = Set(title.filter { !weak.contains($0) }.map(stem))
            let above = Set(command.path.dropLast().flatMap(words).map(stem))
            let topics = Set(command.help.flatMap(words).map(stem))
            var score = 0
            for word in strong { score += name.contains(word) ? 5 : above.contains(word) ? 2 : topics.contains(word) ? 2 : 0 }
            for word in near { score += name.contains(word) ? 3 : above.contains(word) || topics.contains(word) ? 1 : 0 }
            guard score > 0 else { continue }
            score += 2 * direction.intersection(title).count
            // A name the request covers word for word beats a longer name that only shares a word.
            let uncovered = name.subtracting(strong).subtracting(near).count
            score += uncovered == 0 ? 4 : -min(uncovered, 3)
            scored.append((score, order, command))
        }
        return scored.sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }.prefix(limit).map(\.2)
    }
}

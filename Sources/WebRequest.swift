import Foundation

/// A request to open a website, and optionally to search it, read from what the person
/// said or typed: "open <site> [in <browser>] [and search for <words>]".
///
/// MissionX opens an address and nothing more. It never types into a page, presses
/// anything in it, signs in or reads it. The address is always built here from checked
/// parts: a fixed pattern from the site table, or a typed address that passes
/// `WebAddress.typed`. No address is ever copied whole from a model's answer.
struct WebRequest: Equatable {
    /// The site as it was written: a name ("ozbagain") or a typed address ("example.com/news").
    var site: String
    /// The browser as it was written, or nil for the default browser.
    var browser: String?
    /// The words to search for, or nil to open the site itself.
    var query: String?
    /// True when the request itself says a website is meant: the word "site", a typed
    /// address, a browser or search words. A bare name ("open spotify") is not marked,
    /// so an installed app of that name is opened instead.
    var marked = false

    static let key = "webRequests"
    /// On unless it is turned off in the MissionX menu.
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    // MARK: Reading the request

    private static let openers: [[String]] = [
        ["open", "up"], ["open"], ["go", "to"], ["visit"], ["browse", "to"], ["navigate", "to"],
        ["take", "me", "to"], ["bring", "up"], ["pull", "up"]]
    /// Words that start the search part. The short ones need "and" or "then" in front,
    /// so that "open find my" or "open search console" is not cut in two.
    private static let searchers: [(words: [String], joined: Bool)] = [
        (["search", "the", "site", "for"], false), (["search", "it", "for"], false), (["search", "there", "for"], false),
        (["search", "for"], false), (["look", "for"], true), (["look", "up"], true), (["find"], true), (["search"], true)]
    private static let joiners: [[String]] = [["and", "then"], ["and"], ["then"], ["to"]]
    private static let places = ["in", "on", "with", "using", "via"]
    private static let siteWords: [[String]] = [["web", "site"], ["web", "page"], ["home", "page"], ["website"], ["site"], ["webpage"], ["homepage"]]

    /// Nil when the text is not clearly a request to open a website. A bare name that is
    /// not in the site table ("open notes") is never one: it needs the word "site", a
    /// typed address, or a browser together with search words.
    static func parse(_ input: String, browsers: [String] = WebBrowserNames.current) -> WebRequest? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...300).contains(trimmed.utf8.count),
              !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) ||
                  CharacterSet.newlines.contains($0) || $0.properties.generalCategory == .format }) else { return nil }
        var words = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        // A full stop, question mark or comma that ends the sentence is not part of an address.
        // Only the end is cut, and one full stop at most, so "…/docs/.." stays as written and is refused.
        if var last = words.last {
            while let end = last.last, "!?,".contains(end) { last.removeLast() }
            if last.hasSuffix(".") { last.removeLast() }
            if last.isEmpty { words.removeLast() } else { words[words.count - 1] = last }
        }
        // A comma belongs to the sentence, not to a name or an address.
        words = words.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ",")) }.filter { !$0.isEmpty }
        var lower = words.map { $0.lowercased() }
        func drop(first count: Int) { words.removeFirst(count); lower.removeFirst(count) }
        func drop(last count: Int) { words.removeLast(count); lower.removeLast(count) }
        if lower.first == "please" { drop(first: 1) }
        if lower.starts(with: ["can", "you"]) || lower.starts(with: ["could", "you"]) { drop(first: 2) }
        if lower.first == "please" { drop(first: 1) }
        if lower.last == "please" { drop(last: 1) }
        if lower.count > 2, lower.suffix(2) == ["for", "me"] { drop(last: 2) }

        // "In Chrome, open …" names the browser first.
        var browser: String?
        if let first = lower.first, places.contains(first) {
            for length in [3, 2, 1] where lower.count > length + 1 {
                guard let found = browserName(Array(lower[1...length]), among: browsers),
                      openers.contains(where: { Array(lower.dropFirst(length + 1)).starts(with: $0) }) else { continue }
                browser = found
                drop(first: length + 1)
                break
            }
        }
        if let opener = openers.first(where: { lower.starts(with: $0) }) {
            drop(first: opener.count)
            // "Go to" and "visit" are only ever said of a place, "open" also of apps and files.
            let going = !["open", "bring", "pull"].contains(opener[0])
            return opened(words, lower, browser: browser, going: going, browsers: browsers)
        }
        guard browser == nil else { return nil }
        return searched(words, lower, browsers: browsers)
    }

    /// "<site> [site] [in <browser>] [and search for <words>]", after the opening verb.
    private static func opened(_ words: [String], _ lower: [String], browser named: String?, going: Bool, browsers: [String]) -> WebRequest? {
        var head = words, headLower = lower, query: String?, browser = named, signals = named != nil || going
        if let cut = searchStart(lower) {
            var tail = Array(words[cut.end...]), tailLower = Array(lower[cut.end...])
            // "… and search for kettles in Chrome" names the browser last.
            if browser == nil, let (name, count) = trailingBrowser(tailLower, among: browsers, loose: false, afterWords: true) {
                browser = name
                tail.removeLast(count); tailLower.removeLast(count)
            }
            guard !tail.isEmpty else { return nil }
            query = tail.joined(separator: " ")
            head = Array(words[..<cut.start]); headLower = Array(lower[..<cut.start])
            signals = true
        }
        // "Open Chrome and go to …" names the browser first.
        for length in [3, 2, 1] where browser == nil && headLower.count > length + 1 {
            var rest = Array(headLower.dropFirst(length))
            guard ["and", "then"].contains(rest[0]) else { continue }
            rest.removeFirst()
            if rest.first == "then" { rest.removeFirst() }
            guard let opener = openers.first(where: { rest.starts(with: $0) }), rest.count > opener.count,
                  let found = browserName(Array(headLower[..<length]), among: browsers) else { continue }
            browser = found
            let skipped = headLower.count - rest.count + opener.count
            head.removeFirst(skipped); headLower.removeFirst(skipped)
            signals = true
        }
        if browser == nil, let (name, count) = trailingBrowser(headLower, among: browsers, loose: true) {
            browser = name
            head.removeLast(count); headLower.removeLast(count)
            signals = true
        }
        return finish(head, headLower, browser: browser, query: query, signals: signals, browsers: browsers)
    }

    /// "Search <site> for <words>" and "search for <words> on <site>". Only a site in the
    /// table or a typed address counts, so "search Downloads for invoices" stays a file search.
    private static func searched(_ words: [String], _ lower: [String], browsers: [String]) -> WebRequest? {
        var words = words, lower = lower, browser: String?
        guard let first = lower.first else { return nil }
        let lead: Int
        if first == "search" { lead = 1 }
        else if first == "find" { lead = 1 }
        else if lower.starts(with: ["look", "up"]) || lower.starts(with: ["look", "for"]) { lead = 2 }
        else { return nil }
        let looksUp = lower.starts(with: ["look", "up"])
        words.removeFirst(lead); lower.removeFirst(lead)
        if let (name, count) = trailingBrowser(lower, among: browsers, loose: false, afterWords: true), lower.count > count {
            browser = name
            words.removeLast(count); lower.removeLast(count)
        }
        let start = first == "search" && lower.first == "for" ? 1 : 0
        // An address that is refused is kept as the site, so it is refused in words and
        // never becomes search words.
        if let (site, query) = placed(words, lower, leads: first == "search", start: start, where: {
            known($0) || refused($0, web: browser != nil)
        }) {
            return WebRequest(site: site, browser: browser, query: query, marked: true)
        }
        // "Search for <words> in <browser>" is a web search in that browser. "Find" and
        // "look for" are not: they may mean a window or a tab that is already open there.
        if let browser, first == "search" || lead == 2 && first == "look" && looksUp, words.count > start {
            return WebRequest(site: "", browser: browser, query: words[start...].joined(separator: " "), marked: true)
        }
        return nil
    }

    /// The site and the words in "<site> for <words>" (only when `leads`) or "<words> on <site>".
    private static func placed(_ words: [String], _ lower: [String], leads: Bool, start: Int,
                               where fits: (String) -> Bool) -> (site: String, query: String)? {
        if leads, let split = lower.firstIndex(of: "for"), split > 0, split < lower.count - 1 {
            let site = clean(Array(words[..<split]), Array(lower[..<split])).name
            if !site.isEmpty, fits(site) { return (site, words[(split + 1)...].joined(separator: " ")) }
        }
        for split in lower.indices.reversed() where split > start && split < lower.count - 1 && ["on", "at"].contains(lower[split]) {
            let site = clean(Array(words[(split + 1)...]), Array(lower[(split + 1)...])).name
            if !site.isEmpty, fits(site) { return (site, words[start..<split].joined(separator: " ")) }
        }
        return nil
    }

    private static func finish(_ head: [String], _ lower: [String], browser: String?, query: String?, signals: Bool,
                               browsers: [String]) -> WebRequest? {
        // "Open Chrome and search for kettles" is a web search in that browser.
        if browser == nil, let query, let only = browserName(lower.first == "the" ? Array(lower.dropFirst()) : lower, among: browsers, loose: false) {
            // "… and search <address> for kettles": a refused address there is refused too.
            let said = query.split(separator: " ").map(String.init)
            if let (site, words) = placed(said, said.map { $0.lowercased() }, leads: true, start: 0, where: { refused($0, web: true) }) {
                return WebRequest(site: site, browser: only, query: words, marked: true)
            }
            return WebRequest(site: "", browser: only, query: query, marked: true)
        }
        let (name, said) = clean(head, lower)
        guard let first = name.split(separator: " ").first.map(String.init) else { return nil }
        var request = WebRequest(site: name, browser: browser, query: query, marked: true)
        // The address checks come first and have their own length limit.
        switch WebAddress.read(name) {
        case .address: return request
        // An address that fails the checks is still read as one, so that "open file:///…"
        // is refused in words and never searched for or opened. In a longer phrase the
        // address must come first: "open notes on example.com/plans" may name a file.
        case .refused:
            if said || (first == name ? WebAddress.schemed(name) || name.contains(".") : WebAddress.addressed(first)) { return request }
        case .name: break
        }
        guard name.utf8.count <= 120 else { return nil }
        if said { return request }
        switch WebSite.find(name) {
        case .exact:
            request.marked = signals
            return request
        // A near miss counts only beside another sign that a website is meant.
        case .near: return signals ? request : nil
        case .none: return browser != nil && query != nil ? request : nil
        }
    }

    private static func known(_ site: String) -> Bool {
        if case .exact = WebSite.find(site) { return true }
        if case .success = WebAddress.typed(site) { return true }
        return false
    }

    /// True for a written site that reads as an address MissionX refuses. `web` is true when
    /// a browser was named, so the words would otherwise go to a web search. Without one,
    /// "search kind:pdf for rent" stays a file search.
    private static func refused(_ site: String, web: Bool) -> Bool {
        guard case .refused = WebAddress.read(site), let first = site.split(separator: " ").first.map(String.init) else { return false }
        return WebAddress.addressed(first) || web && (first != site || WebAddress.schemed(site))
    }

    /// The site without "the" in front or "site" behind, and whether "site" was said.
    private static func clean(_ words: [String], _ lower: [String]) -> (name: String, marked: Bool) {
        var words = words, lower = lower, marked = false
        while let first = lower.first, ["the", "my"].contains(first), lower.count > 1 { words.removeFirst(); lower.removeFirst() }
        if let tail = siteWords.first(where: { lower.count > $0.count && Array(lower.suffix($0.count)) == $0 }) {
            // Not "home page": that may be a file or a view in an app.
            marked = tail != ["home", "page"] && tail != ["homepage"]
            words.removeLast(tail.count); lower.removeLast(tail.count)
        }
        if lower.count > 1, lower.suffix(2) == ["dot", "com"] {
            words.removeLast(2)
            if let last = words.popLast() { words.append(last + ".com") }
        }
        return (words.joined(separator: " "), marked)
    }

    /// Where the search part starts: the index of its first word and of the first word to search for.
    private static func searchStart(_ lower: [String]) -> (start: Int, end: Int)? {
        for index in lower.indices.dropFirst() {
            let rest = Array(lower[index...])
            let joiner = joiners.first { rest.starts(with: $0) }
            let after = Array(rest.dropFirst(joiner?.count ?? 0))
            for searcher in searchers where after.starts(with: searcher.words) && (joiner != nil || !searcher.joined) {
                return (index, index + (joiner?.count ?? 0) + searcher.words.count)
            }
        }
        return nil
    }

    /// Browser names that are also everyday words. After search words they stay search
    /// words ("music in opera"), unless "browser" or the maker's name is said with them.
    private static let everyday: Set<String> = ["arc", "opera", "zen", "orion", "edge", "brave", "tor"]

    /// A browser named at the end, after "in", "on", "with", "using" or "via".
    private static func trailingBrowser(_ lower: [String], among browsers: [String], loose: Bool, afterWords: Bool = false) -> (String, Int)? {
        for length in [3, 2, 1] where lower.count > length + 1 {
            let at = lower.count - length - 1
            guard places.contains(lower[at]) else { continue }
            var name = Array(lower[(at + 1)...])
            if name.first == "the", name.count > 1 { name.removeFirst() }
            if afterWords, name.count == 1, everyday.contains(name[0]) { continue }
            if let found = browserName(name, among: browsers, loose: loose) { return (found, length + 1) }
        }
        return nil
    }

    // MARK: Browsers

    private static let vendors: Set<String> = ["google", "microsoft", "mozilla", "browser", "web", "the", "app"]

    /// The one listed browser these words name, by its full name or its own word
    /// ("Chrome" for Google Chrome). A misspelling counts only when `loose`.
    static func browserName(_ written: [String], among browsers: [String], loose: Bool = true) -> String? {
        let said = written.filter { $0 != "browser" }
        guard !said.isEmpty else { return nil }
        let joined = WebSite.fold(said.joined())
        guard !joined.isEmpty else { return nil }
        func own(_ name: String) -> [String] {
            name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !vendors.contains($0) }
        }
        let full = browsers.filter { WebSite.fold($0) == joined }
        if full.count == 1 { return full[0] }
        let exact = browsers.filter { own($0).joined() == joined }
        if exact.count == 1 { return exact[0] }
        guard exact.isEmpty, loose, joined.count >= 5 else { return nil }
        let near = browsers.filter { name in
            let target = own(name).joined()
            return target.count >= 5 && target.first == joined.first && WebSite.distance(target, joined) == 1
        }
        return near.count == 1 ? near[0] : nil
    }

    /// True for a sentence that starts like a request to go somewhere, finished or not.
    /// Find Work uses it to keep such a sentence out of the file search while it is typed.
    static func actionShaped(_ input: String) -> Bool {
        guard input.utf8.count <= 300 else { return false }
        let lower = input.lowercased().split(whereSeparator: \.isWhitespace).map {
            $0.trimmingCharacters(in: CharacterSet(charactersIn: ",.!?"))
        }
        guard let opener = openers.first(where: { lower.starts(with: $0) }) else { return false }
        if !["open", "bring", "pull"].contains(opener[0]) { return true }
        let rest = Array(lower.dropFirst(opener.count))
        if rest.contains(where: { ["site", "website", "webpage"].contains($0) }) { return true }
        // "Web page" counts only behind a name: "open web page mockup.pdf" names a file.
        if rest.indices.contains(where: { at in
            at > 0 && rest[at] == "web" && at + 1 < rest.count && rest[at + 1] == "page" &&
                (at + 2 == rest.count || ["in", "on", "and", "then", "with", "using"].contains(rest[at + 2]))
        }) { return true }
        if searchStart(lower) != nil { return true }
        return rest.count > 2 && rest.dropFirst().contains { places.contains($0) } &&
            rest.contains { word in WebBrowserNames.usual.contains { browserName([word], among: [$0]) != nil } }
    }
}

/// The browser names a request may use. The app adds the browsers installed on this Mac.
enum WebBrowserNames {
    static let usual = ["Safari", "Google Chrome", "Firefox", "Microsoft Edge", "Brave Browser", "Arc", "Opera", "Vivaldi",
                        "DuckDuckGo", "Orion", "Zen", "Chromium", "Tor Browser"]
    private static let lock = NSLock()
    private static var names = usual
    static var current: [String] {
        get { lock.lock(); defer { lock.unlock() }; return names }
        set {
            var merged = usual
            for name in newValue where !merged.contains(name) { merged.append(name) }
            lock.lock(); names = merged; lock.unlock()
        }
    }
}

/// Where a search goes when the site has no search address of its own.
enum WebEngine: String, CaseIterable {
    case google, duckduckgo, bing
    static let key = "webSearchEngine"
    static var current: Self {
        get { Self(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .google }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
    var title: String {
        switch self { case .google: return "Google"; case .duckduckgo: return "DuckDuckGo"; case .bing: return "Bing" }
    }
    var pattern: String {
        switch self {
        case .google: return "https://www.google.com/search?q=%s"
        case .duckduckgo: return "https://duckduckgo.com/?q=%s"
        case .bing: return "https://www.bing.com/search?q=%s"
        }
    }
}

/// A well-known site: its home address and, when it has one, the address of its own
/// search with `%s` where the words go. Every address here is `https`. A search address
/// is listed only after it was seen to work on the live site (26 Dec 2026). A site
/// without one is searched through the web search, kept to that site.
struct WebSite {
    let id: String
    let name: String
    let aliases: [String]
    let home: String
    let search: String?
    /// The same site in another country, by region code.
    var regions: [String: (home: String, search: String?)] = [:]

    init(_ id: String, _ name: String, _ home: String, search: String? = nil, aliases: [String] = [],
         regions: [String: (home: String, search: String?)] = [:]) {
        self.id = id; self.name = name; self.home = home; self.search = search; self.aliases = aliases; self.regions = regions
    }

    enum Match { case exact(WebSite), near(WebSite), none }

    /// Letters and digits only, in lower case, so "JB Hi-Fi" and "jbhifi" are one name.
    static func fold(_ value: String) -> String {
        String(value.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII })
    }

    /// The site a written name means. A misspelling is accepted only when it is one
    /// letter away from exactly one site's name (two for a long name) and starts with
    /// the same letter. In a short word that letter must be missing, added or swapped
    /// with its neighbour, not changed, so an ordinary word is never turned into a site.
    static func find(_ written: String) -> Match {
        let key = fold(written)
        guard !key.isEmpty, written.unicodeScalars.allSatisfy({ $0.isASCII }) else { return .none }
        if let site = table.first(where: { $0.keys.contains(key) }) { return .exact(site) }
        guard key.count >= 5 else { return .none }
        var best: (site: WebSite, distance: Int)?, tied = false
        for site in table {
            for name in site.keys where name.count >= 5 && name.first == key.first {
                let allowed = min(name.count, key.count) >= 9 ? 2 : 1
                let d = distance(name, key)
                guard d <= allowed else { continue }
                // One changed letter in a short word is usually another real word ("codes", "ample").
                if key.count < 7, name.count == key.count, zip(name, key).filter({ $0 != $1 }).count == 1 { continue }
                if let current = best {
                    if current.site.id == site.id { if d < current.distance { best = (site, d) } }
                    else if d < current.distance { best = (site, d); tied = false }
                    else if d == current.distance { tied = true }
                } else { best = (site, d) }
            }
        }
        guard let best, !tied else { return .none }
        return .near(best.site)
    }

    private var keys: [String] { ([name, id] + aliases).map(Self.fold) }

    /// Edit distance where swapping two neighbouring letters counts as one change.
    static func distance(_ a: String, _ b: String) -> Int {
        let s = Array(a), t = Array(b)
        guard !s.isEmpty else { return t.count }
        guard !t.isEmpty else { return s.count }
        var rows = [[Int]](repeating: [Int](repeating: 0, count: t.count + 1), count: s.count + 1)
        for i in 0...s.count { rows[i][0] = i }
        for j in 0...t.count { rows[0][j] = j }
        for i in 1...s.count {
            for j in 1...t.count {
                let cost = s[i - 1] == t[j - 1] ? 0 : 1
                rows[i][j] = min(rows[i - 1][j] + 1, rows[i][j - 1] + 1, rows[i - 1][j - 1] + cost)
                if i > 1, j > 1, s[i - 1] == t[j - 2], s[i - 2] == t[j - 1] { rows[i][j] = min(rows[i][j], rows[i - 2][j - 2] + 1) }
            }
        }
        return rows[s.count][t.count]
    }

    static let table: [WebSite] = [
        .init("google", "Google", "https://www.google.com/", search: "https://www.google.com/search?q=%s"),
        .init("bing", "Bing", "https://www.bing.com/", search: "https://www.bing.com/search?q=%s"),
        .init("duckduckgo", "DuckDuckGo", "https://duckduckgo.com/", search: "https://duckduckgo.com/?q=%s", aliases: ["duck duck go", "ddg"]),
        .init("youtube", "YouTube", "https://www.youtube.com/", search: "https://www.youtube.com/results?search_query=%s"),
        .init("wikipedia", "Wikipedia", "https://www.wikipedia.org/", search: "https://en.wikipedia.org/w/index.php?search=%s", aliases: ["wiki"]),
        .init("github", "GitHub", "https://github.com/", search: "https://github.com/search?q=%s"),
        .init("stackoverflow", "Stack Overflow", "https://stackoverflow.com/"),
        .init("reddit", "Reddit", "https://www.reddit.com/"),
        .init("amazon", "Amazon", "https://www.amazon.com/", regions: ["AU": ("https://www.amazon.com.au/", nil)]),
        .init("ebay", "eBay", "https://www.ebay.com/", search: "https://www.ebay.com/sch/i.html?_nkw=%s",
              regions: ["AU": ("https://www.ebay.com.au/", "https://www.ebay.com.au/sch/i.html?_nkw=%s")]),
        .init("ozbargain", "OzBargain", "https://www.ozbargain.com.au/", search: "https://www.ozbargain.com.au/search/node/%s", aliases: ["ozb"]),
        .init("gumtree", "Gumtree", "https://www.gumtree.com.au/"),
        .init("bunnings", "Bunnings", "https://www.bunnings.com.au/", search: "https://www.bunnings.com.au/search/products?q=%s", aliases: ["bunnings warehouse"]),
        .init("jbhifi", "JB Hi-Fi", "https://www.jbhifi.com.au/", search: "https://www.jbhifi.com.au/search?query=%s"),
        .init("kogan", "Kogan", "https://www.kogan.com/au/", search: "https://www.kogan.com/au/shop/?q=%s"),
        .init("officeworks", "Officeworks", "https://www.officeworks.com.au/", search: "https://www.officeworks.com.au/shop/officeworks/search?q=%s"),
        .init("harveynorman", "Harvey Norman", "https://www.harveynorman.com.au/"),
        .init("woolworths", "Woolworths", "https://www.woolworths.com.au/", aliases: ["woolies"]),
        .init("coles", "Coles", "https://www.coles.com.au/", search: "https://www.coles.com.au/search/products?q=%s"),
        .init("googlemaps", "Google Maps", "https://www.google.com/maps", search: "https://www.google.com/maps/search/?api=1&query=%s"),
        .init("gmail", "Gmail", "https://mail.google.com/", aliases: ["google mail"]),
        .init("netflix", "Netflix", "https://www.netflix.com/", search: "https://www.netflix.com/search?q=%s"),
        .init("linkedin", "LinkedIn", "https://www.linkedin.com/", search: "https://www.linkedin.com/search/results/all/?keywords=%s"),
        .init("facebook", "Facebook", "https://www.facebook.com/"),
        .init("instagram", "Instagram", "https://www.instagram.com/"),
        .init("twitter", "X (Twitter)", "https://x.com/"),
        .init("imdb", "IMDb", "https://www.imdb.com/", search: "https://www.imdb.com/find/?q=%s"),
        .init("hackernews", "Hacker News", "https://news.ycombinator.com/", search: "https://hn.algolia.com/?q=%s"),
        .init("bbc", "BBC", "https://www.bbc.com/", aliases: ["bbc news"]),
        .init("abcnews", "ABC News", "https://www.abc.net.au/news"),
        .init("smh", "The Sydney Morning Herald", "https://www.smh.com.au/", aliases: ["sydney morning herald"]),
        .init("guardian", "The Guardian", "https://www.theguardian.com/"),
        .init("spotify", "Spotify", "https://open.spotify.com/", search: "https://open.spotify.com/search/%s"),
        .init("npm", "npm", "https://www.npmjs.com/", search: "https://www.npmjs.com/search?q=%s"),
        .init("pypi", "PyPI", "https://pypi.org/", search: "https://pypi.org/search/?q=%s"),
        .init("mdn", "MDN", "https://developer.mozilla.org/", search: "https://developer.mozilla.org/en-US/search?q=%s"),
        .init("arxiv", "arXiv", "https://arxiv.org/", search: "https://arxiv.org/search/?query=%s&searchtype=all"),
        .init("apple", "Apple", "https://www.apple.com/"),
        .init("chatgpt", "ChatGPT", "https://chatgpt.com/"),
        .init("claude", "Claude", "https://claude.ai/")
    ]
}

/// What MissionX would open for a request, or the reason it will not.
enum WebPlan: Equatable {
    case open(Target)
    case refused(String)

    enum Kind: Equatable {
        /// The site's own front page, or the address that was typed.
        case home
        /// The site's own search.
        case siteSearch
        /// A web search, because no site was named.
        case webSearch
        /// A web search kept to one site, because MissionX has no search address for it.
        case within(String)
        /// A web search for a name MissionX has no address for.
        case unknown(String)
        /// A place inside an app from My Places, by what it is ("Teams channel"). See AppLink.
        case place(String)
    }
    struct Target: Equatable {
        let url: URL
        /// The site's name, or the search engine's for a web search.
        let name: String
        let kind: Kind
        /// The search words in the address, when there are any.
        let words: String?
        /// The name as written, when it was matched to a site by a near spelling.
        let written: String?
        var host: String { url.host ?? "" }
    }

    static let schemeRefusal = "MissionX opens only http and https web addresses."

    /// `region` is a two-letter region code. `site` overrides the written name with a
    /// table entry, for a site the person picked from a suggestion.
    static func make(_ request: WebRequest, engine: WebEngine = .current, region: String? = Locale.current.region?.identifier,
                     site chosen: String? = nil) -> WebPlan {
        let unsafe = WebPlan.refused("MissionX could not build a safe address for that.")
        let words = request.query.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        if let words, !(1...200).contains(words.utf8.count) { return .refused("Use fewer search words.") }
        func build(_ pattern: String, _ text: String?, name: String, kind: Kind, written: String? = nil) -> WebPlan {
            guard let url = WebAddress.fill(pattern, with: text) else { return unsafe }
            return .open(Target(url: url, name: name, kind: kind, words: text, written: written))
        }
        func search(_ text: String, _ kind: Kind, written: String? = nil) -> WebPlan {
            build(engine.pattern, text, name: engine.title, kind: kind, written: written)
        }
        func bare(_ host: String) -> String { host.hasPrefix("www.") ? String(host.dropFirst(4)) : host }
        func known(_ site: WebSite, written: String?) -> WebPlan {
            let local = region.flatMap { site.regions[$0.uppercased()] }
            let home = local?.home ?? site.home, pattern = local == nil ? site.search : local?.search
            guard let words else { return build(home, nil, name: site.name, kind: .home, written: written) }
            if let pattern { return build(pattern, words, name: site.name, kind: .siteSearch, written: written) }
            guard let host = URL(string: home)?.host else { return unsafe }
            return search(words + " site:" + bare(host), .within(site.name), written: written)
        }
        func typed(_ url: URL) -> WebPlan {
            guard let host = url.host else { return .refused(WebAddress.Refusal.shape.message) }
            guard let words else { return .open(Target(url: url, name: host, kind: .home, words: nil, written: nil)) }
            return search(words + " site:" + bare(host), .within(bare(host)))
        }
        if let chosen, let site = WebSite.table.first(where: { $0.id == chosen }) { return known(site, written: request.site) }
        guard !request.site.isEmpty else { return words.map { search($0, .webSearch) } ?? unsafe }
        // Anything that reads as an address is checked as one. One that fails is refused and never searched for.
        switch WebAddress.read(request.site) {
        case .address(let url): return typed(url)
        case .refused(let refusal): return .refused(refusal.message)
        case .name: break
        }
        switch WebSite.find(request.site) {
        case .exact(let site): return known(site, written: nil)
        case .near(let site): return known(site, written: request.site)
        case .none: break
        }
        // A name MissionX does not know is never turned into an address. It becomes a web search.
        return search(words.map { request.site + " " + $0 } ?? request.site, .unknown(request.site))
    }
}

/// The only two ways an address is made: a typed address that passes every check, and
/// a fixed pattern with the search words encoded into it.
enum WebAddress {
    enum Refusal: Error, Equatable {
        case scheme, shape, account, port, query, host
        var message: String {
            switch self {
            case .scheme: return WebPlan.schemeRefusal
            case .shape: return "That does not read as a web address. Nothing opened."
            case .account: return "MissionX does not open an address with a user name or an @ in it."
            case .port: return "MissionX does not open an address with a port number."
            case .query: return "MissionX opens a plain address only. Paste one with a ? or # into your browser yourself."
            case .host: return "MissionX opens named sites only, not a numeric, local or encoded address."
            }
        }
    }

    /// Common endings of a web address. A typed name with another ending ("notes.pdf")
    /// is not an address unless `http://` or `https://` is in front of it.
    private static let endings: Set<String> = ["com", "org", "net", "edu", "gov", "io", "ai", "dev", "co", "au", "uk", "us",
        "nz", "ca", "de", "fr", "jp", "in", "me", "tv", "info", "biz", "xyz", "tech", "online", "site", "store", "shop", "blog",
        "news", "cloud", "wiki", "eu", "es", "it", "nl", "se", "no", "ch", "ie", "sg", "hk", "cn", "kr", "br", "mx", "za", "ae",
        "pk", "id", "pl", "at", "be", "dk", "fi", "pt", "gr", "tr", "il", "sa", "my", "ph", "th", "vn", "tw", "ar", "cl", "so", "fm", "gg"]

    enum Reading { case address(URL), refused(Refusal), name }

    /// How a written site reads: an address that passes every check, an address that
    /// fails one, or a name. This is the one place that decides it.
    static func read(_ text: String) -> Reading {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        if words.count != 1 || words[0] != text {
            // An address with a space in it is refused whole, so no part of it is searched for.
            guard let address = words.first(where: addressed) else {
                // "example.com /account?token=abc": a host with its path split off by a space.
                let split = zip(words, words.dropFirst()).contains { host, next in
                    guard let mark = next.first, "/?#".contains(mark), case .address = read(host) else { return false }
                    return true
                }
                return split ? .refused(.shape) : .name
            }
            if case .refused(let refusal) = read(address) { return .refused(refusal) }
            return .refused(.shape)
        }
        switch typed(text) {
        case .success(let url): return .address(url)
        case .failure(let refusal):
            if schemed(text) || text.contains(where: { "/:@\\".contains($0) }) { return .refused(refusal) }
            if text.contains("."), refusal != .shape || text.contains(where: { "?#%".contains($0) }) { return .refused(refusal) }
            return .name
        }
    }

    /// True when one word in a longer phrase is an address and not part of a name. A bare
    /// host ("booking.com deals"), a title ("Mission: Impossible", "AC/DC") and a date,
    /// time or version ("26.12.2026", "3.30") are not.
    static func addressed(_ word: String) -> Bool {
        let host = word.prefix { !"/?#\\".contains($0) }.lowercased()
        if host.hasPrefix("http:") || host.hasPrefix("https:") || schemed(word) && word.contains("/") { return true }
        // A bracketed numeric host, as in "[::1]/private".
        if host.hasPrefix("["), host.contains(":") { return true }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        let numeric = labels.allSatisfy { $0.allSatisfy(\.isNumber) }
        guard labels.count > 1, labels.count == 4 || !numeric else { return false }
        switch read(word) {
        case .address: return word.contains("/")
        // Refused as an address only with a web ending or four numbers for a host.
        // "Project.v2/budget.xlsx" is a file in a folder.
        case .refused:
            let ending = String(labels.last?.prefix { $0 != ":" } ?? "")
            return numeric || endings.contains(ending) || reserved.contains(ending)
        case .name: return false
        }
    }

    /// Endings kept for private networks and for testing. They never name a public site.
    private static let reserved: Set<String> = ["local", "localhost", "internal", "arpa", "lan", "home", "corp", "intranet",
                                                "private", "test", "example", "invalid", "onion"]

    /// True when the text starts with a scheme, such as `https:`, `file:` or `javascript:`.
    static func schemed(_ text: String) -> Bool {
        guard let colon = text.firstIndex(of: ":"), colon != text.startIndex else { return false }
        let scheme = text[..<colon]
        guard let first = scheme.unicodeScalars.first, first.isASCII, CharacterSet.letters.contains(first) else { return false }
        guard scheme.unicodeScalars.allSatisfy({ $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "+-.".unicodeScalars.contains($0)) }) else { return false }
        // "example.com:8080" is a host with a port, not a scheme.
        let after = text[text.index(after: colon)...]
        return !(scheme.contains(".") && !after.isEmpty && after.allSatisfy(\.isNumber))
    }

    /// A typed address: an optional `http://` or `https://`, a named host and an optional
    /// plain path. `https` is used when none is written.
    static func typed(_ text: String) -> Result<URL, Refusal> {
        guard (4...200).contains(text.utf8.count), text.unicodeScalars.allSatisfy({ $0.isASCII && $0.value > 32 && $0.value != 127 }) else {
            return .failure(.shape)
        }
        var rest = Substring(text), scheme = "https", explicit = false
        if schemed(text), let colon = text.firstIndex(of: ":") {
            let named = text[..<colon].lowercased()
            guard named == "http" || named == "https" else { return .failure(.scheme) }
            let after = text[text.index(after: colon)...]
            guard after.hasPrefix("//") else { return .failure(.shape) }
            scheme = named
            explicit = true
            rest = after.dropFirst(2)
        }
        guard !rest.contains("@") else { return .failure(.account) }
        guard !rest.contains("\\"), !rest.contains("%") else { return .failure(.host) }
        guard !rest.contains("?"), !rest.contains("#") else { return .failure(.query) }
        let slash = rest.firstIndex(of: "/") ?? rest.endIndex
        let host = rest[..<slash].lowercased()
        var path = String(rest[slash...])
        guard !host.contains(":") else { return .failure(host.hasPrefix("[") ? .host : .port) }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, host.utf8.count <= 253, labels.allSatisfy({ label in
            (1...63).contains(label.count) && !label.hasPrefix("-") && !label.hasSuffix("-") &&
                label.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || $0 == "-" }
        }) else { return .failure(.shape) }
        guard let ending = labels.last.map(String.init) else { return .failure(.shape) }
        // A host of numbers alone is a numeric address. "report.v2" is no address at all.
        guard !labels.allSatisfy({ $0.allSatisfy(\.isNumber) }), !labels.contains(where: { $0.hasPrefix("xn--") }),
              !reserved.contains(ending) else { return .failure(.host) }
        guard ending.count >= 2, ending.allSatisfy(\.isLetter) else { return .failure(.shape) }
        guard explicit || endings.contains(ending) else { return .failure(.shape) }
        guard path.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || "/-._~".unicodeScalars.contains($0) }),
              !path.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }), !path.contains("//") else { return .failure(.shape) }
        if path == "/" { path = "" }
        return check(scheme + "://" + host + path, scheme: scheme, host: host).map(Result.success) ?? .failure(.shape)
    }

    /// A fixed pattern with the words put where `%s` is. Everything except letters,
    /// digits, "-", "." , "_" and "~" is percent-encoded, so the words can never add a
    /// path, a second query item or another host.
    static func fill(_ pattern: String, with words: String?) -> URL? {
        guard let parts = URLComponents(string: pattern.replacingOccurrences(of: "%s", with: "x")),
              parts.scheme == "https", let host = parts.host else { return nil }
        var text = pattern
        if pattern.contains("%s") {
            // Words that are only dots would be read by a browser as "the folder above".
            guard let words, words.contains(where: { $0 != "." && $0 != " " }),
                  !words.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
                  let encoded = words.addingPercentEncoding(withAllowedCharacters: unreserved) else { return nil }
            text = pattern.replacingOccurrences(of: "%s", with: encoded)
        }
        return check(text, scheme: "https", host: host)
    }

    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// The finished address must still be the same scheme and host, with no account or port.
    private static func check(_ text: String, scheme: String, host: String) -> URL? {
        guard let parts = URLComponents(string: text), parts.scheme == scheme, parts.host == host,
              parts.user == nil, parts.password == nil, parts.port == nil, let url = parts.url,
              url.scheme == scheme, url.host == host else { return nil }
        return url
    }
}

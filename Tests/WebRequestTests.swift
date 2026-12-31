import Foundation

/// Plain-rule checks for "open a website, optionally search it". Nothing is opened:
/// these read requests and build addresses only.
@main struct WebRequestTests {
    static func main() {
        setbuf(stdout, nil)
        var checks = 0
        func check(_ condition: Bool, _ what: String, line: UInt = #line) {
            precondition(condition, "line \(line): \(what)")
            checks += 1
        }
        let browsers = WebBrowserNames.usual
        func parse(_ text: String) -> WebRequest? { WebRequest.parse(text, browsers: browsers) }
        func plan(_ text: String, region: String? = "AU", engine: WebEngine = .google) -> WebPlan? {
            parse(text).map { WebPlan.make($0, engine: engine, region: region) }
        }
        func address(_ text: String, region: String? = "AU", engine: WebEngine = .google) -> String? {
            guard case .open(let target)? = plan(text, region: region, engine: engine) else { return nil }
            return target.url.absoluteString
        }
        func refusal(_ text: String) -> String? {
            guard case .refused(let why)? = plan(text) else { return nil }
            return why
        }

        // The request that started this: three misspellings, one of them a search word.
        let example = "open ozbagain site in chroem and search for hisese tv"
        check(parse(example) == WebRequest(site: "ozbagain", browser: "Google Chrome", query: "hisese tv", marked: true), "the misspelt example is read")
        if case .open(let target)? = plan(example) {
            check(target.url.absoluteString == "https://www.ozbargain.com.au/search/node/hisese%20tv", "the example opens OzBargain's own search")
            check(target.host == "www.ozbargain.com.au" && target.name == "OzBargain" && target.kind == .siteSearch, "the example names the site and host")
            check(target.written == "ozbagain" && target.words == "hisese tv", "the example keeps what was written")
        } else { check(false, "the example has a plan") }
        check(address("Open OzBargain in Chrome and search for Hisense TV.") == "https://www.ozbargain.com.au/search/node/Hisense%20TV", "the same request spelt correctly")

        // No search words: the site's front page.
        check(parse("open ozbargain") == WebRequest(site: "ozbargain", browser: nil, query: nil, marked: false), "a bare known site is read, unmarked")
        check(address("Open YouTube.") == "https://www.youtube.com/", "a known site opens its front page")
        check(address("go to github") == "https://github.com/", "go to a known site")
        check(address("please open the wikipedia website") == "https://www.wikipedia.org/", "a polite request with the word website")
        check(address("can you open hacker news in safari for me") == "https://news.ycombinator.com/", "a longer polite request")
        check(parse("open reddit in firefox")?.browser == "Firefox", "the browser comes after the site")
        check(parse("in safari open github") == WebRequest(site: "github", browser: "Safari", query: nil, marked: true), "the browser comes first")
        check(parse("Open Chrome and go to YouTube and search for cats") == WebRequest(site: "YouTube", browser: "Google Chrome", query: "cats", marked: true), "open a browser, then go to a site")
        check(address("open chrome and go to youtube and search for cats") == "https://www.youtube.com/results?search_query=cats", "that request searches the site")

        // Searching a known site by other wording.
        check(address("search ozbargain for hisense tv") == "https://www.ozbargain.com.au/search/node/hisense%20tv", "search <site> for <words>")
        check(address("find hisense tv on ozbargain") == "https://www.ozbargain.com.au/search/node/hisense%20tv", "find <words> on <site>")
        check(address("look up urlcomponents on github") == "https://github.com/search?q=urlcomponents", "look up <words> on <site>")
        check(address("open google and search for a b") == "https://www.google.com/search?q=a%20b", "words go into a query value")
        check(address("open arxiv and search for diffusion") == "https://arxiv.org/search/?query=diffusion&searchtype=all", "a pattern with a fixed second item")
        check(address("open ebay and search for kettle", region: "AU") == "https://www.ebay.com.au/sch/i.html?_nkw=kettle", "a regional site in Australia")
        check(address("open ebay and search for kettle", region: "US") == "https://www.ebay.com/sch/i.html?_nkw=kettle", "the same site elsewhere")

        // A browser and search words with no site: a web search in that browser.
        check(parse("open chrome and search for hisense tv") == WebRequest(site: "", browser: "Google Chrome", query: "hisense tv", marked: true), "a web search in a named browser")
        check(address("search for hisense tv in chrome") == "https://www.google.com/search?q=hisense%20tv", "search for <words> in <browser>")
        check(address("open safari and search for tide times", engine: .duckduckgo) == "https://duckduckgo.com/?q=tide%20times", "the chosen search engine is used")

        // An unknown site is never turned into an address. It becomes a web search.
        if case .open(let target)? = plan("open the frobnicate site and search for blue widgets") {
            check(target.url.absoluteString == "https://www.google.com/search?q=frobnicate%20blue%20widgets", "an unknown site is searched for on the web")
            check(target.kind == .unknown("frobnicate") && target.name == "Google", "the plan says the site is unknown")
        } else { check(false, "an unknown site has a plan") }
        check(address("open the frobnicate site") == "https://www.google.com/search?q=frobnicate", "an unknown site with no words")
        check(address("open frobnicate in chrome and search for widgets") == "https://www.google.com/search?q=frobnicate%20widgets", "a browser and words mark an unknown site")
        // A known site with no search address of its own: a web search kept to that site.
        if case .open(let target)? = plan("open amazon and search for hisense tv") {
            check(target.url.absoluteString == "https://www.google.com/search?q=hisense%20tv%20site%3Aamazon.com.au", "a site without a search address")
            check(target.kind == .within("Amazon"), "the plan says it is a web search within the site")
        } else { check(false, "a site without a search address has a plan") }

        // A typed address.
        check(address("open ozbargain.com.au") == "https://ozbargain.com.au", "a typed address gets https")
        check(address("go to http://example.com/news/today") == "http://example.com/news/today", "http is kept when it was typed")
        check(address("open example.com/docs and search for swift") == "https://www.google.com/search?q=swift%20site%3Aexample.com", "searching a typed address")
        check(address("visit https://intranet.example.zone/a-b_c.html") == "https://intranet.example.zone/a-b_c.html", "any ending is allowed after https://")

        // Only http and https. Anything else is refused in words, and nothing is searched for.
        for text in ["open file:///etc/passwd", "go to javascript:alert(1)", "open ftp://example.com/file", "visit data:text/html,hello",
                     "open x-apple.systempreferences:com.apple.preference.security", "open smb://server/share", "open tel:0400000000"] {
            check(refusal(text) == WebPlan.schemeRefusal, "refuses \(text)")
        }
        // Words made to look like one address while going to another, and addresses MissionX will not open.
        for (text, why) in [("open https://google.com@evil.example", WebAddress.Refusal.account),
                            ("open google.com@evil.example", .account),
                            ("open https://user:secret@example.com/", .account),
                            ("open example.com:8080", .port),
                            ("open https://example.com:444/x", .port),
                            ("open http://192.168.0.1/reboot", .host),
                            ("open https://xn--pple-43d.com", .host),
                            ("open https://printer.local/admin", .host),
                            ("open https://example.com%2Fevil.example", .host),
                            ("open https://example.com\\evil.example", .host),
                            ("open https://example.com/a?next=https://evil.example", .query),
                            ("open https://example.com/#frag", .query),
                            ("open https://example.com/../../x", .shape),
                            ("open https://аpple.com", .shape),
                            ("open https:example.com", .shape)] {
            check(refusal(text) == why.message, "refuses \(text)")
        }
        check(WebAddress.typed("localhost") == .failure(.shape) && WebAddress.typed("https://localhost/x") == .failure(.shape), "no bare host name")
        // Search words can never add a path, a query item, a fragment or a host.
        let tricky = "open ozbargain and search for tv&q=x #frag ?a=b /../ https://evil.example"
        check(address(tricky) == "https://www.ozbargain.com.au/search/node/tv%26q%3Dx%20%23frag%20%3Fa%3Db%20%2F..%2F%20https%3A%2F%2Fevil.example", "search words are encoded whole")
        if case .open(let target)? = plan("open google and search for x&q=y site:evil.example") {
            let items = URLComponents(url: target.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            check(target.host == "www.google.com" && items.count == 1 && items[0].value == "x&q=y site:evil.example", "one query item, whatever the words")
        } else { check(false, "tricky words have a plan") }
        check(WebAddress.fill("http://example.com/?q=%s", with: "x") == nil, "a pattern must be https")
        check(WebAddress.fill("https://example.com/search/%s", with: "..") == nil && WebAddress.fill("https://example.com/search/%s", with: ". .") == nil
              && refusal("open spotify and search for . ..") != nil && refusal("open ozbargain and search for ...") != nil, "words of dots alone cannot step up a folder")
        // An address that fails a check is refused. It is never searched for in place of being opened.
        for text in ["open example.com?token=private site", "open the example.com#frag website", "open printer.local site", "open 192.168.0.1 site",
                     "open 192.168.0.1", "go to router.home.arpa", "open https://router.home.arpa/admin", "open https://example.test/",
                     "open https://example.com/docs/..", "open example.com/a/..", "visit example.com%2Fevil"] {
            check(refusal(text) != nil && address(text) == nil, "refused and not searched for: \(text)")
        }
        check(parse("open report.v2") == nil && parse("open notes.2024") == nil && parse("open budget.final") == nil, "a file name with a dot is not a website")
        check(address("open the node.js site") == "https://www.google.com/search?q=node.js", "a name with a dot that is no address is searched for")
        check(address("open youtube.") == "https://www.youtube.com/" && address("go to github.com.") == "https://github.com", "a full stop that ends the sentence is not part of the address")
        if case .open(let target)? = parse("open amazn site and search for kettles").map({ WebPlan.make($0, engine: .google, region: "AU") }) {
            check(target.written == "amazn" && target.kind == .within("Amazon"), "a near spelling is shown even when the search goes through the web")
        } else { check(false, "amazn has a plan") }
        check(!WebRequest.actionShaped("go to " + String(repeating: "x ", count: 200)), "a very long sentence is not read at all")
        check(address("open the Mission: Impossible site") == "https://www.google.com/search?q=Mission%3A%20Impossible", "a title with a colon is a name, not an address")
        check(address("open youtube, then search for cats") == "https://www.youtube.com/results?search_query=cats", "a comma is not part of the name")
        // A refused address where the site goes is refused. It never becomes search words.
        for (text, why) in [("search https://example.com:444/x for kettles in Chrome", WebAddress.Refusal.port),
                            ("search for kettles on https://example.com:444/x in Chrome", .port),
                            ("search https://example.com:444/x for kettles", .port),
                            ("find kettles on the https://example.com:444/x site", .port),
                            ("search https://example.com:444/x for kettles on ozbargain", .port),
                            ("search 192.168.0.1 for kettles in Chrome", .host),
                            ("search javascript:alert(1) for kettles in Chrome", .scheme),
                            ("open chrome and search https://example.com:444/x for kettles", .port),
                            ("open chrome and search for kettles on https://example.com:444/x", .port),
                            ("search https://example.com/reset?token=secret value for kettles in Chrome", .query),
                            ("search [::1]/private for rent in Chrome", .host),
                            ("search example.com /account?token=abc for rent in Chrome", .shape),
                            ("search for rent on example.com /account?token=abc in Chrome", .shape),
                            ("search router.local/admin for rent", .host)] {
            check(refusal(text) == why.message, "refused where the site goes: \(text)")
        }
        check(address("search for kettles in Chrome") == "https://www.google.com/search?q=kettles", "a search in a named browser still works")
        check(address("search AC/DC for lyrics in Chrome") == "https://www.google.com/search?q=AC%2FDC%20for%20lyrics", "a name with a slash is not an address")
        check(address("search for the meeting at 3.30 in Chrome") == "https://www.google.com/search?q=the%20meeting%20at%203.30", "a time is not an address")
        for text in ["search for photos on 26.12.2026", "search kind:pdf for rent", "search tcp/ip for errors", "find TODO on src/main.swift", "search budget.xlsx for rent",
                     "search Project.v2/budget.xlsx for rent", "find notes on booking.com deals"] {
            check(parse(text) == nil, "still a file search: \(text)")
        }
        // An address with a space in it is refused whole, and no part of it is searched for.
        for (text, why) in [("open https://example.com/reset?token=secret value site", WebAddress.Refusal.query),
                            ("open https://example.com/reset?token=secret value", .query),
                            ("open https://example.com/reset?token=secret value in Chrome and search for kettles", .query),
                            ("open example.com/reset?token=secret value site", .query),
                            ("open https://example.com/reset secret site", .shape),
                            ("open the reset page https://example.com/reset?token=secret site", .query),
                            ("open file:///Users/me/my secret site", .scheme)] {
            check(refusal(text) == why.message, "an address with a space is refused: \(text)")
        }
        check(address("open the booking.com deals site") == "https://www.google.com/search?q=booking.com%20deals"
              && address("open the Python 3.12 site") == "https://www.google.com/search?q=Python%203.12"
              && address("open the AC/DC fans site") == "https://www.google.com/search?q=AC%2FDC%20fans", "names with a dot or a slash and a space stay names")
        check(parse("open notes on example.com/plans") == nil, "a document about an address is not a website request")
        // The length limit on a name does not cut off an address, which has its own.
        let long = "https://example.com/" + String(repeating: "a", count: 110)
        check(address("open " + long) == long, "a long address opens")
        check(refusal("open https://example.com/" + String(repeating: "a", count: 200)) == WebAddress.Refusal.shape.message, "an address over its own limit is refused")
        check(parse("open the " + String(repeating: "a", count: 121) + " site") == nil, "a name over 120 bytes is not read")
        // "Web page" marks a website as "webpage" does. "Home page" does not.
        check(address("open the frobnicate web page") == "https://www.google.com/search?q=frobnicate" && address("open the frobnicate webpage") == "https://www.google.com/search?q=frobnicate", "web page means a website")
        check(parse("open the frobnicate home page") == nil && parse("open the frobnicate homepage") == nil && parse("open the web page") == nil, "a home page, or no name, does not")
        // A browser whose name is an everyday word stays a search word after search words.
        check(parse("open youtube and search for music in opera") == WebRequest(site: "youtube", browser: nil, query: "music in opera", marked: true), "music in opera is all search words")
        check(parse("open youtube in opera and search for music")?.browser == "Opera", "the same browser named with the site")
        check(parse("open youtube and search for music in the opera browser")?.browser == "Opera", "or named as a browser")
        check(parse("search for restaurants in orion") == nil && parse("look for the invoice in safari") == nil, "not a web search")
        check(parse("look up tide times in safari") == WebRequest(site: "", browser: "Safari", query: "tide times", marked: true), "look up <words> in <browser>")
        check(WebAddress.fill("https://example.com/?q=%s", with: nil) == nil && WebAddress.fill("https://example.com/?q=%s", with: "") == nil, "a search needs words")
        check(refusal("open google and search for " + String(repeating: "word ", count: 50)) == "Use fewer search words.", "too many search words")

        // Not a web request: these keep going where they go today.
        for text in ["open notes", "open quarterly proposal", "open report.pdf", "Lunar-Garden-notes.pdf", "open frobnicate", "open codes",
                     "open notes and search for budget", "open my budget in excel", "open report in chrome", "open workspace Falcon",
                     "search for the bank update script", "search downloads for invoices", "find close all Chrome windows",
                     "Find text in Safari", "Find in Safari", "find my proposal", "show chrome", "close all chrome windows",
                     "open ozbargain and search for", "open", "go to", "open redit", "", String(repeating: "open youtube ", count: 40)] {
            check(parse(text) == nil, "not a web request: \(text)")
        }
        // A near spelling counts only beside another sign that a website is meant.
        check(address("open redit site") == "https://www.reddit.com/", "a near spelling with the word site")
        check(address("go to youtub") == "https://www.youtube.com/", "a near spelling after go to")
        check(address("open gogle in safari") == "https://www.google.com/", "a near spelling with a browser")
        if case .near(let site) = WebSite.find("ozbagain") { check(site.id == "ozbargain", "one letter missing") } else { check(false, "ozbagain is near OzBargain") }
        if case .exact(let site) = WebSite.find("JB Hi-Fi") { check(site.id == "jbhifi", "spaces and hyphens are ignored") } else { check(false, "JB Hi-Fi is known") }
        for word in ["being", "ping", "codes", "notes", "mail", "x", "amazing", "gitlab"] {
            if case .none = WebSite.find(word) { checks += 1 } else { check(false, "\(word) is not a site") }
        }
        check(WebSite.distance("chroem", "chrome") == 1 && WebSite.distance("ozbagain", "ozbargain") == 1 && WebSite.distance("kitten", "sitting") == 3, "edit distance")
        // Every address in the table is https, with one %s at most.
        for site in WebSite.table {
            var all: [String?] = [site.home, site.search]
            for local in site.regions.values { all += [local.home, local.search] }
            for text in all.compactMap({ $0 }) {
                check(text.hasPrefix("https://") && text.components(separatedBy: "%s").count <= 2 && WebAddress.fill(text, with: "a b") != nil, "table address \(text)")
            }
        }

        // Browsers are matched by their own word, and a misspelling only when asked.
        check(WebRequest.browserName(["chroem"], among: browsers) == "Google Chrome", "a swapped letter")
        check(WebRequest.browserName(["crome"], among: browsers) == "Google Chrome", "a missing letter")
        check(WebRequest.browserName(["chroem"], among: browsers, loose: false) == nil, "no misspelling when exact is asked")
        check(WebRequest.browserName(["edge"], among: browsers) == "Microsoft Edge" && WebRequest.browserName(["microsoft", "edge"], among: browsers) == "Microsoft Edge", "a vendor name is optional")
        check(WebRequest.browserName(["brave", "browser"], among: browsers) == "Brave Browser", "the word browser is optional")
        check(WebRequest.browserName(["chrome"], among: ["Google Chrome", "Google Chrome Canary"]) == "Google Chrome", "the plain name wins over a variant")
        check(WebRequest.browserName(["explorer"], among: browsers) == nil && WebRequest.browserName(["case"], among: browsers) == nil, "an unknown browser")
        check(parse("open ozbargain in explorer") == nil, "an unknown browser is not guessed")

        // Find Work keeps a sentence that starts like this out of the file search while it is typed.
        for text in ["go to", "go to ozbargain", "visit the", "open ozbagain site in", "open chrome and search", "open ozbagain in chroem and", "open the frobnicate web page in", "open the frobnicate web page"] {
            check(WebRequest.actionShaped(text), "action-shaped: \(text)")
        }
        for text in ["open quarterly proposal", "open notes", "open", "budget", "find my proposal", "open the budget and forecast pdf",
                     "open web page mockup.pdf", "open the web page mockup"] {
            check(!WebRequest.actionShaped(text), "not action-shaped: \(text)")
        }
        print("\(checks) web request checks passed; nothing was opened.")
    }
}

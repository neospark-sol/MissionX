import Foundation

// Plain assertion-based tests, run by tools/test.sh and by CI. No XCTest, to keep the build
// dependency-free (swiftc only, no Xcode project).

var failures = 0
func check(_ condition: Bool, _ what: String, file: StaticString = #file, line: UInt = #line) {
    if condition {
        print("  ok   \(what)")
    } else {
        print("  FAIL \(what)  (line \(line))")
        failures += 1
    }
}

func size(_ w: CGFloat, _ h: CGFloat) -> CGSize { CGSize(width: w, height: h) }

print("WindowMatching")

// Exact title is the strongest signal.
let two = [WindowCandidate(title: "Inbox", size: size(800, 600)),
           WindowCandidate(title: "Drafts", size: size(800, 600))]
check(WindowMatching.bestMatch(label: "Drafts", thumbnailAspect: 1.33, in: two) == 1, "picks the exactly matching title")

// Preview: the window title carries a suffix Mission Control doesn't show.
let preview = [WindowCandidate(title: "notes.txt", size: size(600, 400)),
               WindowCandidate(title: "photo.png – 2 documents, 2 total pages", size: size(708, 452))]
check(WindowMatching.bestMatch(label: "photo.png", thumbnailAspect: 1.56, in: preview) == 1, "matches a title with a trailing suffix")

// A title that changed since the index was built (terminal spinner) is caught by the live title.
let spinner = [WindowCandidate(title: "◐ building…", liveTitle: "✳ building…", size: size(900, 600))]
check(WindowMatching.bestMatch(label: "✳ building…", thumbnailAspect: 1.5, in: spinner) == 0, "falls back to the live title")

// Identical titles must never be resolved by size alone.
let duplicates = [WindowCandidate(title: "Untitled", size: size(400, 800)),
                  WindowCandidate(title: "Untitled", size: size(1600, 900))]
check(WindowMatching.bestMatch(label: "Untitled", thumbnailAspect: 1.78, in: duplicates) == nil, "refuses to guess between identical titles")

// Untitled windows are labelled with the app's name.
let byApp = [WindowCandidate(title: "", appName: "Calculator", size: size(300, 400))]
check(WindowMatching.bestMatch(label: "Calculator", thumbnailAspect: 0.75, in: byApp) == 0, "matches on app name when the window has no title")

// An app name can match a different window title.
let both = [WindowCandidate(title: "Calculator", appName: "Notes", size: size(300, 400)),
            WindowCandidate(title: "", appName: "Calculator", size: size(300, 400))]
check(WindowMatching.bestMatch(label: "Calculator", thumbnailAspect: 0.75, in: both) == nil, "does not guess between a title and a fallback label")

check(WindowMatching.bestMatch(label: "Nothing here", thumbnailAspect: 1.5, in: two) == nil, "returns nil when nothing matches")
check(WindowMatching.bestMatch(label: "", thumbnailAspect: 1.5, in: two) == nil, "returns nil for an empty label")

// Mission Control elides long titles in the middle; browsers hit this constantly.
let brave = [
    WindowCandidate(title: "სანიოლის 2 ტყუილი და რას შეცვლის სვანაძე? | ც9 - YouTube - Brave", size: size(1512, 949)),
    WindowCandidate(title: "beqaabu/MissionClose: Close windows straight from Mission Control on macOS - Brave", size: size(1512, 949)),
    WindowCandidate(title: "r/MacApps - Brave", size: size(1512, 949)),
]
check(WindowMatching.bestMatch(label: "beqaabu/MissionClose: Close w…from Mission Control on macOS",
                               thumbnailAspect: 1.59, in: brave) == 1, "matches a title elided in the middle")

check(WindowMatching.matchesElided(label: "Quarterly re…report.pdf", title: "Quarterly revenue report.pdf"),
      "head and tail both present")
check(!WindowMatching.matchesElided(label: "Quarterly re…missing", title: "Quarterly revenue report.pdf"),
      "tail that isn't in the title doesn't match")
check(!WindowMatching.matchesElided(label: "Other doc…pdf", title: "Quarterly revenue report.pdf"),
      "head that doesn't start the title doesn't match")
check(!WindowMatching.matchesElided(label: "Report.pdf", title: "Report.pdf"),
      "a label with no ellipsis isn't treated as elided")
check(WindowMatching.matchesElided(label: "…settings.json", title: "~/Projects/app/settings.json"),
      "handles a label elided only at the front")

check(WindowMatching.bestMatch(label: "◐ building…", thumbnailAspect: 1.5, in: spinner) == nil, "rejects stale title")
check(WindowMatching.bestMatch(label: "In", thumbnailAspect: 1.33, in: two) == nil, "rejects unrelated prefix")
check(WindowMatching.bestMatch(label: "Inbox", thumbnailAspect: 0.5, in: two) == nil, "rejects conflicting geometry")
check(WindowMatching.bestMatch(label: "…", thumbnailAspect: 1.5, in: spinner) == nil, "rejects ellipsis alone")
check(WindowMatching.bestMatch(label: "D…s", thumbnailAspect: 1.33, in: two + [WindowCandidate(title: "Designs", size: size(800,600))]) == nil, "refuses duplicate shortened titles")
print("Desktop actions and cinematic selection")
let remote = WindowLayout(listed: 0, locations: [4: 2], hereID: 3, activeIDs: [3, 17])
check(remote.total == 2 && remote.elsewhere == 2, "keeps two windows on the other desktop visible")
check(remote.closeTitle == nil, "never presents Close All (0)")
check(remote.offerMove && remote.bringTitle == "Bring 2 windows here", "offers a clear action for two remote windows")
let local = WindowLayout(listed: 2, locations: [3: 2], hereID: 3, activeIDs: [3, 17])
check(!local.offerMove && local.closeTitle == "Close All (2)", "two local windows need no move")
let mixed = WindowLayout(listed: 2, locations: [3: 2, 4: 1], hereID: 3, activeIDs: [3, 17])
check(mixed.closeTitle == "Close 2 Listed Windows" && mixed.bringTitle == "Bring all 3 windows here", "mixed desktop scope is explicit")
let ambiguous = WindowLayout(listed: 0, locations: [4: 1], hereID: nil, activeIDs: [3, 17])
check(!ambiguous.offerMove, "never guesses between current displays")
let single = WindowLayout(listed: 1, locations: [17: 1], hereID: 3, activeIDs: [3, 17])
check(single.closeTitle == nil && single.bringTitle == "Bring 1 window here", "single window gets one close control and a singular move label")
check(CarouselIndex.next(0, by: -1, count: 18) == 17 && CarouselIndex.next(17, by: 1, count: 18) == 0, "carousel wraps in both directions")
check(CarouselIndex.next(0, by: 1, count: 0) == nil && CarouselIndex.next(0, by: -1, count: 1) == nil, "no arrows for empty or single results")
for count in [2,3,4,7,18] {
    let positions = (0..<count).map { CarouselIndex.offset($0, from: count - 1, count: count) }
    check(Set(positions).count == count && positions.last == 0, "unique card positions for \(count) apps")
}
print("Find Work")
let work = [WorkItem(app: "Pages", title: "Orchid proposal"), WorkItem(app: "Mail", title: "Re: Orchid"),
            WorkItem(app: "Pages", title: "Other proposal"), WorkItem(app: "Xcode", title: "Palette.swift"),
            WorkItem(app: "Teams", title: ""), WorkItem(app: "Mail", title: "Re: Orchid")]
check(WorkSearch.direct("  ORCHID pages ", in: work) == [0], "text search crosses app and title")
check(WorkSearch.direct("  ", in: work).isEmpty, "empty text is not a match")
check(WorkSearch.direct("orchid", in: work) == [0, 1, 5], "duplicate titles remain separate")
let terms = WorkTerms(names: ["Orchid"], keywords: ["proposal", "pages", "proposal"])
check(WorkSearch.rank(terms, for: "Back to Orchid", in: work) == [0,1,5], "named projects span apps and exclude unrelated documents")
check(WorkSearch.rank(terms, for: "a proposal", in: work) == [0,2], "invented project names cannot restrict the list")
check(WorkSearch.rank(WorkTerms(names: ["coding"], keywords: ["Xcode"]), for: "coding", in: work) == [3], "activity can expand even when it is absent from titles")
check(WorkSearch.rank(WorkTerms(names: [], keywords: ["", " ", "a", "is"]), for: "test", in: work).isEmpty, "discard empty and overly broad model terms")
check(WorkSearch.rank(WorkShortcut.messages.terms, for: "", in: work) == [1,4,5], "messages includes app-only entries")
check(WorkSearch.rank(WorkShortcut.meetings.terms, for: "", in: work) == [4], "meetings shortcut")
check(WorkSearch.rank(WorkShortcut.coding.terms, for: "", in: work) == [3], "coding shortcut")
check(WorkSearch.rank(WorkShortcut.writing.terms, for: "", in: work) == [0,2], "documents shortcut")
print("Documents, commands and cinematic navigation")
let downloads = URL(fileURLWithPath: "/Users/example/Downloads", isDirectory: true)
check(DownloadDocument.words("pdf for Alex in Downloads folder") == ["pdf","alex"], "natural PDF request isolates name and extension")
check(DownloadDocument.words("alex") == ["alex"], "plain surname searches by filename")
check(DownloadDocument.words("the downloads folder").isEmpty, "no blanket catalogue for empty words")
check(DownloadDocument.accepts(downloads.appendingPathComponent("sub/Report.PDF"), in: downloads), "includes nested documents and uppercase extensions")
check(!DownloadDocument.accepts(downloads.appendingPathComponent("../Private.pdf"), in: downloads), "rejects traversal")
check(!DownloadDocument.accepts(downloads.appendingPathComponent(".hidden/Private.pdf"), in: downloads), "skips hidden documents")
check(!DownloadDocument.accepts(downloads.appendingPathComponent("Report.pdf.app"), in: downloads), "does not offer executable results")
check(DownloadDocument.words("pdf for alex in downloads") == ["pdf","alex"], "PDF phrase with location remains supported")
check(DownloadDocument.words("x").isEmpty, "single-character searches stay idle")
check(DownloadDocument.accepts(URL(fileURLWithPath: "/Users/example/Documents/Report.pdf"), in: URL(fileURLWithPath: "/")), "root volume includes user documents")
check(DownloadDocument.accepts(downloads.appendingPathComponent("Project files"), in: downloads), "matching folders can be shown in Finder")
check(!DownloadDocument.accepts(URL(fileURLWithPath: "/System/Library/Test.pdf"), in: URL(fileURLWithPath: "/")), "system contents excluded")
check(!DownloadDocument.accepts(downloads.appendingPathComponent("Library/Test.pdf"), in: downloads), "Library contents excluded")
check(!DownloadDocument.accepts(downloads.appendingPathComponent("App.app/Contents/Readme.pdf"), in: downloads), "bundle descendants excluded")
check(!DownloadDocument(url: downloads.appendingPathComponent("Install.command"), modified: nil).canOpen, "command scripts offer Finder only")
check(DownloadDocument(url: downloads.appendingPathComponent("Report.PDF"), modified: nil).canOpen, "document offers Open")
check(!DownloadDocument(url: downloads.appendingPathComponent("source.swift"), modified: nil).canOpen, "source file offers Finder only")
check(!DownloadDocument(url: downloads.appendingPathComponent("Project"), modified: nil).canOpen, "folder offers Finder only")
check(!DownloadDocument(url: downloads.appendingPathComponent("Folder.pdf"), modified: nil, isFolder: true).canOpen, "folder with document suffix still offers Finder only")
check(DownloadDocument.named("Report-Alex.PDF", words: ["alex","pdf"]), "filename predicate respects file extension")
let predicateRow: NSDictionary = [NSMetadataItemFSNameKey:"Notes.txt", NSMetadataItemTextContentKey:"Alex proposal"]
check(Downloads.predicate(words:["alex"], includeContents:true).evaluate(with:predicateRow), "content search permits indexed text")
check(!Downloads.predicate(words:["alex"], includeContents:false).evaluate(with:predicateRow), "filename phase excludes content-only match")
check(!Downloads.predicate(words:["alex","pdf"], includeContents:true).evaluate(with:predicateRow), "PDF search retains extension requirement")
check(!Downloads.predicate(words:["alex' OR TRUEPREDICATE"], includeContents:true).evaluate(with:predicateRow), "quoted text cannot inject a predicate")
let closeChrome = WindowCommand.parse("Please close all Chrome windows.")
check(closeChrome == .close("chrome", all: true), "explicit Chrome batch command")
check(closeChrome?.matches(name: "Google Chrome", bundleID: "com.google.Chrome") == true, "verified Chrome alias")
check(closeChrome?.matches(name: "Chrome Canary", bundleID: "com.google.Chrome.canary") == false, "no fuzzy Chrome targeting")
check(closeChrome?.matches(name: "Chrome", bundleID: "example.unrelated") == false, "a display name cannot impersonate a known alias")
check(WindowCommand.parse("close all windows") == nil, "no global batch")
check(WindowCommand.parse("do not close all chrome windows") == nil, "no partial command")
check(WindowCommand.parse("force quit Safari") == nil, "voice cannot force quit")
check(WindowCommand.parse("close Safari") == .close("safari", all: false), "no implicit close all")
check(WindowCommand.parse("show all windows for Pages") == .show("pages"), "show command")
check(WindowSequence.next(selected: 2, before: [1,2,3], after: [1,3]) == 3, "advance to next window")
check(WindowSequence.next(selected: 3, before: [1,2,3], after: [2,1]) == 2, "fall back to previous window")
check(WindowSequence.next(selected: 2, before: [1,2,3], after: [2,3]) == 2, "keep selected window when neighbour closes")
check(WindowSequence.next(selected: 2, before: [2], after: []) == nil, "last window leaves no stale selection")
// Spotlight rejects compound predicates with just one child at runtime.
// Use synthetic phrases and retain neither the filenames nor the results.
let spotlight = Downloads()
for phrase in ["MissionXUnlikelyTestFile91731", "pdf for MissionXUnlikelyTestFile91731"] {
    spotlight.search(phrase, scope: .downloads)
    let deadline = Date().addingTimeInterval(Downloads.patience + 1)
    while spotlight.loading && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    check(!spotlight.loading && !spotlight.failed, "Spotlight accepts a \(DownloadDocument.words(phrase).count)-term search")
}
spotlight.search("MissionXUnlikelyTestFile91731", scope: .mac, includeContents: false)
let macDeadline = Date().addingTimeInterval(Downloads.patience + 1)
while spotlight.loading && Date() < macDeadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
check(!spotlight.loading && !spotlight.failed, "Spotlight accepts local-volume filename query")
spotlight.search("MissionXUnlikelyTestFile91731")
spotlight.search("")
check(!spotlight.loading && spotlight.documents.isEmpty, "clearing the search cancels pending work")
check(AssistantRoute.parse("Close all Chrome windows") == .command("Close all Chrome windows"), "direct action is routed for review")
check(AssistantRoute.parse("find close all Chrome windows") == .search("close all Chrome windows"), "search text cannot become an action")
check(AssistantRoute.parse("Resume workspace Falcon.") == .resume("Falcon"), "resume exact workspace")
check(AssistantRoute.parse("new workspace") == .workspaces, "workspace builder")
for phrase in ["sets", "Show sets", "my sets", "window sets", "open sets", "New set."] {
    check(AssistantRoute.parse(phrase) == .workspaces, "\(phrase) opens Sets")
}
check(AssistantRoute.parse("Resume set Falcon.") == .resume("Falcon") && AssistantRoute.parse("restore set Blue Harbor") == .resume("Blue Harbor"), "resume a named set")
check(AssistantRoute.parse("show all apps") == .apps, "open app shelf")
check(AssistantRoute.parse("force quit Finder") == .search("force quit Finder"), "no voice force quit")
check(WindowCommand.parse("minimise all Chrome windows") == .size("chrome", all: true, minimize: true), "minimise group")
check(WindowCommand.parse("Maximize Word") == .size("word", all: false, minimize: false), "maximise individual")
print(failures == 0 ? "\nAll tests passed." : "\n\(failures) test(s) failed.")
exit(failures == 0 ? 0 : 1)

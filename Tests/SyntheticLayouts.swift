import Foundation
import CoreGraphics

// Synthetic data only. This suite never enumerates or changes live windows.
func syntheticLayouts(_ check: (String, Bool) -> Void) {
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let tiny = WorkspacePlacement(frame: CGRect(x: 10, y: 20, width: 20, height: 15), display: screen)
    check("layout expands tiny windows to usable minimums", tiny.frame(in: screen) == CGRect(x: 10, y: 20, width: 100, height: 80))
    check("layout fits minimums within a very small display", tiny.frame(in: CGRect(x: 0, y: 0, width: 60, height: 40)) == CGRect(x: 0, y: 0, width: 60, height: 40))
    let edge = WorkspacePlacement(frame: CGRect(x: 950, y: 750, width: 300, height: 200), display: screen)
    check("layout clamps a partly offscreen window at bottom right", edge.frame(in: screen) == CGRect(x: 700, y: 600, width: 300, height: 200))
    let above = WorkspacePlacement(frame: CGRect(x: -200, y: -300, width: 300, height: 200), display: screen)
    check("layout clamps a window above and left of display", above.frame(in: screen) == CGRect(x: 0, y: 0, width: 300, height: 200))
    let normal = WorkspacePlacement(frame: CGRect(x: 250, y: 200, width: 500, height: 400), display: screen)
    check("layout translates proportionally to a portrait display", normal.frame(in: CGRect(x: 1200, y: -100, width: 800, height: 1200)) == CGRect(x: 1400, y: 200, width: 400, height: 600))
    let badSource = WorkspacePlacement(frame: CGRect(x: 10, y: 20, width: 100, height: 80), display: .zero)
    check("layout rejects coordinates derived from a zero source display", badSource.frame(in: screen) == nil)
    let flat = WorkspacePlacement(frame: CGRect(x: 0, y: 0, width: 300, height: 0), display: screen)
    check("layout rejects saved zero height", flat.frame(in: screen) == nil)
    let json = Data("{\"x\":0.25,\"y\":0.25,\"width\":0.5,\"height\":0.5}".utf8)
    let decoded = try? JSONDecoder().decode(WorkspacePlacement.self, from: json)
    check("layout decodes an independently specified persisted placement", decoded?.frame(in: screen) == CGRect(x: 250, y: 200, width: 500, height: 400))

    let repeated = WorkspaceSuggestions.groups([("Writer", "Nebula Nebula Nebula"), ("Browser", "nebula")])
    check("workspace suggestion counts each window once despite repeated words", repeated.count == 1 && repeated.first?.indices == [0, 1])
    check("workspace suggestions ignore numeric identifiers", WorkspaceSuggestions.groups([("Writer", "20261216"), ("Browser", "20261216")]).isEmpty)
    check("workspace suggestions ignore short common fragments", WorkspaceSuggestions.groups([("Writer", "AI UI"), ("Browser", "AI UI")]).isEmpty)
    check("workspace suggestions reject excessively long project tokens", WorkspaceSuggestions.groups([("Writer", String(repeating: "q", count: 25)), ("Browser", String(repeating: "q", count: 25))]).isEmpty)
    let synonyms = WorkspaceSuggestions.groups([("Writer", "Nebula Aurora"), ("Browser", "Aurora Nebula")])
    check("workspace suggestions deduplicate terms selecting identical windows", synonyms.count == 1 && synonyms.first?.indices == [0, 1])
    let overLimit = (0..<33).map { (app: $0.isMultiple(of: 2) ? "Writer" : "Browser", title: "Nebula") }
    check("workspace suggestions reject groups above the selectable window limit", WorkspaceSuggestions.groups(overLimit).isEmpty)

    let salt = UUID(uuid: (0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15))
    let first = WorkspaceIdentity.digest(bundle: "example.writer", title: "Nebula", salt: salt)
    check("workspace identity treats a changed title as a different window", first != WorkspaceIdentity.digest(bundle: "example.writer", title: "Nebula revised", salt: salt))
    check("workspace identity preserves distinctions in title case", first != WorkspaceIdentity.digest(bundle: "example.writer", title: "NEBULA", salt: salt))
    check("workspace identity separates bundle and title boundaries", WorkspaceIdentity.digest(bundle: "ab", title: "c", salt: salt) != WorkspaceIdentity.digest(bundle: "a", title: "bc", salt: salt))

    let drawing = WindowCandidate(title: "Nebula", size: CGSize(width: 600, height: 400))
    check("window matching rejects zero thumbnail aspect", WindowMatching.bestMatch(label: "Nebula", thumbnailAspect: 0, in: [drawing]) == nil)
    check("window matching rejects a zero-height live window", WindowMatching.bestMatch(label: "Nebula", thumbnailAspect: 1.5, in: [WindowCandidate(title: "Nebula", size: CGSize(width: 600, height: 0))]) == nil)
    check("window matching rejects multiple ellipses in an abbreviated label", !WindowMatching.matchesElided(label: "N…b…a", title: "Nebula"))
    check("window matching keeps elided head and tail from overlapping", !WindowMatching.matchesElided(label: "Nebula…ula", title: "Nebula Extended"))

    let active = WindowLayout(listed: 3, locations: [11: 1, 22: 2], hereID: 11, activeIDs: [11, 22])
    check("window layout distinguishes another active display from inactive desktops", active.elsewhere == 0 && active.offerMove)
    let sparse = WindowLayout(listed: 4, locations: [11: 2], hereID: 11, activeIDs: [11])
    check("window layout retains listed windows when location counts lag", sparse.total == 4 && sparse.closeTitle == "Close All (4)")
    let stale = WindowLayout(listed: 1, locations: [22: 1], hereID: 11, activeIDs: [22])
    check("window layout refuses gathering to a desktop that stopped being active", !stale.offerMove)
    let empty = WindowLayout(listed: 0, locations: [:], hereID: 11, activeIDs: [11])
    check("window layout offers no close or gather action for an empty app", empty.total == 0 && empty.closeTitle == nil && !empty.offerMove)
}

import Foundation
import CoreGraphics

@main struct WorkspaceTests {
    static func main() {
        let display = CGRect(x: -1920, y: -900, width: 1920, height: 1080)
        let original = CGRect(x: -1800, y: -800, width: 960, height: 540)
        let saved = WorkspacePlacement(frame: original, display: display)
        precondition(saved.frame(in: display) == original)
        let changed = CGRect(x: 0, y: 0, width: 3840, height: 2160)
        precondition(saved.frame(in: changed) == CGRect(x: 240, y: 200, width: 1920, height: 1080))
        let outOfBounds = WorkspacePlacement(frame: CGRect(x: -4000, y: -4000, width: 10000, height: 9000), display: display)
        precondition(outOfBounds.frame(in: display) == display)
        let invalid = WorkspacePlacement(frame: .zero, display: display)
        precondition(invalid.frame(in: display) == nil)
        precondition(saved.frame(in: .zero) == nil)
        let salt = UUID()
        let digest = WorkspaceIdentity.digest(bundle: "org.test.Pages", title: "Private proposal", salt: salt)
        precondition(digest.count == 64 && !digest.contains("Private"))
        precondition(digest == WorkspaceIdentity.digest(bundle: "org.test.Pages", title: "Private proposal", salt: salt))
        precondition(digest != WorkspaceIdentity.digest(bundle: "org.test.Other", title: "Private proposal", salt: salt))
        precondition(digest != WorkspaceIdentity.digest(bundle: "org.test.Pages", title: "Private proposal", salt: UUID()))
        let data = try! JSONEncoder().encode(saved)
        let decoded = try! JSONDecoder().decode(WorkspacePlacement.self, from: data)
        precondition(decoded.frame(in: display) == original)
        let ideas = WorkspaceSuggestions.groups([("Pages", "Falcon plan Falcon"), ("Chrome", "falcon brief – Google Chrome"), ("Pages", "Untitled document"), ("Pages", "Brief notes")])
        precondition(ideas.count == 2 && ideas.first?.indices == [1, 3])
        precondition(ideas.last?.indices == [0, 1])
        precondition(WorkspaceSuggestions.groups([("Pages", "Apollo"), ("Pages", "Apollo")]).isEmpty)
        precondition(WorkspaceSuggestions.groups([("Pages", "Chrome document"), ("Chrome", "Chrome document")]).isEmpty)
        print("14 workspace layout, display and title-identity checks passed")
    }
}

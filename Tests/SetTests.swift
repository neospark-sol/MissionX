import CoreGraphics
import Foundation

@main struct SetTests {
    static let salt = UUID()
    static let place = WorkspacePlacement(frame: CGRect(x: 10, y: 10, width: 400, height: 300), display: CGRect(x: 0, y: 0, width: 1000, height: 800))

    static func member(_ title: String, window: CGWindowID? = nil, pid: pid_t? = 50, launched: Double? = 1000, bundle: String = "org.test.Web") -> SetMember {
        SetMember(bundle: bundle, digest: WindowSets.digest(bundle: bundle, title: title, salt: salt), display: "D", placement: place,
                  window: window, pid: window == nil ? nil : pid, launched: window == nil ? nil : launched)
    }
    static func open(_ title: String?, _ window: CGWindowID?, pid: pid_t = 50, launched: Double? = 1000, bundle: String = "org.test.Web") -> OpenWindow {
        OpenWindow(bundle: bundle, title: title, window: window, pid: pid, launched: launched)
    }
    static func find(_ members: [SetMember], _ windows: [OpenWindow], existing: Set<CGWindowID> = [], unread: Set<String> = []) -> [MemberMatch] {
        WindowSets.resolve(members, among: windows, salt: salt, unread: unread) { window, pid, launched in
            existing.contains(window) && pid == 50 && launched == 1000
        }
    }

    static func main() {
        // Identity
        precondition(find([member("Plan", window: 7)], [open("Other", 6), open("Plan, edited", 7)]) == [.open(1)])
        precondition(find([member("Plan", window: 7)], [open("Else", 7, bundle: "org.test.Other")]) == [.missing])
        precondition(find([member("Plan", window: 7)], [open("Else", 7, launched: 2000)]) == [.missing])
        precondition(find([member("Plan", window: 7)], [open("Else", 7, pid: 51)]) == [.missing])
        precondition(find([member("", window: 7)], [open("", 7), open("", 8)]) == [.open(0)])

        // Another desktop: a window with the same title here is not taken instead
        precondition(find([member("Plan", window: 7)], [open("Plan", 8)], existing: [7]) == [.elsewhere])

        // Title, after the window or its app was closed
        precondition(find([member("Plan", window: 7)], [open("Plan", 9)]) == [.open(0)])
        precondition(find([member("Plan", window: 7)], [open("Notes", 7, pid: 90, launched: 5000), open("Plan", 8, pid: 90, launched: 5000)]) == [.open(1)])
        precondition(find([member("Plan")], [open("Plan", nil, launched: nil)]) == [.open(0)])
        precondition(find([member("Plan", window: 7)], [open("Plan", 8), open("Plan", 9)]) == [.ambiguous])
        precondition(find([member("Plan", window: 7), member("Plan", window: 8)], [open("Plan", 9)]) == [.missing, .missing])
        precondition(find([member("", window: 7)], [open("", 9)]) == [.missing])
        // One of two same-titled windows is already another member's by identity, so nothing is certain
        precondition(find([member("Plan"), member("Notes", window: 8)], [open("Plan", 8), open("Plan", 9)]) == [.ambiguous, .open(0)])
        // The only window with the title belongs to a later member by identity
        precondition(find([member("Plan"), member("Notes", window: 8)], [open("Plan", 8)]) == [.missing, .open(0)])

        // The same window in two sets
        let second = UUID(), shared = open("Plan", 7)
        let copy = SetMember(bundle: "org.test.Web", digest: WindowSets.digest(bundle: "org.test.Web", title: "Plan", salt: second),
                             display: "D", placement: place)
        precondition(copy.digest != member("Plan").digest)
        precondition(find([member("Plan", window: 7)], [shared]) == [.open(0)])
        precondition(WindowSets.resolve([copy], among: [shared], salt: second, exists: { _, _, _ in false }) == [.open(0)])

        // Refresh: the latest title is the one found after a restart
        func refresh(_ member: SetMember, _ windows: [OpenWindow], unread: Set<String> = []) -> SetMember {
            WindowSets.refreshed(member, to: 0, among: windows, salt: salt, unread: unread)
        }
        let old = member("Plan", window: 7), new = refresh(old, [open("Plan v2", 7)])
        precondition(new.id == old.id && new.placement == old.placement && new.digest == member("Plan v2").digest)
        precondition(find([new], [open("Plan", 3, pid: 90, launched: 5000), open("Plan v2", 4, pid: 90, launched: 5000)]) == [.open(1)])
        precondition(refresh(old, [open("Plan", 7)]) == old)
        precondition(refresh(old, [open("", 7)]).digest == "")
        // A shared title is dropped, and stored again when it is the window's own. Another app's title does not count
        let common = refresh(old, [open("Plan", 7), open("Plan", 8)])
        precondition(common.digest == "" && common.window == 7 && find([common], [open("Plan", 9)]) == [.missing])
        precondition(refresh(common, [open("Plan", 7), open("Notes", 8)]).digest == old.digest)
        precondition(refresh(old, [open("Plan", 7), open("Plan", 8, bundle: "org.test.Other")]).digest == old.digest)

        // Unreadable is not untitled: the digest stays, and titles of that app are not used in that pass
        precondition(refresh(old, [open(nil, 7)]).digest == old.digest)
        precondition(refresh(old, [open("New", 7), open(nil, 8)]).digest == old.digest)
        precondition(refresh(old, [open("New", 7)], unread: ["org.test.Web"]).digest == old.digest)
        precondition(find([old], [open(nil, 7)]) == [.open(0)])
        precondition(find([old], [open("Plan", 8), open(nil, 9)]) == [.missing])
        precondition(find([old], [open("Plan", 8)], unread: ["org.test.Web"]) == [.missing])
        precondition(find([old], [open("Plan", 8), open(nil, 9, bundle: "org.test.Other")], unread: ["org.test.Third"]) == [.open(0)])

        // Similarity
        let windows = WindowLikeness([("Pages", "Falcon plan"), ("Chrome", "falcon brief - Google Chrome"), ("Chrome", "Weather"), ("Notes", "Untitled document")])
        let like = windows.like(1)
        precondition(like.words == ["falcon"] && like.sameWords == [0, 1] && like.sameApp == [1, 2] && like.both == [0, 1, 2])
        let alone = windows.like(3)
        precondition(alone.words.isEmpty && alone.sameWords.isEmpty && alone.sameApp == [3] && alone.both == [3])

        // Order: backmost first, and windows not on screen behind the rest
        precondition(WindowSets.raiseOrder([1, 2, 3], front: [3, 9, 1, 2]) == [1, 0, 2])
        precondition(WindowSets.raiseOrder([5, 1, nil, 2], front: [2, 1]) == [2, 0, 1, 3])
        // Undo
        precondition(WindowSets.goBackOrder(previous: [1, 2, 3, 4, 5], members: [2, 4]).order == [3, 2, 1])
        precondition(WindowSets.goBackOrder(previous: [1, 2, 3], members: [1]).order == [1])
        precondition(WindowSets.goBackOrder(previous: [1, 2, 3], members: [8]).order == [1])
        precondition(WindowSets.goBackOrder(previous: [], members: [8]).order.isEmpty)
        let long = WindowSets.goBackOrder(previous: Array(1...100), members: [100])
        precondition(long.order == (1...80).reversed() && long.cut == 19)
        precondition(WindowSets.goBackOrder(previous: Array(1...81), members: [81]).cut == 0)
        precondition(WindowSets.goBackSummary(returned: 80, failed: 1, cut: 19, shown: 0)
                     == "Put 80 windows back. 1 could not be put back. 19 windows further back were left where they are.")
        precondition(WindowSets.goBackSummary(returned: 0, failed: 0, cut: 0, shown: 1) == "No windows were put back. 1 app was not hidden again.")
        // Only a real change replaces the earlier way back
        precondition(!WindowSets.reorders([2, 1], front: [1, 2, 3]) && WindowSets.reorders([1, 3], front: [1, 2, 3]))
        precondition(!WindowSets.reorders([], front: [1]) && WindowSets.reorders([9], front: []))
        // Simulated: bring forward, then go back, gives the first order again
        var stack: [CGWindowID] = [1, 2, 3, 4, 5]
        func raise(_ id: CGWindowID) { stack.removeAll { $0 == id }; stack.insert(id, at: 0) }
        let members: [CGWindowID] = [4, 2]
        for index in WindowSets.raiseOrder(members, front: stack) { raise(members[index]) }
        precondition(stack == [2, 4, 1, 3, 5])
        WindowSets.goBackOrder(previous: [1, 2, 3, 4, 5], members: Set(members)).order.forEach(raise)
        precondition(stack == [1, 2, 3, 4, 5])

        precondition(WindowSets.summary(name: "A", brought: 5, elsewhere: 1, ambiguous: 0, missing: 1, failed: 0)
                     == "Brought 5 windows forward. 1 is on another desktop. 1 is not open.")
        precondition(WindowSets.summary(name: "A", brought: 0, elsewhere: 0, ambiguous: 1, missing: 2, failed: 0) == "No windows from A came forward. 1 has more than one match. 2 are not open.")

        // The file: 0.18.2 reads and writes only these fields
        let first = """
        [{"id":"\(salt.uuidString)","name":"Falcon","entries":[{"bundle":"org.test.Web","digest":"\(old.digest)","display":"D",
        "placement":{"x":0.01,"y":0.0125,"width":0.4,"height":0.375}}]}]
        """
        let loaded = try! JSONDecoder().decode([SavedWorkspace].self, from: Data(first.utf8))
        precondition(loaded[0].count == 1 && loaded[0].entries[0].window == nil && loaded[0].entries[0].placement == place)
        precondition(find(loaded[0].entries, [open("Plan", 4)]) == [.open(0)])
        struct OldEntry: Decodable { let bundle: String, digest: String, display: String, placement: WorkspacePlacement }
        struct OldSet: Decodable { let id: UUID, name: String, entries: [OldEntry] }
        let secret = SavedWorkspace(id: salt, name: "Falcon", entries: [member("Private proposal", window: 7), member("", window: 8)])
        let data = try! JSONEncoder().encode([secret]), text = String(decoding: data, as: UTF8.self)
        precondition(!text.contains("Private") && !text.contains("title"))
        precondition(try! JSONDecoder().decode([OldSet].self, from: data)[0].entries.count == 2)
        precondition(try! JSONDecoder().decode([SavedWorkspace].self, from: data) == [secret])

        // A repeated member id, in one set or across two, is replaced and nothing else changes
        let twin = SavedWorkspace(id: UUID(), name: "Twin", entries: [old, old])
        let fixed = SavedWorkspace.withUniqueMembers([twin, SavedWorkspace(id: UUID(), name: "Third", entries: [old])])
        let ids = fixed.flatMap(\.entries).map(\.id)
        precondition(Set(ids).count == 3 && ids[0] == old.id && fixed.flatMap(\.entries).allSatisfy { $0.digest == old.digest && $0.window == 7 })
        precondition(SavedWorkspace.withUniqueMembers([secret]) == [secret])

        // Moves between desktops are allowed only where they were tried
        precondition([25, 26, 27, 28].map(Desktops.canMove(onMajorVersion:)) == [false, true, true, false])
        print("Window set identity, order, file and similarity checks passed")
    }
}

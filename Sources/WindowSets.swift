import CoreGraphics
import Foundation

/// A Set: a named group of windows that is followed by window, not by position.
/// The type keeps its first name, SavedWorkspace, and the file keeps its first format with optional
/// additions only, so version 0.18.2 can still read `workspaces.json` after a rollback.
struct SavedWorkspace: Codable, Identifiable, Equatable {
    static let limit = 24, windowLimit = 32, nameLimit = 60
    let id: UUID
    var name: String
    var entries: [SetMember]
    var count: Int { entries.count }

    /// State is kept by member id, so an id repeated anywhere in the file is replaced.
    static func withUniqueMembers(_ sets: [SavedWorkspace]) -> [SavedWorkspace] {
        var seen = Set<UUID>(), result = sets
        for set in result.indices {
            for member in result[set].entries.indices where !seen.insert(result[set].entries[member].id).inserted {
                result[set].entries[member].id = UUID()
                seen.insert(result[set].entries[member].id)
            }
        }
        return result
    }
}

/// One window in a set. No title is ever stored, only its salted hash.
struct SetMember: Codable, Identifiable, Equatable {
    var id = UUID()
    let bundle: String
    /// Salted hash of the window's latest title, with the set's id as the salt. Empty when the title
    /// cannot single the window out: it has none, or another open window of its app has the same one.
    var digest: String
    let display: String
    let placement: WorkspacePlacement
    var window: CGWindowID?
    var pid: pid_t?
    /// When the owning process started, so a reused process or window number is never mistaken for this one.
    var launched: Double?

    enum CodingKeys: String, CodingKey { case id, bundle, digest, display, placement, window, pid, launched }
}

extension SetMember {
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try box.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
                  bundle: try box.decode(String.self, forKey: .bundle),
                  digest: try box.decode(String.self, forKey: .digest),
                  display: try box.decode(String.self, forKey: .display),
                  placement: try box.decode(WorkspacePlacement.self, forKey: .placement),
                  window: try box.decodeIfPresent(CGWindowID.self, forKey: .window),
                  pid: try box.decodeIfPresent(pid_t.self, forKey: .pid),
                  launched: try box.decodeIfPresent(Double.self, forKey: .launched))
    }
}

struct OpenWindow {
    let bundle: String
    /// Empty for an untitled window, nil when the title could not be read.
    let title: String?
    let window: CGWindowID?
    let pid: pid_t
    let launched: Double?
}

enum MemberMatch: Equatable {
    /// An index into the open windows.
    case open(Int)
    /// The window exists but cannot be raised from here: another desktop or full screen.
    case elsewhere
    /// Several open windows have the title. None is chosen.
    case ambiguous
    case missing
}

enum WindowSets {
    static func digest(bundle: String, title: String, salt: UUID) -> String {
        title.isEmpty ? "" : WorkspaceIdentity.digest(bundle: bundle, title: title, salt: salt)
    }

    static func sameLaunch(_ a: Double?, _ b: Double?) -> Bool {
        guard let a, let b else { return false }
        return abs(a - b) < 1
    }

    /// Finds each member among the open windows. `exists` says whether WindowServer still has a window
    /// for that same launch of a process. Two possible windows are never guessed between, so titles are
    /// not used at all for an app with a window that could not be read. `unread` names apps whose window
    /// list is incomplete. Apps with an unreadable title are found here.
    static func resolve(_ members: [SetMember], among open: [OpenWindow], salt: UUID, unread: Set<String> = [],
                        exists: (CGWindowID, pid_t, Double) -> Bool) -> [MemberMatch] {
        var result = [MemberMatch?](repeating: nil, count: members.count)
        var claimed = Set<Int>()
        let uncertain = unread.union(open.filter { $0.title == nil }.map(\.bundle))
        // Every identity is settled before any title is looked at.
        for (index, member) in members.enumerated() {
            guard let window = member.window, let pid = member.pid, let launched = member.launched else { continue }
            if let found = open.firstIndex(where: {
                $0.window == window && $0.pid == pid && $0.bundle == member.bundle && sameLaunch($0.launched, launched)
            }) {
                result[index] = claimed.insert(found).inserted ? .open(found) : .missing
            } else if exists(window, pid, launched) {
                result[index] = .elsewhere
            }
        }
        for (index, member) in members.enumerated() where result[index] == nil {
            result[index] = .missing
            guard !member.digest.isEmpty, !uncertain.contains(member.bundle) else { continue }
            let titled = open.indices.filter {
                open[$0].bundle == member.bundle &&
                    digest(bundle: member.bundle, title: open[$0].title ?? "", salt: salt) == member.digest
            }
            if titled.count > 1 { result[index] = .ambiguous; continue }
            guard members.filter({ $0.bundle == member.bundle && $0.digest == member.digest }).count == 1 else { continue }
            if titled.count == 1, claimed.insert(titled[0]).inserted { result[index] = .open(titled[0]) }
        }
        return result.map { $0 ?? .missing }
    }

    /// The member as its window is now, so that after its app restarts the latest title still finds it.
    /// A title that other windows share is dropped, and stored again once it is the window's own.
    static func refreshed(_ member: SetMember, to index: Int, among open: [OpenWindow], salt: UUID, unread: Set<String> = []) -> SetMember {
        let window = open[index], peers = open.filter { $0.bundle == member.bundle }
        var next = member
        next.window = window.window
        next.pid = window.pid
        next.launched = window.launched
        guard let title = window.title else { return next }
        if title.isEmpty || peers.filter({ $0.title == title }).count > 1 {
            next.digest = ""
        } else if !unread.contains(member.bundle), peers.allSatisfy({ $0.title != nil }) {
            next.digest = digest(bundle: member.bundle, title: title, salt: salt)
        }
        return next
    }

    /// The order to raise members in, backmost first, so they keep their order on screen.
    /// `front` lists the windows on screen from front to back. Members not on screen go to the back.
    static func raiseOrder(_ members: [CGWindowID?], front: [CGWindowID]) -> [Int] {
        func depth(_ index: Int) -> Int {
            members[index].flatMap { front.firstIndex(of: $0) } ?? front.count + index
        }
        return members.indices.sorted { depth($0) > depth($1) }
    }

    /// The windows to raise, in order, to put things back as they were in `previous` (front to back).
    /// Only what stood in front of the deepest member moved, so nothing further back is touched.
    /// The window that was in front always comes last. With more than `limit`, the front ones win
    /// and `cut` says how many were left out.
    static func goBackOrder(previous: [CGWindowID], members: Set<CGWindowID>, limit: Int = 80) -> (order: [CGWindowID], cut: Int) {
        let deepest = previous.lastIndex(where: members.contains) ?? 0
        return (previous.prefix(min(limit, max(1, deepest))).reversed(), max(0, deepest - limit))
    }

    /// False when the raised windows already stood in front of everything else.
    static func reorders(_ raised: Set<CGWindowID>, front: [CGWindowID]) -> Bool {
        Set(front.prefix(raised.count)) != raised
    }

    private static func rest(_ count: Int, _ one: String, _ many: String) -> String? {
        count == 0 ? nil : "\(count) \(count == 1 ? one : many)."
    }

    /// `failed` windows were closed or did not respond, `cut` were past the limit, `shown` apps were not hidden again.
    static func goBackSummary(returned: Int, failed: Int, cut: Int, shown: Int) -> String {
        [returned == 0 ? "No windows were put back." : "Put \(returned) \(returned == 1 ? "window" : "windows") back.",
         rest(failed, "could not be put back", "could not be put back"),
         rest(cut, "window further back was left where it is", "windows further back were left where they are"),
         rest(shown, "app was not hidden again", "apps were not hidden again")].compactMap { $0 }.joined(separator: " ")
    }

    static func summary(name: String, brought: Int, elsewhere: Int, ambiguous: Int, missing: Int, failed: Int) -> String {
        let first = brought == 0 ? "No windows from \(name) came forward."
            : "Brought \(brought) \(brought == 1 ? "window" : "windows") forward."
        return [first, rest(elsewhere, "is on another desktop", "are on another desktop"),
                rest(ambiguous, "has more than one match", "have more than one match"),
                rest(missing, "is not open", "are not open"),
                rest(failed, "did not respond", "did not respond")].compactMap { $0 }.joined(separator: " ")
    }
}

/// Which open windows are like a given one. Plain word rules on this Mac, shared with the suggestions.
struct WindowLikeness {
    struct Group: Equatable {
        /// The project words shared with at least one other window, in title order.
        let words: [String]
        let sameWords: [Int]
        let sameApp: [Int]
        /// Windows that share a word first, then the rest of the app.
        let both: [Int]
    }

    private let apps: [String]
    private let words: [[String]]

    init(_ entries: [(app: String, title: String)]) {
        let exclude = WorkspaceSuggestions.exclusions(entries)
        apps = entries.map(\.app)
        words = entries.map { WorkspaceSuggestions.projectWords($0.title, excluding: exclude).map { $0.lowercased() } }
    }

    /// Each list includes the window itself, unless nothing else shares its words.
    func like(_ index: Int) -> Group {
        let own = Set(words[index])
        let others = words.indices.filter { $0 != index && !own.isDisjoint(with: words[$0]) }
        let common = Set(others.flatMap { words[$0] })
        var seen = Set<String>()
        let shared = words[index].filter { common.contains($0) && seen.insert($0).inserted }
        let sameWords = others.isEmpty ? [] : (others + [index]).sorted()
        let sameApp = apps.indices.filter { apps[$0] == apps[index] }
        return Group(words: shared, sameWords: sameWords, sameApp: sameApp,
                     both: sameWords + sameApp.filter { !sameWords.contains($0) })
    }
}

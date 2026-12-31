import Foundation

/// WindowServer can locate a window even when Accessibility cannot list its title.
struct WindowLayout {
    let listed: Int
    let locations: [UInt64: Int]
    let hereID: UInt64?
    let activeIDs: Set<UInt64>

    var total: Int { max(listed, locations.values.reduce(0,+)) }
    var elsewhere: Int { locations.filter { !activeIDs.contains($0.key) }.values.reduce(0,+) }
    var offerMove: Bool {
        guard let hereID, activeIDs.contains(hereID) else { return false }
        return locations.contains { $0.key != hereID && $0.value > 0 }
    }
    var closeTitle: String? {
        guard listed > 1 else { return nil }
        return listed == total ? "Close All (\(listed))" : "Close \(listed) Listed Windows"
    }
    var bringTitle: String {
        if total == 1 { return "Bring 1 window here" }
        if locations.count > 1 { return "Bring all \(total) windows here" }
        return "Bring \(total) windows here"
    }
    static func count(_ n: Int) -> String { "\(n) \(n == 1 ? "window" : "windows")" }
}

enum CarouselIndex {
    static func offset(_ item: Int, from current: Int, count: Int) -> Int {
        let delta = item - current
        guard count > 2 else { return delta }
        if delta > count / 2 { return delta - count }
        if delta < -(count / 2) { return delta + count }
        return delta
    }
    static func next(_ current: Int, by step: Int, count: Int) -> Int? {
        guard count > 1 else { return nil }
        return ((current + step) % count + count) % count
    }
}

enum WindowSequence {
    static func next<Key: Equatable>(selected: Key?, before: [Key], after: [Key]) -> Key? {
        guard let selected else { return after.first }
        if after.contains(selected) { return selected }
        guard let index = before.firstIndex(of: selected) else { return after.first }
        return before.dropFirst(index + 1).first(where: after.contains)
            ?? before.prefix(index).reversed().first(where: after.contains)
            ?? after.first
    }
}

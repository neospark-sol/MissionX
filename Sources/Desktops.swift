import AppKit
import Darwin

/// Private WindowServer bridge. Signatures researched against MoveItHere
/// 56468d7e0fb9270e43cfea229bad933f53ab5cf1; implementation written for MissionX.
enum Desktops {
    struct Desktop: Identifiable {
        let id: UInt64
        let name: String
        let current: Bool
    }

    private typealias Connection = @convention(c) () -> Int32
    private typealias Layout = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias Membership = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias Assignment = @convention(c) (Int32, pid_t, UInt64) -> Int32
    private static let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static func symbol<T>(_ name: String, _: T.Type) -> T? {
        guard let library, let address = dlsym(library, name) else { return nil }
        return unsafeBitCast(address, to: T.self)
    }
    private static let connection = symbol("SLSMainConnectionID", Connection.self)
    private static let layout = symbol("SLSCopyManagedDisplaySpaces", Layout.self)
    private static let membership = symbol("SLSCopySpacesForWindows", Membership.self)
    private static let assignment = symbol("SLSProcessAssignToSpace", Assignment.self)

    /// The major versions where a move has been tried on a test app and verified.
    static func canMove(onMajorVersion major: Int) -> Bool { [26, 27].contains(major) }
    private static var testedSystem: Bool {
        canMove(onMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
    }

    static var canMove: Bool {
        testedSystem &&
            connection != nil && layout != nil && membership != nil && assignment != nil
    }

    private static func displayLayout() -> [[String: Any]]? {
        guard let connection, let layout else { return nil }
        return layout(connection())?.takeRetainedValue() as? [[String: Any]]
    }

    private static func spaceID(_ space: [String: Any]) -> UInt64? {
        let value = (space["ManagedSpaceID"] ?? space["id64"]) as? NSNumber
        guard let id = value?.uint64Value, id != 0 else { return nil }
        return id
    }

    static func list() -> [Desktop] {
        guard let raw = displayLayout() else { return [] }
        var desktops: [Desktop] = []
        for (displayIndex, display) in raw.enumerated() {
            let currentID = (display["Current Space"] as? [String: Any]).flatMap(spaceID)
            var number = 0
            for space in display["Spaces"] as? [[String: Any]] ?? [] {
                guard (space["type"] as? NSNumber)?.intValue == 0,
                      let id = spaceID(space) else { continue }
                number += 1
                let suffix = raw.count > 1 ? " · Display \(displayIndex + 1)" : ""
                desktops.append(Desktop(id: id, name: "Desktop \(number)\(suffix)", current: id == currentID))
            }
        }
        return desktops
    }

    /// Match hardware identity, never display-array position. A stale palette,
    /// missing display, fullscreen Space or ambiguous identity has no "here".
    static func here(on screen: NSScreen?, among desktops: [Desktop]) -> Desktop? {
        let numberKey = NSDeviceDescriptionKey("NSScreenNumber")
        guard let screen,
              let number = screen.deviceDescription[numberKey] as? NSNumber,
              NSScreen.screens.contains(where: {
                  ($0.deviceDescription[numberKey] as? NSNumber)?.uint32Value == number.uint32Value
              }),
              let displayUUID = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue(),
              let uuidString = CFUUIDCreateString(nil, displayUUID) as String?,
              let uuid = UUID(uuidString: uuidString),
              let raw = displayLayout() else { return nil }
        let matching = raw.filter {
            guard let identifier = $0["Display Identifier"] as? String else { return false }
            return UUID(uuidString: identifier) == uuid
        }
        guard matching.count == 1, let display = matching.first,
              let current = display["Current Space"] as? [String: Any],
              (current["type"] as? NSNumber)?.intValue == 0,
              let id = spaceID(current),
              let spaces = display["Spaces"] as? [[String: Any]],
              spaces.filter({ spaceID($0) == id && ($0["type"] as? NSNumber)?.intValue == 0 }).count == 1
        else { return nil }
        let existing = desktops.filter { $0.id == id }
        guard existing.count == 1, let desktop = existing.first, desktop.current else { return nil }
        return desktop
    }

    private static func windowCount(_ count: Int) -> String {
        "\(count) \(count == 1 ? "window" : "windows")"
    }

    /// Nil means the read failed; an empty set means a window has no Space
    /// (commonly minimized, or transient WindowServer scaffolding).
    private static func spaces(window: CGWindowID) -> Set<UInt64>? {
        guard let connection, let membership,
              let result = membership(connection(), 7, [NSNumber(value: window)] as CFArray),
              let values = result.takeRetainedValue() as? [NSNumber] else { return nil }
        return Set(values.map(\.uint64Value))
    }

    // WindowServer also returns tiny layer-zero traffic-light overlays (66 × 20
    // on Tahoe). Exclude them in both the palette and movement verification.
    private static func normalWindowID(_ window: [String: Any]) -> CGWindowID? {
        guard (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
              (window[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 0 > 0,
              let bounds = window[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds), frame.height > 32, frame.width > 40
        else { return nil }
        return (window[kCGWindowNumber as String] as? NSNumber)?.uint32Value
    }

    // Closing a retained NSWindow can leave its ID assigned to a Space. A window on
    // another Space is normally offscreen, so only apply this test on active Spaces.
    private static func counts(_ row: [String: Any], spaces: Set<UInt64>, active: Set<UInt64>, hidden: Bool) -> Bool {
        hidden || !spaces.isSubset(of: active) || (row[kCGWindowIsOnscreen as String] as? Bool == true)
    }

    // Moving the whole process also reassigns retained, closed windows. Remember
    // those IDs across a move, since off-Space visibility cannot distinguish them.
    // No titles are retained. Forget each entry once it reappears or disappears.
    private static let cacheLock = NSLock()
    private static var retainedIDs: [pid_t: Set<CGWindowID>] = [:]

    private static func windows(pid: pid_t, preparingMove: Bool = false) -> [CGWindowID: Set<UInt64>]? {
        guard let raw = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        let active = Set(list().filter(\.current).map(\.id))
        let hidden = NSRunningApplication(processIdentifier: pid)?.isHidden == true
        let prior = cacheLock.withLock { retainedIDs[pid] ?? [] }
        var retained = Set<CGWindowID>()
        var result: [CGWindowID: Set<UInt64>] = [:]
        for window in raw {
            guard (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  let id = normalWindowID(window) else { continue }
            guard let membership = spaces(window: id) else { return nil }
            guard !membership.isEmpty else { continue }
            if !counts(window, spaces: membership, active: active, hidden: hidden) ||
                (prior.contains(id) && window[kCGWindowIsOnscreen as String] as? Bool != true) {
                retained.insert(id)
                continue
            }
            result[id] = membership
        }
        if preparingMove {
            cacheLock.withLock { retainedIDs[pid] = retained.isEmpty ? nil : retained }
        }
        return result
    }

    /// Every window these processes still have open on any desktop, with its owner. A closed window that
    /// its app keeps in memory is left out where it can be told apart, which is on the desktops in view.
    static func openWindows(of pids: Set<pid_t>) -> [CGWindowID: pid_t] {
        guard !pids.isEmpty, let raw = listing() else { return [:] }
        return openWindows(of: pids, in: raw)
    }

    /// Every window WindowServer has, closed ones an app keeps included. Nil when it did not answer.
    private static func listing() -> [[String: Any]]? {
        CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    }

    /// Whether WindowServer still has one window, and whether that window is open. Nil when it did not answer.
    static func lookUp(_ id: CGWindowID, pid: pid_t) -> (listed: Bool, open: Bool)? {
        guard let raw = listing(), !raw.isEmpty else { return nil }
        let listed = raw.contains {
            ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id && ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid
        }
        return (listed, listed && openWindows(of: [pid], in: raw)[id] == pid)
    }

    private static func openWindows(of pids: Set<pid_t>, in raw: [[String: Any]]) -> [CGWindowID: pid_t] {
        let active = Set(list().filter(\.current).map(\.id))
        let retained = cacheLock.withLock { retainedIDs }
        var result: [CGWindowID: pid_t] = [:]
        for row in raw {
            guard let pid = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, pids.contains(pid),
                  let id = normalWindowID(row),
                  retained[pid]?.contains(id) != true || row[kCGWindowIsOnscreen as String] as? Bool == true else { continue }
            // Without a Space reading, being listed is the only evidence there is.
            if let ids = spaces(window: id), !counts(row, spaces: ids, active: active, hidden: false) { continue }
            result[id] = pid
        }
        return result
    }

    struct FrontWindow {
        let id: CGWindowID
        let pid: pid_t
    }

    /// The normal windows on screen from front to back, without MissionX's own.
    static func onScreen() -> [FrontWindow] {
        let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return raw.compactMap { row in
            guard let pid = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  pid != ProcessInfo.processInfo.processIdentifier, let id = normalWindowID(row) else { return nil }
            return FrontWindow(id: id, pid: pid)
        }
    }

    /// One WindowServer snapshot per palette refresh, with no window contents or titles.
    static func snapshot() -> [pid_t: [UInt64: Int]] {
        let desktops = list()
        let ordinary = Set(desktops.map(\.id))
        let active = Set(desktops.filter(\.current).map(\.id))
        let hidden = Set(NSWorkspace.shared.runningApplications.filter(\.isHidden).map(\.processIdentifier))
        guard let raw = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return [:] }
        let excluded = cacheLock.withLock { retainedIDs }
        var result: [pid_t: [UInt64: Int]] = [:]
        for window in raw {
            guard let pid = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let id = normalWindowID(window),
                  excluded[pid]?.contains(id) != true || window[kCGWindowIsOnscreen as String] as? Bool == true,
                  let ids = spaces(window: id), ids.count == 1, let desktop = ids.first, ordinary.contains(desktop),
                  counts(window, spaces: ids, active: active, hidden: hidden.contains(pid))
            else { continue }
            result[pid, default: [:]][desktop, default: 0] += 1
        }
        if !excluded.isEmpty {
            var stillHidden: [pid_t: Set<CGWindowID>] = [:]
            for row in raw {
                guard let pid = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                      let id = normalWindowID(row), excluded[pid]?.contains(id) == true,
                      row[kCGWindowIsOnscreen as String] as? Bool != true else { continue }
                stillHidden[pid, default: []].insert(id)
            }
            cacheLock.withLock {
                for (pid, ids) in excluded where retainedIDs[pid] == ids {
                    retainedIDs[pid] = stillHidden[pid]
                }
            }
        }
        return result
    }

    /// Counts normal, non-minimized windows on each ordinary Desktop.
    static func locations(pid: pid_t) -> [UInt64: Int] {
        let ordinary = Set(list().map(\.id))
        var counts: [UInt64: Int] = [:]
        for spaces in windows(pid: pid)?.values ?? Dictionary<CGWindowID, Set<UInt64>>().values {
            for id in spaces.intersection(ordinary) { counts[id, default: 0] += 1 }
        }
        return counts
    }

    /// This is process-wide and deliberately never activates the app or changes
    /// Dock preferences. Fullscreen/unknown memberships block the entire action.
    static func gather(app: NSRunningApplication, to id: UInt64, completion: @escaping (String) -> Void) {
        DispatchQueue.main.async {
            guard testedSystem else {
                completion("Moving windows is available on macOS 26 and 27 only."); return
            }
            guard let connection, let assignment, layout != nil, membership != nil else {
                completion("Moving windows is unavailable on this Mac."); return
            }
            let desktops = list()
            guard let target = desktops.first(where: { $0.id == id }) else {
                completion("Desktop is no longer available. Refresh and try again."); return
            }
            guard !app.isTerminated, app.activationPolicy == .regular else {
                completion("This app is no longer available."); return
            }
            guard let before = windows(pid: app.processIdentifier, preparingMove: true), !before.isEmpty else {
                completion("No windows available to move. Restore minimized windows first."); return
            }
            let ordinary = Set(desktops.map(\.id))
            guard before.values.allSatisfy({ $0.count == 1 && $0.isSubset(of: ordinary) }) else {
                completion("Exit full screen and unpin windows from All Desktops before moving this app."); return
            }
            guard !before.values.allSatisfy({ $0 == [id] }) else {
                completion("\(windowCount(before.count)) \(before.count == 1 ? "is" : "are") already on \(target.name)."); return
            }
            // No persistent Dock binding is written. The API affects the process.
            let status = assignment(connection(), app.processIdentifier, id)
            guard status == 0 else {
                completion("macOS could not move the windows (error \(status))."); return
            }
            verify(app: app, target: target, expected: Set(before.keys), attempts: 40, completion: completion)
        }
    }

    private static func verify(app: NSRunningApplication, target: Desktop, expected: Set<CGWindowID>,
                               attempts: Int, completion: @escaping (String) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            guard !app.isTerminated, list().contains(where: { $0.id == target.id }) else {
                completion("App or target Desktop disappeared. The move could not be verified."); return
            }
            let observed = windows(pid: app.processIdentifier)
            if let observed, expected.isSubset(of: Set(observed.keys)),
               observed.values.allSatisfy({ $0 == [target.id] }) {
                completion("Moved \(windowCount(observed.count)) to \(target.name).")
            } else if attempts > 1 {
                verify(app: app, target: target, expected: expected, attempts: attempts - 1, completion: completion)
            } else {
                let landed = observed?.values.filter { $0 == [target.id] }.count ?? 0
                completion("Move not confirmed. Found \(windowCount(landed)) on \(target.name). Expected at least \(expected.count).")
            }
        }
    }
}

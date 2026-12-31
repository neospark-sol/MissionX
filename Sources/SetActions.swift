import AppKit
import Carbon
import Combine

/// An open window of an app that appears in a set. Minimised and full-screen windows are included.
struct SetWindow {
    let ref: WindowRef
    let open: OpenWindow
    let minimized: Bool
    let fullScreen: Bool
}

enum MemberStatus {
    case open, minimized, elsewhere, ambiguous, missing
    var label: String {
        switch self {
        case .open: return "Open"
        case .minimized: return "Minimised"
        case .elsewhere: return "On another desktop"
        case .ambiguous: return "More than one match"
        case .missing: return "Not open"
        }
    }
}

/// Finds the windows of each set, brings a set forward and puts things back. Accessibility work runs on
/// its own queue with short timeouts, so an app that does not respond cannot stall MissionX.
@MainActor
final class SetActions: ObservableObject {
    static let shared = SetActions()

    struct Resolved {
        /// The member as it is open now, or unchanged when it was not found.
        let member: SetMember
        let status: MemberStatus
        /// Present only for a window that can be raised from here.
        let window: SetWindow?
    }

    /// An app that was unhidden, with the windows it had then.
    private struct Unhidden {
        let pid: pid_t
        let launched: Double?
        let windows: Set<CGWindowID>?
    }

    private struct Undo {
        let previous: [Desktops.FrontWindow]
        let raised: Set<CGWindowID>
        let minimized: [(id: CGWindowID?, window: AXUIElement)]
        let hidden: [Unhidden]
    }

    @Published private(set) var status: [UUID: MemberStatus] = [:]
    /// The listed windows already in each set, so they are not offered again.
    @Published private(set) var windows: [UUID: Set<ElementKey>] = [:]
    /// The last title seen for each member. Kept in memory for this run only.
    private(set) var titles: [UUID: String] = [:]
    @Published private var undo: Undo? { didSet { updateKeys() } }
    private var running = false
    private var refreshes = 0
    private let queue = DispatchQueue(label: "org.missionx.MissionX.sets", qos: .userInitiated)
    private var model: PaletteModel { Palette.shared.model }

    var canGoBack: Bool { undo != nil }

    // MARK: Finding windows

    /// When a process started. macOS gives no launch date for some system apps, so ask the kernel then.
    nonisolated static func launched(_ app: NSRunningApplication) -> Double? {
        if let date = app.launchDate { return date.timeIntervalSinceReferenceDate }
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, app.processIdentifier]
        guard sysctl(&name, UInt32(name.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let start = info.kp_proc.p_un.__p_starttime
        guard start.tv_sec > 0 else { return nil }
        return Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000 - Date.timeIntervalBetween1970AndReferenceDate
    }

    /// Nil when the app did not give its window list.
    nonisolated private static func axWindows(pid: pid_t) -> [AXUIElement]? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.35)
        let list = app.reading(kAXWindowsAttribute)
        guard list.readable else { return nil }
        let windows = list.value as? [AXUIElement] ?? []
        for window in windows { AXUIElementSetMessagingTimeout(window, 0.35) }
        return windows
    }

    /// Every window an app has open, or nil when that cannot be told for certain.
    nonisolated private static func allWindows(pid: pid_t) -> Set<CGWindowID>? {
        guard let listed = axWindows(pid: pid) else { return nil }
        let ids = listed.compactMap(WindowPreview.windowID)
        guard ids.count == listed.count else { return nil }
        return Set(ids).union(Desktops.openWindows(of: [pid]).keys)
    }

    nonisolated private static func resolve(_ sets: [SavedWorkspace]) -> [UUID: [Resolved]] {
        let bundles = Set(sets.flatMap(\.entries).map(\.bundle))
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && bundles.contains($0.bundleIdentifier ?? "")
        }
        var catalogue = [SetWindow](), starts = [pid_t: Double](), unread = Set<String>()
        for app in apps {
            let pid = app.processIdentifier, start = launched(app), bundle = app.bundleIdentifier ?? ""
            starts[pid] = start
            guard let windows = axWindows(pid: pid) else { unread.insert(bundle); continue }
            for window in windows {
                let kind = window.reading(kAXSubroleAttribute)
                if !kind.readable { unread.insert(bundle) }
                guard kind.value as? String == kAXStandardWindowSubrole else { continue }
                let title = window.readTitle
                catalogue.append(SetWindow(
                    ref: WindowRef(app: app, window: window, title: title ?? "", size: window.frame?.size ?? .zero),
                    open: OpenWindow(bundle: bundle, title: title, window: WindowPreview.windowID(of: window),
                                     pid: pid, launched: start),
                    minimized: window.value(kAXMinimizedAttribute) as? Bool == true,
                    fullScreen: window.value("AXFullScreen") as? Bool == true))
            }
        }
        let existing = Desktops.openWindows(of: Set(starts.keys))
        let open = catalogue.map(\.open)
        var result = [UUID: [Resolved]]()
        for set in sets {
            let matches = WindowSets.resolve(set.entries, among: open, salt: set.id, unread: unread) { window, pid, start in
                existing[window] == pid && WindowSets.sameLaunch(starts[pid], start)
            }
            result[set.id] = zip(set.entries, matches).map { member, match in
                switch match {
                case .elsewhere: return Resolved(member: member, status: .elsewhere, window: nil)
                case .ambiguous: return Resolved(member: member, status: .ambiguous, window: nil)
                case .missing: return Resolved(member: member, status: .missing, window: nil)
                case .open(let index):
                    let window = catalogue[index]
                    return Resolved(member: WindowSets.refreshed(member, to: index, among: open, salt: set.id, unread: unread),
                                    status: window.fullScreen ? .elsewhere : window.minimized ? .minimized : .open,
                                    window: window.fullScreen ? nil : window)
                }
            }
        }
        return result
    }

    private func apply(_ resolved: [UUID: [Resolved]]) {
        for (set, members) in resolved {
            for item in members {
                status[item.member.id] = item.status
                if let title = item.window?.open.title, !title.isEmpty { titles[item.member.id] = title }
            }
            windows[set] = Set(members.compactMap { $0.window?.ref.windowKey })
        }
        WorkspaceStore.shared.follow(resolved.mapValues { $0.map(\.member) })
    }

    /// Looks up every set again, for the Sets view.
    func refresh() {
        guard AXIsProcessTrusted() else { return }
        refreshes += 1
        let turn = refreshes, sets = WorkspaceStore.shared.saved
        queue.async { [weak self] in
            let found = Self.resolve(sets)
            DispatchQueue.main.async {
                guard let self, turn == self.refreshes else { return }
                self.apply(found)
            }
        }
    }

    /// Looks up one set, for a review.
    func find(_ set: SavedWorkspace, then done: @escaping @MainActor ([Resolved]) -> Void) {
        queue.async { [weak self] in
            let found = Self.resolve([set])
            DispatchQueue.main.async {
                self?.apply(found)
                done(found[set.id] ?? [])
            }
        }
    }

    // MARK: Bringing forward and going back

    /// Raising works only in the active app, and an app comes forward with its main window. So the window
    /// is made main before its app is put in front, or another window of that app would come too.
    nonisolated private static func raise(_ window: AXUIElement, pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.35)
        _ = window.set(kAXMainAttribute, true)
        _ = app.set(kAXFrontmostAttribute, true)
        _ = window.set(kAXMainAttribute, true)
        let raised = AXUIElementPerformAction(window, kAXRaiseAction as CFString) == .success
        Thread.sleep(forTimeInterval: 0.06)
        return raised
    }

    private func notify(_ order: String, _ outcome: String, failed: Bool = false) {
        model.message = outcome
        OrderBanner.shared.show(order: order, outcome: outcome, failed: failed, symbol: "square.stack.3d.up", source: "Window Sets")
    }

    /// Whether raising may start now. Says why not when the reason is not plain to see.
    private func ready(_ order: String) -> Bool {
        guard !running, !model.busy, model.window?.attachedSheet == nil, NSApp.modalWindow == nil else { return false }
        guard AXIsProcessTrusted() else {
            notify(order, "Allow Accessibility access for MissionX first.", failed: true)
            return false
        }
        guard MissionControl.root() == nil else {
            notify(order, "Leave Mission Control first, then try again.", failed: true)
            return false
        }
        return true
    }

    private func leavePalette() {
        SlideShow.shared.end()
        FloatingAssistant.shared.dismiss(returnFocus: false)
        guard let window = model.window, window.isVisible else { return }
        window.orderOut(nil)
        model.clear()
    }

    /// `details` is shown in the palette in place of the short outcome.
    func finish(_ order: String, _ outcome: String, failed: Bool = false, details: String? = nil) {
        running = false
        model.busy = false
        notify(order, outcome, failed: failed)
        if let details { model.message = details }
        if model.window?.isVisible == true { model.refresh() }
    }

    func bringForward(_ id: UUID) {
        guard let set = WorkspaceStore.shared.saved.first(where: { $0.id == id }), ready(set.name) else { return }
        running = true
        model.busy = true
        let previous = Desktops.onScreen()
        queue.async { [weak self] in
            let found = Self.resolve([set])[set.id] ?? []
            let open = found.compactMap(\.window)
            // Nothing to raise leaves the screen, and any earlier way back, as it was.
            if !open.isEmpty { DispatchQueue.main.sync { self?.leavePalette() } }

            var shown = [pid_t](), minimized = [(id: CGWindowID?, window: AXUIElement)]()
            for pid in Set(open.map(\.open.pid)) {
                let app = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(app, 0.35)
                if app.value(kAXHiddenAttribute) as? Bool == true, app.set(kAXHiddenAttribute, false) { shown.append(pid) }
            }
            for item in open where item.minimized {
                if item.ref.window.set(kAXMinimizedAttribute, false) { minimized.append((item.open.window, item.ref.window)) }
            }
            if !shown.isEmpty || !minimized.isEmpty { Thread.sleep(forTimeInterval: 0.35) }
            // Read once the windows are back on screen, where closed ones can be told apart.
            let hidden = shown.map { pid in
                Unhidden(pid: pid, launched: NSRunningApplication(processIdentifier: pid).flatMap(Self.launched), windows: Self.allWindows(pid: pid))
            }

            var raised = Set<CGWindowID>(), brought = 0
            for index in WindowSets.raiseOrder(open.map(\.open.window), front: previous.map(\.id)) {
                let item = open[index]
                guard Self.raise(item.ref.window, pid: item.open.pid) else { continue }
                brought += 1
                if let window = item.open.window { raised.insert(window) }
            }
            // A window that did not respond may still have brought its app forward, so look.
            let changed = !hidden.isEmpty || !minimized.isEmpty || raised.count < brought ||
                WindowSets.reorders(raised, front: previous.map(\.id)) ||
                (brought < open.count && Desktops.onScreen().map(\.id) != previous.map(\.id))
            let undo = Undo(previous: previous, raised: raised, minimized: minimized, hidden: hidden)
            let count = brought
            DispatchQueue.main.async {
                guard let self else { return }
                self.apply([set.id: found])
                if changed { self.undo = undo }
                self.finish(set.name, WindowSets.summary(
                    name: set.name, brought: count, elsewhere: found.filter { $0.status == .elsewhere }.count,
                    ambiguous: found.filter { $0.status == .ambiguous }.count,
                    missing: found.filter { $0.status == .missing }.count, failed: open.count - count), failed: count == 0)
            }
        }
    }

    /// Brings one window forward, for the slide show. Its number must still be the same.
    func bringForward(_ ref: WindowRef, id: CGWindowID?, note: String?) {
        let order = ref.displayName
        guard ready(order) else { return }
        running = true
        model.busy = true
        leavePalette()
        queue.async { [weak self] in
            let pid = ref.app.processIdentifier
            var brought = false
            if let id, ref.valid, WindowPreview.windowID(of: ref.window) == id {
                let app = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(app, 0.35)
                let hidden = app.value(kAXHiddenAttribute) as? Bool == true && app.set(kAXHiddenAttribute, false)
                let minimized = ref.window.value(kAXMinimizedAttribute) as? Bool == true && ref.window.set(kAXMinimizedAttribute, false)
                if hidden || minimized { Thread.sleep(forTimeInterval: 0.35) }
                brought = Self.raise(ref.window, pid: pid)
            }
            let done = brought
            DispatchQueue.main.async {
                self?.finish(order, [done ? "Brought this window forward." : "This window did not come forward.", note]
                    .compactMap { $0 }.joined(separator: " "), failed: !done)
            }
        }
    }

    /// One step back: the windows that were in front return to the front, and only what bringing a set
    /// forward opened is minimised or hidden again.
    func goBack() {
        guard let undo, ready("Go Back") else { return }
        running = true
        model.busy = true
        self.undo = nil
        leavePalette()
        queue.async { [weak self] in
            var returned = 0, failed = 0, shown = 0
            for item in undo.minimized {
                let same = item.id == nil || WindowPreview.windowID(of: item.window) == item.id
                if same, item.window.set(kAXMinimizedAttribute, true) { returned += 1 } else { failed += 1 }
            }
            for item in undo.hidden {
                // Hide only the app as it was left. A window opened since then may be in use.
                guard let running = NSRunningApplication(processIdentifier: item.pid), !running.isTerminated else { continue }
                let app = AXUIElementCreateApplication(item.pid)
                AXUIElementSetMessagingTimeout(app, 0.35)
                guard WindowSets.sameLaunch(Self.launched(running), item.launched) else { continue }
                guard let before = item.windows, let now = Self.allWindows(pid: item.pid), now.isSubset(of: before),
                      app.set(kAXHiddenAttribute, true) else { shown += 1; continue }
            }
            // Hiding or minimising picks a new front app a moment later. Let that settle first.
            if !undo.minimized.isEmpty || !undo.hidden.isEmpty { Thread.sleep(forTimeInterval: 0.3) }
            let owners = Dictionary(undo.previous.map { ($0.id, $0.pid) }, uniquingKeysWith: { first, _ in first })
            let (order, cut) = WindowSets.goBackOrder(previous: undo.previous.map(\.id), members: undo.raised)
            var elements = [CGWindowID: AXUIElement]()
            for pid in Set(order.compactMap { owners[$0] }) {
                for window in Self.axWindows(pid: pid) ?? [] {
                    if let id = WindowPreview.windowID(of: window), owners[id] == pid { elements[id] = window }
                }
            }
            for id in order {
                guard let window = elements[id], let pid = owners[id],
                      window.value(kAXMinimizedAttribute) as? Bool != true,
                      Self.raise(window, pid: pid) else { failed += 1; continue }
                returned += 1
            }
            let outcome = WindowSets.goBackSummary(returned: returned, failed: failed, cut: cut, shown: shown), nothing = returned == 0
            DispatchQueue.main.async { self?.finish("Go Back", outcome, failed: nothing) }
        }
    }

    // MARK: Keys

    /// Hot key numbers 1 to 3 belong to the palette and the assistant. See main.swift.
    private static let backNumber: UInt32 = 10
    private static let signature: OSType = 0x4d495358
    private static let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                                 kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
    @Published private var keys: [UInt32: EventHotKeyRef] = [:]
    private var watching: AnyCancellable?

    func start() {
        // The new list arrives before the store holds it, so its count is passed along.
        watching = WorkspaceStore.shared.$saved.map(\.count).removeDuplicates().sink { [weak self] in self?.updateKeys(sets: $0) }
    }

    private func updateKeys(sets: Int? = nil) {
        guard watching != nil || sets != nil else { return }
        let count = min(Self.digits.count, sets ?? WorkspaceStore.shared.saved.count)
        var wanted = [UInt32: Int]()
        for index in 0..<count { wanted[Self.backNumber + 1 + UInt32(index)] = Self.digits[index] }
        if canGoBack { wanted[Self.backNumber] = kVK_ANSI_0 }
        for (number, ref) in keys where wanted[number] == nil {
            UnregisterEventHotKey(ref)
            keys[number] = nil
        }
        for (number, code) in wanted where keys[number] == nil {
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(code), UInt32(controlKey | optionKey), EventHotKeyID(signature: Self.signature, id: number),
                                GetApplicationEventTarget(), 0, &ref)
            if let ref { keys[number] = ref }
        }
    }

    /// The key for a set by its place in the list, when macOS accepted it.
    func key(at index: Int) -> String? {
        keys[Self.backNumber + 1 + UInt32(index)] == nil ? nil : "⌃⌥\(index + 1)"
    }
    var backKey: String? { keys[Self.backNumber] == nil ? nil : "⌃⌥0" }

    /// The hot key number for a digit pressed while MissionX has focus, when that digit is in use.
    func number(forKeyCode code: Int) -> UInt32? {
        if code == kVK_ANSI_0 { return canGoBack ? Self.backNumber : nil }
        guard let index = Self.digits.firstIndex(of: code), index < WorkspaceStore.shared.saved.count else { return nil }
        return Self.backNumber + 1 + UInt32(index)
    }

    /// Any other number is ignored.
    func press(_ number: UInt32) {
        if number == Self.backNumber { goBack(); return }
        let sets = WorkspaceStore.shared.saved
        guard number > Self.backNumber, Int(number - Self.backNumber) <= min(Self.digits.count, sets.count) else { return }
        bringForward(sets[Int(number - Self.backNumber) - 1].id)
    }
}

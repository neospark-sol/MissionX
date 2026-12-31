import AppKit
import Combine

struct BrowserTabResult: Identifiable {
    let id = UUID()
    let title: String
    let appName: String
    fileprivate let window: WindowRef
    fileprivate let element: AXUIElement
}

/// Reads the browser chrome exposed through Accessibility. Web areas are never
/// traversed. Only explicit tab controls can become results or receive a press.
@MainActor
final class BrowserTabs: ObservableObject {
    @Published private(set) var matches: [BrowserTabResult] = []
    @Published private(set) var loading = false
    private var scan: TabScan?
    private var generation = UUID()
    private weak var pendingModel: PaletteModel?
    private let queue = DispatchQueue(label: "org.missionx.MissionX.tabs", qos: .userInitiated)
    private static let browsers: Set<String> = ["com.apple.Safari", "com.google.Chrome"]

    func search(_ query: String, groups: [AppGroup]) {
        stop()
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard query.utf8.count <= 512, words.contains(where: { $0.count >= 2 }), AXIsProcessTrusted() else { return }
        let refs = groups.filter { Self.browsers.contains($0.app.bundleIdentifier ?? "") }
            .flatMap(\.windows).prefix(20)
        let token = generation
        let scan = TabScan()
        self.scan = scan
        loading = true
        queue.async { [weak self] in
            guard !scan.cancelled else { return }
            let deadline = ProcessInfo.processInfo.systemUptime + 1.4
            var found: [BrowserTabResult] = []
            for ref in refs {
                guard !scan.cancelled, ProcessInfo.processInfo.systemUptime < deadline else { break }
                guard ref.valid else { continue }
                for element in Self.controls(in: ref.window, deadline: deadline, cancelled: { scan.cancelled }) {
                    guard let title = Self.label(element), words.allSatisfy({ title.localizedStandardContains($0) }) else { continue }
                    found.append(BrowserTabResult(title: title, appName: ref.app.localizedName ?? "Browser", window: ref, element: element))
                    if found.count == 24 { break }
                }
                if found.count == 24 { break }
            }
            DispatchQueue.main.async {
                guard let self, self.generation == token else { return }
                self.matches = found
                self.loading = false
            }
        }
    }

    func stop() {
        scan?.cancel()
        scan = nil
        generation = UUID()
        pendingModel = nil
        matches = []
        loading = false
    }

    func select(_ result: BrowserTabResult, model: PaletteModel) {
        guard !loading, !model.busy, !model.loading, model.window?.isVisible == true, AXIsProcessTrusted(),
              matches.contains(where: { $0.id == result.id }),
              Self.browsers.contains(result.window.app.bundleIdentifier ?? "") else { return }
        let token = generation
        let scan = TabScan()
        self.scan = scan
        loading = true
        pendingModel = model
        queue.async { [weak self] in
            let ref = result.window
            var pid: pid_t = 0
            let current = Self.controls(in: ref.window, deadline: ProcessInfo.processInfo.systemUptime + 0.6, cancelled: { scan.cancelled })
            let valid = ref.valid && ref.window.value(kAXMinimizedAttribute) as? Bool == false &&
                AXUIElementGetPid(result.element, &pid) == .success && pid == ref.app.processIdentifier &&
                Self.label(result.element) == result.title &&
                current.contains(where: { CFEqual($0, result.element) })
            DispatchQueue.main.async {
                guard let self, let model = self.pendingModel, self.generation == token else { return }
                self.loading = false
                guard valid, model.window?.isVisible == true, AXIsProcessTrusted(), ref.valid, Self.label(result.element) == result.title else {
                    model.message = "That browser tab changed. Search again."
                    return
                }
                guard result.element.press() else {
                    model.message = "The browser could not select that tab. Open its window and try again."
                    return
                }
                self.stop()
                model.focus(ref)
            }
        }
    }

    nonisolated private static func label(_ element: AXUIElement) -> String? {
        let title = (element.title ?? element.value(kAXDescriptionAttribute) as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : String(title.prefix(512))
    }

    nonisolated private static func controls(in window: AXUIElement, deadline: TimeInterval, cancelled: () -> Bool) -> [AXUIElement] {
        var stack: [(AXUIElement, Int, Bool)] = [(window, 0, false)]
        var seen = Set<ElementKey>()
        var tabs: [AXUIElement] = []
        var visits = 0
        while let (element, depth, tabGroup) = stack.popLast() {
            guard !cancelled(), visits < 350, ProcessInfo.processInfo.systemUptime < deadline else { break }
            guard depth < 10, seen.insert(ElementKey(element: element)).inserted else { continue }
            visits += 1
            AXUIElementSetMessagingTimeout(element, 0.06)
            let role = element.role
            guard role != "AXWebArea", role != kAXMenuBarRole, role != kAXMenuRole else { continue }
            if tabGroup && role == kAXRadioButtonRole {
                tabs.append(element)
                if tabs.count == 100 { break }
                continue
            }
            // Do not descend into form controls, links, or content containers.
            let allowed = [kAXWindowRole, kAXGroupRole, kAXTabGroupRole, kAXToolbarRole, kAXSplitGroupRole, kAXScrollAreaRole]
            guard let role, allowed.contains(role) else { continue }
            var children: CFArray?
            guard AXUIElementCopyAttributeValues(element, kAXChildrenAttribute as CFString, 0, 100, &children) == .success,
                  let list = children as? [AXUIElement] else { continue }
            for child in list.reversed() { stack.append((child, depth + 1, tabGroup || role == kAXTabGroupRole)) }
        }
        return tabs
    }
}

private final class TabScan: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    func cancel() { lock.lock(); stopped = true; lock.unlock() }
}

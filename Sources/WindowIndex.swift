import Cocoa

struct WindowRef {
    let app: NSRunningApplication
    let window: AXUIElement
    let title: String
    let size: CGSize

    var valid: Bool {
        var pid: pid_t = 0
        return !app.isTerminated && AXUIElementGetPid(window, &pid) == .success &&
            pid == app.processIdentifier && window.subrole == kAXStandardWindowSubrole &&
            window.value("AXFullScreen") as? Bool != true
    }
    var displayName: String { title.isEmpty ? "Untitled window" : title }
}

enum WindowIndex {
    static func windows(of app: NSRunningApplication) -> [WindowRef] {
        guard app.activationPolicy == .regular, !app.isTerminated else { return [] }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(axApp, 0.35)
        return axApp.windows.compactMap { w in
            guard w.subrole == kAXStandardWindowSubrole,
                  w.value("AXFullScreen") as? Bool != true,
                  w.value(kAXMinimizedAttribute) as? Bool != true, let frame = w.frame else { return nil }
            return WindowRef(app: app, window: w, title: w.title ?? "", size: frame.size)
        }
    }

    // On Tahoe the system-wide AX hit test returns the actual app window even where
    // stacked Mission Control thumbnails overlap. Never guess by dictionary order.
    static func hit(_ point: CGPoint) -> WindowRef? {
        var item: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &item) == .success,
              let item else { return nil }
        let w: AXUIElement
        if item.role == kAXWindowRole { w = item }
        else if let parent = item.value(kAXWindowAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID() {
            w = parent as! AXUIElement
        } else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(w, &pid) == .success, let app = NSRunningApplication(processIdentifier: pid),
              app.activationPolicy == .regular, let frame = w.frame else { return nil }
        let ref = WindowRef(app: app, window: w, title: w.title ?? "", size: frame.size)
        return ref.valid ? ref : nil
    }

    static func matches(_ target: WindowRef, label: String, frame: CGRect) -> Bool {
        let candidate = WindowCandidate(title: target.title, appName: target.app.localizedName ?? "", size: target.size)
        return WindowMatching.bestMatch(label: label, thumbnailAspect: frame.width / max(1, frame.height), in: [candidate]) != nil
    }
}

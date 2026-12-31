import AppKit

@MainActor
enum OfficeControl {
    static func isCurrent(_ ref: WindowRef, _ app: OfficeApp) -> Bool {
        AwayMode.shared.console == .unlocked && AXIsProcessTrusted() && ref.app.bundleIdentifier == app.bundleID &&
        ref.valid && (ref.window.title ?? "") == ref.title &&
        ref.window.value(kAXMinimizedAttribute) as? Bool == false &&
        !ref.window.children.contains { $0.role == kAXSheetRole }
    }

    private static func focused(_ ref: WindowRef, _ app: OfficeApp) -> Bool {
        guard isCurrent(ref, app), ref.app.isActive,
              let win = AXUIElementCreateApplication(ref.app.processIdentifier).value(kAXFocusedWindowAttribute)
        else { return false }
        return CFEqual(win, ref.window)
    }

    static func raise(_ ref: WindowRef, app: OfficeApp) async -> Bool {
        guard isCurrent(ref, app), ref.app.activate() else { return false }
        AXUIElementPerformAction(ref.window, kAXRaiseAction as CFString)
        try? await Task.sleep(for: .milliseconds(240))
        return !Task.isCancelled && focused(ref, app)
    }

    // Only paths in the compiled guide catalog can reach the menu bar.
    static func select(_ guide: OfficeGuide, ref: WindowRef) async -> Bool {
        let path = guide.actionPath
        guard path.count == 2, ["View", "File"].contains(path[0]),
              await raise(ref, app: guide.app),
              let bar = AXUIElementCreateApplication(ref.app.processIdentifier).value(kAXMenuBarAttribute),
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return false }
        let heads = (bar as! AXUIElement).children.filter { $0.title == path[0] }
        guard heads.count == 1, let head = heads.first, head.press() else { return false }
        try? await Task.sleep(for: .milliseconds(160))
        let menus = head.children.filter { $0.role == kAXMenuRole }
        let items = menus.flatMap(\.children).filter {
            $0.role == kAXMenuItemRole && OfficeVision.normalized($0.title ?? "") == OfficeVision.normalized(path[1])
        }
        if !Task.isCancelled, items.count == 1, let item = items.first,
           item.value(kAXEnabledAttribute) as? Bool == true, focused(ref, guide.app), item.press() { return true }
        for menu in menus { AXUIElementPerformAction(menu, kAXCancelAction as CFString) }
        return false
    }

    struct Snapshot {
        let ref: WindowRef
        let frame: CGRect
        let image: CGImage
        let labels: [OfficeLabel]
        let taken: ContinuousClock.Instant
    }

    static func capture(_ ref: WindowRef, app: OfficeApp) async -> Snapshot? {
        guard isCurrent(ref, app), let frame = ref.window.frame,
              let image = await WindowPreview.image(for: ref, maxDimension: 4096)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
              frame.width > 0, frame.height > 0,
              abs(CGFloat(image.width) / CGFloat(image.height) - frame.width / frame.height) < 0.01 else { return nil }
        let taken = ContinuousClock.now
        let labels = await Task.detached(priority: .userInitiated) { (try? OfficeVision.read(image)) ?? [] }.value
        guard !Task.isCancelled, isCurrent(ref, app), ref.window.frame == frame else { return nil }
        return Snapshot(ref: ref, frame: frame, image: image, labels: labels, taken: taken)
    }

    /// A refusal explains which guarantee failed, without logging user content.
    static func click(_ shot: Snapshot, app: OfficeApp, point: CGPoint) async -> String? {
        let ref = shot.ref
        guard shot.taken.duration(to: .now) < .seconds(60) else { return "The preview expired." }
        guard let target = OfficeVision.coordinate(point, frame: shot.frame),
              ref.window.frame == shot.frame else { return "The window moved or resized." }
        guard await raise(ref, app: app) else { return "The chosen window couldn’t be focused." }
        guard let now = await WindowPreview.image(for: ref, maxDimension: 4096)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            else { return "The window couldn’t be captured again." }
        guard OfficeVision.sameTarget(shot.image, now, point: point) else { return "The marked area changed." }
        // Ask Office for an accessible control at the marked point. Some
        // spreadsheet cells and custom canvases only accept real mouse events.
        let axApp = AXUIElementCreateApplication(ref.app.processIdentifier)
        AXUIElementSetMessagingTimeout(axApp, 0.25)
        var hit: AXUIElement?
        AXUIElementCopyElementAtPosition(axApp, Float(target.x), Float(target.y), &hit)
        if let parent = hit?.value(kAXWindowAttribute), !CFEqual(parent, ref.window) {
            return "A different window owns the marked control."
        }
        guard ref.window.frame == shot.frame, focused(ref, app), !Task.isCancelled,
              shot.taken.duration(to: .now) < .seconds(60),
              WindowPreview.ownsPoint(target, ref: ref) else { return "The selected window is no longer visible at this point." }
        if let hit, [kAXButtonRole, kAXRadioButtonRole, kAXCheckBoxRole, "AXTab"].contains(hit.role ?? ""),
           hit.frame?.contains(target) == true {
            guard hit.value(kAXEnabledAttribute) as? Bool != false else { return "That control is disabled." }
            // A timeout can mean a press was already delivered. Never retry it.
            return hit.press() ? nil : "The app didn’t confirm the press. Check the result first."
        }
        guard let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: target, mouseButton: .left),
              let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: target, mouseButton: .left),
              !CGEventSource.buttonState(.combinedSessionState, button: .left),
              ref.app.isActive, WindowPreview.ownsPoint(target, ref: ref) else { return "Check the active window and release the mouse." }
        // Process-directed events omit the window routing that Office's drawing
        // surface needs. Post a single pair only at the freshly verified point.
        for event in [down, up] {
            event.flags = []
            event.setIntegerValueField(.mouseEventClickState, value: 1)
            event.post(tap: .cghidEventTap)
        }
        return nil
    }
}

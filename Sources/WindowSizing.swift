import AppKit

extension PaletteModel {
    func resizeWindows(_ refs: [WindowRef], in group: AppGroup, minimize: Bool) {
        guard AXIsProcessTrusted(), !busy, !loading, !refs.isEmpty,
              self.group?.token == group.token,
              Set(refs.map(\.windowKey)).count == refs.count,
              refs.allSatisfy({ ref in
                  ref.app == group.app && group.windows.contains { CFEqual($0.window, ref.window) }
              }) else { return }
        let screens = NSScreen.screens
        let top = screens.first?.frame.maxY ?? 0
        let bounds = screens.map { screen in
            (frame: CGRect(x: screen.frame.minX, y: top - screen.frame.maxY,
                           width: screen.frame.width, height: screen.frame.height),
             visible: CGRect(x: screen.visibleFrame.minX, y: top - screen.visibleFrame.maxY,
                             width: screen.visibleFrame.width, height: screen.visibleFrame.height))
        }
        busy = true
        message = minimize ? "Minimising windows…" : "Filling windows on their current displays…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let live = WindowIndex.windows(of: group.app)
            func valid(_ ref: WindowRef, among windows: [WindowRef]) -> Bool {
                ref.valid && ref.window.title ?? "" == ref.title &&
                    ref.window.value(kAXMinimizedAttribute) as? Bool == false &&
                    windows.contains { CFEqual($0.window, ref.window) }
            }
            var completed = 0
            var reason = ""
            if !refs.allSatisfy({ valid($0, among: live) }) {
                reason = "A window changed. Please choose again."
            } else {
                for ref in refs {
                    AXUIElementSetMessagingTimeout(ref.window, 0.35)
                    guard AXIsProcessTrusted(), valid(ref, among: WindowIndex.windows(of: group.app)) else {
                        reason = "A window changed. The remaining windows were left alone."
                        break
                    }
                    let success: Bool
                    if minimize {
                        if WindowSizing.settable(kAXMinimizedAttribute, on: ref.window) {
                            _ = ref.window.set(kAXMinimizedAttribute, true)
                            success = WindowSizing.waitForChange {
                                ref.window.value(kAXMinimizedAttribute) as? Bool == true
                            }
                        } else { success = false }
                    } else if let original = ref.window.frame,
                              let target = WindowSizing.destination(original, screens: bounds) {
                        success = WindowSizing.fill(ref.window, to: target, original: original)
                    } else {
                        success = false
                    }
                    guard success else {
                        reason = minimize ? "This window could not be minimised. Check its app before trying again." :
                            "This window could not fill its display. It may have a fixed size or an ambiguous display."
                        break
                    }
                    completed += 1
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                self.message = "\(minimize ? "Minimised" : "Filled") \(WindowLayout.count(completed))." + (reason.isEmpty ? "" : " " + reason)
                if self.window?.isVisible == true { self.refresh() }
            }
        }
    }
}

private enum WindowSizing {
    // AX writes can return while the Dock is still animating. Poll the current
    // window off the main thread without reissuing the action.
    static func waitForChange(_ done: () -> Bool) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + 1.5
        repeat {
            if done() { return true }
            Thread.sleep(forTimeInterval: 0.05)
        } while ProcessInfo.processInfo.systemUptime < deadline
        return done()
    }

    static func settable(_ attribute: String, on window: AXUIElement) -> Bool {
        var value = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(window, attribute as CFString, &value) == .success && value.boolValue
    }

    static func destination(_ window: CGRect, screens: [(frame: CGRect, visible: CGRect)]) -> CGRect? {
        let ranked = screens.map { screen -> (area: CGFloat, visible: CGRect) in
            let overlap = window.intersection(screen.frame)
            return (overlap.isNull ? 0 : overlap.width * overlap.height, screen.visible)
        }.sorted { $0.area > $1.area }
        guard let first = ranked.first, first.area > 0,
              ranked.count == 1 || first.area > ranked[1].area,
              first.visible.width > 0, first.visible.height > 0 else { return nil }
        return first.visible
    }

    static func fill(_ window: AXUIElement, to target: CGRect, original: CGRect) -> Bool {
        guard settable(kAXPositionAttribute, on: window), settable(kAXSizeAttribute, on: window) else { return false }
        func position(_ point: CGPoint) -> Bool {
            var point = point
            guard let value = AXValueCreate(.cgPoint, &point) else { return false }
            return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) == .success
        }
        var size = target.size
        guard let value = AXValueCreate(.cgSize, &size), position(target.origin) else { return false }
        guard AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value) == .success else {
            _ = position(original.origin)
            return false
        }
        return waitForChange {
            guard let actual = window.frame else { return false }
            return abs(actual.minX - target.minX) <= 2 && abs(actual.minY - target.minY) <= 2 &&
                abs(actual.width - target.width) <= 2 && abs(actual.height - target.height) <= 2
        }
    }
}

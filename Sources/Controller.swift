import Cocoa

/// Observes trackpad touches (listen-only). Note: don't tap the Dock's private swipe events (type 30)
/// instead; any tap on them, even listen-only, stops an auto-hidden Dock from revealing on hover.
private func touchTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if let refcon { Unmanaged<Controller>.fromOpaque(refcon).takeUnretainedValue().handleTouches(type: type, event: event) }
    return Unmanaged.passUnretained(event)
}

/// Mission Control grabs mouse clicks itself, so the overlay panels never see them.
/// A session event tap sees clicks first: clicks on a visible ✕ are swallowed and handled here.
private func eventTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let controller = Unmanaged<Controller>.fromOpaque(refcon).takeUnretainedValue()
    return controller.handle(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
}

final class Controller {
    private struct Thumb {
        let key: ElementKey
        let element: AXUIElement
        let frame: CGRect
        let panel: WindowButtonsPanel
    }

    private var thumbs: [ElementKey: Thumb] = [:]
    private var timer: Timer?
    /// Filters clicks; only enabled while Mission Control is open.
    private var tap: CFMachPort?
    private var touchTap: CFMachPort?
    private var swallowingMouseUp = false
    /// Consecutive ticks in which no thumbnail moved. Mission Control animates thumbnails on the way
    /// in and out (and follows your fingers during a swipe), so ✕ buttons only show once everything is still.
    private var stillTicks = 0
    /// A 3-finger swipe is under way. It can pause mid-way with the thumbnails standing still, and
    /// macOS keeps following it if some fingers lift, so it only counts as over once every finger is up.
    private var swiping = false
    private var fingersDown = 0
    private var isSettled: Bool { stillTicks >= 2 && !swiping }
    private var badges: [PaletteBadge] = []
    private var swallowingMiddleUp = false
    private var busy = false
    var openPalette: (() -> Void)?

    func start() { schedule(after: 0.1) }

    /// Polls fast while Mission Control is open so buttons vanish as soon as it starts closing.
    private func schedule(after interval: TimeInterval) {
        let t = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.tick()
            self.schedule(after: self.thumbs.isEmpty ? 0.1 : 0.03)
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func installTapsIfNeeded() {
        if tap == nil {
            let mask = [CGEventType.leftMouseDown, .leftMouseUp, .keyDown, .scrollWheel,
                        .otherMouseDown, .otherMouseUp]
                .reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
            tap = makeTap(mask: mask, options: .defaultTap, callback: eventTapCallback)
            if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        }
        if touchTap == nil {
            touchTap = makeTap(mask: 1 << CGEventMask(NSEvent.EventType.gesture.rawValue), options: .listenOnly,
                               callback: touchTapCallback)
        }
    }

    private func makeTap(mask: CGEventMask, options: CGEventTapOptions, callback: CGEventTapCallBack) -> CFMachPort? {
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: options,
                                           eventsOfInterest: mask, callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return port
    }

    private func setClickTapEnabled(_ enabled: Bool) {
        guard let tap, CGEvent.tapIsEnabled(tap: tap) != enabled else { return }
        CGEvent.tapEnable(tap: tap, enable: enabled)
    }

    private func tick() {
        guard AXIsProcessTrusted() else { return clear() }
        installTapsIfNeeded()
        guard tap != nil else { return clear() }
        let roots = MissionControl.roots()
        guard !roots.isEmpty else { return clear() }
        setClickTapEnabled(true)

        if badges.isEmpty { badges = NSScreen.screens.map(PaletteBadge.init) }
        let size = CGFloat(Settings.buttonSize.rawValue), corner = Settings.corner
        var next: [ElementKey: Thumb] = [:]
        for element in roots.flatMap(MissionControl.thumbnails(in:)) {
            guard let frame = element.frame else { continue }
            let key = ElementKey(element: element)
            let fittedSize = min(size, floor((frame.width - 6) / 3.7))
            let panel: WindowButtonsPanel
            if let existing = thumbs[key]?.panel, existing.size == fittedSize {
                panel = existing
            } else {
                thumbs[key]?.panel.orderOut(nil)
                panel = WindowButtonsPanel(size: fittedSize)
            }
            panel.place(on: frame, corner: corner)
            next[key] = Thumb(key: key, element: element, frame: frame, panel: panel)
        }
        for (key, old) in thumbs where next[key] == nil { old.panel.orderOut(nil) }
        let moved = next.count != thumbs.count || next.contains { $0.value.frame != thumbs[$0.key]?.frame }
        stillTicks = moved ? 0 : stillTicks + 1
        thumbs = next
        for badge in badges {
            if isSettled && !badge.isVisible { badge.orderFrontRegardless() }
            if !isSettled && badge.isVisible { badge.orderOut(nil) }
        }
        updateHover(at: CGEvent(source: nil)?.location ?? .zero)
    }

    /// Buttons show on the thumbnail under the pointer (or on all of them, if configured),
    /// and only while Mission Control is at rest.
    private func updateHover(at point: CGPoint) {
        // Stacked thumbnails share screen coordinates. Pick only the visible app
        // window on the polling timer, never by making a blocking AX call in a tap.
        let underPointer = thumbs.values.filter { $0.frame.contains(point) }
        let showAll = Settings.alwaysShow
        var focused = underPointer.first?.key
        if isSettled && underPointer.count > 1 {
            focused = nil
            if let target = WindowIndex.hit(point) {
                let matches = underPointer.filter {
                    WindowIndex.matches(target, label: $0.element.title ?? "", frame: $0.frame)
                }
                if matches.count == 1 { focused = matches[0].key }
            }
        }
        for thumb in thumbs.values {
            let stacked = showAll && underPointer.contains { $0.key == thumb.key }
            let active = isSettled && ((showAll && !stacked) || thumb.key == focused)
            thumb.panel.updateHover(at: active ? point : nil)
            if active, !thumb.panel.isVisible {
                thumb.panel.orderFrontRegardless()
            }
            if !active, thumb.panel.isVisible { thumb.panel.orderOut(nil) }
        }
    }

    /// Returns true when the event should be swallowed.
    fileprivate func handle(type: CGEventType, event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap, !thumbs.isEmpty { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .leftMouseDown:
            if badges.contains(where: { $0.isVisible && $0.hitRect.contains(event.location) }) {
                swallowingMouseUp = true
                DispatchQueue.main.async { [weak self] in self?.openPalette?() }
                return true
            }
            let hits = thumbs.values.filter { $0.panel.isVisible && $0.panel.button(at: event.location) != nil }
            guard !hits.isEmpty else { hideUntilSettled(); return false }
            swallowingMouseUp = true
            guard hits.count == 1, let thumb = hits.first, let button = thumb.panel.button(at: event.location) else {
                NSSound.beep()
                return true
            }
            request(button.action, at: event.location, expected: thumb.key)
            return true
        case .otherMouseDown:
            guard Settings.middleClick, event.getIntegerValueField(.mouseEventButtonNumber) == 2,
                  isSettled, thumbs.values.contains(where: { $0.frame.contains(event.location) }) else { return false }
            swallowingMiddleUp = true
            request(.close, at: event.location)
            return true
        case .otherMouseUp:
            guard event.getIntegerValueField(.mouseEventButtonNumber) == 2 else { return false }
            defer { swallowingMiddleUp = false }
            return swallowingMiddleUp
        case .keyDown:
            let mods = event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
            if mods == [.maskControl, .maskAlternate], event.getIntegerValueField(.keyboardEventKeycode) == 7 {
                if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                    DispatchQueue.main.async { [weak self] in self?.openPalette?() }
                }
                return true
            }
            if let action = Self.shortcut(event) {
                if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 && isSettled {
                    request(action, at: event.location)
                }
                return true
            }
            hideUntilSettled()
            return false
        case .scrollWheel: // space switching, or the start of a swipe
            if !thumbs.isEmpty { hideUntilSettled() }
            return false
        case .leftMouseUp:
            defer { swallowingMouseUp = false }
            return swallowingMouseUp
        default:
            return false
        }
    }

    private static func shortcut(_ event: CGEvent) -> WindowAction? {
        let mods = event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
        let style = Settings.shortcuts
        guard (style == .command && mods == .maskCommand) ||
              (style == .controlOption && mods == [.maskControl, .maskAlternate]) else { return nil }
        let typed = NSEvent(cgEvent: event)?.charactersIgnoringModifiers?.lowercased() ?? ""
        switch typed {
        case "w": return .close
        case "m": return .minimize
        default: return nil
        }
    }

    fileprivate func handleTouches(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput, let touchTap {
            CGEvent.tapEnable(tap: touchTap, enable: true)
            return
        }
        guard let ns = NSEvent(cgEvent: event), ns.type == .gesture else { return }
        // Some gesture events carry no touch data at all; they'd otherwise read as "all fingers lifted".
        guard !ns.touches(matching: .any, in: nil).isEmpty else { return }
        let count = ns.touches(matching: .touching, in: nil).count
        guard count != fingersDown else { return }
        fingersDown = count
        if count >= 3 {
            swiping = true
            hideUntilSettled()
        } else if count == 0 && swiping {
            swiping = false
            stillTicks = 0 // Mission Control keeps animating after the fingers lift
        }
    }

    private func hideUntilSettled() {
        stillTicks = 0
        thumbs.values.forEach { $0.panel.orderOut(nil) }
    }

    private func request(_ action: WindowAction, at point: CGPoint, expected: ElementKey? = nil) {
        guard isSettled, !busy else { return }
        let candidates = thumbs.values.filter { $0.frame.contains(point) && (expected == nil || $0.key == expected) }
        guard !candidates.isEmpty else { NSSound.beep(); return }
        busy = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            defer { self.busy = false }
            guard self.isSettled, MissionControl.root() != nil, let target = WindowIndex.hit(point) else {
                NSSound.beep(); return
            }
            let matches = candidates.filter {
                self.thumbs[$0.key]?.frame == $0.frame && $0.element.frame == $0.frame &&
                    WindowIndex.matches(target, label: $0.element.title ?? "", frame: $0.frame)
            }
            guard matches.count == 1, let thumb = matches.first, target.valid,
                  target.window.value(kAXMinimizedAttribute) as? Bool != true else { NSSound.beep(); return }
            let window = target.window
            let ok: Bool
            switch action {
            case .close: ok = window.pressButton(kAXCloseButtonAttribute)
            case .minimize: ok = window.set(kAXMinimizedAttribute, true) || window.pressButton(kAXMinimizeButtonAttribute)
            case .fullScreen:
                ok = thumb.element.press()
                if ok { self.enterFullScreen(window, of: target.app, deadline: Date().addingTimeInterval(2)) }
            }
            if ok || (action == .close && target.app.isTerminated) {
                self.hideUntilSettled()
                if action == .close {
                    self.refreshOverviewHover(after: target, at: point, remaining: 6)
                }
            } else { NSSound.beep() }
        }
    }

    // The overview host can keep its selection outline after an Accessibility
    // close because it never received the intercepted click. Refresh only that
    // host at the unchanged pointer location once the target has disappeared.
    private func refreshOverviewHover(after target: WindowRef, at point: CGPoint, remaining: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) { [weak self] in
            guard let self, !self.swiping, !self.thumbs.isEmpty,
                  CGEvent(source: nil)?.location == point, let root = MissionControl.root() else { return }
            if self.swallowingMouseUp || self.swallowingMiddleUp || !self.isSettled || target.valid {
                if remaining > 0 { self.refreshOverviewHover(after: target, at: point, remaining: remaining - 1) }
                return
            }
            var host: pid_t = 0
            guard AXUIElementGetPid(root, &host) == .success, host > 1,
                  CGEvent(source: nil)?.location == point else { return }
            CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point,
                    mouseButton: .left)?.postToPid(host)
        }
    }

    /// Waits for Mission Control to close, then makes the window full screen.
    private func enterFullScreen(_ window: AXUIElement, of app: NSRunningApplication, deadline: Date) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            if MissionControl.root() != nil {
                if Date() < deadline { self.enterFullScreen(window, of: app, deadline: deadline) } else { NSSound.beep() }
                return
            }
            // Let the exit animation finish before starting the full-screen one.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                app.activate()
                _ = window.set(kAXMainAttribute, true)
                AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                if !window.set("AXFullScreen", true) && !window.pressButton(kAXFullScreenButtonAttribute) {
                    NSSound.beep()
                }
            }
        }
    }

    private func clear() {
        setClickTapEnabled(false)
        badges.forEach { $0.orderOut(nil) }
        badges.removeAll()
        swallowingMouseUp = false
        swallowingMiddleUp = false
        stillTicks = 0
        thumbs.values.forEach { $0.panel.orderOut(nil) }
        thumbs.removeAll()
    }
}

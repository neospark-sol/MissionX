import Cocoa

/// Only ever targets our disposable fixture. Start the built fixture first.
/// No Mission Control interactions unless explicitly requested with an argument.
@main
struct FixtureProbe {
    static func main() {
        guard AXIsProcessTrusted() else { print("Test runner requires Accessibility"); exit(1) }
        let fixtures = NSRunningApplication.runningApplications(withBundleIdentifier: "org.missionx.MissionXFixture")
        guard fixtures.count == 1, let app = fixtures.first,
              app.executableURL?.lastPathComponent == "WindowFixture" else { print("Start exactly one fixture"); exit(1) }
        let refs = WindowIndex.windows(of: app)
        guard refs.allSatisfy({ $0.title.hasPrefix("MissionX Test ") }) else { print("Unexpected fixture"); exit(1) }
        let action = CommandLine.arguments.dropFirst().first ?? "list"
        let tiles = MissionControl.roots().flatMap(MissionControl.thumbnails(in:))
        print("windows", refs.map(\.title), "locations", Desktops.locations(pid: app.processIdentifier))
        let targets = tiles.filter { $0.title?.hasPrefix("MissionX Test ") == true }
        guard action != "list" else { return }
        guard let tile = targets.first(where: { $0.title == "MissionX Test " + (CommandLine.arguments.last ?? "") }),
              let frame = tile.frame, let title = tile.title else { print("missing target"); exit(2) }
        let point = CGPoint(x: frame.minX + 15, y: frame.minY + 15)
        guard let hit = WindowIndex.hit(point), hit.app == app, hit.title == title,
              WindowIndex.matches(hit, label: title, frame: frame) else { print("hit does not match",frame,WindowIndex.hit(point)?.size ?? .zero); exit(2) }
        print("target",title,point,frame,hit.size)
        func post(_ type: CGEventType, _ button: CGMouseButton) {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)?.post(tap: .cghidEventTap)
        }
        post(.mouseMoved,.left)
        Thread.sleep(forTimeInterval: 0.3)
        let overlays = (CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String:Any]] ?? [])
            .filter { ($0[kCGWindowOwnerName as String] as? String) == "MissionX" }
            .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
        let afterHit = WindowIndex.hit(point)
        print("stable", MissionControl.root() != nil, tile.frame == frame,
              afterHit?.app == app, afterHit?.title == title, afterHit.map { CFEqual($0.window, hit.window) } ?? false,
              overlays.contains(where: { $0.width < 110 && $0.contains(point) }), CGEvent(source:nil)?.location == point)
        guard MissionControl.root() != nil, tile.frame == frame, let current = WindowIndex.hit(point),
              current.app == app, current.title == title, CFEqual(current.window,hit.window),
              overlays.contains(where: { $0.width < 110 && $0.contains(point) }),
              CGEvent(source:nil)?.location == point else { print("No stable MissionX overlay on test window"); exit(3) }
        switch action {
        case "red":
            post(.leftMouseDown,.left); post(.leftMouseUp,.left)
        case "middle":
            post(.otherMouseDown,.center); post(.otherMouseUp,.center)
        case "key", "minimize":
            guard NSWorkspace.shared.frontmostApplication == app else { print("fixture not frontmost"); exit(4) }
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource:nil,virtualKey:action == "key" ? 13 : 46,keyDown:down)!
                event.flags = .maskCommand
                event.location = point
                event.post(tap:.cghidEventTap)
            }
        default: return
        }
        Thread.sleep(forTimeInterval: 0.7)
        let after = WindowIndex.windows(of:app)
        let remaining = Set(after.map(\.title))
        let expected = Set(refs.map(\.title)).subtracting([title])
        print("remaining",remaining,"Mission Control open",MissionControl.root() != nil)
        guard remaining == expected else { exit(5) }
    }
}

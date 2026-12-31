import AppKit
import Foundation

// Standalone fixture: swiftc WindowFixture.swift -o WindowFixture -framework AppKit

func log(_ message: String) {
    FileHandle.standardOutput.write(Data((message + "\n").utf8))
}

final class FixtureDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var windows: [NSWindow] = []
    private var openWindows = Set<ObjectIdentifier>()
    private var identities: [ObjectIdentifier: String] = [:]
    private var exitTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        log("application launched pid=\(ProcessInfo.processInfo.processIdentifier)")
        let duplicates = CommandLine.arguments.contains("--duplicates")
        for (index, name) in ["Alpha", "Bravo", "Charlie"].enumerated() {
            let window = NSWindow(
                contentRect: NSRect(x: 160 + index * 100, y: 200 + index * 70,
                                    width: 480, height: 280),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered, defer: false
            )
            window.title = "MissionX Test \(duplicates && index == 1 ? "Alpha" : name)"
            window.isReleasedWhenClosed = false
            window.delegate = self
            let id = ObjectIdentifier(window)
            identities[id] = "\(name) title=\(window.title) windowNumber=\(window.windowNumber)"
            openWindows.insert(id)
            windows.append(window)
            let label = NSTextField(labelWithString: "Fixture window \(name)")
            label.frame = NSRect(x: 24, y: 120, width: 400, height: 30)
            window.contentView?.addSubview(label)
            window.makeKeyAndOrderFront(nil)
            log("window opened \(identities[id]!)")
        }
        NSApp.activate(ignoringOtherApps: true)
        exitTimer = Timer.scheduledTimer(withTimeInterval: 600, repeats: false) { _ in
            log("application timeout after 600 seconds")
            NSApp.terminate(nil)
        }
    }

    private func identity(_ notification: Notification) -> String {
        guard let window = notification.object as? NSWindow else { return "unknown" }
        return identities[ObjectIdentifier(window)] ?? "unknown"
    }

    func windowWillMiniaturize(_ notification: Notification) {
        log("window minimize requested \(identity(notification))")
    }

    func windowDidMiniaturize(_ notification: Notification) {
        log("window minimized \(identity(notification))")
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        log("window restored \(identity(notification))")
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, openWindows.contains(ObjectIdentifier(closing)) else { return }
        log("window closed \(identity(notification))")
        if let window = notification.object as? NSWindow {
            openWindows.remove(ObjectIdentifier(window))
        }
        if openWindows.isEmpty {
            log("application all windows closed")
            NSApp.terminate(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        exitTimer?.invalidate()
        log("application terminating")
    }
}

let application = NSApplication.shared
let fixtureDelegate = FixtureDelegate()
application.setActivationPolicy(.regular)
application.delegate = fixtureDelegate
application.run()

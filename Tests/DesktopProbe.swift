import AppKit

/// Read-only probe. It never invokes gather or launches an application.
@main
enum DesktopProbe {
    static func main() {
        for desktop in Desktops.list() {
            print("\(desktop.name): id=\(desktop.id) current=\(desktop.current)")
        }
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            print("\(app.localizedName ?? "Unknown") pid=\(app.processIdentifier): \(Desktops.locations(pid: app.processIdentifier))")
        }
    }
}

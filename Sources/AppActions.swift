import AppKit
import SwiftUI

struct AppActionsMenu: View {
    @ObservedObject var model: PaletteModel
    let group: AppGroup
    @State private var pending = false

    var body: some View {
        Menu {
            Button("Restart \(group.name)…") { confirm(restart: true) }
            Button("Force Quit \(group.name)…", role: .destructive) { confirm(restart: false) }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("More actions for \(group.name)")
        .help("Restart or force quit \(group.name)")
        .disabled(pending || model.busy || model.loading || !AppActions.allowed(group.app))
    }

    private func confirm(restart: Bool) {
        guard !pending, !model.busy, !model.loading,
              model.group?.token == group.token, AppActions.allowed(group.app),
              let window = model.window, window.attachedSheet == nil else { return }
        let target = AppActions.Target(group.app)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = restart ? "Restart \(group.name)?" : "Force quit \(group.name)?"
        alert.informativeText = restart
            ? "MissionX will ask this app to quit, wait for it to exit, then reopen the same app. Check the app for any save prompts. If it stays open, restart will stop."
            : "All windows in this \(group.name) process will close immediately. Unsaved work may be lost. This cannot be undone."
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
        alert.addButton(withTitle: restart ? "Restart" : "Force Quit").hasDestructiveAction = true
        alert.beginSheetModal(for: window) { result in
            guard result == .alertSecondButtonReturn,
                  model.group?.token == group.token, !model.busy,
                  target.matches(), AppActions.allowed(group.app) else { return }
            pending = true
            Task { @MainActor in
                await AppActions.perform(target, restart: restart, model: model)
                pending = false
            }
        }
    }
}

@MainActor
private enum AppActions {
    private static var running = Set<pid_t>()

    struct Target {
        let app: NSRunningApplication
        let date: Date?
        let url: URL?
        let executable: URL?
        let bundleID: String?
        let name: String
        init(_ app: NSRunningApplication) {
            self.app = app
            date = app.launchDate
            url = app.bundleURL?.resolvingSymlinksInPath()
            executable = app.executableURL?.resolvingSymlinksInPath()
            bundleID = app.bundleIdentifier
            name = app.localizedName ?? "the app"
        }
        func matches() -> Bool {
            guard !app.isTerminated, let date, let url, let executable,
                  let current = NSRunningApplication(processIdentifier: app.processIdentifier) else { return false }
            return current.launchDate == date && current.bundleURL?.resolvingSymlinksInPath() == url &&
                current.executableURL?.resolvingSymlinksInPath() == executable && current.bundleIdentifier == bundleID
        }
    }

    static func allowed(_ app: NSRunningApplication) -> Bool {
        let protected = ["com.apple.finder", "com.apple.dock", "com.apple.loginwindow",
                         "com.apple.systemuiserver", "com.apple.controlcenter", Bundle.main.bundleIdentifier?.lowercased() ?? "org.missionx.missionx"]
        guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              app.processIdentifier > 1, app.activationPolicy == .regular, !app.isTerminated,
              app.launchDate != nil, let url = app.bundleURL?.resolvingSymlinksInPath(),
              let executable = app.executableURL?.resolvingSymlinksInPath(),
              let id = app.bundleIdentifier, !protected.contains(id.lowercased()),
              !url.path.hasPrefix("/System/Library/"),
              executable.path.hasPrefix(url.path + "/"), url.pathExtension.lowercased() == "app" else { return false }
        return true
    }

    static func perform(_ target: Target, restart: Bool, model: PaletteModel) async {
        let pid = target.app.processIdentifier
        guard target.matches(), allowed(target.app), running.insert(pid).inserted else {
            model.message = "The app changed or already has an action in progress. Please choose it again."
            return
        }
        defer { running.remove(pid) }
        let accepted = restart ? target.app.terminate() : target.app.forceTerminate()
        guard accepted else {
            model.message = "\(target.name) did not accept the \(restart ? "quit" : "force quit") request."
            return
        }
        model.message = restart ? "Waiting for \(target.name) to quit. Check for a save prompt." : "Waiting for \(target.name) to exit…"
        let deadline = Date().addingTimeInterval(restart ? 15 : 5)
        while !target.app.isTerminated && Date() < deadline {
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        guard target.app.isTerminated else {
            model.message = "\(target.name) is still open. \(restart ? "Restart stopped. Check the app for a save prompt." : "Check the app before trying again.")"
            return
        }
        guard restart else {
            model.message = "\(target.name) exited."
            if model.window?.isVisible == true { model.refresh() }
            return
        }
        guard let url = target.url, let id = target.bundleID,
              let bundle = Bundle(url: url), bundle.bundleIdentifier == id,
              bundle.executableURL?.resolvingSymlinksInPath() == target.executable else {
            model.message = "\(target.name) exited, but its app location changed. Open it manually."
            if model.window?.isVisible == true { model.refresh() }
            return
        }
        // Login items or the app's own helper may have already relaunched it.
        if NSWorkspace.shared.runningApplications.contains(where: {
            !$0.isTerminated && $0.bundleURL?.resolvingSymlinksInPath() == url
        }) {
            model.message = "\(target.name) is already running again."
            if model.window?.isVisible == true { model.refresh() }
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
            model.message = "Reopened \(target.name)."
        } catch {
            model.message = "\(target.name) exited, but could not reopen. Open it manually."
        }
        if model.window?.isVisible == true { model.refresh() }
    }
}

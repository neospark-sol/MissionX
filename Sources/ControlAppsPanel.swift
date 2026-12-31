import AppKit
import SwiftUI

/// Where the owner ticks the apps a chat may control. No chat tool reads or changes this list.
@MainActor final class ControlAppsPanel {
    static let shared = ControlAppsPanel()
    private lazy var panel: NSWindow = {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 560), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "MissionX • Apps a Chat May Control"
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]
        window.contentView = NSHostingView(rootView: ControlAppsView(store: .shared))
        window.contentMinSize = NSSize(width: 380, height: 360)
        window.center()
        return window
    }()
    func show() {
        ControlAppsStore.shared.reload()
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }
}

@MainActor final class ControlAppsStore: ObservableObject {
    static let shared = ControlAppsStore()
    @Published private(set) var apps = [InstalledApp]()
    @Published private(set) var chosen = Set<String>()
    @Published private(set) var loading = false

    func reload() {
        chosen = RemoteOptions.controlApps
        guard !loading else { return }
        loading = true
        Task {
            apps = await Task.detached { InstalledLibrary.scan() }.value
            loading = false
        }
    }
    func set(_ app: InstalledApp, _ on: Bool) {
        guard !on || !ControlPolicy.blocked(app.id) else { return }
        var now = RemoteOptions.controlApps
        if on { now.insert(app.id) } else { now.remove(app.id) }
        RemoteOptions.controlApps = now
        chosen = now
        AppControl.shared.recheck()
    }
}

private struct ControlAppsView: View {
    @ObservedObject var store: ControlAppsStore
    @State private var search = ""
    private var shown: [InstalledApp] {
        let words = search.trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? store.apps : store.apps.filter { $0.name.localizedStandardContains(words) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("A chat you unlock can see the windows of the apps you tick, and click and type in them.").fixedSize(horizontal: false, vertical: true)
            if !RemoteOptions.appControl {
                Text("App Control is off. Turn on Allow App Control from Chats in the menu to use this list.").font(.callout).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TextField("Search apps", text: $search).textFieldStyle(.roundedBorder)
            if store.loading && store.apps.isEmpty { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                List(shown) { app in
                    let blocked = ControlPolicy.blocked(app.id)
                    HStack {
                        Toggle(app.name, isOn: Binding(get: { !blocked && store.chosen.contains(app.id) }, set: { store.set(app, $0) }))
                            .disabled(blocked)
                        Spacer()
                        if blocked { Text("Blocked").font(.callout).foregroundStyle(.secondary) }
                    }
                }
            }
            Text("Blocked apps can run commands, hold passwords or reach another computer.").font(.caption).foregroundStyle(.secondary)
        }.padding(16).frame(minWidth: 380, minHeight: 360)
    }
}

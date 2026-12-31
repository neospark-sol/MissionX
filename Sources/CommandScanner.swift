import AppKit
import ApplicationServices
import CoreSpotlight

/// Reads what a running app offers, without opening or pressing anything. The menu bar
/// is read once for each version of an app and kept on this Mac. Buttons are read from
/// the window in front each time, because they change with what the window shows.
@MainActor enum CommandScanner {
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(Bundle.main.bundleIdentifier ?? "org.missionx.MissionX", isDirectory: true)
        .appendingPathComponent("Commands", isDirectory: true)
    static func file(_ app: InstalledApp) -> URL { folder.appendingPathComponent(app.id + ".json") }

    /// The kept index, only while it matches the app version that is installed now.
    static func saved(_ app: InstalledApp) -> CommandIndex? {
        guard InstalledLibrary.validID(app.id), let data = try? Data(contentsOf: file(app)), data.count <= 4_000_000,
              let index = try? JSONDecoder().decode(CommandIndex.self, from: data), index.format == CommandIndex.current,
              index.app == app.id, index.version == app.version, !index.commands.isEmpty,
              // A kept file that is not what a scan writes is thrown away and the app is scanned again.
              index.commands.allSatisfy({ command in
                  command.kind == .menu && (2...5).contains(command.path.count) &&
                      command.path.allSatisfy { $0.utf8.count <= 64 && !CommandIndex.plain($0).isEmpty }
              }) else { return nil }
        return index
    }

    /// The app's commands: the kept index, or one scan of its menus and help that is then kept.
    static func index(_ app: InstalledApp, live: NSRunningApplication) async -> CommandIndex? {
        if let kept = saved(app) { return kept }
        let process = live.processIdentifier
        // Reading the menus and the help, and matching one to the other, is kept off the
        // main thread, so the panel and its Stop button answer while a slow app is read.
        let (index, complete) = await Task.detached { () -> (CommandIndex?, Bool) in
            let scan = menus(process)
            guard !scan.items.isEmpty else { return (nil, false) }
            let topics = AppHelp.indexedHelp(app).compactMap { item -> (title: String, text: String)? in
                let attributes = item.attributeSet
                guard let title = attributes.displayName ?? attributes.title else { return nil }
                return (title, attributes.textContent ?? attributes.contentDescription ?? "")
            }
            return (CommandIndex(app: app.id, version: app.version, menus: scan.items, help: topics), scan.complete)
        }.value
        guard let index, !index.commands.isEmpty, InstalledLibrary.validID(app.id) else { return nil }
        // A scan that ran out of time serves this request only. It is not kept, so the next request reads the app again.
        guard complete else { return index }
        guard let data = try? JSONEncoder().encode(index) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? data.write(to: file(app), options: .atomic)
        return index
    }

    /// Every item of the app's menu bar as a path of titles, with the shortcut beside it.
    /// `complete` is false when the time limit ended the scan before every menu was read.
    nonisolated static func menus(_ processID: pid_t) -> (items: [(path: [String], shortcut: String)], complete: Bool) {
        let process = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(process, 0.25)
        guard let bar = process.value(kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return ([], false) }
        var found = [(path: [String], shortcut: String)]()
        let deadline = Date().addingTimeInterval(4)
        func collect(_ item: AXUIElement, _ path: [String]) {
            guard path.count <= 5, found.count < 3000, Date() < deadline else { return }
            let inner = item.children.filter { $0.role == kAXMenuRole }
            if inner.isEmpty {
                if path.count > 1 { found.append((path, shortcut(item))) }
                return
            }
            // Recent files, services and people to share with are never read.
            guard !CommandIndex.personal(path[path.count - 1]) else { return }
            for menu in inner {
                for child in menu.children.prefix(150) where Date() < deadline && child.role == kAXMenuItemRole {
                    guard let title = child.title, !title.isEmpty else { continue }
                    collect(child, path + [title])
                }
            }
        }
        // The first item is the Apple menu, which belongs to the Mac and not to the app.
        let tops = (bar as! AXUIElement).children.dropFirst().filter { $0.role == kAXMenuBarItemRole }
        // Menus that hold the owner's own things are told apart by their English names, so
        // an app whose menus are in another language is not scanned at all.
        let english: Set<String> = ["file", "edit", "view", "window", "help"]
        guard tops.filter({ english.contains(CommandIndex.plain($0.title ?? "")) }).count >= 2 else { return ([], false) }
        for top in tops where Date() < deadline {
            guard let title = top.title, !title.isEmpty else { continue }
            collect(top, [title])
        }
        return (found, Date() < deadline)
    }

    nonisolated private static func shortcut(_ item: AXUIElement) -> String {
        guard let key = item.value(kAXMenuItemCmdCharAttribute) as? String, (1...2).contains(key.count) else { return "" }
        let flags = item.value(kAXMenuItemCmdModifiersAttribute) as? Int ?? 0
        return (flags & 4 != 0 ? "⌃" : "") + (flags & 2 != 0 ? "⌥" : "") + (flags & 1 != 0 ? "⇧" : "") + (flags & 8 == 0 ? "⌘" : "") + key.uppercased()
    }

    /// Named, enabled buttons of one window. Their names only, never what a field or the page shows.
    static func buttons(_ window: AXUIElement) -> [(command: AppCommand, node: AXUIElement)] {
        let pressable = ["AXButton", "AXCheckBox", "AXRadioButton", "AXTab", "AXPopUpButton", "AXMenuButton"]
        let groups = ["AXWindow", "AXGroup", "AXToolbar", "AXScrollArea", "AXTabGroup", "AXSplitGroup", "AXList", "AXRadioGroup", "AXLayoutArea"]
        let frame = [kAXCloseButtonSubrole, kAXMinimizeButtonSubrole, kAXZoomButtonSubrole, kAXFullScreenButtonSubrole]
        var queue = [window], next = 0
        var found = [(command: AppCommand, node: AXUIElement)]()
        let deadline = Date().addingTimeInterval(1.5)
        while next < queue.count, next < 480, Date() < deadline {
            let element = queue[next]
            next += 1
            let role = element.role ?? ""
            if groups.contains(role), queue.count < 500 { queue.append(contentsOf: element.children.prefix(50)) }
            guard pressable.contains(role), element.value(kAXEnabledAttribute) as? Bool == true, !frame.contains(element.subrole ?? ""),
                  let name = [element.title, element.value(kAXDescriptionAttribute) as? String].compactMap({ $0 }).first(where: { !$0.isEmpty }),
                  name.utf8.count <= 64, ScreenPolicy.task(name) != nil, !CommandIndex.plain(name).isEmpty else { continue }
            found.append((AppCommand(kind: .button, path: [name]), element))
        }
        let counts = Dictionary(grouping: found, by: { $0.command.id })
        return found.filter { counts[$0.command.id]?.count == 1 }
    }
}

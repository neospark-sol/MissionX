import AppKit
import SwiftUI

private struct WorkspaceScreen {
    let id: String
    let number: Int
    let displayID: CGDirectDisplayID
    let frame: CGRect
    let visible: CGRect
    static func list() -> [WorkspaceScreen] {
        let screens = NSScreen.screens
        let top = screens.first?.frame.maxY ?? 0
        return screens.enumerated().compactMap { index, screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() else { return nil }
            func ax(_ rect: CGRect) -> CGRect {
                CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
            }
            return WorkspaceScreen(id: CFUUIDCreateString(nil, uuid) as String, number: index + 1, displayID: number.uint32Value,
                                   frame: ax(screen.frame), visible: ax(screen.visibleFrame))
        }
    }
    static func containing(_ frame: CGRect, in screens: [WorkspaceScreen]) -> WorkspaceScreen? {
        let overlaps = screens.map { screen -> (WorkspaceScreen, CGFloat) in
            let area = frame.intersection(screen.frame)
            return (screen, area.isNull ? 0 : area.width * area.height)
        }.sorted { $0.1 > $1.1 }
        guard let first = overlaps.first, first.1 > 0,
              overlaps.count == 1 || first.1 > overlaps[1].1 else { return nil }
        return first.0
    }
}

/// Holds the sets. It keeps its first name, as the file does. See WindowSets.swift.
@MainActor
final class WorkspaceStore: ObservableObject {
    static let shared = WorkspaceStore()
    @Published private(set) var saved: [SavedWorkspace] = []
    @Published private(set) var message = ""
    private var readable = true
    private let file: URL

    private init() {
        file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "org.missionx.MissionX", isDirectory: true)
            .appendingPathComponent("workspaces.json")
        if FileManager.default.fileExists(atPath: file.path) {
            do {
                let data = try Data(contentsOf: file)
                guard data.count <= 1_000_000 else { throw CocoaError(.fileReadCorruptFile) }
                let loaded = try JSONDecoder().decode([SavedWorkspace].self, from: data)
                guard loaded.count <= SavedWorkspace.limit, loaded.allSatisfy({ $0.count <= SavedWorkspace.windowLimit }),
                      Set(loaded.map(\.id)).count == loaded.count else { throw CocoaError(.fileReadCorruptFile) }
                saved = SavedWorkspace.withUniqueMembers(loaded)
            } catch {
                readable = false
                message = "Saved sets could not be read. The existing file has been preserved."
            }
        }
    }

    func clearMessage() { if readable { message = "" } }

    /// The name to store, or nil with a message when it cannot be used.
    private func usable(_ name: String, except id: UUID? = nil) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= SavedWorkspace.nameLimit else {
            message = "Use a name up to \(SavedWorkspace.nameLimit) characters."
            return nil
        }
        guard !saved.contains(where: { $0.id != id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
            message = "That set name is already in use. Choose a different name."
            return nil
        }
        return name
    }

    /// Members for windows chosen in the palette. A window with no number can only be followed by its
    /// title, so it needs one that no other window of its app has.
    private func members(_ refs: [WindowRef], salt: UUID, model: PaletteModel) -> [SetMember] {
        let screens = WorkspaceScreen.list(), catalogue = model.groups.flatMap(\.windows)
        return refs.compactMap { ref in
            guard ref.valid, catalogue.contains(where: { CFEqual($0.window, ref.window) }),
                  let bundle = ref.app.bundleIdentifier, let frame = ref.window.frame, frame.width > 0, frame.height > 0,
                  let screen = WorkspaceScreen.containing(frame, in: screens) ?? screens.first else { return nil }
            let title = ref.window.readTitle ?? "", launched = SetActions.launched(ref.app)
            let window = launched == nil ? nil : WindowPreview.windowID(of: ref.window)
            // A title shared with another window would find the wrong one later, so it is not kept.
            let own = !title.isEmpty && !catalogue.contains {
                $0.app.bundleIdentifier == bundle && $0.title == title && !CFEqual($0.window, ref.window)
            }
            guard window != nil || own else { return nil }
            return SetMember(bundle: bundle, digest: own ? WindowSets.digest(bundle: bundle, title: title, salt: salt) : "", display: screen.id,
                             placement: WorkspacePlacement(frame: frame, display: screen.visible),
                             window: window, pid: window == nil ? nil : ref.app.processIdentifier,
                             launched: window == nil ? nil : launched)
        }
    }

    private func ready(_ model: PaletteModel) -> Bool { readable && !model.busy && !model.loading && AXIsProcessTrusted() }
    private static func skipped(_ count: Int) -> String {
        count == 0 ? "" : " \(count) changed or unidentified \(count == 1 ? "window was" : "windows were") skipped."
    }

    /// Returns the new set's id.
    @discardableResult
    func save(name: String, refs: [WindowRef], model: PaletteModel) -> UUID? {
        guard ready(model), let name = usable(name) else { return nil }
        guard !refs.isEmpty, refs.count <= SavedWorkspace.windowLimit, saved.count < SavedWorkspace.limit else {
            message = "Select 1 to \(SavedWorkspace.windowLimit) windows. Up to \(SavedWorkspace.limit) sets can be saved."
            return nil
        }
        let id = UUID(), entries = members(refs, salt: id, model: model)
        guard !entries.isEmpty else {
            message = "None of those windows could be saved. Refresh and choose again."
            return nil
        }
        guard write(saved + [SavedWorkspace(id: id, name: name, entries: entries)]) else { return nil }
        message = "Saved \(WindowLayout.count(entries.count)) in \(name)." + Self.skipped(refs.count - entries.count)
        return id
    }

    @discardableResult
    func add(_ refs: [WindowRef], to id: UUID, model: PaletteModel) -> Bool {
        guard ready(model), let set = saved.first(where: { $0.id == id }) else { return false }
        let entries = members(refs, salt: id, model: model).filter { new in
            !set.entries.contains { $0.window != nil && $0.window == new.window && $0.pid == new.pid && WindowSets.sameLaunch($0.launched, new.launched) }
        }
        guard !entries.isEmpty else { message = "None of those windows could be added. Refresh and choose again."; return false }
        guard set.count + entries.count <= SavedWorkspace.windowLimit else {
            message = "A set holds up to \(SavedWorkspace.windowLimit) windows. \(set.name) has \(set.count)."
            return false
        }
        guard change(id, { $0.entries += entries }) else { return false }
        message = "Added \(WindowLayout.count(entries.count)) to \(set.name)." + Self.skipped(refs.count - entries.count)
        return true
    }

    func remove(_ member: UUID, from id: UUID) {
        if change(id, { $0.entries.removeAll { $0.id == member } }) { message = "Removed from the set. The window was not closed." }
    }

    private func change(_ id: UUID, _ edit: (inout SavedWorkspace) -> Void) -> Bool {
        guard let index = saved.firstIndex(where: { $0.id == id }) else { return false }
        var next = saved
        edit(&next[index])
        return write(next)
    }

    /// Keeps the latest identity of windows that were found. Members removed meanwhile stay removed,
    /// and nothing is written when nothing changed.
    func follow(_ found: [UUID: [SetMember]]) {
        var next = saved
        for index in next.indices {
            guard let members = found[next[index].id] else { continue }
            let latest = Dictionary(members.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            next[index].entries = next[index].entries.map { latest[$0.id] ?? $0 }
        }
        if next != saved { _ = write(next) }
    }

    func rename(_ set: SavedWorkspace, model: PaletteModel) {
        guard let window = model.window, window.attachedSheet == nil, !model.busy else { return }
        let field = NSTextField(string: set.name)
        field.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        field.setAccessibilityLabel("Set name")
        let alert = NSAlert()
        alert.messageText = "Rename \(set.name)"
        alert.informativeText = "Use up to \(SavedWorkspace.nameLimit) characters."
        alert.accessoryView = field
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] result in
            guard let self, result == .alertFirstButtonReturn, let name = self.usable(field.stringValue, except: set.id) else { return }
            if self.change(set.id, { $0.name = name }) { self.message = "Renamed to \(name)." }
        }
    }

    private func write(_ next: [SavedWorkspace]) -> Bool {
        guard readable else { return false }
        do {
            let directory = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            try JSONEncoder().encode(next).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            saved = next
            return true
        } catch { message = "Couldn’t save sets on this Mac."; return false }
    }

    func delete(_ workspace: SavedWorkspace, model: PaletteModel) {
        guard let window = model.window, window.attachedSheet == nil, !model.busy else { return }
        let alert = NSAlert()
        alert.messageText = "Delete \(workspace.name)?"
        alert.informativeText = "This removes the set. Your windows and documents stay open."
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
        alert.addButton(withTitle: "Delete Set").hasDestructiveAction = true
        alert.beginSheetModal(for: window) { [weak self] result in
            guard let self, result == .alertSecondButtonReturn else { return }
            if self.write(self.saved.filter { $0.id != workspace.id }) {
                if model.selectedSet == workspace.id { model.selectedSet = nil }
                self.message = "Deleted \(workspace.name)."
            }
        }
    }

    private struct Match {
        let ref: WindowRef
        let target: CGRect
        let screen: WorkspaceScreen
    }

    func review(_ workspace: SavedWorkspace, model: PaletteModel) {
        guard AXIsProcessTrusted(), !model.busy, !model.loading,
              saved.contains(where: { $0.id == workspace.id }),
              let window = model.window, window.attachedSheet == nil else { return }
        model.busy = true
        message = ""
        SetActions.shared.find(workspace) { [weak self, weak model] found in
            model?.busy = false
            guard let self, let model, model.window?.isVisible == true, model.window?.attachedSheet == nil else { return }
            self.confirm(workspace, found: found, model: model, window: window)
        }
    }

    private func confirm(_ workspace: SavedWorkspace, found: [SetActions.Resolved], model: PaletteModel, window: NSWindow) {
        let screens = WorkspaceScreen.list()
        let matches = found.compactMap { item -> Match? in
            let entry = item.member
            guard let ref = item.window?.ref, ref.valid, ref.window.title ?? "" == ref.title,
                  ref.window.value(kAXMinimizedAttribute) as? Bool == false,
                  let screen = screens.first(where: { $0.id == entry.display }),
                  let frame = entry.placement.frame(in: screen.visible) else { return nil }
            return Match(ref: ref, target: frame, screen: screen)
        }
        guard !matches.isEmpty else {
            model.message = "No open windows from \(workspace.name) can be restored on the connected displays. Open or unminimise them and try again."
            message = model.message
            return
        }
        let alert = NSAlert()
        alert.messageText = "Restore \(workspace.name)?"
        alert.informativeText = "Move, resize and raise these \(matches.count) open windows. \(workspace.count - matches.count) unavailable windows will be skipped."
        let summary = matches.map { match in
            let frame = match.target
            return "\(match.ref.app.localizedName ?? "App"): \(match.ref.displayName)\nDisplay \(match.screen.number) · x \(Int(frame.minX)), y \(Int(frame.minY)) · \(Int(frame.width)) × \(Int(frame.height))"
        }.joined(separator: "\n\n")
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 440, height: min(270, 56 * matches.count)))
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 56 * matches.count + 20))
        text.string = summary
        text.isEditable = false
        text.font = .systemFont(ofSize: 12)
        text.isVerticallyResizable = true
        text.textContainer?.widthTracksTextView = true
        scroll.hasVerticalScroller = true
        scroll.documentView = text
        alert.accessoryView = scroll
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
        alert.addButton(withTitle: "Restore \(matches.count) Windows")
        alert.beginSheetModal(for: window) { [weak self, weak model] result in
            guard let self, let model, result == .alertSecondButtonReturn, !model.busy,
                  self.saved.contains(where: { $0.id == workspace.id }) else { return }
            self.restore(matches, model: model)
        }
    }

    private func restore(_ matches: [Match], model: PaletteModel) {
        let screens = WorkspaceScreen.list()
        guard AXIsProcessTrusted(), matches.allSatisfy({ match in
            screens.contains { $0.id == match.screen.id && $0.visible == match.screen.visible }
        }) else { model.message = "The display layout changed. Review the set again."; return }
        model.busy = true
        let finish: @MainActor @Sendable (Int) -> Void = { restored in
            model.busy = false
            model.message = "Restored \(restored) of \(matches.count) windows. Unavailable or changed windows were skipped."
            if model.window?.isVisible == true { model.refresh() }
        }
        DispatchQueue.global(qos: .userInitiated).async {
            var restored = 0
            for match in matches {
                let ref = match.ref
                AXUIElementSetMessagingTimeout(ref.window, 0.35)
                guard AXIsProcessTrusted(), CGDisplayIsActive(match.screen.displayID) != 0,
                      CGDisplayBounds(match.screen.displayID) == match.screen.frame,
                      ref.valid, ref.window.title ?? "" == ref.title,
                      ref.window.value(kAXMinimizedAttribute) as? Bool == false,
                      WindowIndex.windows(of: ref.app).contains(where: { CFEqual($0.window, ref.window) }) else { continue }
                var canPosition = DarwinBoolean(false), canSize = DarwinBoolean(false)
                guard AXUIElementIsAttributeSettable(ref.window, kAXPositionAttribute as CFString, &canPosition) == .success,
                      AXUIElementIsAttributeSettable(ref.window, kAXSizeAttribute as CFString, &canSize) == .success,
                      canPosition.boolValue, canSize.boolValue else { continue }
                guard let original = ref.window.frame else { continue }
                var point = match.target.origin, size = match.target.size
                guard let position = AXValueCreate(.cgPoint, &point), let dimensions = AXValueCreate(.cgSize, &size),
                      AXUIElementSetAttributeValue(ref.window, kAXPositionAttribute as CFString, position) == .success else { continue }
                guard AXUIElementSetAttributeValue(ref.window, kAXSizeAttribute as CFString, dimensions) == .success else {
                    var oldPoint = original.origin
                    if let rollback = AXValueCreate(.cgPoint, &oldPoint) {
                        _ = AXUIElementSetAttributeValue(ref.window, kAXPositionAttribute as CFString, rollback)
                    }
                    continue
                }
                Thread.sleep(forTimeInterval: 0.12)
                guard let frame = ref.window.frame,
                      abs(frame.minX - point.x) < 3, abs(frame.minY - point.y) < 3,
                      abs(frame.width - size.width) < 3, abs(frame.height - size.height) < 3 else { continue }
                if AXUIElementPerformAction(ref.window, kAXRaiseAction as CFString) == .success { restored += 1 }
            }
            let count = restored
            DispatchQueue.main.async { finish(count) }
        }
    }
}

import SwiftUI
import AppKit
import ServiceManagement
import CoreImage.CIFilterBuiltins

@MainActor final class AwayPanel {
    static let shared = AwayPanel()
    private lazy var panel: NSWindow = {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 630),
                              styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
        window.title = "MissionX • Away Mode"
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]
        window.contentView = NSHostingView(rootView: AwayView())
        window.contentMinSize = NSSize(width: 525, height: 490)
        window.center()
        return window
    }()
    func show() {
        guard AwayMode.shared.console == .unlocked else { return }
        AwayMode.shared.queue.prune()
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    /// Work with a freshly resolved app, never an AX object retained across lock.
    func review(_ item: AwayRequest) -> String? {
        let away = AwayMode.shared, palette = Palette.shared
        let model = palette.model
        guard away.console == .unlocked, away.enabled, away.queueEnabled,
              RemoteAvailability.shared.listening else { return "Resume Remote Control and Away Mode to review requests." }
        guard AXIsProcessTrusted(), !model.busy, !model.loading, model.afterRefresh == nil,
              model.window?.attachedSheet == nil, MissionControl.root() == nil else {
            return "Check Accessibility and finish any open MissionX action first."
        }
        away.queue.prune()
        guard away.queue.items.contains(item) else { return "The request has changed. Check the inbox again." }
        let name = item.target
        if item.action == .workspace {
            guard WorkspaceStore.shared.saved.filter({$0.name == name}).count == 1 else {
                return "No unique saved set matches this name. The request is still here."
            }
        }
        model.afterRefresh = { [weak self] in
            guard let self, away.console == .unlocked, away.enabled, away.queueEnabled,
                  RemoteAvailability.shared.listening, !model.busy, model.window?.isVisible == true,
                  model.window?.attachedSheet == nil else { return }
            away.queue.prune()
            guard away.queue.items.contains(item) else { model.message = "Request changed or expired."; return }
            var group: AppGroup?
            if item.action != .workspace {
                let check = WindowCommand.show(name.lowercased())
                let matches = model.groups.filter { check.matches(name: $0.name, bundleID: $0.app.bundleIdentifier) }
                guard matches.count == 1, let match = matches.first, !match.windows.isEmpty else {
                    model.message = "No unique app with listed windows matches this request. It remains in Away Mode."
                    self.show()
                    return
                }
                group = match
            }
            do { try away.queue.update(item.id, approve: false) }
            catch { model.message = "Couldn’t update the inbox. Nothing was changed."; return }
            if let group {
                model.showingSpaces = false
                model.findingWork = false
                model.query = ""
                model.inspect(group)
                switch item.action {
                case .show: model.message = "Showing \(group.name) from Away Mode."
                case .close: model.close(group.windows, in: group, confirm: true, request: "Away Mode • \(item.action.title)")
                case .minimize, .maximize:
                    let minimize = item.action == .minimize
                    let alert = NSAlert()
                    alert.messageText = "\(minimize ? "Minimise" : "Maximise") \(group.windows.count) listed \(group.name) windows?"
                    alert.informativeText = "Away Mode\n\n" + group.windows.prefix(5).map { String($0.displayName.prefix(80)) }.joined(separator: "\n")
                    alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
                    alert.addButton(withTitle: minimize ? "Minimise" : "Maximise")
                    guard let window = model.window else { return }
                    alert.beginSheetModal(for: window) { result in
                        guard result == .alertSecondButtonReturn, away.console == .unlocked else { return }
                        model.resizeWindows(group.windows, in: group, minimize: minimize)
                    }
                case .workspace: break
                }
            } else { model.route(.resume(name)) }
        }
        panel.orderOut(nil)
        palette.show()
        return nil
    }
}

private struct AwayView: View {
    @ObservedObject private var away = AwayMode.shared
    @ObservedObject private var queue = AwayMode.shared.queue
    @ObservedObject private var remote = RemoteAvailability.shared
    @State private var reason = ""
    @State private var clear = false
    @State private var login = SMAppService.mainApp.status == .enabled

    private func qr(_ url: URL) -> NSImage {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        let image = NSImage(size: NSSize(width: 96, height: 96))
        if let code = filter.outputImage {
            let rep = NSCIImageRep(ciImage: code.transformed(by: CGAffineTransform(scaleX: 6, y: 6)))
            image.addRepresentation(rep)
        }
        return image
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    Image(systemName: "lock.laptopcomputer").font(.system(size: 28)).foregroundStyle(.white)
                        .frame(width: 54,height: 54).background(Color.blue.gradient, in: RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Away Mode").font(.title.bold())
                        Text(!remote.listening ? "Remote Control is paused or unavailable." : away.enabled ? "Available while this Mac is awake and locked." : "Locked Macs refuse all requests.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Away Mode", isOn: $away.enabled).labelsHidden().toggleStyle(.switch)
                        .accessibilityLabel("Away Mode")
                }
                if let url = away.phoneURL {
                    HStack(spacing: 16) {
                        Image(nsImage: qr(url)).resizable().interpolation(.none).frame(width: 86, height: 86)
                            .padding(10).background(.white, in: RoundedRectangle(cornerRadius: 9)).accessibilityLabel("Phone sign-in QR code")
                        VStack(alignment: .leading,spacing: 7) {
                            Text("Open on your phone").font(.headline)
                            Text("Scan to sign in with Google for 24 hours. The QR code contains only the web address.")
                                .fixedSize(horizontal: false, vertical: true)
                            HStack {
                                Link("Open dashboard", destination: url)
                                Button("Copy link") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(url.absoluteString, forType: .string)
                                }
                            }
                        }
                    }.padding(14).frame(maxWidth: .infinity,alignment: .leading)
                        .background(Color.blue.opacity(0.08),in: RoundedRectangle(cornerRadius: 14))
                }
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Share power, free storage, uptime and thermal status", isOn: $away.healthEnabled)
                    Toggle("Accept requests for review after unlocking", isOn: $away.queueEnabled)
                    Text("While locked, live app names and window titles stay private. Phone approval prepares a review. Only you can confirm window changes on this Mac.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false, vertical:true)
                }.disabled(!away.enabled)
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Save new Office files from connected chats automatically", isOn: $away.officeSaving)
                    Text("Saves Word, Excel and PowerPoint files in ~/MissionX Inbox without a prompt. Duplicate names are numbered. Locked saves also require Away Mode.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if FileManager.default.fileExists(atPath: OfficeInbox.folder.path) {
                        Button("Show MissionX Inbox in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([OfficeInbox.folder])
                        }
                    }
                }
                HStack {
                    Toggle("Launch at Login", isOn: Binding(get: { login }, set: { newValue in
                        do {
                            if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            login = SMAppService.mainApp.status == .enabled
                            if newValue && !login { reason = "Allow MissionX in System Settings → Login Items." }
                        } catch { reason = error.localizedDescription }
                    }))
                    Spacer()
                    if let until = away.keepUntil {
                        Text("Awake until \(until.formatted(date: .omitted, time: .shortened))")
                        Button("Stop") { away.endAwake() }
                    } else {
                        Button("Keep awake for 1 hour") { away.keepAwake() }.disabled(!away.enabled || !remote.listening)
                    }
                }
                Divider()
                HStack {
                    Text("Inbox").font(.title2.bold())
                    Text("\(queue.items.count)").foregroundStyle(.secondary)
                    Spacer()
                    if !queue.items.isEmpty || queue.storageError { Button("Clear inbox", role: .destructive) { clear = true } }
                }
                if queue.storageError { Text(AwayError.storage.rawValue).foregroundStyle(.orange) }
                if !reason.isEmpty { Text(reason).foregroundStyle(.orange).fixedSize(horizontal:false, vertical:true) }
                if queue.items.isEmpty && !queue.storageError {
                    Label("No requests waiting. Try “Queue Show Safari for when I return.”",systemImage:"tray").foregroundStyle(.secondary)
                }
                ForEach(queue.items.sorted { $0.approved && !$1.approved }) { item in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading,spacing: 4) {
                            Text(item.action.title).font(.headline)
                            Text(verbatim: item.target).lineLimit(3).help(item.target)
                            Text((item.approved ? "Approved on web • " : "") + "Expires " + Date(timeIntervalSince1970: Double(item.expiresAt)).formatted(date:.abbreviated,time:.shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Review") { reason = AwayPanel.shared.review(item) ?? "" }.buttonStyle(.borderedProminent)
                            .disabled(!away.enabled || !away.queueEnabled || !remote.listening)
                        Button { do { try queue.update(item.id,approve:false); reason = "" } catch { reason = "Couldn’t discard request." } }
                        label: { Image(systemName:"trash") }.help("Discard request")
                    }.padding(12).background(.quaternary,in: RoundedRectangle(cornerRadius:12))
                }
            }.padding(24).frame(maxWidth:.infinity,alignment:.leading)
        }.alert("Discard all Away Mode requests?", isPresented: $clear) {
            Button("Cancel", role:.cancel) {}
            Button("Discard all",role:.destructive) { do { try queue.clear(); reason = "" } catch { reason = "Couldn’t clear inbox." } }
        }
    }
}

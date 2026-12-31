import SwiftUI
import AppKit
import UniformTypeIdentifiers


@MainActor
final class OfficeStudio: NSObject, NSWindowDelegate, ObservableObject {
    static let shared = OfficeStudio()
    private var window: NSWindow?
    private var job: Task<Void, Never>?
    private var drafts: [OfficeApp: OfficeDraft] = [:]
    @Published var guide = OfficeGuide.create(for: .word)
    @Published var query = ""
    @Published var draft = OfficeDraft()
    @Published var remote = false
    @Published var message = ""
    @Published var busy = false
    @Published var windows: [WindowRef] = []
    @Published var selected = -1
    @Published var snapshot: OfficeControl.Snapshot?
    @Published var point: CGPoint?
    @Published var target = ""
    var visible: Bool { window?.isVisible == true || window?.isMiniaturized == true }
    var current: WindowRef? { windows.indices.contains(selected) ? windows[selected] : nil }
    var app: OfficeApp { guide.app }
    var creating: Bool { guide.id.hasSuffix(".create") }

    func show(_ choice: OfficeGuide? = nil, proposed: OfficeDraft? = nil, fromChat: Bool = false) {
        guard !busy, window?.attachedSheet == nil, AwayMode.shared.console == .unlocked else { return }
        if window == nil {
            let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 990, height: 660),
                               styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            win.title = "MissionX • Office"
            win.isReleasedWhenClosed = false
            win.isRestorable = false
            win.delegate = self
            let host = NSHostingView(rootView: OfficeStudioView(model: self))
            host.sizingOptions = [.minSize]
            win.contentView = host
            win.contentMinSize = NSSize(width: 820, height: 530)
            win.center()
            window = win
        }
        if let choice { choose(choice) } else if !visible { choose(.create(for: .word)) }
        if let proposed { draft = proposed }
        if fromChat { remote = true }
        query = ""
        NSApp.activate()
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        job?.cancel()
        job = nil
        clearImage()
        windows = []
        selected = -1
        drafts = [:]
        draft = OfficeDraft()
        remote = false
        message = ""
        query = ""
    }

    func choose(_ next: OfficeGuide) {
        guard !busy else { return }
        let old = current
        drafts[app] = draft
        guide = next
        draft = drafts[app] ?? OfficeDraft()
        refresh(keeping: old)
    }

    func refresh(keeping old: WindowRef? = nil) {
        clearImage()
        message = ""
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID)
        windows = running.flatMap { WindowIndex.windows(of: $0) }
        let previous = old.flatMap { prior in windows.firstIndex { CFEqual($0.window, prior.window) } }
        selected = previous ?? (windows.count == 1 ? 0 : -1)
    }

    func clearImage() {
        snapshot = nil
        point = nil
        target = ""
    }

    func openApp(file: URL? = nil) {
        guard AwayMode.shared.console == .unlocked else { return }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) else {
            message = "Install Microsoft " + app.name + " to open it here."
            if let file { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        let requested = app
        let completion: @Sendable (NSRunningApplication?, Error?) -> Void = { [weak self] _, error in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(600))
                guard let self, self.visible, self.app == requested else { return }
                self.refresh()
                self.message = error == nil ? (file.map { "Saved " + $0.lastPathComponent } ?? "Refresh the list after opening a document.") :
                    (file == nil ? "Couldn’t open the app." : "File saved. Open it from Finder.")
            }
        }
        if let file { NSWorkspace.shared.open([file], withApplicationAt: url, configuration: configuration, completionHandler: completion) }
        else { NSWorkspace.shared.openApplication(at: url, configuration: configuration, completionHandler: completion) }
    }

    func suggest() {
        let text = query
        run {
            let answer = await OfficeSuggestion.suggest(for: text)
            guard !Task.isCancelled, self.query == text else { return }
            guard let answer else { self.message = "No guide suggested. Try an app name and a short task."; return }
            self.busy = false
            self.query = ""
            self.choose(answer)
            self.message = "Apple Intelligence suggested this guide. Check the steps before acting."
        }
    }

    func save() {
        guard let window, !busy, window.attachedSheet == nil, AwayMode.shared.console == .unlocked else { return }
        let panel = NSSavePanel()
        panel.title = "Save a new " + app.name + " file"
        panel.message = "Choose a new filename. MissionX won’t replace existing files."
        if let type = UTType(filenameExtension: app.fileExtension) { panel.allowedContentTypes = [type] }
        panel.nameFieldStringValue = String(draft.title.prefix(80)).components(separatedBy: CharacterSet(charactersIn: "/:\n\r")).joined(separator: "-") + "." + app.fileExtension
        let data = draft, requested = app
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self, self.visible,
                  AwayMode.shared.console == .unlocked, self.app == requested else { return }
            self.run {
                do {
                    try await Task.detached(priority: .userInitiated) {
                        try OfficeDocuments.create(app: requested, title: data.title, content: data.content, at: url)
                    }.value
                    guard !Task.isCancelled else { return }
                    self.message = "Saved " + url.lastPathComponent
                    self.openApp(file: url)
                } catch {
                    guard !Task.isCancelled else { return }
                    self.message = error.localizedDescription
                }
            }
        }
    }

    private func run(_ work: @escaping @MainActor () async -> Void) {
        guard !busy else { return }
        busy = true
        message = ""
        job = Task {
            await work()
            self.busy = false
            self.job = nil
        }
    }

    func performMenu() {
        guard let ref = current else { return }
        let guide = guide
        clearImage()
        run {
            let sent = await OfficeControl.select(guide, ref: ref)
            guard !Task.isCancelled else { return }
            self.message = sent ? "Requested " + guide.actionPath.joined(separator: " → ") + ". Check " + guide.app.name + " for any prompts." :
                "Couldn’t select this menu in the chosen window. Try the visual controls or follow the steps."
            if !sent { self.window?.makeKeyAndOrderFront(nil); NSApp.activate() }
        }
    }

    func scan() {
        guard let ref = current else { return }
        clearImage()
        guard WindowPreview.authorized || WindowPreview.requestAccess() else {
            message = "Allow Screen Recording for MissionX in System Settings and reopen MissionX to scan."
            return
        }
        run {
            // Use the same active appearance that Office will have when the
            // user approves a click. An inactive ribbon may have different pixels.
            let raised = await OfficeControl.raise(ref, app: self.app)
            let image = raised ? await OfficeControl.capture(ref, app: self.app) : nil
            guard !Task.isCancelled, AwayMode.shared.console == .unlocked else { return }
            if ref.app.isActive {
                NSApp.activate()
                self.window?.makeKeyAndOrderFront(nil)
            }
            guard let image else { self.message = "No preview. Check Screen Recording, restore the window and refresh."; return }
            self.snapshot = image
            self.target = self.guide.visualTarget
            self.locate()
        }
    }

    func locate() {
        guard let snapshot else { return }
        point = OfficeVision.match(target, in: snapshot.labels)?.center
        message = point == nil ? "No unique label. Select a point on the preview or try another label." : "Check the marker before clicking."
    }

    func click() {
        guard let shot = snapshot, let point else { return }
        clearImage()
        run {
            let refusal = await OfficeControl.click(shot, app: self.app, point: point)
            guard !Task.isCancelled else { return }
            if let refusal {
                self.message = "Click not confirmed. " + refusal + " Scan again to retry."
                self.window?.makeKeyAndOrderFront(nil)
                NSApp.activate()
            } else { self.message = "One click sent. Check " + self.app.name + " for the result." }
        }
    }
}

private struct OfficeStudioView: View {
    @ObservedObject var model: OfficeStudio
    @State private var magnify = false
    private var app: OfficeApp { model.app }
    private var guide: OfficeGuide { model.guide }
    private var guides: [OfficeGuide] {
        OfficeGuide.search(model.query, app: model.query.isEmpty ? app : nil)
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                Label("Office guides", systemImage: "books.vertical.fill").font(.title2.bold())
                TextField("Search all guides", text: $model.query).textFieldStyle(.roundedBorder)
                if !model.query.isEmpty && WorkSearch.available {
                    Button { model.suggest() } label: { Label("Suggest guide on this Mac", systemImage: "sparkles") }
                        .disabled(model.query.utf8.count > 512)
                }
                HStack(spacing: 7) {
                    ForEach(OfficeApp.allCases) { item in
                        Button {
                            model.query = ""
                            model.choose(.create(for: item))
                        } label: {
                            VStack(spacing: 4) {
                                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleID) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 38, height: 38)
                                } else { Image(systemName: "doc").font(.title) }
                                Text(item.name).font(.caption).lineLimit(1)
                            }.frame(maxWidth: .infinity, minHeight: 68).background(app == item ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 10))
                        }.buttonStyle(.plain)
                    }
                }
                Divider()
                ScrollView {
                    VStack(spacing: 4) {
                        if guides.isEmpty { Text("Try “save” or “slide sorter”.").foregroundStyle(.secondary) }
                        ForEach(guides) { item in
                            Button {
                                model.choose(item)
                            } label: {
                                HStack {
                                    Text(item.title).multilineTextAlignment(.leading)
                                    Spacer()
                                    if guide.id == item.id { Image(systemName: "chevron.right").font(.caption) }
                                }.padding(10).contentShape(Rectangle())
                                .foregroundStyle(guide.id == item.id ? .white : Color.primary)
                                .background(guide.id == item.id ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 8))
                            }.buttonStyle(.plain)
                        }
                    }
                }
                Label("Screen images stay on this Mac", systemImage: "lock.fill").font(.caption).foregroundStyle(.secondary)
            }.padding(18).frame(width: 268).background(.bar)
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                if model.remote {
                    Label("From a connected AI chat. Review the request here before acting.", systemImage: "person.crop.circle.badge.questionmark")
                        .foregroundStyle(.orange).font(.callout)
                }
                HStack {
                    Text(guide.title).font(.title2.bold())
                    Spacer()
                    Button("Open " + app.name) { model.openApp() }
                }
                if !model.message.isEmpty { Text(model.message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                if let shot = model.snapshot {
                    preview(shot)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            if model.creating { composer }
                            else { controls }
                            Divider()
                            Text("Quick guide").font(.headline)
                            ForEach(Array(guide.steps.enumerated()), id: \.offset) { index, step in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(String(index + 1)).bold().foregroundStyle(Color.accentColor)
                                    Text(step).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            Link("Microsoft Support ↗", destination: guide.source).font(.callout)
                            if model.creating { Divider(); controls }
                        }.padding(2).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if model.busy { ProgressView().controlSize(.small) }
            }.padding(22).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }.disabled(model.busy)
        .onReceive(DistributedNotificationCenter.default().publisher(for: Notification.Name("com.apple.screenIsLocked"))) { _ in
            model.clearImage()
        }
    }

    @ViewBuilder private var composer: some View {
        TextField("File title", text: $model.draft.title).textFieldStyle(.roundedBorder).font(.title3)
        Text(app == .word ? "Enter the document text below. The title becomes the heading." :
             app == .excel ? "Paste a table with tabs or commas between cells. Each line is a row." :
             "Enter one slide per line. Separate the heading and subtitle with |.").foregroundStyle(.secondary)
        TextEditor(text: $model.draft.content).font(.body).padding(6).frame(minHeight: 128)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.secondary.opacity(0.3)))
        HStack {
            Button("Save & Open ." + app.fileExtension) { model.save() }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(model.draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Text("Creates a new file only").foregroundStyle(.secondary).font(.caption)
        }
    }

    @ViewBuilder private var controls: some View {
        HStack {
            Text("Work in an open window").font(.headline)
            Spacer()
            Button { model.refresh(keeping: model.current) } label: { Label("Refresh", systemImage: "arrow.clockwise") }
        }
        if model.windows.isEmpty {
            Text("Open a document in " + app.name + ", then refresh. Use a regular, unminimised window.").foregroundStyle(.secondary)
        } else {
            Picker("Window", selection: $model.selected) {
                Text("Choose a window…").tag(-1)
                ForEach(model.windows.indices, id: \.self) { index in
                    Text(String(index + 1) + ". " + model.windows[index].displayName).tag(index)
                }
            }.onChange(of: model.selected) { _, _ in model.clearImage(); model.message = "" }
            HStack {
                if !guide.actionPath.isEmpty {
                    Button(guide.actionPath.joined(separator: " → ")) { model.performMenu() }.buttonStyle(.borderedProminent)
                }
                Button { model.scan() } label: {
                    Label(WindowPreview.authorized ? "Scan window" : "Enable Screen Recording & Scan", systemImage: "viewfinder")
                }
            }.disabled(model.current == nil)
            Text("Scanning briefly brings this window forward. You approve each click.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func preview(_ shot: OfficeControl.Snapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(shot.ref.displayName).font(.headline).lineLimit(1)
            HStack {
                TextField("Button label", text: $model.target)
                    .onChange(of: model.target) { _, _ in model.locate() }.onSubmit { model.locate() }
                Button("Find label") { model.locate() }
                Toggle("Zoom", isOn: $magnify).toggleStyle(.button)
                Button("Rescan") { model.scan() }
            }
            GeometryReader { proxy in
                let ratio = min(proxy.size.width / CGFloat(shot.image.width), proxy.size.height / CGFloat(shot.image.height))
                let scale = magnify ? max(ratio, 1) : ratio
                let width = CGFloat(shot.image.width) * scale
                let height = CGFloat(shot.image.height) * scale
                ScrollView([.vertical, .horizontal]) {
                ZStack(alignment: .topLeading) {
                    Image(decorative: shot.image, scale: 1).resizable().frame(width: width, height: height)
                    if let point = model.point {
                        Circle().stroke(.white, lineWidth: 5).overlay(Circle().stroke(.red, lineWidth: 3))
                            .frame(width: 24, height: 24).position(x: point.x * width, y: point.y * height).allowsHitTesting(false)
                    }
                }.frame(width: width, height: height).contentShape(Rectangle())
                .onTapGesture { position in
                    guard width > 0, height > 0 else { return }
                    model.point = CGPoint(x: position.x / width, y: position.y / height)
                    model.message = "Manual selection. Check the marker before clicking."
                }
                }.frame(width: proxy.size.width, height: proxy.size.height)
                .defaultScrollAnchor(magnify ? .topLeading : .center)
            }
            HStack {
                Button("Back") { model.clearImage(); model.message = "" }
                Spacer()
                Button("Click marked point in " + app.name) { model.click() }
                    .buttonStyle(.borderedProminent).disabled(model.point == nil)
            }
        }
    }
}

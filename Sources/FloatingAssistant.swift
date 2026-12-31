import AppKit
import SwiftUI

private final class CommandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { FloatingAssistant.shared.dismiss() }
}

@MainActor
final class FloatingAssistant: NSObject, NSWindowDelegate {
    static let shared = FloatingAssistant()
    private let voice = VoiceInput()
    private let catalogue = PaletteModel()
    private var panel: CommandPanel?
    private var assessment: Task<Void,Never>?
    /// A typed request that is still being read. Closing the assistant stops it.
    private var reading: Task<Void,Never>?
    var isVisible: Bool { panel?.isVisible == true }
    private weak var priorApp: NSRunningApplication?

    func toggle(voice speak: Bool) {
        if let panel, panel.isVisible {
            if speak {
                if voice.active { voice.finish() } else { listen() }
            } else { dismiss() }
            return
        }
        guard !Palette.shared.model.busy, Palette.shared.model.window?.attachedSheet == nil else {
            Palette.shared.model.window?.makeKeyAndOrderFront(nil)
            NSSound.beep()
            return
        }
        guard AXIsProcessTrusted() else { WelcomeWindow.shared.show(); return }
        if MissionControl.root() != nil {
            Palette.shared.show(.search(""))
            return
        }
        priorApp = NSWorkspace.shared.frontmostApplication
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let bounds = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 900, height: 700)
        let width = min(644, bounds.width - 30)
        let panel = CommandPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: 264),
                                 styleMask: [.borderless], backing: .buffered, defer: false)
        self.panel = panel
        panel.title = "MissionX Assistant"
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: AssistantBar(model: catalogue, voice: voice, owner: self)
            .frame(width: width, height: 264).environment(\.colorScheme, .dark))
        panel.setFrameTopLeftPoint(NSPoint(x: bounds.midX - width / 2, y: bounds.maxY - 38))
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        catalogue.refresh()
        if speak { listen() }
    }

    func listen() {
        guard panel?.isVisible == true else { return }
        if voice.active { voice.finish(); return }
        assessment?.cancel()
        voice.onStableSpeech = { [weak self] phrase in self?.evaluate(phrase) }
        voice.start { [weak self] phrase in self?.evaluate(phrase) }
    }

    private func evaluate(_ phrase: String) {
        guard panel?.isVisible == true, AppNavigator.available(false) else { return }
        assessment?.cancel()
        voice.assess(phrase)
        assessment = Task { [weak self] in
            let intent = await Task.detached { VoiceIntent.resolve(phrase) }.value
            guard let self, !Task.isCancelled, self.panel?.isVisible == true, self.voice.assessing == phrase,
                  AppNavigator.available(false) else { return }
            self.assessment = nil
            if case .review = intent { self.voice.finishAssessment(review:true); return }
            self.voice.finishAssessment(review:false)
            self.perform(intent, phrase)
        }
    }

    /// Carries out a request that was read as one clear thing to do.
    private func perform(_ intent: VoiceIntent, _ phrase: String) {
        switch intent {
        case .local:
            // MissionX's own words go straight to their place, so "Open apps" is the
            // app shelf and not an installed app that happens to be called Apps.
            let route = AssistantRoute.parse(phrase)
            switch route {
            case .apps, .workspaces, .resume: open(route)
            case .search, .command, .web, .place: submit(phrase)
            }
        case .launch(let app):
            dismiss(returnFocus:false)
            SoftwarePanel.shared.run(app,fromAssistant:true)
        case .navigation(let app,let id):
            let actions = (AppNavigation.known[app.id] ?? []) + AppNavigation.standard
            guard let action = actions.first(where:{ $0.id == id }) else { return }
            dismiss(returnFocus:false)
            SoftwarePanel.shared.run(app,action,fromAssistant:true)
        case .screen(let app):
            dismiss(returnFocus:false)
            // A chain of the app's own commands when that is turned on and one fits, else the screen route.
            ChainRunner.shared.local(app,goal:phrase) { ScreenTask.shared.local(app,goal:phrase) }
        case .web(let request):
            // The address and the browser are shown first. Nothing opens without Open.
            dismiss(returnFocus:false)
            WebOpener.shared.begin(request)
        case .place(let request):
            // The address and the app that receives it are shown first. Nothing opens without Open.
            dismiss(returnFocus:false)
            WebOpener.shared.begin(request)
        case .review: break
        }
    }

    /// A sentence typed into Find Work that asks for something to be done is read the way
    /// a spoken one is. From a search field it may open an app, one listed place in it or
    /// a website. A task inside an app starts in App Library, never here. False when it
    /// could not be read as one of those, so nothing was done.
    func act(_ phrase: String) async -> Bool {
        if exactPlace(phrase) { return true }
        if SoftwarePanel.shared.handle(phrase) { return true }
        guard AppNavigator.available(false) else { return false }
        let intent = await Task.detached { VoiceIntent.resolve(phrase, apps: InstalledLibrary.scan()) }.value
        guard !Task.isCancelled, AppNavigator.available(false) else { return true }
        switch intent {
        case .screen, .local, .review: return false
        case .launch, .navigation, .web, .place:
            perform(intent, phrase)
            return true
        }
    }

    /// A place saved under exactly these words is shown for approval. It comes before an
    /// app's own listed place of the same name. False when the words are not one.
    private func exactPlace(_ input: String) -> Bool {
        guard case .place(let request) = AssistantRoute.parse(input), request.written == nil else { return false }
        open(.place(request))
        return true
    }

    func submit(_ input: String) {
        if exactPlace(input) { return }
        if SoftwarePanel.shared.handle(input) { return }
        switch AssistantRoute.parse(input) {
        case .web: open(AssistantRoute.parse(input)); return
        case .place:
            // Not the exact saved name. It is read the way a spoken request is, so a place the
            // app itself lists under these words comes first. Otherwise the saved place is shown to check.
            reading?.cancel()
            reading = Task { @MainActor in
                let done = await act(input)
                if !done && !Task.isCancelled { open(AssistantRoute.parse(input)) }
            }
            return
        case .apps, .workspaces, .resume, .search, .command: break
        }
        if let guide = OfficeGuide.match(input) {
            office(guide)
        } else if ["office guides", "office help", "open office guides"].contains(input.lowercased()) {
            office()
        } else { open(AssistantRoute.parse(input)) }
    }

    func office(_ guide: OfficeGuide? = nil) {
        dismiss(returnFocus: false)
        OfficeStudio.shared.show(guide)
        if let guide, guide.id.hasSuffix(".open"), OfficeStudio.shared.guide.id == guide.id, !OfficeStudio.shared.busy {
            OfficeStudio.shared.openApp()
        }
    }

    func open(_ route: AssistantRoute) {
        dismiss(returnFocus: false)
        if case .web(let request) = route { WebOpener.shared.begin(request); return }
        if case .place(let request) = route { WebOpener.shared.begin(request); return }
        if case .search(let text) = route, ["away mode","show away mode","open away mode","away inbox","show away inbox"].contains(text.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))) {
            AwayPanel.shared.show()
            return
        }
        Palette.shared.show(route)
    }

    func dismiss(returnFocus: Bool = true) {
        guard let old = panel else { return }
        let wasKey = old.isKeyWindow
        self.panel = nil
        assessment?.cancel()
        assessment = nil
        reading?.cancel()
        reading = nil
        voice.cancel()
        catalogue.clear()
        old.delegate = nil
        old.orderOut(nil)
        old.contentView = nil
        old.close()
        if returnFocus && wasKey && priorApp != NSRunningApplication.current { priorApp?.activate() }
        priorApp = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === panel, !voice.active else { return }
        dismiss(returnFocus: false)
    }
}

private struct AssistantBar: View {
    @ObservedObject var model: PaletteModel
    @ObservedObject var voice: VoiceInput
    let owner: FloatingAssistant
    @ObservedObject private var store = WorkspaceStore.shared
    @StateObject private var files = Downloads()
    @State private var input = ""
    @FocusState private var focused: Bool

    private var text: String { input.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var request: AssistantRoute { AssistantRoute.parse(text) }
    private var term: String {
        switch request {
        case .search(let query), .resume(let query): return query
        case .command: return WindowCommand.parse(text)?.target ?? ""
        default: return ""
        }
    }
    private var matching: [SavedWorkspace] {
        store.saved.filter { term.isEmpty || $0.name.localizedStandardContains(term) }
    }
    private var windowMatches: [(AppGroup, WindowRef)] {
        guard !term.isEmpty else { return [] }
        let words = term.split(whereSeparator: \.isWhitespace).map(String.init)
        return model.groups.flatMap { group in
            group.windows.compactMap { ref -> (AppGroup, WindowRef)? in
                let label = group.name + " " + ref.displayName
                return words.allSatisfy { label.localizedStandardContains($0) } ? (group, ref) : nil
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 23, height: 23)
                Text("MissionX").font(.system(size: 14, weight: .semibold))
                Spacer()
                RemoteStatusLabel().font(.caption).foregroundStyle(.secondary)
                Button { owner.dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 17)) }
                    .buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("Close assistant")
            }
            HStack(spacing: 11) {
                Image(systemName: voice.active ? "waveform" : "magnifyingglass").foregroundStyle(.cyan)
                if !voice.assessing.isEmpty {
                    Text(voice.assessing).lineLimit(2).frame(maxWidth:.infinity,alignment:.leading)
                } else if voice.active {
                    Text(voice.transcript.isEmpty ? (voice.finishing ? "Finishing…" : "Listening for your request…") : voice.transcript)
                        .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    TextField("Find a file, show an app or resume a set", text: $input)
                        .textFieldStyle(.plain).focused($focused)
                        .onSubmit { if !text.isEmpty { owner.submit(text) } }
                    if !text.isEmpty {
                        Button { input = ""; focused = true } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel("Clear")
                    }
                }
                if voice.finishing || !voice.assessing.isEmpty {
                    ProgressView().controlSize(.small).frame(width: 34, height: 34)
                        .accessibilityLabel("Finishing speech recognition")
                } else {
                    Button { owner.listen() } label: {
                        Image(systemName: voice.active ? "stop.fill" : "mic.fill").font(.system(size: 16))
                            .frame(width: 34, height: 34).foregroundStyle(.white)
                            .background(voice.active ? Color.red : .blue, in: Circle())
                    }.buttonStyle(.plain).keyboardShortcut("d").help("Toggle voice (⌘D)")
                     .accessibilityLabel(voice.active ? "Finish speaking" : "Speak")
                }
            }.font(.system(size: 16)).padding(.horizontal, 12).frame(height: 52)
             .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 14))
             .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.cyan.opacity(0.5)))
            VStack(alignment: .leading, spacing: 3) {
                if !voice.assessing.isEmpty {
                    Text("\(ModelProvider.label) is checking your request…").font(.headline)
                    Button("Cancel") { owner.dismiss() }
                } else if voice.active {
                    Text("Try “Open Teams” or “Help with Outlook”.").font(.headline)
                    Text("Pause for 1.5 seconds. \(ModelProvider.transcriptNote)").foregroundStyle(.secondary)
                    Button("Cancel voice input") { voice.cancel(); focused = true }
                } else if voice.draft != nil {
                    Text("Check what I heard").font(.headline)
                    Text("Edit the text above or press Return to continue.").foregroundStyle(.secondary)
                    Button("Submit reviewed text") { owner.submit(text) }
                        .buttonStyle(.borderedProminent).disabled(text.isEmpty)
                } else if !voice.error.isEmpty {
                    Text(voice.error).foregroundStyle(.orange).font(.callout).lineLimit(3)
                } else if text.isEmpty {
                    if !store.saved.isEmpty {
                        Text("Resume a set").font(.caption).foregroundStyle(.secondary)
                        ForEach(store.saved.prefix(2)) { ws in workspaceRow(ws) }
                    } else {
                        Text("Try a request").font(.caption).foregroundStyle(.secondary)
                        row("macwindow", "Show Chrome", "See its windows") { owner.open(.command("Show Chrome")) }
                        row("square.stack.3d.up", "Create a set", "Group your windows") { owner.open(.workspaces) }
                    }
                } else if let guide = OfficeGuide.match(text) {
                    row("books.vertical", guide.title, "Review in Office  ↩") { owner.office(guide) }
                    Text(guide.steps.first ?? "").font(.callout).foregroundStyle(.secondary)
                } else { suggestions }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Divider()
            HStack(spacing: 20) {
                Button { owner.open(.apps) } label: { Label("Apps", systemImage: "square.grid.2x2") }
                Button { owner.open(.search(text)) } label: { Label("Find Work", systemImage: "magnifyingglass") }
                Button { owner.dismiss(returnFocus:false); SoftwarePanel.shared.show(text) } label: { Label("Library", systemImage: "books.vertical") }
                Button { owner.office() } label: { Label("Office", systemImage: "doc.text") }
                Button { owner.open(.workspaces) } label: { Label("Sets", systemImage: "square.stack.3d.up") }
                Spacer()
                Text(voice.active ? "Esc to cancel" : "⌘D  Voice     Esc  Dismiss").foregroundStyle(.secondary).font(.caption)
            }.buttonStyle(.plain).disabled(voice.active || !voice.assessing.isEmpty)
        }
        .padding(.horizontal, 20).padding(.vertical, 15)
        .background(LinearGradient(colors: [Color(red: 0.10, green: 0.15, blue: 0.25), Color(red: 0.045, green: 0.065, blue: 0.108)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.18)))
        .onAppear { DispatchQueue.main.async { focused = true } }
        .onDisappear { files.stop() }
        .onChange(of: voice.draft) { _, draft in
            guard let draft else { return }
            input = draft
            files.stop()
            DispatchQueue.main.async { focused = true }
        }
        .onChange(of: voice.active) { _, active in
            if active { files.stop() }
            else { DispatchQueue.main.async { focused = true } }
        }
        .onChange(of: input) { _, value in
            if voice.draft == value { return }
            voice.clearFeedback()
            if case .search(let query) = request { files.search(query, includeContents: false) }
            else { files.search("") }
        }
    }

    @ViewBuilder private var suggestions: some View {
        switch request {
        case .command:
            row("rectangle.on.rectangle", text, "Review  ↩") { owner.open(request) }
            Text("Only a matched app can receive a command. Changes require confirmation.")
                .font(.callout).foregroundStyle(.secondary)
        case .web:
            row("globe", text, "Review  ↩") { owner.submit(text) }
            Text("MissionX shows the address and the browser first. Nothing opens until you choose Open.")
                .font(.callout).foregroundStyle(.secondary)
        case .place:
            row("link", text, "Review  ↩") { owner.submit(text) }
            Text("MissionX shows the address and the app that receives it first. Nothing opens until you choose Open.")
                .font(.callout).foregroundStyle(.secondary)
        case .workspaces, .apps:
            row("square.grid.2x2", text, "Open  ↩") { owner.open(request) }
        case .resume, .search:
            let ws = term.isEmpty ? nil : matching.first
            let win = windowMatches.first
            if let ws { workspaceRow(ws) }
            if let (group, ref) = win {
                row("macwindow", ref.displayName, group.name) {
                    guard ref.valid, ref.window.title == ref.title,
                          ref.window.value(kAXMinimizedAttribute) as? Bool == false else { owner.open(.search(term)); return }
                    model.focus(ref)
                    owner.dismiss(returnFocus: false)
                }
            }
            if let file = files.documents.first, win == nil || ws == nil {
                row("doc.text", file.url.lastPathComponent, "Reveal") {
                    owner.dismiss(returnFocus: false)
                    NSWorkspace.shared.activateFileViewerSelecting([file.url])
                }
            }
            if case .resume = request {
                row("square.stack.3d.up", "Review set", "Return  ↩") { owner.open(request) }
            } else {
                row("magnifyingglass", "Search all windows, tabs and files", "Return  ↩") { owner.open(request) }
            }
        }
    }
    private func workspaceRow(_ workspace: SavedWorkspace) -> some View {
        row("square.stack.3d.up", workspace.name, "Review · \(WindowLayout.count(workspace.count))") {
            owner.open(.resume(workspace.name))
        }
    }

    private func row(_ symbol: String, _ title: String, _ action: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 20).foregroundStyle(.cyan)
                Text(title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(action).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }.frame(height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

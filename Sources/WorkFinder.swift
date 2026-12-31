import SwiftUI

struct WorkFinder: View {
    @ObservedObject var model: PaletteModel
    @FocusState private var focused: Bool
    @StateObject private var downloads = Downloads()
    @StateObject private var tabs = BrowserTabs()
    @ObservedObject private var spaces = WorkspaceStore.shared
    @State private var scope = FileScope.mac
    @State private var contents = true
    @State private var source = Source.all

    private enum Source: String, CaseIterable { case all = "All", windows = "Windows", files = "Files", tabs = "Tabs" }
    private var workspaces: [SavedWorkspace] {
        guard source == .all, !text.isEmpty else { return [] }
        return spaces.saved.filter { $0.name.localizedStandardContains(text) }
    }
    private var showFiles: Bool { source == .all || source == .files }
    private var showTabs: Bool { source == .all || source == .tabs }
    private var showWindows: Bool { source == .all || source == .windows }
    /// The words on show, read as a request. Read once and kept until the words, the
    /// website setting, My Places or the known browser names change, because several
    /// parts of this view ask for it.
    private var route: AssistantRoute { memo.route(text) }
    private var isCommand: Bool {
        switch route {
        case .command, .workspaces, .apps, .resume, .web: return true
        // A place matched by its exact name goes straight to its approval. A near match is
        // read the way a spoken request is, so an app's own listed place can come first.
        case .place(let request): return request.written == nil
        case .search: return false
        }
    }
    private var isWeb: Bool { if case .web = route { return true } else { return false } }
    private var isPlace: Bool { if case .place = route { return true } else { return false } }
    /// "Open", "launch", "start" or "in" with the name of an installed app after it.
    private var namesApp: Bool {
        guard text.utf8.count <= 300, let first = text.lowercased().split(whereSeparator: \.isWhitespace).first,
              ["open", "launch", "start", "in"].contains(first) else { return false }
        return VoiceIntent.names(text, apps: apps)
    }
    /// A sentence that asks for something to be done is not looked up as a file or a tab.
    /// The button, the search as you type and Return all go by this one answer.
    private var isAction: Bool { isCommand || isPlace || isWebOff || WebRequest.actionShaped(text) || namesApp }
    /// Text that would open a website if that were not turned off in the menu. A bare name
    /// ("open netflix") counts only once the scan shows that no one installed app has it,
    /// which is when `WebOpener.begin` would show a website.
    private var isWebOff: Bool {
        guard !WebRequest.enabled, !isCommand, case .web(let request) = memo.route(text, forced: true) else { return false }
        return request.marked || scanned && WebOpener.apps(named: request, in: apps).count != 1
    }
    private var query: String {
        get { model.workQuery }
        nonmutating set { model.workQuery = newValue }
    }
    @State private var shortcut: WorkShortcut?
    @State private var terms: WorkTerms?
    @State private var pending: Task<Void, Never>?
    @State private var notice = ""
    @State private var reading = false
    @State private var apps: [InstalledApp] = []
    @State private var scanned = false
    @State private var memo = RouteMemo()
    /// Return was pressed before the installed apps were known. The search runs after the scan.
    @State private var waiting = false
    @State private var available = WorkSearch.available

    private struct Row: Identifiable {
        let group: AppGroup
        let ref: WindowRef?
        let index: Int
        var id: String { group.token + "-\(index)" }
        var item: WorkItem { WorkItem(app: group.name, title: ref?.title ?? "") }
    }

    private var rows: [Row] {
        model.groups.flatMap { group -> [Row] in
            if group.windows.isEmpty { return [Row(group: group, ref: nil, index: 0)] }
            return group.windows.enumerated().map { Row(group: group, ref: $1, index: $0) }
        }
    }
    private var text: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("Find Work").font(.system(size: 24, weight: .bold))
                Spacer()
                Picker("Results", selection: $source) {
                    ForEach(Source.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).frame(width: 320)
            }
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search windows, tabs, files or sets", text: Binding(
                    get: { query }, set: { reset(); query = $0; model.message = "" }
                )).textFieldStyle(.plain).font(.system(size: 16)).focused($focused).onSubmit { search() }
                if !query.isEmpty || shortcut != nil {
                    Button { reset(); query = ""; focused = true } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain).accessibilityLabel("Clear work search")
                }
                if pending != nil || waiting {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { reset() }
                } else if isAction {
                    Button(isWeb || isWebOff ? "Review website" : isPlace ? "Review place" : isCommand ? "Review command" : "Do This") { search() }
                        .buttonStyle(.borderedProminent).controlSize(.large).disabled(isWebOff)
                } else if available && showWindows {
                    Button { search() } label: { Label("Find related", systemImage: "sparkles") }
                        .buttonStyle(.borderedProminent).controlSize(.large).disabled(text.isEmpty)
                }
            }.padding(.horizontal, 14).frame(height: 54)
             .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
             .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(focused ? Color.accentColor : .clear, lineWidth: 1.5))

            if showFiles {
                HStack(spacing: 16) {
                    Label("Files", systemImage: "folder").foregroundStyle(.secondary)
                    Picker("Search location", selection: $scope) {
                        ForEach(FileScope.allCases) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.menu).labelsHidden().frame(width: 150)
                    Toggle("Search indexed contents", isOn: $contents).toggleStyle(.checkbox)
                    Spacer()
                    if downloads.loading || tabs.loading { ProgressView().controlSize(.small) }
                }
            }
            if text.isEmpty && showWindows {
            HStack(spacing: 10) {
                ForEach(WorkShortcut.allCases, id: \.self) { option in
                    Button {
                        let previous = shortcut
                        reset()
                        query = ""
                        if previous != option { shortcut = option }
                    } label: {
                        Label(option.rawValue, systemImage: option.icon).fontWeight(.medium)
                            .padding(.horizontal, 14).frame(height: 33)
                            .foregroundStyle(shortcut == option ? Color.white : .primary)
                            .background(shortcut == option ? Color.accentColor : .primary.opacity(0.075), in: Capsule())
                            .contentShape(Capsule())
                    }.buttonStyle(.plain).accessibilityAddTraits(shortcut == option ? .isSelected : [])
                }
            }
            }
            Text(status).foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
            Divider()
            results
        }
        .padding(.horizontal, 36).padding(.vertical, 25)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            // Let AppKit install the field editor after replacing the app search.
            DispatchQueue.main.async { focused = true }
        }
        .task {
            apps = await Task.detached { InstalledLibrary.scan() }.value
            scanned = true
            refreshResults()
            if waiting { search() }
        }
        .onDisappear { reset(); downloads.stop(); tabs.stop() }
        .onChange(of: text, initial: true) { _, _ in refreshResults() }
        .onChange(of: model.voiceSearchID) { _, _ in reset(); source = .all; scope = .mac; refreshResults() }
        .onChange(of: source) { _, _ in reset(); refreshResults() }
        .onChange(of: scope) { _, _ in refreshResults() }
        .onChange(of: contents) { _, _ in refreshResults() }
        .onChange(of: model.loading) { _, loading in if !loading { available = WorkSearch.available; refreshResults() } }
    }

    private func refreshResults() {
        let lookup = isAction ? "" : text
        downloads.search(showFiles ? lookup : "", scope: scope, includeContents: contents)
        tabs.search(showTabs ? lookup : "", groups: model.groups)
    }

    private var status: String {
        if !notice.isEmpty { return notice }
        if let shortcut { return "Showing \(shortcut.rawValue.lowercased()) across apps. Click the shortcut again to see everything." }
        if waiting { return "Checking the apps on this Mac…" }
        if pending != nil { return reading ? "Reading that request…" : "Looking for related windows on this Mac…" }
        if terms != nil { return "Related suggestions use Apple Intelligence. Check the app and title before switching." }
        if isWebOff { return "Opening websites is turned off. Turn on Open Websites on Request in the MissionX menu." }
        if source == .tabs { return "Search tab titles that Safari and Google Chrome expose through Accessibility." }
        if source == .files { return "Spotlight searches indexed local items. Filenames appear before content matches." }
        if isWeb { return "Press Return to see the address and the browser. Nothing opens until you choose Open." }
        if isPlace { return "Press Return to see the address and the app that receives it. Nothing opens until you choose Open." }
        if isAction && !isCommand && !isPlace { return "This reads as something to do, not a search. Press Return to do it. MissionX opens an app, one listed place in it or a website, and nothing else from here." }
        if !available { return "Search by name or type a command such as “show Chrome” or “open YouTube”." }
        return "Press Return to find related windows or try “resume Design”, “show Chrome” and “open YouTube”."
    }

    private func reset() {
        pending?.cancel()
        pending = nil
        reading = false
        waiting = false
        shortcut = nil
        terms = nil
        notice = ""
    }

    private func search() {
        guard !text.isEmpty, pending == nil else { return }
        reset()
        if isCommand { model.route(AssistantRoute.parse(text)); return }
        let request = text
        // Turned off in the menu: the sentence is neither opened nor passed on to anything else.
        guard !isWebOff else { return }
        // Whether "Open Notes" is an action or a search depends on the installed apps.
        guard scanned else { waiting = true; return }
        if isAction {
            pending = Task { @MainActor in
                reading = true
                let done = await FloatingAssistant.shared.act(request)
                guard !Task.isCancelled else { return }
                reading = false
                if !done {
                    notice = "MissionX could not read that as one clear thing to do, so nothing was done. Try “Open Notes” or “Open YouTube and search for kettles”, or choose the app in App Library for a task inside it."
                }
                pending = nil
            }
            return
        }
        guard showWindows else { return }
        available = WorkSearch.available
        guard available else { return }
        pending = Task { @MainActor in
            do {
                let result = try await WorkSearch.interpret(request)
                guard !Task.isCancelled else { return }
                terms = result
            } catch {
                guard !Task.isCancelled else { return }
                notice = request.utf8.count > 512 ? "Try a shorter phrase. Showing text matches only." :
                    "Apple Intelligence couldn’t expand this search. Showing text matches only."
            }
            pending = nil
        }
    }

    @ViewBuilder private var results: some View {
        let catalogue = rows
        let items = catalogue.map(\.item)
        let all = text.isEmpty && shortcut == nil
        let direct = !showWindows ? [] : all ? Array(items.indices) : WorkSearch.direct(text, in: items)
        let existing = Set(direct)
        let related = (shortcut?.terms ?? terms).map { keywords in
            WorkSearch.rank(keywords, for: text, in: items).filter { !existing.contains($0) }
        } ?? []
        if direct.isEmpty && related.isEmpty && downloads.documents.isEmpty && tabs.matches.isEmpty && workspaces.isEmpty {
            if pending != nil || waiting || model.loading || downloads.loading || tabs.loading {
                ProgressView("Searching…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label(downloads.failed ? "Spotlight search incomplete" : text.isEmpty ? "Type a search above" :
                          isWebOff ? "Opening websites is turned off" : isAction ? (isWeb || isPlace || isCommand ? "Press Return to review this" : "Press Return to do this") : "No matches", systemImage: isAction && !downloads.failed ? "arrow.turn.down.left" : "magnifyingglass")
                } description: {
                    Text(downloads.failed ? "Check Spotlight indexing or try again with ⌘R." :
                         isAction ? "Files and tabs are not searched for a request like this." :
                         "Try part of a title or filename. Files and tabs need at least two characters.")
                } actions: {
                    Button("Show all windows") { reset(); source = .all; query = ""; focused = true }
                }
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if !workspaces.isEmpty {
                        Text("Sets").font(.headline).foregroundStyle(.secondary)
                        ForEach(workspaces) { item in
                            HStack {
                                Label(item.name, systemImage: "square.stack.3d.up")
                                Spacer()
                                Button("Review & Restore") { model.route(.resume(item.name)) }
                            }.padding(12).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 11))
                        }
                    }
                    section(all ? "Across all apps" : "Open windows", indices: direct, catalogue: catalogue)
                    if showTabs && !tabs.matches.isEmpty {
                        Text("Browser tabs  ·  \(tabs.matches.count)").font(.headline).foregroundStyle(.secondary)
                        ForEach(tabs.matches) { tab in
                            HStack {
                                Label(tab.title, systemImage: "rectangle.on.rectangle").lineLimit(1)
                                Spacer()
                                Text(tab.appName).font(.caption).foregroundStyle(.secondary)
                                Button("Switch to tab") { tabs.select(tab, model: model) }.disabled(tabs.loading)
                            }.padding(12).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 11))
                        }
                    }
                    if showFiles && !text.isEmpty { fileResults }
                    section(shortcut?.rawValue ?? "Related suggestions", indices: related, catalogue: catalogue)
                }
            }.id(query + (shortcut?.rawValue ?? "")).disabled(model.loading || model.busy)
        }
    }

    @ViewBuilder private func section(_ title: String, indices: [Int], catalogue: [Row]) -> some View {
        if !indices.isEmpty {
            Text("\(title)  ·  \(indices.count)").font(.headline).foregroundStyle(.secondary).padding(.vertical, 4)
            ForEach(indices.map { catalogue[$0] }) { row in
                HStack(spacing: 12) {
                    Image(nsImage: row.group.icon).resizable().frame(width: 35, height: 35)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.ref?.displayName ?? row.group.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                        Text(row.ref == nil ? location(row.group) : row.group.name)
                            .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Button("Show app") {
                        model.query = ""
                        model.inspect(row.group)
                        model.findingWork = false
                    }.help("See all \(row.group.name) windows and desktop controls")
                    if let ref = row.ref {
                        Button { model.close([ref], in: row.group, confirm: false) } label: {
                            Label("Close", systemImage: "xmark.circle.fill").foregroundStyle(.red)
                        }.buttonStyle(.plain).accessibilityLabel("Close \(ref.displayName)").help("Close this window")
                        Button("Switch") {
                            guard ref.valid, ref.window.title ?? "" == ref.title,
                                  ref.window.value(kAXMinimizedAttribute) as? Bool != true else {
                                model.message = "That window changed. Please choose again."
                                model.refresh()
                                return
                            }
                            model.focus(ref)
                        }.buttonStyle(.borderedProminent).help("Switch to \(ref.displayName)")
                    }
                }.padding(.horizontal, 15).frame(height: 60)
                 .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11))
            }
        }
    }

    @ViewBuilder private var fileResults: some View {
        if downloads.loading { Text("Searching local files…").foregroundStyle(.secondary) }
        if downloads.failed { Text("Spotlight couldn’t finish searching. Press ⌘R to retry.").foregroundStyle(.secondary) }
        if !downloads.documents.isEmpty {
            let count = downloads.total > 12 ? "Top 12" : "\(downloads.documents.count)"
            Label("Files  ·  \(count)", systemImage: "folder").font(.headline)
                .foregroundStyle(.secondary).padding(.vertical, 4)
            ForEach(downloads.documents) { document in
                let url = document.url
                HStack(spacing: 12) {
                    Image(systemName: document.isFolder ? "folder.fill" : "doc.text.fill").font(.system(size: 28)).frame(width: 35)
                        .foregroundStyle(url.pathExtension.lowercased() == "pdf" ? Color.red : Color.accentColor)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(url.lastPathComponent).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                        Text((document.contentMatch ? "Contents  ·  " : "") + document.location + (document.modified.map {
                            "  ·  " + $0.formatted(date: .abbreviated, time: .shortened)
                        } ?? "")).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    if document.canOpen {
                    Button("Open") {
                        if !NSWorkspace.shared.open(url) {
                            model.message = "Couldn’t open the document. Check its location in Finder."
                        }
                    }.buttonStyle(.borderedProminent).help("Open \(url.lastPathComponent)")
                    }
                }.padding(.horizontal, 15).frame(height: 60)
                 .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11))
            }
        }
    }

    private func location(_ group: AppGroup) -> String {
        let places = model.desktops.filter { group.locations[$0.id, default: 0] > 0 }.map(\.name)
        return (places.isEmpty ? "" : places.joined(separator: ", ") + "  ·  ") + "Window titles unavailable"
    }
}

/// Keeps the last reading of a request for Find Work: as the settings stand, and as it
/// would be read with opening websites turned on.
private final class RouteMemo {
    private struct Stamp: Equatable {
        let text: String
        let web: Bool
        let places: Int
        let browsers: [String]
    }
    private var kept = [Bool: (stamp: Stamp, route: AssistantRoute)]()

    /// `forced` reads the words as if opening websites were turned on.
    func route(_ text: String, forced: Bool = false) -> AssistantRoute {
        let stamp = Stamp(text: text, web: forced || WebRequest.enabled, places: AppPlaces.generation, browsers: WebBrowserNames.current)
        if let held = kept[forced], held.stamp == stamp { return held.route }
        let fresh = AssistantRoute.parse(text, web: stamp.web)
        kept[forced] = (stamp, fresh)
        return fresh
    }
}

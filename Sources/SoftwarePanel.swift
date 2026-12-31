import SwiftUI
import AppKit

@MainActor final class SoftwarePanel: ObservableObject {
    static let shared = SoftwarePanel()
    private var window: NSWindow?
    @Published var apps: [InstalledApp] = []
    @Published var selection: String?
    @Published var query = ""
    @Published var task = ""
    @Published var message = ""
    @Published var busy = false
    @Published var learning = false
    @Published var notes = ""
    @Published var actions: [AppNavigation] = []
    @Published var topics: [HelpTopic] = []
    private var lookup: Task<Void,Never>?
    var matches: [InstalledApp] { InstalledLibrary.search(apps,query) }
    var current: InstalledApp? { apps.first { $0.id == selection } }
    func show(_ initial: String = "", help: String = "") {
        guard AppNavigator.available(false) else { return }
        if window == nil {
            let win = NSWindow(contentRect:NSRect(x:0,y:0,width:960,height:650),
                               styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
            win.title = "MissionX • App Library"
            win.isReleasedWhenClosed = false
            win.isRestorable = false
            let host = NSHostingView(rootView:SoftwareView(model:self))
            host.sizingOptions = [.minSize]
            win.contentView = host
            win.contentMinSize = NSSize(width:800,height:520)
            win.center()
            window = win
        }
        apps = InstalledLibrary.scan()
        query = initial
        select(matches.first?.id, help:help)
        NSApp.activate()
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
    }
    func select(_ id: String?, help: String = "") {
        selection = id
        task = help
        message = ""
        topics = []
        lookup?.cancel()
        guard let app = current else { actions = []; notes = ""; return }
        notes = LunaGuide.saved(app) ?? ""
        actions = AppNavigator.actions(app)
        search()
    }
    func search() {
        lookup?.cancel()
        topics = []
        guard let app = current else { return }
        let text = task.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        lookup = Task {
            try? await Task.sleep(for:.milliseconds(230))
            guard !Task.isCancelled else { return }
            let hits = await Task.detached { AppHelp.find(app,query:text) }.value
            guard !Task.isCancelled, app.id == selection else { return }
            topics = hits
        }
    }
    func run(_ app: InstalledApp, _ action: AppNavigation? = nil, fromAssistant: Bool = false) {
        guard !busy else { return }
        busy = true
        message = ""
        Task {
            defer { busy = false }
            do {
                let state = try await AppNavigator.perform(app,actionID:action?.id,remote:false)
                if selection == app.id {
                    message = state.hasPrefix("tab_") ? "Requested \(action?.label ?? "tab") in Teams." : state == "shortcut_sent" ? "Shortcut sent to \(app.name). Check its active view." :
                        state == "menu_pressed" ? "Selected \(action?.label ?? "menu") in \(app.name)." : "\(app.name) is running."
                    actions = AppNavigator.actions(app)
                }
            } catch {
                if fromAssistant { show(app.name) }
                if selection == app.id { message = error.localizedDescription }
            }
        }
    }
    func learn(_ app: InstalledApp) {
        guard !learning else { return }
        learning = true
        message = ""
        Task {
            defer { learning = false }
            do {
                let result = try await Task.detached { try LunaGuide.learn(app) }.value
                UserDefaults.standard.set(["version":app.version,"text":result],forKey:LunaGuide.key(app))
                if selection == app.id { notes = result; search() }
            } catch {
                if selection == app.id { message = "\(ModelProvider.label) couldn’t create tips. Check AI Model in the MissionX menu or try again. The built-in guide still works." }
            }
        }
    }
    func handle(_ input: String) -> Bool {
        let text = input.trimmingCharacters(in:.whitespacesAndNewlines).lowercased().trimmingCharacters(in:CharacterSet(charactersIn:".!?"))
        if ["app library","open app library","software guides","app guides"].contains(text) {
            FloatingAssistant.shared.dismiss(returnFocus:false); show(); return true
        }
        for prefix in ["search help in ","help with ","help for ","open ","launch ","start "] where text.hasPrefix(prefix) {
            let target = String(text.dropFirst(prefix.count))
            let parts = target.components(separatedBy:" for ")
            let help = prefix.contains("help")
            let name = help ? parts[0] : target
            let fresh = InstalledLibrary.scan()
            // Only names and explicit product aliases can launch. Never launch from fuzzy results.
            let exact = fresh.filter { $0.names.prefix(3).contains { $0.lowercased() == name } }
            let aliases = fresh.filter { $0.guide?.aliases.first?.lowercased() == name }
            let found = exact.isEmpty ? aliases : exact
            if found.isEmpty && !help {
                for app in fresh {
                    for action in AppNavigation.known[app.id] ?? [] {
                        let labels = [action.id, action.label.lowercased()]
                        let products = [app.name.lowercased(), app.guide?.aliases.first?.lowercased() ?? app.name.lowercased()]
                        if products.contains(where: { product in labels.contains { name == product + " " + $0 } }) {
                            FloatingAssistant.shared.dismiss(returnFocus:false)
                            run(app,action,fromAssistant:true)
                            return true
                        }
                    }
                }
            }
            guard found.count == 1, let app = found.first else { return false }
            FloatingAssistant.shared.dismiss(returnFocus:false)
            if help { show(app.name,help:parts.dropFirst().joined(separator:" for ")) }
            else { run(app,fromAssistant:true) }
            return true
        }
        return false
    }
}

private struct SoftwareView: View {
    @ObservedObject var model: SoftwarePanel
    @State private var confirmTips = false
    // Read in detail so its privacy notes follow a change in the AI Model menu.
    @AppStorage(ModelProvider.providerKey) private var provider = ""
    @AppStorage(ModelProvider.seenKey) private var seen = 0.0
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text("App Library").font(.title2.bold())
                    Spacer()
                    Button { model.show(model.query,help:model.task) } label: { Image(systemName:"arrow.clockwise") }
                        .buttonStyle(.plain).help("Rescan installed apps")
                }
                TextField("Find an app or task",text:Binding(get:{model.query},set:{ if model.query != $0 { model.query = $0; model.select(model.matches.first?.id) } }))
                    .textFieldStyle(.roundedBorder).focused($focused)
                    // Return on a website request, such as "open YouTube and search for kettles", shows it for approval.
                    .onSubmit { WebOpener.shared.offer(model.query) }
                Text(model.matches.count == 1 ? "1 APP" : "\(model.matches.count) APPS").font(.caption.bold()).foregroundStyle(.secondary)
                List(model.matches,selection:Binding(get:{model.selection},set:{ if $0 != model.selection { model.select($0) } })) { app in
                    HStack(spacing:9) {
                        Image(nsImage:NSWorkspace.shared.icon(forFile:app.url.path)).resizable().frame(width:30,height:30)
                        Text(app.name).lineLimit(1)
                        Spacer()
                        if app.guide != nil { Image(systemName:"book.closed").font(.caption).foregroundStyle(.secondary) }
                    }.padding(.vertical,3).tag(app.id)
                }.listStyle(.sidebar).scrollContentBackground(.hidden)
            }.padding(16).frame(width:267).background(.quaternary.opacity(0.45))
            Divider()
            if let app = model.current {
                ScrollView { detail(app).padding(24).frame(maxWidth:.infinity,alignment:.leading) }.id(app.id)
            } else {
                ContentUnavailableView("No app found",systemImage:"square.grid.2x2",description:Text("Try a shorter name or rescan after installing an app."))
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }.frame(minWidth:800,minHeight:520).onAppear { focused = true }
    }
    @ViewBuilder func detail(_ app: InstalledApp) -> some View {
        let _ = (provider, seen)
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:14) {
                Image(nsImage:NSWorkspace.shared.icon(forFile:app.url.path)).resizable().frame(width:58,height:58)
                VStack(alignment:.leading,spacing:4) {
                    Text(app.name).font(.title.bold()).lineLimit(2)
                    Text(app.guide?.summary ?? "Open the app to discover supported menu actions.").foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
                Spacer()
                Button("Open") { model.run(app) }.buttonStyle(.borderedProminent).controlSize(.large).disabled(model.busy)
            }
            Divider()
            HStack {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField("Search \(app.name) help",text:$model.task).textFieldStyle(.plain)
                    .onChange(of:model.task) { _,_ in model.search() }
                if !model.task.isEmpty { Button { model.task = "" } label:{ Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain) }
            }.padding(11).background(.quaternary,in:RoundedRectangle(cornerRadius:10))
            HStack(spacing:10) {
                Button {
                    let task = model.task
                    // With a browser selected, a website request is shown for approval and opened there.
                    if WebOpener.shared.offer(task, in: app) { return }
                    // Otherwise the button does only what its label says.
                    if WindowPreview.authorized {
                        ChainRunner.shared.local(app,goal:task) { ScreenTask.shared.local(app,goal:task) }
                    } else { _ = WindowPreview.requestAccess() }
                } label: {
                    Label(WindowPreview.authorized ? "Do with AI" : "Enable Screen Recording",systemImage:"viewfinder")
                }.buttonStyle(.borderedProminent).disabled(WindowPreview.authorized && model.task.trimmingCharacters(in:.whitespaces).isEmpty)
                Text(ModelProvider.screenNote)
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            let available = model.task.isEmpty ? model.actions : AppHelp.candidates(model.actions,query:model.task,topics:model.topics)
            if !available.isEmpty {
                Text(model.task.isEmpty ? "Actions" : "Matching actions").font(.headline)
                LazyVGrid(columns:[GridItem(.adaptive(minimum:150),alignment:.leading)],alignment:.leading,spacing:8) {
                    ForEach(available) { action in
                        Button { model.run(app,action) } label: {
                            Label(action.label,systemImage:"arrow.up.forward.square").lineLimit(1).frame(maxWidth:.infinity,alignment:.leading)
                        }.controlSize(.large).disabled(model.busy)
                    }
                }
            }
            if !model.message.isEmpty { Text(model.message).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true) }
            if !model.task.isEmpty {
                ForEach(model.topics) { hit in
                    VStack(alignment:.leading,spacing:5) {
                        Text(hit.source).font(.caption.bold()).foregroundStyle(.secondary)
                        Text(hit.title).font(.headline)
                        Text(hit.detail).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                    }.padding(12).frame(maxWidth:.infinity,alignment:.leading).background(.quaternary.opacity(0.55),in:RoundedRectangle(cornerRadius:10))
                }
                if model.topics.isEmpty && available.isEmpty { Text("No local match. Try a keyword or open the app’s Help.").foregroundStyle(.secondary) }
                if let book = Bundle(url:app.url)?.object(forInfoDictionaryKey:"CFBundleHelpBookName") as? String {
                    Button("Search in Help Viewer") { NSHelpManager.shared.find(model.task,inBook:NSHelpManager.BookName(book)) }
                }
            } else if let guide = app.guide {
                Text("Quick guide").font(.headline)
                ForEach(Array(guide.steps.enumerated()),id:\.offset) { pos,step in
                    HStack(alignment:.top,spacing:10) {
                        Text(String(pos+1)).font(.caption.bold()).foregroundStyle(.blue).frame(width:22,height:22).background(.blue.opacity(0.12),in:Circle())
                        Text(step).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
                    }
                }
            }
            if let guide = app.guide, let url = URL(string:guide.source) { Link("Open official help ↗",destination:url) }
            Divider()
            HStack {
                Image(systemName:"sparkles").foregroundStyle(.indigo)
                Text("AI tips").font(.headline)
                Spacer()
                if model.learning { ProgressView().controlSize(.small) }
                Button(model.notes.isEmpty ? "Learn with AI" : "Refresh tips") { confirmTips = true }
                    .disabled(model.learning || !ModelProvider.available || !ModelProvider.writesText)
            }
            if !model.notes.isEmpty {
                Text(model.notes).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                Button("Remove tips") { UserDefaults.standard.removeObject(forKey:LunaGuide.key(app));model.notes = "";model.search() }
            } else {
                Text("Optional. \(ModelProvider.tipsNote) Tips are saved on this Mac for this app version.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }.alert("Ask AI about \(app.name)?",isPresented:$confirmTips) {
            Button("Cancel",role:.cancel) {}
            Button("Learn with AI") { model.learn(app) }
        } message: { Text("\(ModelProvider.tipsNote) Your documents and screen stay out of the prompt. Connected chats can search the saved tips. AI tips can be wrong.") }
    }
}

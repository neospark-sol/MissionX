import Cocoa
import Carbon
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller = Controller()
    private var statusItem: NSStatusItem!
    private var hotKey: EventHotKeyRef?
    private var assistantKey: EventHotKeyRef?
    private var voiceKey: EventHotKeyRef?
    private var localShortcuts: Any?
    @MainActor private lazy var remote = RemoteBridge(handler: RemoteTools().handle)
    @MainActor private var remoteConfigured: Bool {
        FileManager.default.fileExists(atPath: RemoteBridge.keyFile.path)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Accessory apps do not inherit a standard Edit menu. Keep search field
        // shortcuts scoped to the active text editor, including paste and select all.
        let mainMenu = NSMenu()
        let editMenu = NSMenu(title: "Edit")
        let edit = mainMenu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "")
        edit.submenu = editMenu
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        NSApp.mainMenu = mainMenu
        // With no model chosen, start looking for a model server on this Mac now, so the
        // first request and the menu already know whether one answers.
        _ = ModelProvider.current
        // So a request can name any browser installed here, not only the usual ones.
        WebBrowserNames.current = WebBrowsers.names()
        // The places the person saved, so a request can name one. Read from the file once, here.
        AppPlaces.current = PlaceFile.load().places
        // The App Control record keeps seven days, also when no new run starts.
        ControlRecord(folder: AppControl.folder).prune()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = MenuBarIcon.make()
        statusItem.button?.toolTip = "MissionX"
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var key = EventHotKeyID()
            guard let event, GetEventParameter(event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                  key.signature == 0x4d495358 else { return OSStatus(eventNotHandledErr) }
            let number = key.id
            DispatchQueue.main.async {
                switch number {
                case 1: FloatingAssistant.shared.dismiss(); Palette.shared.show()
                case 2, 3: FloatingAssistant.shared.toggle(voice: true)
                default: SetActions.shared.press(number)
                }
            }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: 0x4d495358, id: 1)
        RegisterEventHotKey(UInt32(kVK_ANSI_X), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &hotKey)
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), EventHotKeyID(signature: id.signature, id: 2), GetApplicationEventTarget(), 0, &assistantKey)
        RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(controlKey | optionKey), EventHotKeyID(signature: id.signature, id: 3), GetApplicationEventTarget(), 0, &voiceKey)
        // App-targeted key events can bypass Carbon. Consume only our own
        // shortcuts while MissionX has focus, including in a text field.
        localShortcuts = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection([.control, .option, .command, .shift, .function])
            guard flags == [.control, .option] else { return event }
            let code = Int(event.keyCode)
            if let number = SetActions.shared.number(forKeyCode: code) {
                if !event.isARepeat { DispatchQueue.main.async { SetActions.shared.press(number) } }
                return nil
            }
            guard [kVK_Space, kVK_ANSI_V, kVK_ANSI_X].contains(code) else { return event }
            guard !event.isARepeat else { return nil }
            DispatchQueue.main.async {
                if code == kVK_ANSI_X { FloatingAssistant.shared.dismiss(); Palette.shared.show() }
                else { FloatingAssistant.shared.toggle(voice: true) }
            }
            return nil
        }
        SetActions.shared.start()
        controller.openPalette = { FloatingAssistant.shared.dismiss(); Palette.shared.show() }
        if remoteConfigured {
            AwayMode.shared.start(button: statusItem.button)
            if !UserDefaults.standard.bool(forKey: "remotePaused") { remote.start() }
        }
        controller.start()
        WelcomeWindow.shared.showIfNeeded()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if FloatingAssistant.shared.isVisible { return true }
        if AXIsProcessTrusted() { Palette.shared.show() } else { WelcomeWindow.shared.show() }
        return true
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector, checked: Bool = false) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.state = checked ? .on : .off
        }
        func choices<T: Equatable>(_ title: String, _ values: [T], _ current: T, _ label: (T)->String, _ action: Selector) {
            let parent = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
            let child = NSMenu()
            for (i, value) in values.enumerated() {
                let item = child.addItem(withTitle: label(value), action: action, keyEquivalent: "")
                item.tag = i
                item.target = self
                item.state = value == current ? .on : .off
            }
            parent.submenu = child
        }
        let speechShortcuts = [(assistantKey, "⌃⌥Space"), (voiceKey, "⌃⌥V")].compactMap { $0.0 == nil ? nil : $0.1 }.joined(separator: " / ")
        add("Speak to MissionX…" + (speechShortcuts.isEmpty ? "" : "      " + speechShortcuts), #selector(openVoice))
        add("Type to MissionX…", #selector(openAssistant))
        add("App Library…", #selector(openLibrary))
        add("Office Guides…", #selector(openOffice))
        let sets = menu.addItem(withTitle: "Window Sets", action: nil, keyEquivalent: "")
        sets.submenu = setsMenu()
        add(hotKey == nil ? "Open Apps…" : "Open Apps…      ⌃⌥X", #selector(openPalette))
        if !AXIsProcessTrusted() { add("Allow Accessibility Access…", #selector(allow)) }
        menu.addItem(.separator())
        choices("Button Position", Settings.Corner.allCases, Settings.corner, { $0.title }, #selector(corner))
        choices("Button Size", Settings.ButtonSize.allCases, Settings.buttonSize, { $0.title }, #selector(size))
        choices("Hover Shortcuts", Settings.Shortcuts.allCases, Settings.shortcuts, { $0.label }, #selector(shortcuts))
        add("Show Buttons on All Windows", #selector(always), checked: Settings.alwaysShow)
        add("Middle-Click to Close", #selector(middle), checked: Settings.middleClick)
        menu.addItem(.separator())
        if remoteConfigured {
            let away = AwayMode.shared
            let count = away.queue.items.count
            add(count == 0 ? "Away Mode…" : "Away Mode • \(count) waiting…", #selector(openAway), checked: away.enabled && remote.isRunning)
            add(remote.isRunning ? "Pause Remote Control" : "Start Remote Control",
                #selector(toggleRemote), checked: remote.isRunning)
            menu.addItem(.separator())
        }
        let model = menu.addItem(withTitle: "AI Model", action: nil, keyEquivalent: "")
        let models = NSMenu()
        func option(_ title: String, _ action: Selector, _ on: Bool) {
            let item = models.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.state = on ? .on : .off
        }
        let provider = ModelProvider.current
        // The tick shows the model in use, whether it was chosen here or picked by default.
        option(ModelProvider.localModel.isEmpty ? "Local model on this Mac" : "Local model: " + ModelProvider.localModel, #selector(useLocal), provider == .local)
        option("GPT-6 Luna through Codex" + (LunaGuide.cli == nil ? " (Codex CLI not found)" : ""), #selector(useLuna), provider == .luna)
        option("Jev through TypeSafe AI" + (ModelProvider.jevKey() == nil ? " (no API key)" : ""), #selector(useJev), provider == .jev)
        option("Apple on-device model" + (ModelProvider.appleReady ? " (less accurate)" : " (not available on this Mac)"), #selector(useApple), provider == .apple)
        models.addItem(.separator())
        option("Choose Local Model…", #selector(chooseLocal), false)
        option("Set Jev API Key…", #selector(setJevKey), false)
        model.submenu = models
        add("Command Chains (Experimental)", #selector(chains), checked: ChainRunner.enabled)
        add("Open Websites on Request", #selector(webRequests), checked: WebRequest.enabled)
        choices("Web Search With", WebEngine.allCases, WebEngine.current, { $0.title }, #selector(webEngine))
        add("My Places…", #selector(openPlaces))
        if remoteConfigured {
            add("Allow File Search from Chats", #selector(fileSearch), checked: RemoteFind.enabled)
            add("Show Chat Orders on Screen", #selector(chatBanner), checked: RemoteOptions.banner)
            add("Allow WARP Control from Chats", #selector(warpControl), checked: RemoteOptions.warpControl)
            add("Allow Window Screenshots to Chats", #selector(chatScreenshots), checked: RemoteOptions.screenshots)
            add("Allow Advanced Features from Chats", #selector(chatAdvanced), checked: RemoteOptions.advanced)
            add("Allow App Control from Chats", #selector(chatControl), checked: RemoteOptions.appControl)
            add("Apps a Chat May Control…", #selector(controlApps))
            add("Show App Control Record", #selector(controlRecord))
        }
        add("Launch at Login", #selector(login), checked: SMAppService.mainApp.status == .enabled)
        add("About MissionX", #selector(about))
        menu.addItem(withTitle: "Quit MissionX", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }
    @MainActor private func setsMenu() -> NSMenu {
        let menu = NSMenu(), actions = SetActions.shared
        func add(_ title: String, _ key: String?, _ action: Selector, _ set: UUID? = nil) {
            let item = menu.addItem(withTitle: title + (key.map { "      " + $0 } ?? ""), action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = set
        }
        for (index, set) in WorkspaceStore.shared.saved.enumerated() {
            add(set.name, actions.key(at: index), #selector(bringSet), set.id)
        }
        if actions.canGoBack { add("Go Back", actions.backKey, #selector(goBack)) }
        if menu.numberOfItems > 0 { menu.addItem(.separator()) }
        add("Manage Sets…", nil, #selector(openSpaces))
        return menu
    }
    @MainActor @objc func bringSet(_ item: NSMenuItem) {
        if let set = item.representedObject as? UUID { SetActions.shared.bringForward(set) }
    }
    @MainActor @objc func goBack() { SetActions.shared.goBack() }
    @MainActor @objc func openLibrary() { FloatingAssistant.shared.dismiss(); SoftwarePanel.shared.show() }
    @MainActor @objc func openOffice() { FloatingAssistant.shared.dismiss(); OfficeStudio.shared.show() }
    @MainActor @objc func openAway() { AwayPanel.shared.show() }

    @MainActor @objc func toggleRemote() {
        let wasRunning = remote.isRunning
        UserDefaults.standard.set(wasRunning, forKey: "remotePaused")
        if wasRunning { remote.stop() } else { remote.start() }
    }

    @MainActor @objc func openAssistant() { FloatingAssistant.shared.toggle(voice: false) }
    @MainActor @objc func openVoice() { FloatingAssistant.shared.toggle(voice: true) }
    @MainActor @objc func openSpaces() { FloatingAssistant.shared.dismiss(); Palette.shared.show(.workspaces) }
    @MainActor @objc func openPalette() { FloatingAssistant.shared.dismiss(); Palette.shared.show() }
    @objc func allow() { WelcomeWindow.openSettings() }
    @objc func about() { WelcomeWindow.shared.show() }
    @objc func corner(_ item: NSMenuItem) { Settings.corner = Settings.Corner.allCases[item.tag] }
    @objc func size(_ item: NSMenuItem) { Settings.buttonSize = Settings.ButtonSize.allCases[item.tag] }
    @objc func shortcuts(_ item: NSMenuItem) { Settings.shortcuts = Settings.Shortcuts.allCases[item.tag] }
    @MainActor @objc func fileSearch() {
        RemoteFind.enabled.toggle()
        if !RemoteFind.enabled { RemoteFind.shared.clear() }
    }
    @objc func chatBanner() { RemoteOptions.banner.toggle() }
    @objc func warpControl() { RemoteOptions.warpControl.toggle() }
    @MainActor @objc func chatScreenshots() {
        guard !RemoteOptions.screenshots else { RemoteOptions.screenshots = false; return }
        let alert = NSAlert()
        alert.messageText = "Send window pictures to your chat?"
        alert.informativeText = "When you ask, MissionX will send one picture of one window you name to the connected chat. The picture goes through Cloudflare to the chat provider, with whatever that window shows. A notice appears on this Mac each time. Nothing is sent while the Mac is locked. Known password managers and system security apps are refused. Any other window is sent exactly as it looks."
        alert.addButton(withTitle: "Allow")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn { RemoteOptions.screenshots = true }
    }
    @MainActor @objc func chatAdvanced() {
        guard !RemoteOptions.advanced else {
            RemoteOptions.advanced = false
            RemoteGate.shared.lock()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Allow advanced features from your chat?"
        alert.informativeText = """
        A connected chat that gives the two unlock values can open a website, open a saved place and run a command chain, with no one at this Mac. The chat gets the plan back first, then confirms it. It can also read the names of your saved places straight away, with no second call: each name, its kind and its app, never the address.

        The unlock is for the chat app that gave the values. Other chat apps you have connected stay locked. An app that was connected before the Worker was updated must disconnect and connect again before it can use advanced features.

        Commands that quit, delete, send, share, accept, buy, install, sign out or change an account stay refused.

        A notice appears on this Mac each time it is unlocked. It locks again after 15 minutes without use, at the end of the day, when the Mac locks or when Remote Control is paused.

        The unlock values are not a strong secret. Your sign-in is the real protection.
        """
        alert.addButton(withTitle: "Allow")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn { RemoteGate.shared.allow() }
    }
    @MainActor @objc func chatControl() {
        guard !RemoteOptions.appControl else {
            RemoteOptions.appControl = false
            AppControl.shared.recheck()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Allow App Control from your chat?"
        alert.informativeText = "A chat you unlock will see the windows of the apps on your list, and it can click and type in them. Steps that could send, delete or change something wait for you to choose Press once on this Mac."
            + (RemoteOptions.advanced ? "" : "\n\nApp Control also needs Allow Advanced Features from Chats, which is off.")
        alert.addButton(withTitle: "Allow")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn { RemoteOptions.appControl = true }
    }
    @MainActor @objc func controlApps() { FloatingAssistant.shared.dismiss(); ControlAppsPanel.shared.show() }
    @MainActor @objc func controlRecord() {
        ControlRecord(folder: AppControl.folder).prepare()
        NSWorkspace.shared.open(AppControl.folder)
    }
    @MainActor @objc func useApple() {
        if ModelProvider.appleReady {
            UserDefaults.standard.set(ModelProvider.apple.rawValue, forKey: ModelProvider.providerKey)
            return
        }
        let alert = NSAlert()
        alert.messageText = "Apple’s on-device model is not available"
        alert.informativeText = "Turn on Apple Intelligence in System Settings, then try again. It needs macOS 26 and a Mac that supports Apple Intelligence."
        NSApp.activate()
        alert.runModal()
    }
    @objc func useLuna() { UserDefaults.standard.set(ModelProvider.luna.rawValue, forKey: ModelProvider.providerKey) }
    /// Counts choices of Local model, so only the latest look for a server saves or undoes anything.
    @MainActor private var localTurn = 0
    /// True while a look for a server is running, and the model that was chosen before it began.
    @MainActor private var localLooking = false, localBefore: String?
    @MainActor @objc func useLocal() {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: ModelProvider.urlKey) != nil, ModelProvider.validModel(ModelProvider.savedLocalModel) {
            defaults.set(ModelProvider.local.rawValue, forKey: ModelProvider.providerKey)
            return
        }
        // Nothing complete is saved. Look for the server again now, so a server that has
        // since stopped is never kept, and save what is found so this choice stays the same one.
        // Local is in force from this moment, so a request made during the look never goes
        // to the model chosen before.
        // Local chosen again during the look must not take the first, unfinished Local as the choice to go back to.
        localBefore = ModelProvider.rollback(saved: defaults.string(forKey: ModelProvider.providerKey), looking: localLooking, before: localBefore)
        localLooking = true
        defaults.set(ModelProvider.local.rawValue, forKey: ModelProvider.providerKey)
        localTurn += 1
        let turn = localTurn
        Task {
            _ = await Task.detached { LocalServer.refresh() }.value
            // Local chosen again meanwhile is the newer choice, and its own look finishes the job.
            guard turn == self.localTurn else { return }
            self.localLooking = false
            // Another model chosen in the menu meanwhile is the newer choice. Leave it.
            guard defaults.string(forKey: ModelProvider.providerKey) == ModelProvider.local.rawValue else { return }
            guard let (base, model) = ModelProvider.localTarget else {
                // No server to use. The earlier choice returns until one is picked by hand.
                defaults.set(self.localBefore, forKey: ModelProvider.providerKey)
                self.chooseLocal()
                return
            }
            defaults.set(base.absoluteString, forKey: ModelProvider.urlKey)
            defaults.set(model, forKey: ModelProvider.modelKey)
        }
    }
    /// Ask the local server which models it has. The address must be on this Mac.
    @MainActor @objc func chooseLocal() {
        let address = NSTextField(string: UserDefaults.standard.string(forKey: ModelProvider.urlKey) ?? ModelProvider.localBase?.absoluteString ?? ModelProvider.defaultLocalURL)
        let name = NSComboBox()
        name.stringValue = ModelProvider.localModel
        name.placeholderString = "Model name, for example qwen4-35b-a3b"
        let form = NSStackView(views: [NSTextField(labelWithString: "Server address (Ollama 11434, LM Studio 1234, llama.cpp 8080)"), address,
                                       NSTextField(labelWithString: "Model"), name])
        form.orientation = .vertical
        form.alignment = .leading
        form.frame = NSRect(x: 0, y: 0, width: 340, height: 104)
        for field in [address, name] as [NSView] { field.widthAnchor.constraint(equalToConstant: 340).isActive = true }
        let base = ModelProvider.localBase
        Task {
            let found = await Task.detached { ModelProvider.localModels(base: base) }.value
            name.addItems(withObjectValues: found)
            if name.stringValue.isEmpty, let first = found.first { name.stringValue = first }
        }
        let alert = NSAlert()
        alert.messageText = "Use a local model"
        alert.informativeText = "MissionX will send voice transcripts and screen-task choices to this model instead of the current one. Start Ollama, LM Studio or a llama.cpp server first. Small models can misread requests. An answer MissionX cannot check stops for review."
        alert.accessoryView = form
        alert.addButton(withTitle: "Use This Model")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let chosen = name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ModelProvider.loopback(address.stringValue) != nil, ModelProvider.validModel(chosen) else {
            let problem = NSAlert()
            problem.messageText = "That model could not be used"
            problem.informativeText = "The address must be http on this Mac with a port, such as http://127.0.0.1:11434/v1, and the model needs a plain name."
            problem.runModal()
            return
        }
        UserDefaults.standard.set(address.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: ModelProvider.urlKey)
        UserDefaults.standard.set(chosen, forKey: ModelProvider.modelKey)
        UserDefaults.standard.set(ModelProvider.local.rawValue, forKey: ModelProvider.providerKey)
    }
    @MainActor @objc func useJev() {
        if ModelProvider.jevKey() != nil { UserDefaults.standard.set(ModelProvider.jev.rawValue, forKey: ModelProvider.providerKey) }
        else { setJevKey() }
    }
    /// The owner types the key here. It goes straight to a private file on this Mac.
    @MainActor @objc func setJevKey() {
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
        field.placeholderString = "TypeSafe AI API key"
        let alert = NSAlert()
        alert.messageText = "Use Jev from TypeSafe AI"
        alert.informativeText = "Jev is a paid, hosted decision model. MissionX will send voice transcripts, the matched app name and its action names to TypeSafe AI instead of the current model. For screen tasks it also sends the task you asked for, the names of on-screen controls and short help excerpts for the app. Audio and screenshots stay on this Mac. Jev cannot write app tips, so switch to another model for those. The key is saved in a private file on this Mac and is not shown again."
        alert.accessoryView = field
        alert.addButton(withTitle: "Save and Use Jev")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard ModelProvider.saveJevKey(field.stringValue), ModelProvider.jevKey() != nil else {
            let problem = NSAlert()
            problem.messageText = "That key could not be saved"
            problem.informativeText = "Paste the API key from the TypeSafe AI console, with no spaces."
            problem.runModal()
            return
        }
        UserDefaults.standard.set(ModelProvider.jev.rawValue, forKey: ModelProvider.providerKey)
    }
    @objc func always() { Settings.alwaysShow.toggle() }
    @MainActor @objc func chains() { ChainRunner.enabled.toggle() }
    @MainActor @objc func webRequests() {
        WebRequest.enabled.toggle()
        if !WebRequest.enabled { WebOpener.shared.cancel() }
    }
    @objc func webEngine(_ item: NSMenuItem) { WebEngine.current = WebEngine.allCases[item.tag] }
    @MainActor @objc func openPlaces() { FloatingAssistant.shared.dismiss(); PlacesPanel.shared.show() }
    @objc func middle() { Settings.middleClick.toggle() }
    @objc func login() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { NSAlert(error: error).runModal() }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

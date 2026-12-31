import AppKit
import SwiftUI

/// Covers one screen without a new Space. Keys are read before any button sees them.
private final class SlideWindow: NSWindow {
    var onKey: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKey?(event) == true { return }
        super.sendEvent(event)
    }
}

/// A full-screen show of open windows. Nothing closes before the end page is confirmed. Pictures are
/// held in memory for the current slide and its neighbours, and dropped on leaving.
@MainActor
final class SlideShow: ObservableObject {
    static let shared = SlideShow()

    private struct Item {
        let ref: WindowRef
        let id: CGWindowID?
        let title: String?
        /// Seen open on a desktop when last read, so leaving the screen later is not mistaken for minimising.
        var wasOpen = false
    }
    struct Picture {
        let title: String?
        /// Nil when no picture could be made.
        let image: NSImage?
        /// Minimised or not readable, so no picture was tried.
        var waiting = false
    }
    private struct Reading {
        let presence: SlideDeck.Presence
        /// Nil when WindowServer was not asked or did not answer, or the app does not list the window.
        let open: Bool?
        let title: String?
        let minimized: Bool?
    }

    @Published private(set) var deck: SlideDeck?
    @Published private(set) var pictures: [Int: Picture] = [:]
    /// Whether pictures are switched on and allowed.
    @Published private(set) var previews = false
    @Published private(set) var asked = false
    private var items: [Item] = []
    /// Counts starts and ends, so a start that was overtaken never covers the screen.
    private var turn = 0
    private var window: SlideWindow?
    private var loading: Task<Void, Never>?
    private var ticker: Task<Void, Never>?
    private var watcher: Task<Void, Never>?
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    /// Tab was pressed on the end page, so Space belongs to the button in focus.
    private var tabbed = false
    private let queue = DispatchQueue(label: "org.missionx.MissionX.slides", qos: .userInitiated)
    private var model: PaletteModel { Palette.shared.model }

    // MARK: Starting

    private var ready: Bool {
        !model.busy && !model.loading && AXIsProcessTrusted() && model.window?.isVisible == true && model.window?.attachedSheet == nil
    }

    func start(set: SavedWorkspace) {
        guard ready else { return }
        let turn = begin()
        SetActions.shared.find(set) { [weak self] found in
            let refs = found.compactMap { $0.window?.ref }
            guard !refs.isEmpty else {
                self?.model.busy = false
                self?.model.message = "No slides to show. The windows in \(set.name) are not open or are on another desktop."
                return
            }
            self?.prepare(refs, notShown: found.count - refs.count, turn)
        }
    }

    private func begin() -> Int {
        model.message = ""
        model.busy = true
        turn += 1
        return turn
    }

    /// Reads each window away from the main thread, then shows the slides if the palette is still in use.
    private func prepare(_ refs: [WindowRef], notShown: Int = 0, _ turn: Int) {
        queue.async { [weak self] in
            let items = refs.map { ref in
                AXUIElementSetMessagingTimeout(ref.window, 0.35)
                return Item(ref: ref, id: WindowPreview.windowID(of: ref.window), title: ref.window.readTitle)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.model.busy = false
                guard turn == self.turn, self.ready, NSApp.isActive, self.model.window?.isKeyWindow == true else {
                    if self.model.window?.isVisible == true { self.model.message = "The slides did not start because you moved to another window." }
                    return
                }
                self.present(items, notShown: notShown)
            }
        }
    }

    /// The chosen window, then those of the same app or with shared words in their titles.
    func start(similarTo ref: WindowRef) {
        guard ready else { return }
        let all = model.groups.flatMap(\.windows)
        guard let index = all.firstIndex(where: { $0.windowKey == ref.windowKey }) else {
            model.message = "No slides to show. That window is no longer available."
            return
        }
        let like = WindowLikeness(all.map { (app: $0.app.localizedName ?? "", title: $0.title) }).like(index)
        prepare(SlideDeck.order(like.both, first: index).map { all[$0] }, begin())
    }

    private func present(_ items: [Item], notShown: Int) {
        end()
        guard let screen = model.window?.screen ?? NSScreen.main,
              let deck = SlideDeck(items.map { ($0.ref.app.localizedName ?? "App", $0.ref.app.processIdentifier, $0.title) }, notShown: notShown) else { return }
        self.items = items
        self.deck = deck
        asked = false
        tabbed = false

        let window = SlideWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.title = "MissionX Slide Show"
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.backgroundColor = .black
        window.appearance = NSAppearance(named: .darkAqua)
        window.collectionBehavior = [.fullScreenNone]
        window.onKey = { [weak self] in self?.key($0) ?? false }
        window.contentView = NSHostingView(rootView: SlideShowView(show: self))
        window.setFrame(screen.frame, display: false)
        self.window = window
        observe(window)
        NSApp.activate()
        // Applies only while MissionX is in front, so another app gets its menu bar and Dock back.
        NSApp.presentationOptions = [.hideDock, .hideMenuBar]
        window.makeKeyAndOrderFront(nil)
        previews = Self.previewsOn
        changed()
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled else { return }
                await self?.watch()
            }
        }
    }

    private func observe(_ window: NSWindow) {
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ object: Any? = nil, _ act: @escaping @MainActor (SlideShow) -> Void) {
            observers.append((center, center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { act(self) } }
            }))
        }
        let workspace = NSWorkspace.shared.notificationCenter
        on(.default, NSWindow.didResignKeyNotification, window) { $0.pause() }
        on(workspace, NSWorkspace.willSleepNotification) { $0.pause() }
        on(workspace, NSWorkspace.screensDidSleepNotification) { $0.pause() }
        on(workspace, NSWorkspace.sessionDidResignActiveNotification) { $0.pause() }
        on(workspace, NSWorkspace.activeSpaceDidChangeNotification) { $0.pause() }
        on(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked")) { $0.pause() }
        on(.default, NSWindow.didBecomeKeyNotification, window) { show in
            guard show.previews != Self.previewsOn else { return }
            show.previews.toggle()
            show.load()
        }
        on(.default, NSApplication.didChangeScreenParametersNotification) { show in
            guard let window = show.window, let screen = window.screen ?? NSScreen.main else { return }
            window.setFrame(screen.frame, display: true)
        }
    }

    // MARK: Leaving

    /// Takes the show away and forgets everything in it. The caller decides what comes to the front.
    func end() {
        turn += 1
        guard deck != nil else { return }
        for task in [loading, ticker, watcher] { task?.cancel() }
        for observer in observers { observer.center.removeObserver(observer.token) }
        observers = []
        NSApp.presentationOptions = []
        window?.onKey = nil
        let old = window
        old?.orderOut(nil)
        window = nil
        // This can run from a button inside the window, so its view goes a moment later.
        DispatchQueue.main.async { old?.contentView = nil }
        deck = nil
        pictures = [:]
        items = []
    }

    /// Back to the palette the show was started from, with everything as it was.
    func leave() {
        guard deck != nil else { return }
        end()
        if let palette = model.window, palette.isVisible {
            NSApp.activate()
            palette.makeKeyAndOrderFront(nil)
        } else { Palette.shared.show() }
    }

    func openCurrent() {
        guard let deck, let slide = deck.current, !slide.closed else { return }
        let item = items[slide.id]
        SetActions.shared.bringForward(item.ref, id: item.id, note: deck.marked ? "Nothing was closed and your marks were dropped." : nil)
    }

    // MARK: Moving and marking

    private func pause() { if deck?.playing == true { togglePlay() } }
    func togglePlay() {
        deck?.togglePlay()
        tick()
    }
    func step(_ amount: Int) {
        let before = deck?.index
        deck?.step(amount)
        if deck?.index != before { changed() }
    }
    func finish() {
        deck?.finish()
        changed()
    }
    func mark(_ mark: SlideDeck.Mark) {
        guard let current = deck?.current, !current.closed else { return }
        deck?.mark(mark)
        announce()
    }

    private func changed() {
        tabbed = false
        announce()
        load()
        tick()
        if deck?.atEnd == true { Task { await watch() } }
    }

    private func tick() {
        ticker?.cancel()
        guard deck?.playing == true else { return }
        ticker = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.step(1) }
        }
    }

    private func announce() {
        guard let window, let deck else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: deck.spoken, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// True when the key was used here. Return never reaches a button, so it can never close anything.
    private func key(_ event: NSEvent) -> Bool {
        guard let deck, event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        let first = !event.isARepeat
        switch event.keyCode {
        case 123: step(-1)
        case 124: step(1)
        case 36, 76: if first { openCurrent() }
        case 53: if first { leave() }
        case 48:
            tabbed = deck.atEnd
            return false
        case 49:
            if deck.atEnd, tabbed { return !first }
            if first { togglePlay() }
        default:
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "k": if first { mark(.keep) }
            case "c": if first { mark(.close) }
            default: return false
            }
        }
        return true
    }

    // MARK: Reading windows and pictures

    private static var previewsOn: Bool { UserDefaults.standard.bool(forKey: "windowPreviews") && WindowPreview.authorized }

    /// The same steps as in WindowReel: macOS is asked only from this click.
    func enablePreviews() {
        if WindowPreview.authorized || (!asked && WindowPreview.requestAccess()) {
            UserDefaults.standard.set(true, forKey: "windowPreviews")
            previews = Self.previewsOn
            load()
        } else { asked = true }
    }

    /// An app that does not answer, or a window that only one of Accessibility and WindowServer still has, is unclear.
    nonisolated private static func presence(_ item: Item, wasOpen: Bool) -> (presence: SlideDeck.Presence, open: Bool?) {
        let app = item.ref.app, pid = app.processIdentifier
        var listed: Bool?
        if app.isTerminated { listed = false } else {
            let element = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(element, 0.35)
            let list = element.reading(kAXWindowsAttribute)
            if list.readable { listed = (list.value as? [AXUIElement] ?? []).contains { CFEqual($0, item.ref.window) } }
        }
        let found = item.id.flatMap { Desktops.lookUp($0, pid: pid) }
        let server = found.map { $0.open ? SlideDeck.Server.open : $0.listed ? .offScreen : .absent }
        return (SlideDeck.presence(listed: listed, server: server, wasOpen: wasOpen), listed == true ? found?.open : nil)
    }

    /// Nil when the app did not answer.
    nonisolated private static func standard(_ window: AXUIElement) -> Bool? {
        let kind = window.reading(kAXSubroleAttribute), full = window.reading("AXFullScreen")
        guard kind.readable, full.readable else { return nil }
        return kind.value as? String == kAXStandardWindowSubrole && full.value as? Bool != true
    }

    /// Reads the live state of some slides away from the main thread. Gives whether each one that answered is minimised.
    private func refresh(_ ids: [Int]) async -> [Int: Bool] {
        let wanted = ids.map { ($0, items[$0]) }
        guard !wanted.isEmpty, let window else { return [:] }
        let readings: [(Int, Reading)] = await withCheckedContinuation { done in
            queue.async {
                done.resume(returning: wanted.map { id, item in
                    let state = Self.presence(item, wasOpen: item.wasOpen), small = item.ref.window.reading(kAXMinimizedAttribute)
                    return (id, Reading(presence: state.presence, open: state.open, title: item.ref.window.readTitle,
                                        minimized: small.readable ? small.value as? Bool == true : nil))
                })
            }
        }
        // The show may have ended, or another begun, in the meantime.
        guard window === self.window, var next = deck else { return [:] }
        var minimized = [Int: Bool]()
        for (id, reading) in readings {
            if let open = reading.open { items[id].wasOpen = open }
            switch reading.presence {
            case .gone: next.markClosed(id)
            case .open:
                if let title = reading.title { next.retitle(id, title) }
                minimized[id] = reading.minimized
            case .unclear: break
            }
        }
        if next.slides != deck?.slides {
            let before = deck
            deck = next
            if next.current?.closed != before?.current?.closed || next.current?.unmarked != before?.current?.unmarked ||
                (next.atEnd && next.closeList != before?.closeList) { announce() }
        }
        return minimized
    }

    /// Notices windows that closed or changed while the show stays on one page.
    private func watch() async {
        guard let deck else { return }
        let state = await refresh(deck.current.map { [$0.id] } ?? deck.closeList.map(\.id))
        if previews, let current = self.deck?.current, !current.closed, let picture = pictures[current.id],
           picture.title != current.title || picture.waiting != (state[current.id] != false) { load() }
    }

    private func load() {
        loading?.cancel()
        guard let near = deck?.near else { return }
        pictures = pictures.filter { near.contains($0.key) }
        if !previews { pictures = [:] }
        loading = Task { [weak self] in
            for id in near {
                guard !Task.isCancelled else { return }
                await self?.load(id)
            }
        }
    }

    private func load(_ id: Int) async {
        let state = await refresh([id])
        guard !Task.isCancelled, previews, let slide = deck?.slides[id], !slide.closed else { return }
        guard state[id] == false else {
            pictures[id] = Picture(title: slide.title, image: nil, waiting: true)
            return
        }
        let held = pictures[id]
        if held?.image != nil, held?.title == slide.title { return }
        let ref = items[id].ref, screen = window?.screen
        let size = screen?.frame.size ?? NSSize(width: 1440, height: 900)
        let image = await WindowPreview.image(for: WindowRef(app: ref.app, window: ref.window, title: slide.title ?? "", size: ref.size),
                                              maxDimension: max(size.width, size.height) * (screen?.backingScaleFactor ?? 1))
        // Moving on cancels this task, so a late picture is never kept.
        guard !Task.isCancelled, previews else { return }
        pictures[id] = Picture(title: slide.title, image: image)
    }

    // MARK: Closing

    /// Closes exactly the windows on the end page. The show leaves first, so a save prompt can be seen.
    func closeMarked() {
        guard let deck, deck.atEnd, !deck.closeList.isEmpty else { return }
        guard !model.busy else { NSSound.beep(); return }
        let list = deck.closeList, items = items
        model.busy = true
        leave()
        model.message = "Closing \(SlideDeck.windows(list.count))…"
        queue.async {
            var wasOpen = Dictionary(uniqueKeysWithValues: list.map { ($0.id, items[$0.id].wasOpen) })
            // Gone must hold on two readings, because an app can lose track of a window for a moment.
            func presence(_ id: Int) -> SlideDeck.Presence {
                let first = Self.presence(items[id], wasOpen: wasOpen[id] == true)
                if let open = first.open { wasOpen[id] = open }
                guard first.presence == .gone else { return first.presence }
                Thread.sleep(forTimeInterval: 0.1)
                return Self.presence(items[id], wasOpen: wasOpen[id] == true).presence == .gone ? .gone : .unclear
            }
            let results = SlideDeck.close(list, check: { slide in
                let window = items[slide.id].ref.window
                return SlideDeck.check(presence(slide.id), number: items[slide.id].id, now: WindowPreview.windowID(of: window),
                                       title: slide.title, titleNow: window.readTitle, standard: Self.standard(window))
            }, press: { slide in
                // The answer is not relied on. Only the window going away counts.
                _ = items[slide.id].ref.window.pressButton(kAXCloseButtonAttribute)
            }, wait: { slide in
                let limit = Date().addingTimeInterval(2)
                repeat {
                    Thread.sleep(forTimeInterval: 0.1)
                    if presence(slide.id) == .gone { return true }
                } while Date() < limit
                return false
            })
            DispatchQueue.main.async {
                SetActions.shared.finish("Slide Show", SlideDeck.report(results),
                                         failed: results.contains { $0.outcome == .leftOpen || $0.outcome == .changed },
                                         details: SlideDeck.details(results))
            }
        }
    }
}

// MARK: - View

private struct SlideShowView: View {
    @ObservedObject var show: SlideShow
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.07, green: 0.09, blue: 0.15), .black], startPoint: .top, endPoint: .bottom)
            if let deck = show.deck {
                VStack(spacing: 18) {
                    HStack {
                        if let text = deck.notShownText { Text(text).foregroundStyle(.secondary) }
                        Spacer()
                        Button("Leave  Esc") { show.leave() }.accessibilityLabel("Leave the slide show")
                    }
                    Group {
                        if let slide = deck.current { page(slide, deck) } else { ending(deck) }
                    }.id(deck.index).transition(still ? .identity : .opacity)
                     .frame(maxWidth: .infinity, maxHeight: .infinity)
                    controls(deck)
                }.padding(.horizontal, 44).padding(.vertical, 34)
                 .animation(still ? nil : .easeOut(duration: 0.18), value: deck.index)
            }
        }.ignoresSafeArea().controlSize(.large).environment(\.colorScheme, .dark)
    }

    // MARK: One window

    private func icon(_ pid: pid_t) -> NSImage { NSRunningApplication(processIdentifier: pid)?.icon ?? NSApp.applicationIconImage }

    private func page(_ slide: SlideDeck.Slide, _ deck: SlideDeck) -> some View {
        let picture = slide.closed ? nil : show.pictures[slide.id]
        return VStack(spacing: 18) {
            VStack(spacing: 18) {
                if let image = picture?.image {
                    // A small window is not stretched over the whole screen.
                    Image(nsImage: image).resizable().scaledToFit()
                        .frame(maxWidth: image.size.width * 1.5, maxHeight: image.size.height * 1.5)
                        .clipShape(RoundedRectangle(cornerRadius: 10)).shadow(color: .black.opacity(0.6), radius: 24, y: 10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 20) {
                        Image(nsImage: icon(slide.pid)).resizable().frame(width: 128, height: 128).opacity(slide.closed ? 0.4 : 1)
                        Text(slide.name).font(.system(size: 34, weight: .bold)).lineLimit(3).multilineTextAlignment(.center)
                        if slide.closed { Text("This window is closed").font(.title3).foregroundStyle(.secondary) }
                        else if show.previews, picture != nil { Text("No picture for this window").foregroundStyle(.secondary) }
                    }.frame(maxWidth: 900, maxHeight: .infinity)
                }
                HStack(spacing: 12) {
                    Image(nsImage: icon(slide.pid)).resizable().frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(slide.app).font(.headline)
                        Text(slide.name).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    }
                    if slide.mark == .close { badge("Close", "xmark.circle.fill", .red) }
                    if slide.mark == .keep { badge("Keep", "checkmark.circle.fill", .green) }
                    if slide.closed { badge("Closed", "minus.circle.fill", .gray) }
                    Spacer()
                    Text(deck.position).font(.title3).monospacedDigit()
                }
            }.accessibilityElement(children: .ignore).accessibilityLabel(deck.spoken)
            if slide.unmarked {
                Label("The title changed, so the Close mark was cleared. Press C to mark it again.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            if !show.previews {
                HStack {
                    Button(show.asked ? "Check preview access" : "Enable previews") { show.enablePreviews() }
                    Text(show.asked ? "Allow MissionX in Screen & System Audio Recording, then reopen the app." :
                         "Uses Screen Recording permission. Pictures stay in memory on this Mac.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func badge(_ text: String, _ symbol: String, _ color: Color) -> some View {
        Label(text, systemImage: symbol).fontWeight(.semibold).padding(.horizontal, 10).padding(.vertical, 5)
            .background(color.opacity(0.35), in: Capsule())
    }

    // MARK: The end page

    private func ending(_ deck: SlideDeck) -> some View {
        let list = deck.closeList
        return VStack(spacing: 20) {
            Text(SlideDeck.endTitle(list.count)).font(.system(size: 34, weight: .bold)).accessibilityAddTraits(.isHeader)
            if let text = deck.unmarkedText { Text(text).foregroundStyle(.orange) }
            if list.isEmpty {
                Text("Your windows stay as they are.").foregroundStyle(.secondary)
                Button("Leave") { show.leave() }
            } else {
                Text("Only these windows will close. The number is the slide. If an app asks about saving, its window stays open for you to answer.")
                    .foregroundStyle(.secondary)
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(list) { slide in
                            HStack(spacing: 12) {
                                Text("\(slide.number)").font(.headline).monospacedDigit().foregroundStyle(.secondary).frame(minWidth: 28, alignment: .trailing)
                                Image(nsImage: icon(slide.pid)).resizable().frame(width: 32, height: 32)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(slide.name).frame(maxWidth: .infinity, alignment: .leading)
                                    Text(slide.app).font(.callout).foregroundStyle(.secondary)
                                }
                            }.padding(10).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
                             .accessibilityElement(children: .ignore).accessibilityLabel("Slide \(slide.number), \(slide.app), \(slide.name)")
                        }
                    }
                }.frame(maxWidth: 720, maxHeight: min(460, CGFloat(list.count) * 66))
                HStack(spacing: 16) {
                    Button("Leave Without Closing") { show.leave() }
                    // No key on purpose. This is the one confirmation.
                    Button(list.count == 1 ? "Close 1 Window" : "Close \(list.count) Windows", role: .destructive) { show.closeMarked() }
                        .buttonStyle(.borderedProminent).tint(.red)
                }
            }
        }
    }

    // MARK: Controls

    private func controls(_ deck: SlideDeck) -> some View {
        let slide = deck.current, usable = slide?.closed == false
        return HStack(spacing: 12) {
            Button("←  Previous") { show.step(-1) }.disabled(deck.index == 0).accessibilityLabel("Previous window")
            Button("Next  →") { show.step(1) }.disabled(deck.atEnd).accessibilityLabel(deck.canPlay ? "Next window" : "End page")
            if !deck.atEnd {
                Button(deck.playing ? "Pause  Space" : "Play  Space") { show.togglePlay() }.disabled(!deck.canPlay)
                    .accessibilityLabel(deck.playing ? "Pause" : "Play")
                Spacer()
                Button("Keep  K") { show.mark(.keep) }.tint(slide?.mark == .keep ? .green : nil).disabled(!usable)
                    .accessibilityLabel(slide?.mark == .keep ? "Clear the keep mark" : "Mark to keep")
                Button("Close  C") { show.mark(.close) }.tint(slide?.mark == .close ? .red : nil).disabled(!usable)
                    .accessibilityLabel(slide?.mark == .close ? "Clear the close mark" : "Mark to close")
                    .help("Marks this window. Nothing closes until you confirm on the last page.")
                Spacer()
                Button("Open  ↩") { show.openCurrent() }.disabled(!usable).accessibilityLabel("Open this window")
                Button("Finish") { show.finish() }.accessibilityLabel("Finish and go to the end page")
            } else { Spacer() }
        }.buttonStyle(.bordered)
    }
}

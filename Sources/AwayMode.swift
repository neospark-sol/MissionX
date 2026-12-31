import AppKit
import Combine

@MainActor final class AwayMode: ObservableObject {
    static let shared = AwayMode()
    let queue: AwayQueue
    private let defaults = UserDefaults.standard
    @Published var enabled: Bool {
        didSet {
            defaults.set(enabled, forKey: "awayEnabled")
            if !enabled { endAwake() }
        }
    }
    @Published var officeSaving: Bool { didSet { defaults.set(officeSaving, forKey: "unattendedOfficeSaving") } }
    @Published var healthEnabled: Bool { didSet { defaults.set(healthEnabled, forKey: "awayHealth") } }
    @Published var queueEnabled: Bool { didSet { defaults.set(queueEnabled, forKey: "awayQueue") } }
    @Published private(set) var keepUntil: Date?
    private var activity: NSObjectProtocol?
    private var observedLock = false
    private var timer: Timer?
    private var observing = false
    private var previous: ConsoleState?
    private var subscriptions = Set<AnyCancellable>()
    private var unlockPromptPending = false

    init() {
        let file = RemoteBridge.keyFile
        queue = AwayQueue(file: file.deletingLastPathComponent().appendingPathComponent("away-inbox.bin"),
                          secret: RemoteBridge.readKey(file.path))
        enabled = defaults.bool(forKey: "awayEnabled")
        officeSaving = defaults.bool(forKey: "unattendedOfficeSaving")
        healthEnabled = defaults.object(forKey: "awayHealth") as? Bool ?? true
        queueEnabled = defaults.object(forKey: "awayQueue") as? Bool ?? true
    }

    var console: ConsoleState {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return .unavailable }
        return .resolve(onConsole: session[kCGSessionOnConsoleKey as String] as? Bool,
                        loggedIn: session[kCGSessionLoginDoneKey as String] as? Bool,
                        correctUser: (session[kCGSessionUserIDKey as String] as? NSNumber)?.uint32Value == getuid(),
                        screenLocked: session["CGSSessionScreenIsLocked"] as? Bool, observedLock: observedLock)
    }

    func start(button: NSStatusBarButton?) {
        guard !observing else { return }
        observing = true
        let center = DistributedNotificationCenter.default()
        for locked in [true, false] {
            let event = Notification.Name(locked ? "com.apple.screenIsLocked" : "com.apple.screenIsUnlocked")
            _ = center.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.observedLock = locked
                    self?.refresh()
                }
            }
        }
        queue.$items.combineLatest($enabled).sink { [weak button] items, enabled in
            let count = enabled ? items.count : 0
            button?.toolTip = count > 0 ? "MissionX • \(count) waiting in Away Mode" : "MissionX"
            button?.image = count > 0 ? NSImage(systemSymbolName: "tray.full.fill", accessibilityDescription: "Away inbox") : MenuBarIcon.make()
        }.store(in: &subscriptions)
        RemoteAvailability.shared.$listening.sink { [weak self] active in
            if !active { self?.endAwake() }
        }.store(in: &subscriptions)
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer?.tolerance = 1
    }

    func refresh() {
        if let keepUntil, Date() >= keepUntil { endAwake() }
        queue.prune()
        let current = console
        if let previous, previous != .unlocked && current == .unlocked { unlockPromptPending = true }
        previous = current
        guard unlockPromptPending, current == .unlocked else { return }
        guard enabled, queueEnabled, !queue.items.isEmpty, RemoteAvailability.shared.listening else {
            unlockPromptPending = false
            return
        }
        guard !Palette.shared.model.busy, Palette.shared.model.window?.attachedSheet == nil,
              !FloatingAssistant.shared.isVisible, MissionControl.root() == nil else { return }
        unlockPromptPending = false
        AwayPanel.shared.show()
    }

    func keepAwake() {
        guard enabled, RemoteAvailability.shared.listening, console == .unlocked else { return }
        endAwake()
        activity = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled], reason: "MissionX Away Mode for one hour")
        keepUntil = Date().addingTimeInterval(3600)
    }

    func endAwake() {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        keepUntil = nil
    }

    var phoneURL: URL? {
        let file = RemoteBridge.keyFile.deletingLastPathComponent().appendingPathComponent("away.url")
        guard let string = try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: string), url.scheme == "https", url.host != nil, url.path == "/away",
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return nil }
        return url
    }
}

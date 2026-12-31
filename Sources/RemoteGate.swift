import AppKit
import Combine

/// Holds the unlock for this run of MissionX, for the one connected app that gave the values.
/// It ends when the Mac locks, sleeps or changes user, or when Remote Control is paused.
/// Neither value is kept or logged.
@MainActor final class RemoteGate {
    static let shared = RemoteGate()
    static let locked = "Advanced features are locked on this Mac."
    private var gate = UnlockGate()
    /// Time since start-up at the unlock or the last gated call. It cannot be set back, unlike the clock.
    private var touched: TimeInterval = 0
    private var quiet: TimeInterval { ProcessInfo.processInfo.systemUptime - touched }
    private var subscriptions = Set<AnyCancellable>()

    private init() {
        // Made at the first use, which is always before the first unlock.
        RemoteAvailability.shared.$listening.dropFirst().sink { [weak self] active in
            if !active { self?.lock() }
        }.store(in: &subscriptions)
        let workspace = NSWorkspace.shared.notificationCenter
        let events: [(NotificationCenter, Notification.Name)] = [
            (DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked")),
            (workspace, NSWorkspace.willSleepNotification), (workspace, NSWorkspace.sessionDidResignActiveNotification)]
        for (center, event) in events {
            _ = center.addObserver(forName: event, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { RemoteGate.shared.lock() }
            }
        }
    }

    /// The switch is on, the Mac is unlocked and Remote Control is running.
    private var enabled: Bool {
        RemoteOptions.advanced && AwayMode.shared.console == .unlocked && RemoteAvailability.shared.listening
    }
    /// The unlock that is open now, or nil. An unlock that has run out ends here for good.
    var pass: UnlockGate.Pass? {
        if enabled, quiet < UnlockGate.idle, let pass = gate.pass(now: Date()) { return pass }
        gate.lock()
        return nil
    }
    /// Unlocked for some connected app.
    var open: Bool { pass != nil }
    /// Still the same unlock. A lock and a fresh unlock, even by the same app, make another one.
    func open(for pass: UnlockGate.Pass) -> Bool { self.pass == pass }

    /// The owner turned the switch on at this Mac, so an earlier lock-out no longer applies.
    func allow() {
        gate.reset()
        RemoteOptions.advanced = true
    }
    func lock() {
        gate.lock()
        RemoteAdvanced.shared.drop()
        AppControl.shared.end("Advanced features were locked.")
    }
    /// The unlock a gated call runs under. The call may act only while that same unlock is open.
    func admit(_ tool: String, client: String?) throws -> UnlockGate.Pass {
        guard let client else { throw RemoteRefusal(UnlockGate.unnamed) }
        guard let pass, gate.admit(tool, client: client, enabled: enabled, now: Date()) else { throw RemoteRefusal(Self.locked) }
        touched = ProcessInfo.processInfo.systemUptime
        return pass
    }

    /// Unlock and lock. Every refusal reads the same whichever value was wrong.
    /// A lock needs no client. An unlock without one is refused before anything is read or counted.
    func handle(_ name: String, _ args: [String: Any], client: String?) throws -> [String: Any] {
        guard name == "missionx_unlock" else {
            lock()
            return ["state": "locked"]
        }
        guard let client else { throw RemoteRefusal(UnlockGate.unnamed) }
        let file = RemoteBridge.keyFile.deletingLastPathComponent().appendingPathComponent("unlock.word")
        let shaped = Set(args.keys) == ["first", "second"]
        switch gate.attempt(first: shaped ? args["first"] as? String ?? "" : "", second: shaped ? args["second"] as? String ?? "" : "",
                            word: UnlockGate.readWord(file.path) ?? UnlockGate.builtIn, client: client, enabled: enabled, now: Date()) {
        case .unlocked:
            // What was prepared under an earlier unlock goes with it, whichever app that was.
            RemoteAdvanced.shared.drop()
            AppControl.shared.end("Advanced features were unlocked again.")
            touched = ProcessInfo.processInfo.systemUptime
            return ["state": "unlocked"]
        case .refused:
            lock()
            throw RemoteRefusal("That did not unlock advanced features.")
        case .switchedOff:
            RemoteOptions.advanced = false
            lock()
            throw RemoteRefusal("That did not unlock advanced features.")
        case .barred: throw RemoteRefusal("Advanced features are locked for now. Try again later.")
        case .unavailable: throw RemoteRefusal("Advanced features are not available on this Mac right now.")
        }
    }
}

/// One plain sentence that goes back to the chat.
struct RemoteRefusal: Error, LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

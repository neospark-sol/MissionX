import Foundation

/// One run of App Control: one app, one unlock, a limited number of steps. Pure state: it says what
/// may happen next and never does it.
struct ControlRun {
    enum State: String { case active, awaiting = "awaiting_approval", ended }
    enum Outcome: String { case done, refused, expired, failed }
    enum Next { case perform, wait }
    struct Pending: Equatable {
        let id = UUID()
        let what: String, reason: String
        let since: Date
        var expires: Date { since.addingTimeInterval(ControlPolicy.approvalLifetime) }
        /// A clock set back to before the step was asked for counts as run out.
        func open(_ now: Date) -> Bool { now >= since.addingTimeInterval(-1) && now < expires }
    }
    struct Last: Equatable { let what: String, outcome: Outcome, detail: String }
    enum Refusal: String, Error, LocalizedError {
        case ended = "The App Control run has ended. Start it again if it is still needed."
        case stale = "Look again first."
        case waiting = "A step is waiting for approval on the Mac. Call missionx_look with waitSeconds 10."
        case busy = "The last step is still being carried out. Look again in a moment."
        var errorDescription: String? { rawValue }
    }

    let id = UUID()
    let app: String
    let pass: UnlockGate.Pass
    private(set) var steps = 0
    private(set) var state = State.active
    /// The newest look. Nil once a step was carried out, because the window may have changed since.
    private(set) var look: String?
    private(set) var pending: Pending?
    private(set) var last: Last?
    /// True from the moment a step may be carried out until its result is known.
    private(set) var acting = false
    var left: Int { max(0, ControlPolicy.steps - steps) }

    init(app: String, pass: UnlockGate.Pass) {
        self.app = app
        self.pass = pass
    }

    mutating func looked(_ id: String) { if state != .ended { look = id } }

    /// Whether a step that cites this look may be considered at all.
    mutating func ready(_ cited: String, now: Date) throws {
        expire(now)
        switch state {
        case .ended: throw Refusal.ended
        case .awaiting: throw Refusal.waiting
        case .active: break
        }
        guard !acting else { throw Refusal.busy }
        guard cited == look else { throw Refusal.stale }
    }

    /// What happens to a step that was judged. A refused one is noted and thrown.
    mutating func propose(_ what: String, look cited: String, verdict: ControlPolicy.Verdict, now: Date) throws -> Next {
        try ready(cited, now: now)
        switch verdict {
        case .routine:
            acting = true
            return .perform
        case .risky(let reason):
            pending = Pending(what: what, reason: reason, since: now)
            state = .awaiting
            return .wait
        case .refused(let why):
            last = Last(what: what, outcome: .refused, detail: why)
            throw ControlRefusal(why)
        }
    }

    /// The person at the Mac chose Press once for exactly this step. False when it is not the waiting one or came too late.
    mutating func approve(_ step: UUID, now: Date) -> Bool {
        expire(now)
        guard state == .awaiting, pending?.id == step else { return false }
        pending = nil
        state = .active
        acting = true
        return true
    }
    mutating func refuse() {
        guard state == .awaiting, let pending else { return }
        settle(pending, .refused, "Refused on the Mac.")
    }
    mutating func expire(_ now: Date) {
        guard state == .awaiting, let pending, !pending.open(now) else { return }
        settle(pending, .expired, "Nobody approved it in time. Nothing was pressed.")
    }
    private mutating func settle(_ step: Pending, _ outcome: Outcome, _ detail: String) {
        last = Last(what: step.what, outcome: outcome, detail: detail)
        pending = nil
        state = .active
    }

    /// A step that was carried out, or was stopped by a check. `counted` is false when nothing was pressed.
    /// The last step of the limit ends the run.
    mutating func performed(_ what: String, _ outcome: Outcome, detail: String = "", counted: Bool = true) {
        guard acting else { return }
        acting = false
        if counted {
            steps += 1
            look = nil
        }
        last = Last(what: what, outcome: outcome, detail: detail)
        if left == 0 { stop() }
    }

    /// Ends the run when its unlock is no longer the open one.
    mutating func check(_ open: UnlockGate.Pass?) { if open != pass { stop() } }
    /// Ends the run and drops a waiting step.
    mutating func stop() {
        guard state != .ended else { return }
        if let pending { last = Last(what: pending.what, outcome: .refused, detail: "The run ended before it was approved.") }
        pending = nil
        look = nil
        acting = false
        state = .ended
    }
}

/// A refusal in one plain sentence. `pressed` is true when part of the step had already been carried out.
struct ControlRefusal: Error, LocalizedError {
    let errorDescription: String?
    let pressed: Bool
    init(_ text: String, pressed: Bool = false) {
        errorDescription = text
        self.pressed = pressed
    }
}

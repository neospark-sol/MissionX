import Foundation
import Darwin

/// Decides whether a connected chat may use the advanced tools right now. Pure state:
/// nothing here reads a setting, shows anything or remembers what was tried.
/// An unlock belongs to the one connected app that gave the values, its holder.
struct UnlockGate {
    static let zone = TimeZone(identifier: "Australia/Sydney")!
    /// Seconds without a gated call before an unlock ends, and seconds a lock-out lasts.
    static let idle: TimeInterval = 900, bar: TimeInterval = 900
    /// Wrong attempts in a row before a lock-out, and lock-outs in one day before the switch goes off.
    static let tries = 3, bars = 3
    /// The one place for a built-in default. Nil means the private file is the only source.
    static let builtIn: String? = nil
    /// The tools that need an unlock. Any name added here is gated.
    static let advanced: Set<String> = ["missionx_open_website", "missionx_open_place", "missionx_chain", "missionx_step_status",
                                        "missionx_approve_step", "missionx_cancel_step", "missionx_list_places",
                                        "missionx_control_start", "missionx_look", "missionx_act", "missionx_choose_file", "missionx_control_stop"]
    static let names = advanced.union(["missionx_unlock", "missionx_lock"])

    /// What a call without a valid client is told. It is never treated as an attempt.
    static let unnamed = "Advanced features need a fresh sign-in. Disconnect MissionX in this app and connect it again."
    /// One unlock: the app that holds it and its number. A later unlock by the same app is another one.
    struct Pass: Equatable { let client: String, generation: Int }

    enum Outcome { case unlocked, refused, barred, unavailable, switchedOff }

    /// When the current unlock ends whatever happens, and when it was last used. Nil when locked.
    private var ends: Date?
    /// The connected app that unlocked. Nil when locked.
    private(set) var holder: String?
    /// Goes up at every unlock and every lock, so nothing allowed under one unlock carries over to a later one.
    private(set) var generation = 0
    private var used = Date.distantPast
    private var wrong = 0
    private var barredUntil: Date?
    private var barsToday = 0
    private var barDay: Date?

    mutating func attempt(first: String, second: String, word: String?, client: String, enabled: Bool, now: Date) -> Outcome {
        guard enabled, Self.real(client), let word, !Self.fold(word).isEmpty else { return .unavailable }
        if let barredUntil, now < barredUntil { return .barred }
        barredUntil = nil
        // Both are always worked out, so neither the answer nor its timing says which was wrong.
        let one = Self.same(first, word), two = Self.today(second, now: now)
        guard one && two else {
            lock()
            wrong += 1
            guard wrong >= Self.tries else { return .refused }
            wrong = 0
            barredUntil = now.addingTimeInterval(Self.bar)
            let day = Self.calendar.startOfDay(for: now)
            barsToday = barDay == day ? barsToday + 1 : 1
            barDay = day
            return barsToday >= Self.bars ? .switchedOff : .refused
        }
        wrong = 0
        holder = client
        generation += 1
        used = now
        ends = Self.calendar.date(byAdding: .day, value: 1, to: Self.calendar.startOfDay(for: now))
        return .unlocked
    }

    /// True only for a gated tool, from the holder, while unlocked. Each admitted call restarts the idle clock.
    mutating func admit(_ tool: String, client: String, enabled: Bool, now: Date) -> Bool {
        guard enabled, Self.advanced.contains(tool), settle(for: client, now: now) else { return false }
        used = now
        return true
    }
    func open(for client: String, now: Date) -> Bool { held(now: now) && client == holder }
    /// The unlock that is open now, or nil.
    func pass(now: Date) -> Pass? {
        guard held(now: now), let holder else { return nil }
        return Pass(client: holder, generation: generation)
    }
    /// Unlocked for some connected app.
    func held(now: Date) -> Bool {
        guard let ends else { return false }
        let quiet = now.timeIntervalSince(used)
        // A clock set back to before the last use counts as run out.
        return now < ends && quiet > -60 && quiet < Self.idle
    }
    /// Ends for good an unlock that has run out, so a clock that is set back later cannot bring it back.
    /// Another app's call changes nothing for the holder.
    mutating func settle(for client: String, now: Date) -> Bool {
        if !held(now: now) { lock() }
        return open(for: client, now: now)
    }
    /// Ends an unlock. Wrong attempts and lock-outs stay counted.
    mutating func lock() {
        ends = nil
        holder = nil
        generation += 1
    }
    /// Forgets wrong attempts and lock-outs as well. The count of unlocks goes on.
    mutating func reset() {
        lock()
        let reached = generation
        self = UnlockGate()
        generation = reached
    }

    /// Which connected app a request came from: a lowercase UUID the Worker adds to the calls of the
    /// gated tools.
    enum Sender: Equatable {
        case named(String), unnamed, invalid
        var client: String? { if case .named(let id) = self { return id } else { return nil } }
    }
    static func sender(_ request: [String: Any]) -> Sender {
        guard let sent = request["client"] else { return .unnamed }
        guard let text = sent as? String, real(text) else { return .invalid }
        return .named(text)
    }
    private static func real(_ client: String) -> Bool { UUID(uuidString: client)?.uuidString.lowercased() == client }

    // MARK: The two values

    /// Outer spaces and the full stop or quote marks a dictated or quoted value can pick up are dropped.
    private static let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,!?\"'“”‘’"))
    private static func fold(_ value: String) -> String {
        value.trimmingCharacters(in: edges).lowercased().precomposedStringWithCanonicalMapping
    }
    /// Reads every byte whatever the first difference is.
    private static func same(_ a: String, _ b: String) -> Bool {
        let x = Array(fold(a).utf8), y = Array(fold(b).utf8)
        var difference = x.count ^ y.count
        for i in 0..<max(x.count, y.count) {
            difference |= Int(i < x.count ? x[i] : 0) ^ Int(i < y.count ? y[i] : 0)
        }
        return difference == 0
    }

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }()
    private static let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october",
                                 "november", "december"]
    private static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
    /// "first" and "one" to "thirty first" and "thirty one".
    private static let dayWords: [String: Int] = {
        let ordinals = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh",
                        "twelfth", "thirteenth", "fourteenth", "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth"]
        let cardinals = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
                         "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
        var table = ["twenty": 20, "twentieth": 20, "thirty": 30, "thirtieth": 30]
        for list in [ordinals, cardinals] {
            for (i, name) in list.enumerated() {
                table[name] = i + 1
                if i < 9 { table["twenty " + name] = 21 + i }
            }
            table["thirty " + list[0]] = 31
        }
        return table
    }()

    private static func index(_ token: String, in names: [String]) -> Int? {
        names.firstIndex { $0 == token || String($0.prefix(3)) == token }.map { $0 + 1 }
    }
    /// ASCII digits only, of an allowed length.
    private static func number(_ text: String, _ lengths: ClosedRange<Int>) -> Int? {
        guard lengths.contains(text.utf8.count), text.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return Int(text)
    }

    static func today(_ written: String, now: Date) -> Bool {
        // 64 is the longest value the tool accepts, and a full spoken form needs more than 40.
        let text = written.trimmingCharacters(in: edges)
        guard text.count <= 64, text.unicodeScalars.allSatisfy(\.isASCII) else { return false }
        let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: now)
        guard let year = parts.year, let month = parts.month, let day = parts.day, let weekday = parts.weekday else { return false }

        var tokens = [String]()
        for piece in text.lowercased().replacingOccurrences(of: ",", with: " ").split(whereSeparator: \.isWhitespace) {
            // "twenty-seventh" is two words. A hyphen between digits separates the parts of a numeric form.
            if piece.contains(where: \.isNumber) { tokens.append(String(piece)) }
            else { tokens += piece.split(separator: "-", omittingEmptySubsequences: false).map(String.init) }
        }
        tokens.removeAll { $0 == "the" || $0 == "of" }
        if let at = tokens.firstIndex(where: { index($0, in: weekdays) != nil }) {
            guard index(tokens[at], in: weekdays) == weekday else { return false }
            tokens.remove(at: at)
        }

        if tokens.count == 1, let separator = tokens[0].first(where: { "/-.".contains($0) }) {
            let fields = tokens[0].split(separator: separator, omittingEmptySubsequences: false).map(String.init)
            switch fields.count {
            case 3 where fields[0].count == 4:
                return number(fields[0], 4...4) == year && number(fields[1], 1...2) == month && number(fields[2], 1...2) == day
            case 3:
                let short = fields[2].count == 2
                return number(fields[0], 1...2) == day && number(fields[1], 1...2) == month &&
                    number(fields[2], short ? 2...2 : 4...4) == (short ? year % 100 : year)
            case 2:
                // Day first, always.
                return number(fields[0], 1...2) == day && number(fields[1], 1...2) == month
            default: return false
            }
        }

        var months = [Int](), years = [Int](), days = [(at: Int, word: String)]()
        for (at, token) in tokens.enumerated() {
            if let found = token == "sept" ? 9 : index(token, in: Self.months) { months.append(found) }
            else if let found = number(token, 4...4) { years.append(found) }
            else { days.append((at, token)) }
        }
        guard months == [month], years.isEmpty || years == [year], let first = days.first, let last = days.last,
              last.at - first.at == days.count - 1 else { return false }
        if days.count == 1, let start = first.word.first, start.isNumber {
            let ended = ["st", "nd", "rd", "th"].contains { first.word.hasSuffix($0) }
            return number(ended ? String(first.word.dropLast(2)) : first.word, 1...2) == day
        }
        return dayWords[days.map(\.word).joined(separator: " ")] == day
    }

    /// The first value, from a private file of this account only. The same checks as `RemoteBridge.readKey`.
    static func readWord(_ path: String) -> String? {
        let fd = Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              (info.st_mode & 0o7777) == 0o600, info.st_uid == getuid(),
              (1...128).contains(info.st_size) else { return nil }
        var bytes = [UInt8](repeating: 0, count: 129)
        let size = read(fd, &bytes, bytes.count)
        guard size == info.st_size, let text = String(bytes: bytes.prefix(size), encoding: .utf8) else { return nil }
        let word = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (4...64).contains(word.count),
              !word.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }) else { return nil }
        return word
    }
}

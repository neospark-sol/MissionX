import Foundation

/// What a slide show holds: its windows, the one on show, the marks and the end page. Plain values with
/// no windows involved, so the rules can be tested on their own. See SlideShow.swift.
struct SlideDeck {
    enum Mark { case keep, close }

    struct Slide: Identifiable, Equatable {
        /// Its place in the show, from 0.
        let id: Int
        let app: String
        let pid: pid_t
        /// Nil while the title could not be read. Such a window is never closed.
        fileprivate(set) var title: String?
        fileprivate(set) var mark: Mark?
        /// Its Close mark was cleared because the title changed, so it may show something else now.
        fileprivate(set) var unmarked = false
        /// The window went away while the show was open.
        fileprivate(set) var closed = false
        var number: Int { id + 1 }
        var name: String { title.flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled window" }
    }

    private(set) var slides: [Slide]
    /// The slide on show. One past the last slide is the end page.
    private(set) var index = 0
    private(set) var playing = false
    /// Windows of the set that could not be included.
    let notShown: Int

    /// Nil when there is nothing to show.
    init?(_ windows: [(app: String, pid: pid_t, title: String?)], notShown: Int = 0) {
        guard !windows.isEmpty else { return nil }
        slides = windows.enumerated().map { Slide(id: $0, app: $1.app, pid: $1.pid, title: $1.title) }
        self.notShown = notShown
    }

    /// The chosen window first, then the rest in their own order.
    static func order(_ indices: [Int], first: Int) -> [Int] { [first] + indices.filter { $0 != first } }

    var atEnd: Bool { index == slides.count }
    var current: Slide? { atEnd ? nil : slides[index] }
    var canPlay: Bool { index < slides.count - 1 }
    var marked: Bool { slides.contains { $0.mark != nil } }
    /// Exactly the windows the end page lists and offers to close.
    var closeList: [Slide] { slides.filter { $0.mark == .close } }
    /// How many Close marks were cleared because a title changed.
    var unmarked: Int { slides.filter(\.unmarked).count }
    /// The slides to hold pictures for: the current one first, then its neighbours. None on the end page.
    var near: [Int] { atEnd ? [] : [index, index + 1, index - 1].filter(slides.indices.contains) }

    // MARK: Moving

    mutating func step(_ amount: Int) {
        index = min(slides.count, max(0, index + amount))
        if !canPlay { playing = false }
    }
    mutating func finish() { step(slides.count) }
    mutating func togglePlay() { playing = !playing && canPlay }
    mutating func pause() { playing = false }

    // MARK: Marks and changes

    /// Marks the current slide, or clears the same mark.
    mutating func mark(_ mark: Mark) {
        guard let current, !current.closed else { return }
        slides[index].mark = current.mark == mark ? nil : mark
        slides[index].unmarked = false
    }

    /// The latest title that was read. A Close mark was for what the window showed before, so it is cleared.
    mutating func retitle(_ id: Int, _ title: String) {
        guard slides[id].title != title else { return }
        slides[id].title = title
        if slides[id].mark == .close {
            slides[id].mark = nil
            slides[id].unmarked = true
        }
    }
    mutating func markClosed(_ id: Int) {
        guard !slides[id].closed else { return }
        slides[id].closed = true
        slides[id].mark = nil
        slides[id].unmarked = false
    }

    // MARK: Words

    var position: String { "\(min(index + 1, slides.count)) of \(slides.count)" }
    var spoken: String {
        guard let current else { return Self.endTitle(closeList.count) }
        let state = current.closed ? "closed" : current.mark == .close ? "marked to close"
            : current.mark == .keep ? "marked to keep" : current.unmarked ? "title changed, Close mark cleared" : nil
        return [current.app, current.name, position, state].compactMap { $0 }.joined(separator: ", ")
    }
    var notShownText: String? {
        notShown == 0 ? nil : notShown == 1 ? "1 window is not shown" : "\(notShown) windows are not shown"
    }
    var unmarkedText: String? {
        unmarked == 0 ? nil : unmarked == 1 ? "1 Close mark was cleared because the window’s title changed."
            : "\(unmarked) Close marks were cleared because the windows’ titles changed."
    }
    static func endTitle(_ count: Int) -> String {
        count == 0 ? "Nothing is marked to close" : "Close \(windows(count))?"
    }
    static func windows(_ count: Int) -> String { "\(count) \(count == 1 ? "window" : "windows")" }

    // MARK: Closing

    /// Where WindowServer has a window. Off screen covers minimised and hidden ones, and closed ones an app keeps.
    enum Server { case open, offScreen, absent }
    enum Presence { case open, gone, unclear }

    /// Accessibility and WindowServer must agree. Nil means that one did not answer. `wasOpen` says the window
    /// was on show before, so being off screen and no longer listed means closed, not minimised or hidden.
    static func presence(listed: Bool?, server: Server?, wasOpen: Bool) -> Presence {
        guard let listed, let server else { return .unclear }
        if listed { return server == .absent ? .unclear : .open }
        return server == .absent || (server == .offScreen && wasOpen) ? .gone : .unclear
    }

    /// Whether a listed window may be closed. Anything that could not be read counts against it.
    /// `standard` says it is an ordinary window and not in full screen.
    static func check(_ presence: Presence, number first: UInt32?, now: UInt32?, title listed: String?, titleNow: String?, standard: Bool?) -> Check {
        switch presence {
        case .gone: return .gone
        case .unclear: return .unclear
        case .open:
            guard let first, let now, let listed, let titleNow, let standard else { return .unclear }
            return first == now && listed == titleNow && standard ? .same : .changed
        }
    }

    enum Check { case same, changed, gone, unclear }
    enum Outcome { case closed, alreadyClosed, changed, leftOpen }

    /// Closes the listed windows one at a time. A window that stays open holds back the rest of its app,
    /// because that app may be asking about unsaved work. `wait` says whether the window went away.
    /// A window counts as closed only when that is certain.
    static func close(_ list: [Slide], check: (Slide) -> Check, press: (Slide) -> Void,
                      wait: (Slide) -> Bool) -> [(slide: Slide, outcome: Outcome)] {
        var held = Set<pid_t>(), pressed = Set<Int>()
        let results = list.map { slide -> (slide: Slide, outcome: Outcome) in
            guard !held.contains(slide.pid) else { return (slide, .leftOpen) }
            switch check(slide) {
            case .gone: return (slide, .alreadyClosed)
            case .changed: return (slide, .changed)
            case .unclear: break
            case .same:
                pressed.insert(slide.id)
                press(slide)
                if wait(slide) { return (slide, .closed) }
            }
            held.insert(slide.pid)
            return (slide, .leftOpen)
        }
        // A slow window may have closed while the others were handled.
        return results.map { result in
            result.outcome == .leftOpen && pressed.contains(result.slide.id) && check(result.slide) == .gone
                ? (result.slide, .closed) : result
        }
    }

    /// The short result, for the notice.
    static func report(_ results: [(slide: Slide, outcome: Outcome)]) -> String {
        func count(_ outcome: Outcome) -> Int { results.filter { $0.outcome == outcome }.count }
        let closed = count(.closed), already = count(.alreadyClosed), left = count(.leftOpen), changed = count(.changed)
        return [closed == 0 ? "No windows were closed." : "Closed \(windows(closed)).",
                left == 0 ? nil : "\(left) may still be open.",
                changed == 0 ? nil : "\(changed) changed, not closed.",
                already == 0 ? nil : "\(already) \(already == 1 ? "was" : "were") already closed."]
            .compactMap { $0 }.joined(separator: " ")
    }

    /// The result with every window that was not closed, one on each line.
    static func details(_ results: [(slide: Slide, outcome: Outcome)]) -> String {
        func lines(_ outcome: Outcome, _ heading: String) -> [String] {
            let found = results.filter { $0.outcome == outcome }.map { "• \($0.slide.app): \($0.slide.name)" }
            return found.isEmpty ? [] : [heading] + found
        }
        return ([report(results)] + lines(.leftOpen, "May still be open. Check these apps for a save prompt:")
            + lines(.changed, "Changed, not closed:")).joined(separator: "\n")
    }
}

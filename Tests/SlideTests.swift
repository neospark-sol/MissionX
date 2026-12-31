import Foundation

@main struct SlideTests {
    static func deck(_ count: Int, notShown: Int = 0) -> SlideDeck {
        SlideDeck((0..<count).map { ("App", 50, "Window \($0 + 1)") }, notShown: notShown)!
    }

    static func main() {
        // Starting
        precondition(SlideDeck([]) == nil)
        precondition(SlideDeck.order([0, 1, 2, 3], first: 2) == [2, 0, 1, 3] && SlideDeck.order([4], first: 4) == [4])
        precondition(deck(1).notShownText == nil && deck(1, notShown: 1).notShownText == "1 window is not shown")
        precondition(deck(1, notShown: 2).notShownText == "2 windows are not shown")

        // Moving, and the slides that hold pictures
        var show = deck(3)
        precondition(show.near == [0, 1] && show.position == "1 of 3")
        show.step(-1)
        precondition(show.index == 0)
        show.step(1)
        precondition(show.near == [1, 2, 0])
        show.step(1)
        precondition(show.near == [2, 1] && !show.atEnd)
        show.step(1)
        precondition(show.atEnd && show.current == nil && show.near.isEmpty)
        show.step(1)
        precondition(show.atEnd && show.index == 3)
        show.step(-1)
        precondition(show.index == 2)
        show = deck(5)
        show.finish()
        precondition(show.atEnd)

        // Playing stops at the last window and never reaches the end page
        show = deck(3)
        show.togglePlay()
        precondition(show.playing)
        show.step(1)
        precondition(show.playing)
        show.step(1)
        precondition(!show.playing && show.index == 2)
        show.togglePlay()
        precondition(!show.playing)
        show = deck(3)
        show.togglePlay()
        show.pause()
        precondition(!show.playing)
        show.togglePlay()
        show.finish()
        precondition(!show.playing)

        // Marks
        show = deck(3)
        show.mark(.close)
        precondition(show.closeList.map(\.id) == [0] && show.marked && show.spoken == "App, Window 1, 1 of 3, marked to close")
        show.mark(.close)
        precondition(!show.marked && show.spoken == "App, Window 1, 1 of 3")
        show.mark(.close)
        show.mark(.keep)
        precondition(show.closeList.isEmpty && show.marked && show.spoken.hasSuffix("marked to keep"))
        show.step(1)
        show.mark(.close)
        show.step(1)
        show.mark(.close)
        show.finish()
        precondition(show.closeList.map(\.id) == [1, 2] && show.spoken == "Close 2 windows?")
        show.mark(.close)
        precondition(show.closeList.map(\.id) == [1, 2])
        // A window that closes, or whose title changes, leaves the list. The number is that of its slide.
        show.markClosed(1)
        show.retitle(2, "Window 3")
        precondition(show.closeList.map(\.number) == [3] && show.unmarkedText == nil)
        show.retitle(2, "Other")
        precondition(show.closeList.isEmpty && show.unmarkedText == "1 Close mark was cleared because the window’s title changed.")
        show.step(-1)
        precondition(show.spoken == "App, Other, 3 of 3, title changed, Close mark cleared")
        show.mark(.close)
        precondition(show.closeList.map(\.title) == ["Other"] && show.unmarked == 0)
        // Only a Close mark is cleared, and only a fresh mark brings it back
        show.mark(.keep)
        show.retitle(2, "Third")
        precondition(show.current?.mark == .keep && show.unmarked == 0)
        show.step(-1)
        show.mark(.close)
        precondition(show.current?.mark == nil && show.spoken == "App, Window 2, 2 of 3, closed")
        show = deck(1)
        show.finish()
        precondition(show.spoken == "Nothing is marked to close")
        show.step(-1)
        show.retitle(0, "")
        precondition(show.spoken == "App, Untitled window, 1 of 1")

        // Whether a window is still there: both sides must answer and agree
        precondition(SlideDeck.presence(listed: true, server: .open, wasOpen: true) == .open)
        precondition(SlideDeck.presence(listed: true, server: .offScreen, wasOpen: false) == .open)
        precondition(SlideDeck.presence(listed: false, server: .absent, wasOpen: false) == .gone)
        precondition(SlideDeck.presence(listed: false, server: .offScreen, wasOpen: true) == .gone)
        precondition(SlideDeck.presence(listed: false, server: .offScreen, wasOpen: false) == .unclear)
        precondition(SlideDeck.presence(listed: false, server: .open, wasOpen: true) == .unclear)
        precondition(SlideDeck.presence(listed: true, server: .absent, wasOpen: true) == .unclear)
        precondition(SlideDeck.presence(listed: nil, server: .absent, wasOpen: true) == .unclear)
        precondition(SlideDeck.presence(listed: false, server: nil, wasOpen: true) == .unclear)

        // Whether it may be closed: every reading succeeded and none changed
        func may(_ presence: SlideDeck.Presence = .open, _ first: UInt32? = 7, _ now: UInt32? = 7, _ title: String? = "", _ titleNow: String? = "",
                 _ standard: Bool? = true) -> SlideDeck.Check {
            SlideDeck.check(presence, number: first, now: now, title: title, titleNow: titleNow, standard: standard)
        }
        precondition(may() == .same && may(.open, 7, 7, "Plan", "Plan") == .same)
        precondition(may(.open, nil, nil) == .unclear && may(.open, nil, 7) == .unclear && may(.open, 7, nil) == .unclear)
        precondition(may(.open, 7, 7, "", nil) == .unclear && may(.open, 7, 7, nil, "") == .unclear && may(.open, 7, 7, nil, nil) == .unclear)
        precondition(may(.open, 7, 7, "", "", nil) == .unclear && may(.open, 7, 7, "", "", false) == .changed)
        precondition(may(.open, 7, 8) == .changed && may(.open, 7, 7, "Plan", "Notes") == .changed)
        precondition(may(.gone) == .gone && may(.unclear) == .unclear)

        // Closing: A1 closes, A2 asks to save, A3 is held back, B1 closes, B2 changed, C1 is gone, D1 gives no answer
        var mixed = SlideDeck([("A", 1, "A1"), ("A", 1, "A2"), ("A", 1, "A3"), ("B", 2, "B1"), ("B", 2, "B2"), ("C", 3, "C1"), ("D", 4, "D1"), ("D", 4, "D2")])!
        for _ in mixed.slides { mixed.mark(.close); mixed.step(1) }
        var pressed = [String]()
        func check(_ slide: SlideDeck.Slide) -> SlideDeck.Check {
            ["B2": .changed, "C1": .gone, "D1": .unclear][slide.name] ?? .same
        }
        var results = SlideDeck.close(mixed.closeList, check: check, press: { pressed.append($0.name) }, wait: { $0.title != "A2" })
        precondition(pressed == ["A1", "A2", "B1"])
        precondition(results.map(\.outcome) == [.closed, .leftOpen, .leftOpen, .closed, .changed, .alreadyClosed, .leftOpen, .leftOpen])
        precondition(SlideDeck.report(results) == "Closed 2 windows. 4 may still be open. 1 changed, not closed. 1 was already closed.")
        precondition(SlideDeck.details(results) == SlideDeck.report(results) + "\nMay still be open. Check these apps for a save prompt:\n• A: A2\n• A: A3\n• D: D1\n• D: D2\nChanged, not closed:\n• B: B2")
        // A window that closes late is counted as closed, and what it held back stays open
        var late = false
        results = SlideDeck.close(Array(mixed.closeList.prefix(3)), check: { late && $0.title == "A1" ? .gone : .same },
                                  press: { _ in }, wait: { _ in late = true; return false })
        precondition(results.map(\.outcome) == [.closed, .leftOpen, .leftOpen])
        precondition(SlideDeck.details(Array(results.prefix(1))) == "Closed 1 window.")
        precondition(SlideDeck.report([]) == "No windows were closed.")
        print("Slide order, marks, end page and closing checks passed")
    }
}

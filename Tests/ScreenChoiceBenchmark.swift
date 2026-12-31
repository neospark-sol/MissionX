import Foundation

/// A report on the question a screen task asks today: given the controls on show, which
/// one is pressed next, and is that the last step? It runs MissionX's own prompt and
/// checks, one step at a time as a screen task does, on menus written by hand.
/// Nothing is pressed.
@main struct ScreenChoiceBenchmark {
    /// The presses expected, in order. None means the model should find no control.
    typealias Case = (app: CommandFixtures.App, goal: String, expected: [String])
    static let calc = CommandFixtures.calculator, text = CommandFixtures.textEdit, finder = CommandFixtures.finder
    static let preview = CommandFixtures.preview, slides = CommandFixtures.slides, movie = CommandFixtures.movie

    static let cases: [Case] = [
        (calc, "press 7", ["Button 7"]),
        (calc, "press 4 then press 2", ["Button 4", "Button 2"]),
        (calc, "switch to scientific then press 7", ["Menu View > Scientific", "Button 7"]),
        (calc, "press 7 then add then press 5 then equals", ["Button 7", "Button Add", "Button 5", "Button Equals"]),
        (calc, "show thousands separators", ["Menu View > Show Thousands Separators"]),
        (calc, "open settings", ["Menu Calculator > Settings…"]),
        (calc, "clear everything", ["Button All Clear"]),
        (calc, "switch to programmer mode", ["Menu View > Programmer"]),
        (calc, "turn on dark mode", []),
        (text, "zoom in twice", ["Menu View > Zoom In", "Menu View > Zoom In"]),
        (text, "find text", ["Menu Edit > Find > Find…"]),
        (text, "print it", ["Menu File > Print…"]),
        (text, "make it bold", []),
        (text, "new document", ["Menu File > New"]),
        (finder, "show as list", ["Menu View > as List"]),
        (finder, "go to downloads then show as columns", ["Menu Go > Downloads", "Menu View > as Columns"]),
        (finder, "show the sidebar", ["Menu View > Show Sidebar"]),
        (finder, "open applications", ["Menu Go > Applications"]),
        (finder, "make a new folder", ["Menu File > New Folder"]),
        (finder, "email this file to Sam", []),
        (preview, "zoom in then actual size", ["Menu View > Zoom In", "Menu View > Actual Size"]),
        (preview, "show thumbnails", ["Menu View > Thumbnails"]),
        (preview, "rotate left", ["Menu Tools > Rotate Left"]),
        (preview, "show the inspector", ["Menu Tools > Show Inspector"]),
        (slides, "switch to slide sorter", ["Menu View > Slide Sorter"]),
        (slides, "add a new slide", ["Menu Insert > New Slide"]),
        (slides, "play the slide show", []),
        (movie, "zoom in", ["Menu View > Zoom In"]),
        (movie, "split the clip", []),
    ]

    /// The controls a screen task would list: only public menu words and words of the goal.
    static func options(_ app: CommandFixtures.App, _ goal: String) -> [String] {
        let context = goal + " " + app.name
        var out = app.lines.filter { $0.allSatisfy { ScreenPolicy.allowed($0, context: context) } }.map { "Menu " + $0.joined(separator: " > ") }
        if app.id == calc.id { out += CommandFixtures.calculatorButtons.filter { ScreenPolicy.allowed($0, context: context) }.map { "Button " + $0 } }
        return out
    }

    static func main() {
        if CommandLine.arguments.contains("--list") {
            for (app, goal, expected) in cases {
                let listed = options(app, goal)
                let absent = expected.filter { !listed.contains($0) }
                print("\(app.name): \(goal) | \(listed.count) controls" + (absent.isEmpty ? "" : " | FIXTURE PROBLEM, not listed: \(absent)"))
            }
            return
        }
        guard Bench.model() else { return }
        var correct = 0, total = 0, seconds = [Double]()
        var wrong = [String](), early = [String](), nothing = [String](), unsaid = [String](), errors = [String]()
        for (app, goal, expected) in cases {
            let listed = options(app, goal)
            total += 1
            var pressed = [String](), outcome = ""
            for _ in 1...ScreenPolicy.limit {
                let start = Date()
                do {
                    let choice = try ScreenPolicy.choose(app: app.id, goal: goal, help: [], options: listed, previous: pressed)
                    seconds.append(Date().timeIntervalSince(start))
                    pressed.append(listed[choice.index])
                    if choice.last { outcome = "last"; break }
                } catch ScreenFailure.missing {
                    seconds.append(Date().timeIntervalSince(start))
                    outcome = "none"; break
                } catch { outcome = "error"; break }
            }
            let line = "  \(app.name): \(goal) | expected \(expected.isEmpty ? "no control" : expected.joined(separator: ", ")) | pressed \(pressed.isEmpty ? "nothing" : pressed.joined(separator: ", ")) | ended \(outcome.isEmpty ? "at the step limit" : outcome)"
            if outcome == "error" { errors.append(line) }
            else if pressed != Array(expected.prefix(pressed.count)) || pressed.count > expected.count { wrong.append(line) }
            else if pressed == expected, outcome == (expected.isEmpty ? "none" : "last") { correct += 1 }
            else if pressed == expected { unsaid.append(line) }
            else if pressed.isEmpty { nothing.append(line) }
            else { early.append(line) }
        }
        print("\nSCREEN TASK CHOICES: \(correct) of \(total) tasks correct")
        func section(_ name: String, _ lines: [String]) { print("  \(name): \(lines.count)"); lines.forEach { print("  " + $0) } }
        section("pressed a wrong control", wrong)
        section("stopped part way", early)
        section("pressed nothing when a control was listed", nothing)
        section("pressed the right controls but did not say it had finished", unsaid)
        section("model errors (not counted as correct)", errors)
        print(String(format: "  seconds per step: median %.2f, worst %.2f, %d steps", Bench.middle(seconds), seconds.max() ?? 0, seconds.count))
        print("\nREPORT ONLY. Menus are hand-written fixtures. Nothing was pressed.")
    }
}

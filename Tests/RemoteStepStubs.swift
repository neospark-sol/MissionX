import AppKit
import Combine

// Stand-ins for the parts of the app that touch the Mac. They let the real gate, step and
// chain code run in a test with no panel on screen, nothing pressed and nothing opened.

/// The panel is made and never shown.
class NSPanel: AppKit.NSPanel {
    override func orderFrontRegardless() {}
}
func AXIsProcessTrusted() -> Bool { true }

@MainActor enum Fake {
    static let app = InstalledApp(id: "com.example.notes", name: "Notes", version: "1")
    /// What the window in front shows now.
    static var title = "First"
    static var window = AXUIElementCreateApplication(100)
    static var buttons = [(command: AppCommand, node: AXUIElement)]()
    static var pressed = [String]()
    /// Runs after each press, as an app that changes its window would.
    static var onPress: () -> Void = {}
    /// Runs while the buttons of a window are read, and while a menu item is looked for.
    static var onScan: () -> Void = {}, onItem: () -> Void = {}
    /// While true, no menu item is found.
    static var menusOff = false
    /// While true, reading an app's commands does not come back.
    static var slowIndex = false
    /// Seconds the scan of installed apps takes.
    nonisolated(unsafe) static var scan: TimeInterval = 0
    static func button(_ name: String, _ number: pid_t) -> (command: AppCommand, node: AXUIElement) {
        (AppCommand(kind: .button, path: [name]), AXUIElementCreateApplication(number))
    }
}

extension AXUIElement {
    func value(_ name: String) -> AnyObject? { nil }
    var role: String? { nil }
    var subrole: String? { nil }
    var title: String? { MainActor.assumeIsolated { Fake.title } }
    func press() -> Bool {
        var number: pid_t = 0
        AXUIElementGetPid(self, &number)
        MainActor.assumeIsolated { Fake.pressed.append("\(number)"); Fake.onPress() }
        return true
    }
}

struct InstalledApp: Identifiable {
    let id: String, name: String, version: String
    var running: NSRunningApplication? { .current }
    var names: [String] { [name] }
}
enum InstalledLibrary {
    static func scan() -> [InstalledApp] {
        Thread.sleep(forTimeInterval: Fake.scan)
        return [InstalledApp(id: "com.example.notes", name: "Notes", version: "1")]
    }
}
enum AppHelp {
    static func named(_ apps: [InstalledApp], _ name: String) -> (app: InstalledApp?, choices: [String]) { (apps.first { $0.name == name }, []) }
}
struct AppNavigation {
    let menu: [String]
    static let known = [String: [AppNavigation]](), standard = [AppNavigation(menu: ["View", "Zoom In"])]
}
struct ModelQuestion {
    let state: [String: Any], questions: [String: [String: Any]], examples: [String], answer: ([String: [String: Any]]) -> String?
    init(state: [String: Any], questions: [String: [String: Any]], examples: [String], answer: @escaping ([String: [String: Any]]) -> String?) {
        self.state = state; self.questions = questions; self.examples = examples; self.answer = answer
    }
    static func sure(_ value: [String: Any]?, atLeast: Double) -> String? { nil }
    static func unit(_ value: Any?) -> Double? { nil }
}
enum ModelProvider { static let onDevice = true }
enum LunaGuide {
    static func ask(_ prompt: String, minimum: Int, typed: ModelQuestion? = nil, onDevice: Bool = false) throws -> String { throw CocoaError(.featureUnsupported) }
}

enum AppFailure: String, Error, LocalizedError {
    case locked = "locked", accessibility = "accessibility"
    var errorDescription: String? { rawValue }
}
@MainActor enum AppNavigator {
    static func available(_ remote: Bool) -> Bool { !Task.isCancelled }
    static func perform(_ app: InstalledApp, actionID: String?, remote: Bool) async throws -> String { "active" }
    static func item(_ app: NSRunningApplication, _ path: [String]) -> AXUIElement? { Fake.onItem(); return Fake.menusOff ? nil : AXUIElementCreateApplication(900) }
}
enum AppTool {
    static func unclear(_ choices: [String]) -> Error { CocoaError(.featureUnsupported) }
}
struct WindowRef { let app: NSRunningApplication, window: AXUIElement }
@MainActor enum ScreenScanner {
    static func focused(_ app: InstalledApp, remote: Bool) throws -> WindowRef { WindowRef(app: .current, window: Fake.window) }
}
@MainActor enum CommandScanner {
    static func index(_ app: InstalledApp, live: NSRunningApplication) async -> CommandIndex? {
        // Cancelling does not end it, as with a real scan.
        while Fake.slowIndex { await withCheckedContinuation { go in DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { go.resume() } } }
        return CommandIndex(app: app.id, version: app.version, menus: [(["View", "Zoom In"], ""), (["View", "Zoom Out"], "")])
    }
    static func buttons(_ window: AXUIElement) -> [(command: AppCommand, node: AXUIElement)] { Fake.onScan(); return Fake.buttons }
}

/// App Control is not part of these tests. It only counts how often a lock ended it.
@MainActor final class AppControl { static let shared = AppControl(); var ended = 0; func end(_ why: String) { ended += 1 } }
@MainActor final class Palette {
    static let shared = Palette()
    struct Model { var busy = false; var window: NSWindow? }
    var model = Model()
}
@MainActor final class OfficeStudio { static let shared = OfficeStudio(); var busy = false, visible = false }
@MainActor final class FloatingAssistant { static let shared = FloatingAssistant(); var isVisible = false }
@MainActor final class ScreenTask {
    static let shared = ScreenTask()
    var working = false
    static func statusArguments(_ args: [String: Any]) -> Int? { args["waitSeconds"] as? Int ?? 0 }
}

@MainActor final class AwayMode { static let shared = AwayMode(); var console = ConsoleState.unlocked }
@MainActor final class RemoteAvailability: ObservableObject { static let shared = RemoteAvailability(); @Published var listening = true }
@MainActor enum RemoteOptions { static var advanced = true }
enum RemoteBridge {
    /// A new folder for each run. The real one is never read.
    static let keyFile = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("remote.key")
}

struct WebBrowser { let name: String }
/// The panel's state changes in the same order as in the real opener.
@MainActor final class WebOpener: ObservableObject {
    static let shared = WebOpener()
    @Published private(set) var target: WebPlan.Target?
    private(set) var browser = "", problem = "", placed = false, handed = 0, turn = UUID()
    /// False when the developer of the app on show could not be read.
    var signed = true
    static func apps(named request: WebRequest, in apps: [InstalledApp]) -> [InstalledApp] { [] }
    func begin(_ request: WebRequest) {
        cancel()
        browser = "Safari"
        if case .open(let found) = WebPlan.make(request) { target = found } else { problem = "refused" }
    }
    func begin(_ request: AppPlaceRequest) {
        cancel()
        let place = request.place
        placed = true
        browser = "Safari"
        target = place.address(native: false).map { .init(url: $0, name: place.name, kind: .place(place.kind), words: nil, written: request.written) }
    }
    /// Open was chosen. macOS answers later, through `finish`.
    func open() {}
    func finish(_ failure: String? = nil) {
        if let failure { problem = failure; target = nil } else { handed += 1; cancel() }
    }
    func cancel() { turn = UUID(); target = nil; browser = ""; problem = ""; placed = false }
    /// A panel the person at the Mac has on screen, with only a message.
    func local(_ text: String) { cancel(); problem = text }
}

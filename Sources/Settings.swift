import Foundation

enum Settings {
    enum Corner: String, CaseIterable {
        case topLeft, topRight
        var title: String { self == .topLeft ? "Top Left" : "Top Right" }
    }
    enum ButtonSize: Int, CaseIterable {
        case small = 16, medium = 20, large = 24
        var title: String { ["Small", "Medium", "Large"][Self.allCases.firstIndex(of: self)!] }
    }
    enum Shortcuts: String, CaseIterable {
        case command, controlOption, disabled
        var label: String {
            switch self {
            case .command: return "⌘W and ⌘M"
            case .controlOption: return "⌃⌥W and ⌃⌥M"
            case .disabled: return "Off"
            }
        }
    }

    private static let defaults = UserDefaults.standard
    static var corner: Corner {
        get { defaults.string(forKey: "corner").flatMap(Corner.init) ?? .topLeft }
        set { defaults.set(newValue.rawValue, forKey: "corner") }
    }
    static var buttonSize: ButtonSize {
        get { ButtonSize(rawValue: defaults.integer(forKey: "buttonSize")) ?? .large }
        set { defaults.set(newValue.rawValue, forKey: "buttonSize") }
    }
    static var alwaysShow: Bool {
        get { defaults.bool(forKey: "alwaysShow") }
        set { defaults.set(newValue, forKey: "alwaysShow") }
    }
    static var middleClick: Bool {
        get { defaults.object(forKey: "middleClick") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "middleClick") }
    }
    static var shortcuts: Shortcuts {
        get { defaults.string(forKey: "shortcuts").flatMap(Shortcuts.init) ?? .command }
        set { defaults.set(newValue.rawValue, forKey: "shortcuts") }
    }
}

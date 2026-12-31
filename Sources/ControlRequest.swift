import Foundation

/// The arguments of `missionx_act`, read strictly: exactly the fields the action needs, or nothing.
struct ControlRequest: Equatable {
    enum Place: Equatable { case item(Int), spot(Int, Int) }
    static let invalid = "Invalid arguments."
    static let directions = ["up", "down", "left", "right"], modifiers = ["command", "shift", "option", "control"]
    static let keys: Set<String> = Set(["return", "tab", "escape", "delete", "space", "up", "down", "left", "right", "home", "end", "pageup",
                                        "pagedown"] + (1...12).map { "f\($0)" })

    let look: String
    let action: ControlStep.Action
    var at: Place?, to: Place?
    var direction = "", amount = 3
    var text = "", key = "", held = Set<String>(), menu = [String]()

    /// The lowercase UUID the contract asks for.
    static func identifier(_ value: Any?) -> String? {
        guard let text = value as? String, UUID(uuidString: text)?.uuidString.lowercased() == text else { return nil }
        return text
    }
    /// A whole number in range. True and false are not numbers here.
    static func number(_ value: Any?, _ range: ClosedRange<Int>) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let whole = Int(exactly: number.doubleValue), range.contains(whole) else { return nil }
        return whole
    }
    /// The one place named by `item` or `spot`. Both together name none.
    private static func place(_ args: [String: Any]) -> Place? {
        switch (args["item"], args["spot"]) {
        case (let item?, nil): return number(item, 1...ControlPolicy.items).map(Place.item)
        case (nil, let spot as [String: Any]):
            guard Set(spot.keys) == ["x", "y"], let x = number(spot["x"], 0...4096), let y = number(spot["y"], 0...4096) else { return nil }
            return .spot(x, y)
        default: return nil
        }
    }

    init?(_ args: [String: Any]) {
        guard let look = Self.identifier(args["lookId"]),
              let action = (args["action"] as? String).flatMap({ ControlStep.Action(rawValue: $0) }) else { return nil }
        self.look = look
        self.action = action
        let given = Set(args.keys).subtracting(["lookId", "action"])
        func only(_ needed: Set<String>, _ optional: Set<String> = []) -> Bool { given.isSuperset(of: needed) && given.isSubset(of: needed.union(optional)) }
        switch action {
        case .click, .doubleClick, .rightClick:
            guard given.count == 1, let at = Self.place(args) else { return nil }
            self.at = at
        case .drag:
            guard given.count == 2, let at = Self.place(args), let to = args["to"] as? [String: Any], to.count == 1, let end = Self.place(to) else { return nil }
            self.at = at
            self.to = end
        case .scroll:
            guard only(["direction"], ["amount", "item", "spot"]), let direction = args["direction"] as? String, Self.directions.contains(direction) else { return nil }
            self.direction = direction
            if let sent = args["amount"] {
                guard let amount = Self.number(sent, 1...10) else { return nil }
                self.amount = amount
            }
            if given.contains("item") || given.contains("spot") {
                guard let at = Self.place(args) else { return nil }
                self.at = at
            }
        case .type:
            // What the text holds is judged by the policy, which says why it refuses.
            guard only(["text"]), let text = args["text"] as? String, !text.isEmpty else { return nil }
            self.text = text
        case .key:
            guard only(["key"], ["modifiers"]), let key = args["key"] as? String,
                  Self.keys.contains(key) || (key.utf8.count == 1 && key.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) })
            else { return nil }
            self.key = key.lowercased()
            if let sent = args["modifiers"] {
                guard let sent = sent as? [String], !sent.isEmpty, Set(sent).count == sent.count, Set(sent).isSubset(of: Self.modifiers) else { return nil }
                held = Set(sent)
            }
        case .menu:
            guard only(["menu"]), let menu = args["menu"] as? [String], (2...5).contains(menu.count),
                  menu.allSatisfy({ (1...200).contains($0.count) && !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }) else { return nil }
            self.menu = menu
        }
    }
}

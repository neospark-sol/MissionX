import Foundation

/// Curated English-language Mac workflows. Sources are opened only on request.
/// Guide text and screenshot text are never interpreted as executable commands.
struct OfficeGuide: Identifiable {
    let id: String
    let app: OfficeApp
    let title: String
    let steps: [String]
    let menu: [String]
    let visualTarget: String
    let source: URL

    private static let saving = "https://support.microsoft.com/en-us/word/save-a-file-in-office-for-mac"
    private static let wordHelp = "https://support.microsoft.com/en-us/accessibility/word/keyboard-shortcuts-in-word"
    private static let excelHelp = "https://support.microsoft.com/en-us/excel/enter-and-format-data"
    private static let views = "https://support.microsoft.com/en-us/powerpoint/training/choose-the-right-view-for-the-task-in-powerpoint"
    private static func guide(_ app: OfficeApp, _ suffix: String, _ title: String, _ steps: [String], _ target: String, _ source: String, menu: [String] = []) -> OfficeGuide {
        OfficeGuide(id: app.rawValue + "." + suffix, app: app, title: title, steps: steps, menu: menu, visualTarget: target, source: URL(string: source)!)
    }

    static let all: [OfficeGuide] = [
        guide(.word, "open", "Open Word", ["Open Microsoft Word from Applications or MissionX.", "Choose a document or create a blank document."], "Word", wordHelp),
        guide(.word, "create", "Create a Word document", ["Choose New in Word and select Blank Document.", "Enter a heading and body text.", "Choose a name and local folder when saving."], "Blank Document", wordHelp),
        guide(.word, "save", "Save a Word document", ["Choose File, then Save, or press Command-S.", "For a new file, choose On My Mac if shown, then a folder and file name.", "Check the destination before confirming Save."], "Save", saving),
        guide(.word, "saveas", "Save a Word copy", ["Choose File, then Save As.", "Choose a different file name and local folder.", "Check the file format and confirm Save."], "Save As", saving),
        guide(.word, "edit", "Edit text in Word", ["Click the text you want to edit.", "Select the exact text before replacing it.", "Review the edit and press Command-S when ready."], "Home", wordHelp),
        guide(.word, "printlayout", "Word Print Layout view", ["Open View.", "Choose Print Layout to see page boundaries."], "Print Layout", wordHelp, menu: ["View", "Print Layout"]),
        guide(.word, "draft", "Word Draft view", ["Open View.", "Choose Draft for text editing."], "Draft", wordHelp, menu: ["View", "Draft"]),
        guide(.excel, "open", "Open Excel", ["Open Microsoft Excel from Applications or MissionX.", "Choose a workbook or create a blank workbook."], "Excel", excelHelp),
        guide(.excel, "create", "Create an Excel workbook", ["Choose New and select Blank Workbook.", "Enter column headings and rows.", "Save the workbook with a name in a local folder."], "Blank Workbook", saving),
        guide(.excel, "save", "Save an Excel workbook", ["Choose File, then Save, or press Command-S.", "Choose a name and local folder for a new workbook.", "Review the destination and confirm Save."], "Save", saving),
        guide(.excel, "edit", "Enter or edit an Excel cell", ["Select the intended cell, such as B2.", "Type a value or use the formula bar to edit the existing value.", "Press Return and check the resulting cell before saving."], "Name Box", excelHelp),
        guide(.excel, "normal", "Excel Normal view", ["Open View.", "Choose Normal for the standard worksheet view."], "Normal", "https://support.microsoft.com/en-us/excel/excel-status-bar-options", menu: ["View", "Normal"]),
        guide(.excel, "pagelayout", "Excel Page Layout view", ["Open View.", "Choose Page Layout to inspect the worksheet as printed pages."], "Page Layout", "https://support.microsoft.com/en-us/excel/excel-status-bar-options", menu: ["View", "Page Layout"]),
        guide(.powerpoint, "open", "Open PowerPoint", ["Open Microsoft PowerPoint from Applications or MissionX.", "Choose a presentation or create a blank presentation."], "PowerPoint", views),
        guide(.powerpoint, "create", "Create a PowerPoint presentation", ["Choose New and select Blank Presentation.", "Add a title and use New Slide to add slides.", "Save the presentation in a local folder."], "Blank Presentation", "https://support.microsoft.com/en-us/accessibility/powerpoint/basic-tasks-to-create-a-presentation-in-powerpoint-with-a-screen-reader"),
        guide(.powerpoint, "save", "Save a PowerPoint presentation", ["Choose File, then Save, or press Command-S.", "Choose a file name and local folder for a new presentation.", "Review the destination and confirm Save."], "Save", saving),
        guide(.powerpoint, "edit", "Edit PowerPoint slide text", ["Select the slide in Normal view.", "Click a text placeholder and select the text to change.", "Review the slide and save when ready."], "Normal", views),
        guide(.powerpoint, "normal", "PowerPoint Normal view", ["Open View.", "Choose Normal to edit slides and their text."], "Normal", views, menu: ["View", "Normal"]),
        guide(.powerpoint, "sorter", "PowerPoint Slide Sorter view", ["Open View.", "Choose Slide Sorter to see all slides.", "Select a slide before rearranging it."], "Slide Sorter", views, menu: ["View", "Slide Sorter"])
    ]

    static func search(_ query: String, app: OfficeApp? = nil) -> [OfficeGuide] {
        let words = normalized(query).split(separator: " ").map(String.init)
        return all.filter { guide in
            guard app == nil || guide.app == app else { return false }
            let haystack = normalized(([guide.app.name, guide.title, guide.visualTarget] + guide.steps).joined(separator: " "))
            return words.allSatisfy { haystack.contains($0) }
        }
    }

    /// Routes an explicitly named Office request to a guide for local review.
    /// It does not extract content, execute menus or consume arbitrary search text.
    static func match(_ input: String) -> OfficeGuide? {
        let text = normalized(input).replacingOccurrences(of: "power point", with: "powerpoint")
        guard !text.isEmpty, text.count <= 500 else { return nil }
        let words = Set(text.split(separator: " ").map(String.init))
        let blocked = ["find", "search", "delete", "close", "quit", "restart", "remove", "send", "email", "upload", "ignore"]
        guard blocked.allSatisfy({ !words.contains($0) }) else { return nil }
        let apps = OfficeApp.allCases.filter { words.contains($0.rawValue) }
        guard apps.count == 1, let app = apps.first else { return nil }
        var action = text
        for prefix in ["please ", "can you ", "help me ", "how do i ", "how can i "] where action.hasPrefix(prefix) { action.removeFirst(prefix.count) }
        let prefixes = ["open ", "launch ", "create ", "make ", "new ", "save ", "edit ", "enter ", "show ", "switch ", "change ", "use ", app.rawValue + " "]
        guard prefixes.contains(where: { action.hasPrefix($0) }) else { return nil }
        let suffix: String
        if words.contains("save") {
            suffix = app == .word && (words.contains("as") || words.contains("copy")) ? "saveas" : "save"
        } else if app == .powerpoint && text.contains("slide sorter") { suffix = "sorter"
        } else if app == .word && text.contains("print layout") { suffix = "printlayout"
        } else if app == .word && words.contains("draft") { suffix = "draft"
        } else if app == .excel && text.contains("page layout") { suffix = "pagelayout"
        } else if (app == .excel || app == .powerpoint) && words.contains("normal") { suffix = "normal"
        } else if words.contains("create") || words.contains("make") || words.contains("new") { suffix = "create"
        } else if words.contains("edit") || words.contains("enter") { suffix = "edit"
        } else if ["open " + app.rawValue, "launch " + app.rawValue, "open microsoft " + app.rawValue, "open ms " + app.rawValue, app.rawValue + " open"].contains(action) { suffix = "open"
        } else { return nil }
        return all.first { $0.id == app.rawValue + "." + suffix }
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }
}

extension OfficeGuide {
    var actionPath: [String] {
        if id.hasSuffix(".save") { return ["File", "Save"] }
        if id == "word.saveas" { return ["File", "Save As"] }
        return menu
    }

    static func create(for app: OfficeApp) -> OfficeGuide {
        all.first { $0.id == app.rawValue + ".create" }!
    }
}

struct OfficeDraft {
    var title = ""
    var content = ""
}

/// Untrusted remote proposals can populate a local form. They have no destination,
/// executable command, screen data or access to the currently selected window.
struct OfficeProposal {
    let guide: OfficeGuide
    let draft: OfficeDraft?
    init?(_ args: [String: Any]) {
        guard let id = args["guideId"] as? String,
              let item = OfficeGuide.all.first(where: { $0.id == id }) else { return nil }
        guide = item
        if id.hasSuffix(".create") {
            guard Set(args.keys).isSubset(of: ["guideId", "title", "content"]),
                  let title = (args["title"] ?? "") as? String, let content = (args["content"] ?? "") as? String,
                  title.count <= 200, content.utf8.count <= 10000,
                  title.rangeOfCharacter(from: CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\:"))) == nil,
                  args["title"] == nil || !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            draft = OfficeDraft(title: title, content: content)
        } else {
            guard args.count == 1 else { return nil }
            draft = nil
        }
    }
}

import Foundation

/// Menus written by hand after five real Mac apps, for tests and benchmarks. They are
/// not scans: the scanner needs Accessibility access, which a test run does not have.
enum CommandFixtures {
    struct App {
        let id: String, name: String, lines: [[String]], index: CommandIndex
        init(_ id: String, _ name: String, _ menus: String, help: [(title: String, text: String)] = []) {
            self.id = id
            self.name = name
            lines = menus.split(whereSeparator: \.isNewline).map { $0.components(separatedBy: " > ").map { $0.trimmingCharacters(in: .whitespaces) } }
            index = CommandIndex(app: id, version: "1", menus: lines.map { (path: $0, shortcut: "") }, help: help)
        }
    }

    static let textEdit = App("com.apple.TextEdit", "TextEdit", """
    TextEdit > About TextEdit
    TextEdit > Settings…
    TextEdit > Hide TextEdit
    TextEdit > Quit TextEdit
    File > New
    File > Open…
    File > Open Recent > Budget 2026.rtf
    File > Open Recent > Clear Menu
    File > Close
    File > Save…
    File > Duplicate
    File > Rename…
    File > Revert To > Browse All Versions…
    File > Export as PDF…
    File > Print…
    Edit > Undo
    Edit > Redo
    Edit > Cut
    Edit > Copy
    Edit > Paste
    Edit > Paste and Match Style
    Edit > Delete
    Edit > Select All
    Edit > Insert > Line Break
    Edit > Insert > Page Break
    Edit > Add Link…
    Edit > Find > Find…
    Edit > Find > Find and Replace…
    Edit > Find > Find Next
    Edit > Find > Find Previous
    Edit > Spelling and Grammar > Show Spelling and Grammar
    Edit > Spelling and Grammar > Check Document Now
    Edit > Speech > Start Speaking
    Edit > Speech > Stop Speaking
    Format > Font > Show Fonts
    Format > Font > Bold
    Format > Font > Italic
    Format > Font > Underline
    Format > Font > Bigger
    Format > Font > Smaller
    Format > Font > Show Colors
    Format > Text > Align Left
    Format > Text > Center
    Format > Text > Justify
    Format > Text > Align Right
    Format > Text > Show Ruler
    Format > Make Plain Text
    Format > Wrap to Page
    Format > List…
    Format > Table…
    View > Show Tab Bar
    View > Actual Size
    View > Zoom In
    View > Zoom Out
    View > Enter Full Screen
    Window > Minimize
    Window > Zoom
    Window > Bring All to Front
    Window > Letter to the bank.rtf
    Help > TextEdit Help
    """, help: [("Change the font size", "Select the text, then choose Format > Font > Bigger, or choose Format > Font > Smaller."),
                ("Make text bold, italic or underlined", "Choose Format > Font > Bold.\nChoose Format > Font > Italic."),
                ("Hear a document read aloud", "Choose Edit > Speech > Start Speaking.")])

    static let preview = App("com.apple.Preview", "Preview", """
    Preview > About Preview
    Preview > Settings…
    Preview > Quit Preview
    File > Open…
    File > Close Window
    File > Save
    File > Duplicate
    File > Export…
    File > Export as PDF…
    File > Print…
    Edit > Undo
    Edit > Redo
    Edit > Cut
    Edit > Copy
    Edit > Paste
    Edit > Delete
    Edit > Select All
    Edit > Invert Selection
    View > Thumbnails
    View > Table of Contents
    View > Contact Sheet
    View > Continuous Scroll
    View > Single Page
    View > Two Pages
    View > Zoom In
    View > Zoom Out
    View > Actual Size
    View > Zoom to Fit
    View > Show Markup Toolbar
    View > Enter Full Screen
    View > Slideshow
    Go > Previous
    Go > Next
    Go > Go to Page…
    Tools > Show Inspector
    Tools > Adjust Color…
    Tools > Adjust Size…
    Tools > Rotate Left
    Tools > Rotate Right
    Tools > Flip Horizontal
    Tools > Flip Vertical
    Tools > Crop
    Tools > Remove Background
    Tools > Annotate > Rectangle
    Tools > Annotate > Oval
    Tools > Annotate > Line
    Tools > Annotate > Arrow
    Tools > Annotate > Text
    Tools > Text Selection
    Tools > Rectangular Selection
    Window > Minimize
    Window > Bring All to Front
    Help > Preview Help
    """, help: [("Resize, rotate or flip an image", "Choose Tools > Adjust Size, then enter new values.\nChoose Tools > Rotate Left or Tools > Rotate Right."),
                ("Change an image's colours", "Choose Tools > Adjust Color, then drag the sliders.")])

    static let movie = App("com.apple.iMovieApp", "iMovie", """
    iMovie > About iMovie
    iMovie > Settings…
    iMovie > Quit iMovie
    File > New Movie
    File > New Trailer
    File > Import Media…
    File > Share > Email…
    File > Share > File…
    Edit > Undo
    Edit > Redo
    Edit > Cut
    Edit > Copy
    Edit > Paste
    Edit > Delete
    Edit > Select All
    Edit > Add Cross Dissolve
    Edit > Add to Movie
    Mark > Favorite
    Mark > Unfavorite
    Mark > Add Marker
    Modify > Enhance
    Modify > Fade to > Black and White
    Modify > Fade to > Sepia
    Modify > Fade to > Dream
    Modify > Add Freeze Frame
    Modify > Split Clip
    Modify > Join Clips
    Modify > Trim to Playhead
    Modify > Detach Audio
    Modify > Mute Clip
    Modify > Slow Motion > 50%
    Modify > Slow Motion > 25%
    Modify > Fast Forward > 2x
    Modify > Fast Forward > 4x
    Modify > Instant Replay > 100%
    Modify > Reset Speed
    View > Play
    View > Play from Beginning
    View > Play Full Screen
    View > Loop Playback
    View > Zoom In
    View > Zoom Out
    View > Zoom to Fit
    View > Show Waveforms
    Window > Go to Library
    Window > Show Clip Trimmer
    Window > Minimize
    Help > iMovie Help
    """)

    static let slides = App("com.microsoft.Powerpoint", "PowerPoint", """
    PowerPoint > About PowerPoint
    PowerPoint > Preferences…
    PowerPoint > Quit PowerPoint
    File > New Presentation
    File > Open…
    File > Close
    File > Save
    File > Save As…
    File > Export…
    File > Print…
    Edit > Undo
    Edit > Redo
    Edit > Cut
    Edit > Copy
    Edit > Paste
    Edit > Select All
    Edit > Duplicate
    Edit > Find > Find…
    View > Normal
    View > Slide Sorter
    View > Notes Page
    View > Outline View
    View > Presenter View
    View > Ruler
    View > Guides
    View > Zoom…
    Insert > New Slide
    Insert > Duplicate Slide
    Insert > Picture > Picture from File…
    Insert > Text Box
    Insert > Table…
    Insert > Chart
    Insert > Audio > Audio from File…
    Insert > Video > Movie from File…
    Insert > Slide Number
    Format > Font…
    Format > Paragraph…
    Format > Bullets and Numbering…
    Format > Slide Background…
    Arrange > Bring to Front
    Arrange > Send to Back
    Arrange > Bring Forward
    Arrange > Send Backward
    Arrange > Group
    Arrange > Ungroup
    Slide Show > Play from Start
    Slide Show > Play from Current Slide
    Slide Show > Rehearse with Coach
    Slide Show > Set Up Slide Show…
    Window > Minimize
    Help > PowerPoint Help
    """)

    static let finder = App("com.apple.finder", "Finder", """
    Finder > About Finder
    Finder > Settings…
    Finder > Empty Trash…
    File > New Finder Window
    File > New Folder
    File > New Smart Folder
    File > New Tab
    File > Open
    File > Close Window
    File > Get Info
    File > Rename
    File > Compress
    File > Duplicate
    File > Make Alias
    File > Quick Look
    File > Move to Trash
    File > Eject
    File > Find
    Edit > Undo
    Edit > Redo
    Edit > Cut
    Edit > Copy
    Edit > Paste
    Edit > Select All
    Edit > Show Clipboard
    View > as Icons
    View > as List
    View > as Columns
    View > as Gallery
    View > Show Sidebar
    View > Show Preview
    View > Show Path Bar
    View > Show Status Bar
    View > Show Tab Bar
    View > Enter Full Screen
    View > Show View Options
    Go > Back
    Go > Forward
    Go > Enclosing Folder
    Go > Documents
    Go > Desktop
    Go > Downloads
    Go > Home
    Go > Computer
    Go > AirDrop
    Go > Network
    Go > iCloud Drive
    Go > Applications
    Go > Utilities
    Go > Go to Folder…
    Go > Connect to Server…
    Window > Minimize
    Window > Bring All to Front
    Help > macOS Help
    """)

    static let calculator = App("com.apple.calculator", "Calculator", """
    Calculator > About Calculator
    Calculator > Settings…
    Calculator > Quit Calculator
    File > Close
    File > Save Tape As…
    File > Print Tape…
    Edit > Undo
    Edit > Redo
    Edit > Cut
    Edit > Copy
    Edit > Paste
    View > Basic
    View > Scientific
    View > Programmer
    View > Show Thousands Separators
    View > RPN Mode
    Convert > Currency…
    Convert > Length…
    Window > Show Paper Tape
    Window > Minimize
    Help > Calculator Help
    """)
    static let calculatorButtons = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "Add", "Subtract", "Multiply", "Divide", "Equals", "All Clear", "Per cent", "Point"]
}

/// Shared set-up for the report-only benchmarks.
enum Bench {
    static func value(_ name: String) -> String? {
        let all = CommandLine.arguments
        guard let i = all.firstIndex(of: name), i + 1 < all.count else { return nil }
        return all[i + 1]
    }
    /// Applies --provider, --url and --model in memory only, and says which model answers.
    /// False when that model cannot be reached.
    static func model() -> Bool {
        var forced = [String: Any]()
        if let name = value("--provider") { forced[ModelProvider.providerKey] = name }
        if let url = value("--url") { forced[ModelProvider.urlKey] = url }
        if let model = value("--model") { forced[ModelProvider.modelKey] = model }
        UserDefaults.standard.setVolatileDomain(forced, forName: UserDefaults.argumentDomain)
        let looked = DispatchSemaphore(value: 0)
        Thread.detachNewThread { _ = ModelProvider.current; looked.signal() }
        looked.wait()
        let provider = ModelProvider.current
        print("PROVIDER  \(provider.rawValue)" + (provider == .local ? " at \(ModelProvider.localBase?.absoluteString ?? "no address"), model \(ModelProvider.localModel)" : ""))
        guard ModelProvider.available else { print("SKIPPED  This provider is not set up on this Mac."); return false }
        if provider == .local, ModelProvider.localModels().isEmpty { print("SKIPPED  No model server answers at that address. Start it first."); return false }
        return true
    }
    static func middle(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        return sorted.isEmpty ? 0 : sorted[sorted.count / 2]
    }
}

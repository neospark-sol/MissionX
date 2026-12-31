import Foundation

enum OfficeApp: String, CaseIterable, Identifiable {
    case word, excel, powerpoint
    var id: String { rawValue }
    var name: String {
        switch self {
        case .word: return "Word"
        case .excel: return "Excel"
        case .powerpoint: return "PowerPoint"
        }
    }
    var bundleID: String { self == .powerpoint ? "com.microsoft.Powerpoint" : "com.microsoft." + name }
    var fileExtension: String {
        switch self {
        case .word: return "docx"
        case .excel: return "xlsx"
        case .powerpoint: return "pptx"
        }
    }
}

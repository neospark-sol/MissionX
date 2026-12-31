import AppKit
import Security

struct AppGuide {
    let summary: String
    let steps: [String]
    let source: String
    let aliases: [String]
}

struct AppNavigation: Identifiable {
    let id: String
    let label: String
    let menu: [String]
    let key: CGKeyCode?
    var teamsTab: Bool { menu.isEmpty && key == nil }
    init(_ id: String, _ label: String, _ menu: [String] = [], key: CGKeyCode? = nil) {
        self.id = id
        self.label = label
        self.menu = menu
        self.key = key
    }
    static let standard: [Self] = [
        .init("find", "Find", ["Edit","Find","Find"]),
        .init("find-text", "Find text", ["Edit","Find"]),
        .init("zoom-in", "Zoom in", ["View","Zoom In"]),
        .init("zoom-out", "Zoom out", ["View","Zoom Out"]),
        .init("actual-size", "Actual size", ["View","Actual Size"]),
        .init("bring-forward", "Bring all to front", ["Window","Bring All to Front"])
    ]
    static let known: [String: [Self]] = [
        "com.microsoft.Outlook": [.init("mail","Mail",key:18), .init("calendar","Calendar",key:19),
                                  .init("people","People",key:20)],
        "com.microsoft.teams2": [.init("search","Search Teams",key:14),.init("chat","Chat"),.init("calendar","Calendar"),
                                 .init("activity","Activity"),.init("people","People")],
        "com.apple.finder": [.init("list","List view",["View","as List"]), .init("icons","Icon view",["View","as Icons"]),
                             .init("columns","Column view",["View","as Columns"]), .init("downloads","Downloads",["Go","Downloads"]),
                             .init("applications","Applications",["Go","Applications"])],
        "com.apple.iCal": ["Day","Week","Month","Year"].map { Self($0.lowercased(),$0,["View",$0]) },
        "com.apple.calculator": ["Basic","Scientific","Programmer"].map { Self($0.lowercased(),$0,["View",$0]) },
        "com.apple.Preview": [.init("thumbnails","Thumbnails",["View","Thumbnails"]), .init("contact-sheet","Contact sheet",["View","Contact Sheet"])],
        "com.apple.Safari": [.init("new-tab","New tab",["File","New Tab"]), .init("overview","Tab overview",["View","Show Tab Overview"])],
        "com.google.Chrome": [.init("new-tab","New tab",["File","New Tab"]), .init("downloads","Downloads",["Window","Downloads"])],
        "com.apple.mail": [.init("inbox","Inbox",["Mailbox","Go to Favorite Mailbox","Inbox"])],
        "com.microsoft.Word": [.init("print-layout","Print Layout",["View","Print Layout"]),.init("draft","Draft view",["View","Draft"])],
        "com.microsoft.Excel": [.init("normal","Normal view",["View","Normal"]),.init("page-layout","Page Layout",["View","Page Layout"])],
        "com.microsoft.Powerpoint": [.init("normal","Normal view",["View","Normal"]),.init("sorter","Slide Sorter",["View","Slide Sorter"])],
        "com.apple.Notes": [.init("gallery","Gallery view",["View","as Gallery"]), .init("list","List view",["View","as List"])]
    ]
}

struct InstalledApp: Identifiable {
    let id: String
    let name: String
    let url: URL
    let version: String
    var guide: AppGuide? { MacAppGuides.entries[id] ?? ProductivityGuides.entries[id] }
    var running: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier:id).first {
            !$0.isTerminated && $0.bundleURL?.resolvingSymlinksInPath().path == url.path
        }
    }
    var names: [String] {
        [name, url.deletingPathExtension().lastPathComponent, id] + (guide?.aliases ?? [])
    }
    func rank(_ query: String) -> Int {
        let q = query.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        if q.isEmpty { return 1 }
        if names.prefix(3).contains(where: { $0.lowercased() == q }) { return 5 }
        if names.contains(where: { $0.lowercased() == q }) { return 4 }
        if names.contains(where: { $0.localizedStandardContains(q) }) { return 3 }
        var words = names
        if let guide { words.append(guide.summary); words.append(contentsOf: guide.steps) }
        if let actions = AppNavigation.known[id] { words.append(contentsOf: actions.map { $0.label }) }
        let text = words.joined(separator:" ")
        return q.split(whereSeparator:\.isWhitespace).allSatisfy { text.localizedStandardContains(String($0)) } ? 2 : 0
    }
}

enum InstalledLibrary {
    static func validID(_ id: String) -> Bool {
        (1...180).contains(id.utf8.count) && id.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45,46,95].contains($0)
        }
    }

    static func scan() -> [InstalledApp] {
        let fm = FileManager.default
        let roots = [URL(fileURLWithPath:"/System/Applications"),URL(fileURLWithPath:"/Applications"),
                     fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
        var urls = [URL(fileURLWithPath:"/System/Library/CoreServices/Finder.app")]
        let safari = URL(fileURLWithPath:"/Applications/Safari.app")
        let resolved = safari.resolvingSymlinksInPath()
        if resolved != safari, resolved.path.hasPrefix("/System/"), Bundle(url:resolved)?.bundleIdentifier == "com.apple.Safari" {
            urls.append(resolved)
        }
        func collect(_ dir: URL, depth: Int) {
            let keys: Set<URLResourceKey> = [.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey]
            guard let children = try? fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:Array(keys),options:.skipsHiddenFiles) else { return }
            for u in children {
                guard let values = try? u.resourceValues(forKeys:keys), values.isSymbolicLink == false,
                      values.isDirectory == true else { continue }
                if u.pathExtension == "app" { urls.append(u) }
                else if depth > 0 && values.isPackage == false { collect(u,depth:depth-1) }
            }
        }
        for root in roots where root.resolvingSymlinksInPath().path == root.path { collect(root, depth:2) }
        var byID = [String:[InstalledApp]]()
        for url in urls {
            guard let bundle = Bundle(url:url), let id = bundle.bundleIdentifier, validID(id),
                  id != Bundle.main.bundleIdentifier, url.lastPathComponent != "MissionX.app",
                  bundle.object(forInfoDictionaryKey:"CFBundlePackageType") as? String == "APPL" || (id == "com.apple.Passwords" && url.path == "/System/Applications/Passwords.app") || (id == "com.apple.finder" && url.path == "/System/Library/CoreServices/Finder.app"),
                  (bundle.object(forInfoDictionaryKey:"LSBackgroundOnly") as? Bool != true || id == "com.microsoft.OneDrive-mac"),
                  let executable = bundle.executableURL, executable.resolvingSymlinksInPath().path.hasPrefix(url.path + "/"),
                  fm.isExecutableFile(atPath:executable.path) else { continue }
            let name = fm.displayName(atPath:url.path)
            let label = name.hasSuffix(".app") ? String(name.dropLast(4)) : name
            guard !label.isEmpty, label.utf8.count <= 180,
                  label.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil else { continue }
            let version = bundle.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""
            byID[id,default:[]].append(InstalledApp(id:id,name:label,url:url,version:version))
        }
        return byID.values.compactMap { $0.count == 1 ? $0[0] : nil }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func search(_ apps: [InstalledApp], _ query: String) -> [InstalledApp] {
        if query.isEmpty { return apps }
        var ranked = [(InstalledApp,Int)]()
        for app in apps {
            let rank = app.rank(query)
            if rank > 0 { ranked.append((app,rank)) }
        }
        ranked.sort { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            return lhs.0.name.localizedStandardCompare(rhs.0.name) == .orderedAscending
        }
        return ranked.map { $0.0 }
    }

    // Reject impostors, unsigned bundles and changed launch targets. Never execute
    // paths, arguments or scripts supplied by a guide, chat or language model.
    static func trusted(_ app: InstalledApp) -> Bool {
        guard validID(app.id), app.url.resolvingSymlinksInPath().path == app.url.path else { return false }
        var code: SecStaticCode?
        var req: SecRequirement?
        var rule = "anchor apple generic and identifier \"\(app.id)\""
        if app.id.hasPrefix("com.apple.") {
            rule = "(anchor apple or (anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.9] exists)) and identifier \"\(app.id)\""
        }
        let flags = SecCSFlags(rawValue:0)
        guard SecStaticCodeCreateWithPath(app.url as CFURL,flags,&code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule as CFString,flags,&req) == errSecSuccess, let req else { return false }
        guard SecStaticCodeCheckValidity(code, SecCSFlags(rawValue:kSecCSDoNotValidateResources), req) == errSecSuccess else { return false }
        if app.id.hasPrefix("com.microsoft.") {
            var info: CFDictionary?
            guard SecCodeCopySigningInformation(code,SecCSFlags(rawValue:kSecCSSigningInformation), &info) == errSecSuccess,
                  let values = info as? [String:Any], values[kSecCodeInfoTeamIdentifier as String] as? String == "UBF8T346G9" else { return false }
        }
        return true
    }
}

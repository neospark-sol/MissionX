import Foundation
import CoreSpotlight
import Compression

struct HelpTopic: Identifiable {
    let title: String
    let detail: String
    let source: String
    var id: String { source + title + detail }
}

enum AppHelp {
    static let ignored = Set(["how","do","i","can","a","the","to","in","on","open","show","use","switch","please","view","for","my"])
    static func terms(_ text: String) -> [String] {
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let filtered = words.filter { !ignored.contains($0) }
        return filtered.isEmpty ? words : filtered
    }

    static func candidates(_ actions: [AppNavigation], query: String, topics: [HelpTopic] = []) -> [AppNavigation] {
        let tokens = terms(query)
        guard !tokens.isEmpty else { return [] }
        let direct = actions.filter { action in
            let keywords = terms(action.label + " " + action.id)
            return keywords.contains(where: tokens.contains)
        }
        if !direct.isEmpty { return direct }
        // A Help topic may name a mode the user did not know, e.g. scientific.
        // Only suggest a pre-existing action. Never execute a title or excerpt.
        guard let best = topics.first, best.source == "Mac Help" else { return [] }
        let heading = terms(best.title)
        return actions.filter { action in
            let labels = terms(action.label)
            return !labels.isEmpty && labels.allSatisfy(heading.contains)
        }
    }

    /// How one spoken order for a named app should run. The choice is made locally
    /// from fixed actions. A request that says more than one known action goes to
    /// the reviewed screen route, so no clause is ever dropped.
    enum Order: Equatable { case launch, action(String), screen }
    static func order(_ actions: [AppNavigation], request: String, appNames: [String] = []) -> Order {
        let plain = request.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator:" ")
        if plain.isEmpty || ["open","open it","launch","launch it","start","start it","show","show it","bring it up","activate"].contains(plain) { return .launch }
        let exact = actions.filter { plain == $0.label.lowercased() || plain == $0.id.replacingOccurrences(of:"-",with:" ") }
        if exact.count == 1 { return .action(exact[0].id) }
        // "Open Teams" names the app, not its Search Teams action. Words of the app's
        // own name are not part of the order, and a fixed action runs only when the
        // remaining words are exactly that action, never a one-word overlap.
        let filler = Set(["tab","mode","go","me","it","now"])
        func words(_ text: String) -> Set<String> { Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)) }
        let said = words(plain).subtracting(appNames.reduce(into:Set<String>()) { $0.formUnion(words($1)) })
        if said.subtracting(ignored).subtracting(filler).isEmpty { return said == words(plain) ? .screen : .launch }
        // Small words are dropped from the request only when the action itself does
        // not use them, so "zoom" alone is never read as "zoom in".
        let matching = actions.filter { action in
            [action.label, action.id.replacingOccurrences(of:"-",with:" ")].contains { name in
                let target = words(name)
                return !target.subtracting(filler).isEmpty &&
                    said.subtracting(ignored.subtracting(target)).subtracting(filler) == target.subtracting(filler)
            }
        }
        return matching.count == 1 ? .action(matching[0].id) : .screen
    }

    /// One installed app for a spoken name. Exact names win. A partial name must be unique.
    static func named(_ apps: [InstalledApp], _ name: String) -> (app: InstalledApp?, choices: [String]) {
        let query = name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !query.isEmpty else { return (nil,[]) }
        let ranked = apps.map { ($0,$0.rank(query)) }
        for level in [5,4,3] {
            let hits = ranked.filter { $0.1 == level }.map(\.0)
            if hits.count == 1 { return (hits[0],[]) }
            if hits.count > 1 { return (nil,hits.prefix(5).map(\.name)) }
        }
        return (nil,[])
    }

    static func find(_ app: InstalledApp, query: String) -> [HelpTopic] {
        let tokens = terms(query)
        guard !tokens.isEmpty else { return [] }
        var hits = [(Int,HelpTopic)]()
        func add(_ title: String, _ text: String, _ source: String, boost: Int = 0) {
            let content = String(text.prefix(50000))
            let heading = tokens.filter { title.localizedStandardContains($0) }.count
            let matches = tokens.filter { content.localizedStandardContains($0) }
            guard heading + matches.count > 0 else { return }
            let lines = content.split(whereSeparator:\.isNewline).map(String.init)
            func relevant(_ line: String) -> Bool { matches.contains { line.localizedStandardContains($0) } }
            let start = lines.firstIndex { line in relevant(line) && (line.contains(">") || line.contains("Choose ") || line.contains("Press ")) }
                ?? lines.firstIndex(where:relevant) ?? 0
            let joined = lines.dropFirst(start).filter { $0 != title }.prefix(3).joined(separator:" ")
            let excerpt = joined.count > 340 ? String(joined.prefix(337)) + "…" : joined
            let score = heading * 4 + matches.count + boost
            hits.append((score, HelpTopic(title:title,detail:excerpt,source:source)))
        }
        if let guide = app.guide {
            for step in guide.steps { add(app.name,step,"Quick guide") }
        }
        if let notes = LunaGuide.saved(app) { add(app.name,notes,"AI suggestion") }
        for item in indexedHelp(app) {
            let attributes = item.attributeSet
            guard let label = attributes.displayName ?? attributes.title, !label.isEmpty else { continue }
            add(String(label.prefix(160)),attributes.textContent ?? attributes.contentDescription ?? "", "Mac Help",boost:1)
        }
        return hits.sorted { $0.0 > $1.0 }.prefix(5).map { $0.1 }
    }

    // Read only the installed Apple app's specific Help book. Some macOS releases
    // do not cache a book; in that case the local guide and native Help still work.
    static func indexedHelp(_ app: InstalledApp) -> [CSSearchableItem] {
        guard MacAppGuides.entries[app.id] != nil, InstalledLibrary.trusted(app),
              let book = Bundle(url:app.url)?.object(forInfoDictionaryKey:"CFBundleHelpBookName") as? String,
              book.hasPrefix("com.apple."), InstalledLibrary.validID(book) else { return [] }
        let fm = FileManager.default
        let root = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/com.apple.helpd/Generated")
        guard root.resolvingSymlinksInPath().path == root.path,
              let dirs = try? fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil) else { return [] }
        let choices = dirs.filter { $0.lastPathComponent.hasPrefix(book + "*") && $0.resolvingSymlinksInPath().path == $0.path }
        guard let dir = choices.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending }).first,
              let files = try? fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil) else { return [] }
        let locale = Locale.current.identifier
        let indexes = files.filter { $0.pathExtension == "cshelpindex" }
        guard let path = indexes.first(where: { $0.deletingPathExtension().lastPathComponent == locale }) ?? indexes.first(where: { $0.lastPathComponent.hasPrefix("en") }) ?? indexes.first,
              path.resolvingSymlinksInPath().path == path.path,
              let info = try? path.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey]), info.isRegularFile == true,
              let size = info.fileSize, (1...4_194_304).contains(size),
              let bytes = try? Data(contentsOf:path), bytes.count == size else { return [] }
        let limit = 12 * 1024 * 1024
        var out = Data(count:limit)
        let written = out.withUnsafeMutableBytes { dst in bytes.withUnsafeBytes { src in
            compression_decode_buffer(dst.bindMemory(to:UInt8.self).baseAddress!,limit,src.bindMemory(to:UInt8.self).baseAddress!,size,nil,COMPRESSION_LZFSE)
        }}
        guard written > 0, written < limit else { return [] }
        out.count = written
        let types: [AnyClass] = [NSDictionary.self,NSArray.self,NSString.self,NSNumber.self,NSData.self,CSSearchableItem.self,CSSearchableItemAttributeSet.self]
        guard let root = try? NSKeyedUnarchiver.unarchivedObject(ofClasses:types,from:out) as? [String:Any],
              let items = root["CS_INDEXABLE_ITEMS"] as? [CSSearchableItem] else { return [] }
        return Array(items.prefix(1000))
    }
}

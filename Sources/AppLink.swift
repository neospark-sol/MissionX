import Foundation

/// An app that has links of its own to places inside it.
struct AppLinkApp: Equatable {
    let id: String
    /// The product's full name, and the short name people say.
    let name: String
    let short: String
    /// How a request may name it, in lower case.
    let aliases: [String]
    /// The bundle identifiers of the Mac app that takes the app's own scheme. Empty
    /// when every link of this app is a web address.
    let bundles: [String]

    static let all: [AppLinkApp] = [
        .init(id: "teams", name: "Microsoft Teams", short: "Teams", aliases: ["microsoft teams", "ms teams", "teams"],
              bundles: ["com.microsoft.teams2", "com.microsoft.teams"]),
        .init(id: "slack", name: "Slack", short: "Slack", aliases: ["slack"], bundles: ["com.tinyspeck.slackmacgap"]),
        .init(id: "sharepoint", name: "SharePoint", short: "SharePoint", aliases: ["share point", "sharepoint"], bundles: []),
        .init(id: "onedrive", name: "OneDrive", short: "OneDrive", aliases: ["one drive", "onedrive"], bundles: [])
    ]
    static func find(_ id: String) -> AppLinkApp? { all.first { $0.id == id } }
}

/// One kind of link to a place inside an app. The scheme, the host and the fixed parts
/// of the path are written here. Only the named gaps change, and each gap takes one
/// checked, encoded value. Every pattern was read from the vendor's own documentation
/// (27 Dec 2026): Microsoft Learn for Teams, SharePoint and OneDrive, docs.slack.dev
/// for Slack. A link that does more than go to a place (start a call, open a form,
/// fill in a message, share a file) has no pattern here on purpose.
struct AppLinkPattern {
    /// What may fill a gap.
    enum Gap: Equatable {
        /// A GUID: 8-4-4-4-12 hexadecimal digits.
        case guid
        /// A Teams conversation ID: "19:", letters, digits, "_", "-" and ".", then "@" and a domain.
        case thread
        /// Digits only.
        case digits
        /// A Slack ID: one of these capital letters, then capital letters and digits.
        case slack(String)
        /// A Slack message: "p" and digits.
        case message
        /// A Slack thread time: digits, a full stop, digits.
        case stamp
        /// One label of a host name: letters, digits and hyphens.
        case label
        /// A name shown to the person, kept as one path part or one query value.
        case text
        /// One or more plain path parts of a SharePoint address. A part that starts with
        /// "_" is a system page ("_layouts", "_api") and is refused, except this one view at
        /// the end. A page that is a form to fill in is refused too.
        case pages(view: String?)
        /// A plain path from the top of the host, as SharePoint writes the folder on show.
        case folder
        /// One of a few fixed values.
        case one([String])
    }

    let id: String
    let app: String
    /// What the place is called: "channel", "site".
    let noun: String
    /// The gap that makes it a deeper place, and what that is called. A path gap counts
    /// when it has more than one part, any other gap when it is filled.
    let deep: (gap: String, noun: String)?
    /// The web address, when the place has one.
    let web: String?
    /// The address in the app's own scheme, when the app has one for this place.
    let native: String?
    let gaps: [String: Gap]
    /// A gap that must lie inside the place itself, and where that place starts: fixed
    /// words and the names of gaps in braces (a path gap gives its first part).
    var rooted: (gap: String, under: [String])? = nil
    /// A gap that names one item, and the only page it belongs to: the page that shows a list item.
    var item: (gap: String, page: String, in: String)? = nil

    private static let teamsHost = "https://teams.microsoft.com", teamsScheme = "msteams:"
    private static func teams(_ id: String, _ noun: String, _ path: String, _ gaps: [String: Gap]) -> AppLinkPattern {
        .init(id: "teams." + id, app: "teams", noun: noun, deep: nil, web: teamsHost + path, native: teamsScheme + path, gaps: gaps)
    }

    /// In a template, `{name}` is a gap that must be filled, `{name~}` one that may be
    /// left out, and `{name+}` the rest of the path, one part or more.
    static let table: [AppLinkPattern] = [
        teams("channel", "channel", "/l/channel/{channel}/{label}?groupId={group}&tenantId={tenant}&ngc={private~}&allowXTenantAccess={shared~}",
              ["channel": .thread, "label": .text, "group": .guid, "tenant": .guid, "private": .one(["true"]), "shared": .one(["true"])]),
        teams("team", "team", "/l/team/{channel}/conversations?groupId={group}&tenantId={tenant}",
              ["channel": .thread, "group": .guid, "tenant": .guid]),
        teams("chat", "chat", "/l/chat/{chat}/conversations", ["chat": .thread]),
        teams("message", "message", "/l/message/{thread}/{message}?tenantId={tenant~}&groupId={group~}&parentMessageId={parent~}&teamName={team~}&channelName={label~}&createdTime={created~}&context={chat~}",
              ["thread": .thread, "message": .digits, "tenant": .guid, "group": .guid, "parent": .digits, "team": .text, "label": .text,
               "created": .digits, "chat": .one(["{\"contextType\":\"chat\"}"])]),
        .init(id: "slack.channel", app: "slack", noun: "channel", deep: nil,
              web: "https://slack.com/app_redirect?channel={channel}&team={team}", native: "slack://channel?team={team}&id={channel}",
              gaps: ["channel": .slack("CGD"), "team": .slack("TE")]),
        .init(id: "slack.person", app: "slack", noun: "direct message", deep: nil,
              web: nil, native: "slack://user?team={team}&id={user}", gaps: ["user": .slack("UW"), "team": .slack("TE")]),
        .init(id: "slack.archive", app: "slack", noun: "channel", deep: ("message", "message"),
              web: "https://{workspace}.slack.com/archives/{channel}/{message~}?thread_ts={thread~}&cid={cid~}", native: nil,
              gaps: ["workspace": .label, "channel": .slack("CGD"), "message": .message, "thread": .stamp, "cid": .slack("CGD")]),
        // OneDrive comes before SharePoint: its host is a SharePoint host with "-my" in it.
        // The "id" item is the folder on show in a copied address. It is kept only when it
        // is a plain path inside the same site or the same person's files. The "ID" item is
        // the number of a list item, kept only on the page that shows one item.
        .init(id: "onedrive.files", app: "onedrive", noun: "files", deep: ("path", "folder"),
              web: "https://{tenant}-my.sharepoint.com/personal/{path+}?id={folder~}&ID={item~}", native: nil,
              gaps: ["tenant": .label, "path": .pages(view: "_layouts/15/onedrive.aspx"), "folder": .folder, "item": .digits],
              rooted: ("folder", ["personal", "{path}"]), item: ("item", "dispform.aspx", "path")),
        .init(id: "sharepoint.site", app: "sharepoint", noun: "site", deep: ("path", "folder or page"),
              web: "https://{tenant}.sharepoint.com/{collection}/{path+}?id={folder~}&ID={item~}", native: nil,
              gaps: ["tenant": .label, "collection": .one(["sites", "teams"]), "path": .pages(view: nil), "folder": .folder, "item": .digits],
              rooted: ("folder", ["{collection}", "{path}"]), item: ("item", "dispform.aspx", "path"))
    ]
    static func find(_ id: String) -> AppLinkPattern? { table.first { $0.id == id } }

    /// What this place is called for these values: "channel", or "message" for a link to one.
    func noun(for values: [String: String]) -> String {
        if let item, values[item.gap] != nil { return "list item" }
        if let rooted, values[rooted.gap] != nil { return "folder" }
        guard let deep, let value = values[deep.gap] else { return noun }
        if case .pages(let view) = gaps[deep.gap] {
            var shown = value
            if let view, shown.lowercased().hasSuffix("/" + view) { shown.removeLast(view.count + 1) }
            return shown.contains("/") ? deep.noun : noun
        }
        return deep.noun
    }

    /// True when the item gap, if it is filled, is on the page that shows one item, with no folder beside it.
    func itemShown(_ values: [String: String]) -> Bool {
        guard let item, values[item.gap] != nil else { return true }
        if let rooted, values[rooted.gap] != nil { return false }
        return values[item.in]?.split(separator: "/").last?.lowercased() == item.page
    }

    /// True when the rooted gap, if it is filled, lies inside the place these values name.
    func contained(_ values: [String: String]) -> Bool {
        guard itemShown(values) else { return false }
        guard let rooted, let inner = values[rooted.gap] else { return true }
        var root = ""
        for part in rooted.under {
            if part.hasPrefix("{"), part.hasSuffix("}") {
                guard let first = values[String(part.dropFirst().dropLast())]?.split(separator: "/").first else { return false }
                root += "/" + first
            } else { root += "/" + part }
        }
        let lower = inner.lowercased(), top = root.lowercased()
        return lower == top || lower.hasPrefix(top + "/")
    }
}

/// The two things done with a link: reading one that was pasted, and writing one from
/// checked values. A link is never kept or opened as it was pasted. Only the values of
/// its named gaps are kept, and the address is written again from the pattern each time.
enum AppLink {
    /// The schemes besides `https` that a pattern may use. Nothing else is ever written.
    static let schemes: Set<String> = Set(AppLinkPattern.table.compactMap { $0.native.map { Shape($0).scheme } })

    enum Refusal: Error, Equatable {
        case shape, scheme, account, unknown
        var message: String {
            switch self {
            case .shape: return "That does not read as a link. Nothing was saved."
            case .scheme: return "MissionX saves https links, and the msteams: and slack: links it knows. Nothing was saved."
            case .account: return "MissionX does not save a link with a user name or a port number in it."
            case .unknown: return "That link is not a kind MissionX knows. It saves a Teams channel, team, chat or message, a Slack channel, direct message or message, a SharePoint site, folder or page, and OneDrive files or a folder. A link that starts a call, opens a form or fills in a message is never saved."
            }
        }
    }

    struct Reading: Equatable {
        let pattern: String
        let values: [String: String]
        /// The parts of the pasted link that were left out, by name.
        let dropped: [String]
    }

    // MARK: Templates

    struct Shape {
        enum Piece: Equatable {
            case fixed(String)
            case gap(String, optional: Bool, rest: Bool)
        }
        let scheme: String
        /// Nil when the link has no host ("msteams:/l/…"). Else the gap in front, if any, and the fixed rest.
        let host: (gap: String?, fixed: String)?
        let path: [Piece]
        let query: [(name: String, gap: String, optional: Bool)]

        init(_ template: String) {
            let colon = template.firstIndex(of: ":") ?? template.endIndex
            scheme = String(template[..<colon])
            var rest = colon == template.endIndex ? Substring() : template[template.index(after: colon)...]
            var items = Substring()
            if let mark = rest.firstIndex(of: "?") {
                items = rest[rest.index(after: mark)...]
                rest = rest[..<mark]
            }
            if rest.hasPrefix("//") {
                rest = rest.dropFirst(2)
                let slash = rest.firstIndex(of: "/") ?? rest.endIndex
                let named = rest[..<slash]
                if named.hasPrefix("{"), let close = named.firstIndex(of: "}") {
                    host = (String(named[named.index(after: named.startIndex)..<close]), String(named[named.index(after: close)...]))
                } else { host = (nil, String(named)) }
                rest = rest[slash...]
            } else { host = nil }
            func gap(_ text: Substring) -> (name: String, optional: Bool, rest: Bool)? {
                guard text.hasPrefix("{"), text.hasSuffix("}") else { return nil }
                var name = text.dropFirst().dropLast()
                let optional = name.hasSuffix("~"), more = name.hasSuffix("+")
                if optional || more { name = name.dropLast() }
                return (String(name), optional, more)
            }
            path = rest.split(separator: "/").map { part in
                gap(part).map { Piece.gap($0.name, optional: $0.optional, rest: $0.rest) } ?? .fixed(String(part))
            }
            query = items.split(separator: "&").compactMap { item in
                let pair = item.split(separator: "=", maxSplits: 1)
                guard pair.count == 2, let found = gap(pair[1]) else { return nil }
                return (String(pair[0]), found.name, found.optional)
            }
        }
    }

    // MARK: Checking one value

    private static let hex = CharacterSet(charactersIn: "0123456789abcdefABCDEF")
    private static let digits = CharacterSet(charactersIn: "0123456789")
    private static let capitals = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
    private static let letters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
    private static let unreserved = letters.union(CharacterSet(charactersIn: "-._~"))

    /// SharePoint pages that are a form to fill in, not a place to go to.
    private static let forms: Set<String> = ["newform.aspx", "editform.aspx"]

    private static func only(_ text: Substring, _ allowed: CharacterSet) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy(allowed.contains)
    }
    private static func plain(_ text: String) -> Bool {
        (1...120).contains(text.utf8.count) && text != "." && text != ".." && !text.contains("/") && !text.contains("\\") &&
            !text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ||
                $0.properties.generalCategory == .format }
    }

    /// The value as it is kept, or nil when it is not what the gap takes.
    static func checked(_ value: String, _ gap: AppLinkPattern.Gap) -> String? {
        switch gap {
        case .guid:
            let groups = value.split(separator: "-", omittingEmptySubsequences: false)
            guard groups.map(\.count) == [8, 4, 4, 4, 12], groups.allSatisfy({ only($0, hex) }) else { return nil }
            return value.lowercased()
        case .thread:
            guard value.hasPrefix("19:"), value.utf8.count <= 200 else { return nil }
            let sides = value.dropFirst(3).split(separator: "@", omittingEmptySubsequences: false)
            guard sides.count == 2, only(sides[0], letters.union(CharacterSet(charactersIn: "_-."))),
                  only(sides[1], letters.union(CharacterSet(charactersIn: "."))), !sides[1].hasPrefix("."), !sides[1].hasSuffix(".") else { return nil }
            return value
        case .digits:
            return (1...24).contains(value.count) && only(Substring(value), digits) ? value : nil
        case .slack(let first):
            guard (3...24).contains(value.count), let lead = value.first, first.contains(lead), only(Substring(value), capitals) else { return nil }
            return value
        case .message:
            guard value.hasPrefix("p"), (10...24).contains(value.count - 1), only(value.dropFirst(), digits) else { return nil }
            return value
        case .stamp:
            let sides = value.split(separator: ".", omittingEmptySubsequences: false)
            guard sides.count == 2, value.count <= 40, sides.allSatisfy({ only($0, digits) }) else { return nil }
            return value
        case .label:
            let lower = value.lowercased()
            guard (1...63).contains(lower.count), !lower.hasPrefix("-"), !lower.hasSuffix("-"), !lower.hasPrefix("xn--"),
                  only(Substring(lower), CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")) else { return nil }
            return lower
        case .text:
            return plain(value) ? value : nil
        case .pages(let view):
            var parts = value.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            guard (1...12).contains(parts.count), value.utf8.count <= 400, parts.allSatisfy(plain) else { return nil }
            if let view, value.lowercased().hasSuffix("/" + view) { parts.removeLast(view.split(separator: "/").count) }
            guard let last = parts.last?.lowercased(), !parts.contains(where: { $0.hasPrefix("_") }), !forms.contains(last) else { return nil }
            return value
        case .folder:
            guard value.hasPrefix("/"), value.utf8.count <= 400 else { return nil }
            let parts = value.dropFirst().split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            guard (2...14).contains(parts.count), parts.allSatisfy(plain), !parts.contains(where: { $0.hasPrefix("_") }) else { return nil }
            return value
        case .one(let choices):
            return choices.first { $0.lowercased() == value.lowercased() }
        }
    }

    // MARK: Writing an address

    private static func encode(_ value: String) -> String? { value.addingPercentEncoding(withAllowedCharacters: unreserved) }

    /// The address for these values in this template, or nil when a value is missing or
    /// fails its check. The finished address is read back and must have the same scheme,
    /// host, path and query that were written, with no account, port or fragment.
    static func write(_ template: String, _ values: [String: String], gaps: [String: AppLinkPattern.Gap]) -> URL? {
        let shape = Shape(template)
        func value(_ name: String) -> String? { values[name].flatMap { found in gaps[name].flatMap { checked(found, $0) } } }
        var host: String?
        if let named = shape.host {
            if let gap = named.gap {
                guard gaps[gap] == .label, let label = value(gap) else { return nil }
                host = label + named.fixed
            } else { host = named.fixed }
        }
        var parts = [String]()
        for piece in shape.path {
            switch piece {
            case .fixed(let text): parts.append(text)
            case .gap(let name, let optional, let rest):
                if values[name] == nil, optional { continue }
                guard let found = value(name) else { return nil }
                let pieces = rest ? found.split(separator: "/").map(String.init) : [found]
                for piece in pieces {
                    guard let encoded = encode(piece) else { return nil }
                    parts.append(encoded)
                }
            }
        }
        var items = [String]()
        for item in shape.query {
            if values[item.gap] == nil, item.optional { continue }
            guard let found = value(item.gap), let encoded = encode(found) else { return nil }
            items.append(item.name + "=" + encoded)
        }
        let path = parts.isEmpty ? "" : "/" + parts.joined(separator: "/")
        let query = items.isEmpty ? nil : items.joined(separator: "&")
        let text = shape.scheme + ":" + (host.map { "//" + $0 } ?? "") + path + (query.map { "?" + $0 } ?? "")
        guard text.utf8.count <= 2000, let read = URLComponents(string: text), read.scheme == shape.scheme, read.host == host,
              read.user == nil, read.password == nil, read.port == nil, read.fragment == nil,
              read.percentEncodedPath == path, read.percentEncodedQuery == query, let url = read.url,
              url.absoluteString == text else { return nil }
        return url
    }

    // MARK: Reading a pasted link

    private struct Parts {
        let scheme: String
        let host: String?
        let path: [String]
        let query: [(name: String, value: String)]
        let fragment: Bool
    }

    private static func parts(_ text: String) -> Result<Parts, Refusal> {
        guard (8...2000).contains(text.utf8.count),
              text.unicodeScalars.allSatisfy({ $0.isASCII && $0.value > 32 && $0.value != 127 }), !text.contains("\\"),
              let colon = text.firstIndex(of: ":"), colon != text.startIndex else { return .failure(.shape) }
        let scheme = text[..<colon].lowercased()
        guard only(Substring(scheme), letters.union(CharacterSet(charactersIn: "+-."))) else { return .failure(.shape) }
        guard scheme == "https" || schemes.contains(scheme) else { return .failure(.scheme) }
        guard let read = URLComponents(string: text) else { return .failure(.shape) }
        var host = read.host?.lowercased()
        if host?.isEmpty == true { host = nil }
        // The part between "//" and the path is read here as well, and must be the host and
        // nothing more. So an account, a port or anything else in front of the path is refused.
        let after = text[text.index(after: colon)...]
        if after.hasPrefix("//") {
            let named = after.dropFirst(2).prefix { !"/?#".contains($0) }
            guard !named.contains("@"), !named.contains(":") else { return .failure(.account) }
            guard named.lowercased() == host else { return .failure(.shape) }
        } else if host != nil { return .failure(.shape) }
        guard read.user == nil, read.password == nil, read.port == nil else { return .failure(.account) }
        if let host, !only(Substring(host), CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-.")) { return .failure(.shape) }
        var path = [String]()
        var encoded = read.percentEncodedPath
        if encoded.hasSuffix("/") { encoded.removeLast() }
        if encoded.hasPrefix("/") { encoded.removeFirst() }
        if !encoded.isEmpty {
            for part in encoded.split(separator: "/", omittingEmptySubsequences: false) {
                guard let plainPart = part.removingPercentEncoding, plain(plainPart) else { return .failure(.shape) }
                path.append(plainPart)
            }
        }
        var query = [(name: String, value: String)]()
        for item in read.percentEncodedQueryItems ?? [] {
            guard let name = item.name.removingPercentEncoding, let value = (item.value ?? "").removingPercentEncoding else { return .failure(.shape) }
            query.append((name, value))
        }
        return .success(Parts(scheme: scheme, host: host, path: path, query: query, fragment: read.fragment != nil))
    }

    /// The values of one template's gaps in these parts, or nil when the parts do not fit it.
    private static func fit(_ parts: Parts, _ template: String, gaps: [String: AppLinkPattern.Gap]) -> (values: [String: String], dropped: [String])? {
        let shape = Shape(template)
        guard parts.scheme == shape.scheme else { return nil }
        var values = [String: String]()
        func take(_ name: String, _ written: String) -> Bool {
            guard let gap = gaps[name], let kept = checked(written, gap) else { return false }
            values[name] = kept
            return true
        }
        if let named = shape.host {
            guard let host = parts.host else { return nil }
            if let gap = named.gap {
                guard host.hasSuffix(named.fixed), host.count > named.fixed.count,
                      take(gap, String(host.dropLast(named.fixed.count))) else { return nil }
            } else if host != named.fixed { return nil }
        } else if parts.host != nil { return nil }
        var index = 0
        for piece in shape.path {
            switch piece {
            case .fixed(let text):
                guard index < parts.path.count, parts.path[index].lowercased() == text.lowercased() else { return nil }
                index += 1
            case .gap(let name, let optional, let rest):
                if rest {
                    guard index < parts.path.count, take(name, parts.path[index...].joined(separator: "/")) else { return nil }
                    index = parts.path.count
                } else if index < parts.path.count {
                    guard take(name, parts.path[index]) else { return nil }
                    index += 1
                } else if !optional { return nil }
            }
        }
        guard index == parts.path.count else { return nil }
        var dropped = [String]()
        let wanted = Set(shape.query.map(\.name))
        for item in shape.query {
            // A name given twice could mean two things to the app that receives it, and so
            // could two names that differ only by capitals ("id" and "ID").
            guard parts.query.filter({ $0.name.lowercased() == item.name.lowercased() }).count <= 1 else { return nil }
            if let only = parts.query.first(where: { $0.name == item.name }) {
                if !take(item.gap, only.value) {
                    guard item.optional else { return nil }
                    dropped.append(item.name)
                }
            } else if !item.optional { return nil }
        }
        for item in parts.query where !wanted.contains(item.name) && !dropped.contains(item.name) { dropped.append(item.name) }
        if parts.fragment { dropped.append("#") }
        return (values, dropped)
    }

    /// Reads a pasted link against every pattern. Only the gaps' values come out of it.
    static func read(_ pasted: String) -> Result<Reading, Refusal> {
        let text = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        switch parts(text) {
        case .failure(let refusal): return .failure(refusal)
        case .success(let parts):
            for pattern in AppLinkPattern.table {
                for template in [pattern.web, pattern.native].compactMap({ $0 }) {
                    guard var found = fit(parts, template, gaps: pattern.gaps) else { continue }
                    // An item number on any other page is left out, like any other extra item.
                    if let item = pattern.item, !pattern.itemShown(found.values) {
                        found.values[item.gap] = nil
                        found.dropped.insert(Shape(template).query.first { $0.gap == item.gap }?.name ?? item.gap, at: 0)
                    }
                    // A folder that is not inside the place itself is left out, like any other extra item.
                    if let rooted = pattern.rooted, !pattern.contained(found.values) {
                        found.values[rooted.gap] = nil
                        found.dropped.insert(Shape(template).query.first { $0.gap == rooted.gap }?.name ?? rooted.gap, at: 0)
                    }
                    // What was read must also write, so a saved place always has an address.
                    guard [pattern.web, pattern.native].contains(where: { $0.flatMap { write($0, found.values, gaps: pattern.gaps) } != nil }) else { continue }
                    return .success(Reading(pattern: pattern.id, values: found.values, dropped: found.dropped))
                }
            }
            return .failure(.unknown)
        }
    }
}

/// A place inside an app that the person saved under a name of their own. It holds the
/// pattern and the checked values, never the link itself.
struct AppPlace: Codable, Equatable, Identifiable {
    let name: String
    let pattern: String
    let values: [String: String]

    var id: String { pattern + "|" + AppPlaces.key(name) }
    var entry: AppLinkPattern? { AppLinkPattern.find(pattern) }
    var app: AppLinkApp? { entry.flatMap { AppLinkApp.find($0.app) } }
    /// "Teams channel", "SharePoint site".
    var kind: String {
        guard let entry, let app else { return "place" }
        return app.short + " " + entry.noun(for: values)
    }
    /// The address written from the pattern: the app's own scheme, or the web address.
    func address(native: Bool) -> URL? {
        guard let entry, entry.contained(values), let template = native ? entry.native : entry.web else { return nil }
        return AppLink.write(template, values, gaps: entry.gaps)
    }
    /// True when the place has a name MissionX accepts and at least one address.
    var valid: Bool {
        guard let entry, AppPlaces.name(name) == name, values.keys.allSatisfy({ entry.gaps[$0] != nil }) else { return false }
        return address(native: false) != nil || address(native: true) != nil
    }
}

/// The saved places, as the request reader sees them. The app fills this from its file
/// when it starts. Tests and benchmarks leave it empty, so no request is read as a place.
enum AppPlaces {
    static let limit = 200
    private static let lock = NSLock()
    private static var saved = [AppPlace]()
    private static var index = [Keyed]()
    static var current: [AppPlace] {
        get { lock.lock(); defer { lock.unlock() }; return saved }
        set { let kept = clean(newValue), keys = keyed(kept); lock.lock(); saved = kept; index = keys; changes += 1; lock.unlock() }
    }
    private static var changes = 0
    /// Goes up each time the list is set, so a reading of a request can be kept until then.
    static var generation: Int { lock.lock(); defer { lock.unlock() }; return changes }

    /// A saved place with the keys a request is compared by, worked out once when the list changes.
    struct Keyed {
        let place: AppPlace
        let app: String
        let key: String
        let bare: String
    }
    static var indexed: [Keyed] { lock.lock(); defer { lock.unlock() }; return index }
    static func keyed(_ places: [AppPlace]) -> [Keyed] {
        places.compactMap { place in place.entry.map { Keyed(place: place, app: $0.app, key: key(place.name), bare: bare(place.name)) } }
    }
    /// What a kind word in a request may mean, in the words a place's own kind uses.
    private static let meanings: [String: [String]] = ["conversation": ["chat"], "thread": ["message"], "post": ["message"],
                                                       "dm": ["direct message"], "library": ["folder"], "files": ["files", "folder"],
                                                       "item": ["list item"]]
    /// True when a kind word said after the name fits this place: it is part of the saved name, or it is what the place is.
    static func agrees(_ entry: Keyed, with noun: String) -> Bool {
        if entry.key.hasSuffix(fold(noun)) { return true }
        guard let kind = entry.place.entry?.noun(for: entry.place.values) else { return false }
        return (meanings[noun] ?? [noun]).contains { kind.contains($0) }
    }

    /// Words that say what a place is. They may follow its name in a request.
    static let nouns: Set<String> = ["channel", "team", "chat", "conversation", "message", "thread", "post", "site", "page",
                                     "folder", "library", "files", "dm", "item"]
    /// The kind words at the end of a name, when more words come before them: "channel",
    /// or the two words "list item". Nil when the name does not end in one.
    static func kind(_ words: [String]) -> String? {
        if words.count > 2, words.suffix(2) == ["list", "item"] { return "list item" }
        guard words.count > 1, let last = words.last, nouns.contains(last) else { return nil }
        return last
    }

    /// A name as it is kept: single spaces, 1 to 60 characters, at least one letter or digit.
    static func name(_ written: String) -> String? {
        let name = written.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard (1...60).contains(name.count), name.utf8.count <= 240, !fold(name).isEmpty,
              !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ||
                  $0.properties.generalCategory == .format }) else { return nil }
        return name
    }

    /// Letters and digits only, in lower case.
    static func fold(_ value: String) -> String {
        String(value.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }
    private static func words(_ value: String) -> [String] {
        var words = value.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        while let first = words.first, ["the", "my", "our"].contains(first), words.count > 1 { words.removeFirst() }
        return words
    }
    /// What two names are compared by: without "the" or "my" in front, letters and digits only.
    static func key(_ name: String) -> String { fold(words(name).joined()) }
    /// The same without a last word that says what the place is ("Marketing channel").
    static func bare(_ name: String) -> String {
        var words = words(name)
        if let kind = kind(words) { words.removeLast(kind == "list item" ? 2 : 1) }
        return fold(words.joined())
    }

    /// Only places that pass every check, one per name and app, up to the limit.
    static func clean(_ places: [AppPlace]) -> [AppPlace] {
        var seen = Set<String>(), kept = [AppPlace]()
        for place in places where kept.count < limit {
            guard place.valid, let app = place.entry?.app, seen.insert(app + "|" + key(place.name)).inserted else { continue }
            kept.append(place)
        }
        return kept
    }

    /// The saved places in a file's bytes, or nil when the file is not a list of places.
    static func decode(_ data: Data) -> [AppPlace]? {
        guard data.count <= 1_000_000, let places = try? JSONDecoder().decode([AppPlace].self, from: data) else { return nil }
        return clean(places)
    }
    static func encode(_ places: [AppPlace]) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(clean(places))
    }

    enum Problem: Error, Equatable {
        case name, taken(String), full, link(AppLink.Refusal)
        var message: String {
            switch self {
            case .name: return "Give the place a name of 1 to 60 characters with a letter or a digit in it."
            case .taken(let app): return "You already have a place with that name in \(app). Choose another name."
            case .full: return "My Places is full. Remove a place first."
            case .link(let refusal): return refusal.message
            }
        }
    }

    /// The place a pasted link and a name make, checked against the places already saved.
    static func make(name written: String, link: String, among places: [AppPlace]) -> Result<AppPlace, Problem> {
        guard let name = name(written) else { return .failure(.name) }
        switch AppLink.read(link) {
        case .failure(let refusal): return .failure(.link(refusal))
        case .success(let reading):
            let place = AppPlace(name: name, pattern: reading.pattern, values: reading.values)
            guard place.valid, let app = place.app else { return .failure(.link(.unknown)) }
            guard places.count < limit else { return .failure(.full) }
            guard !places.contains(where: { $0.entry?.app == app.id && key($0.name) == key(name) }) else { return .failure(.taken(app.short)) }
            return .success(place)
        }
    }
}

/// The file that holds My Places: names, patterns and checked values, never a link.
enum PlaceFile {
    static let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(Bundle.main.bundleIdentifier ?? "org.missionx.MissionX", isDirectory: true)
        .appendingPathComponent("places.json")

    /// The saved places, and false when a file is there but could not be read. Such a
    /// file is kept as it is and never written over.
    static func load(from url: URL = url) -> (places: [AppPlace], readable: Bool) {
        guard let facts = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return ([], !FileManager.default.fileExists(atPath: url.path))
        }
        // Its kind and size are looked at first, so a huge or odd file is never read in.
        guard facts[.type] as? FileAttributeType == .typeRegular, let size = facts[.size] as? NSNumber, size.intValue <= 1_000_000,
              let data = try? Data(contentsOf: url), let places = AppPlaces.decode(data) else { return ([], false) }
        return (places, true)
    }

    static func save(_ places: [AppPlace], to url: URL = url) -> Bool {
        guard let data = AppPlaces.encode(places) else { return false }
        let folder = url.deletingLastPathComponent()
        let fresh = folder.appendingPathComponent("places.json." + UUID().uuidString + ".new")
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return false }
        // A new file of its own beside the list, readable by this account only, then moved
        // over the list in one step. Nothing that was already there is removed.
        let descriptor = open(fresh.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard descriptor >= 0 else { return false }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: data)
            try handle.close()
        } catch {
            unlink(fresh.path)
            return false
        }
        guard rename(fresh.path, url.path) == 0 else {
            unlink(fresh.path)
            return false
        }
        return true
    }
}

/// A request to go to a saved place: "open the Marketing channel in Teams". It is read
/// in plain code and exists only when the app is named and exactly one saved place of
/// that app has the name. Anything else is left to the rules that were there before.
struct AppPlaceRequest: Equatable {
    let place: AppPlace
    /// The name as it was written, when it is not exactly the saved name: a near spelling,
    /// or a kind word that is not what this place is ("the Marketing chat" for a channel).
    /// The panel then asks the person to check, and an app's own listed place comes first.
    let written: String?

    private static let openers: [[String]] = [
        ["open", "up"], ["open"], ["go", "to"], ["take", "me", "to"], ["bring", "up"], ["pull", "up"], ["show", "me"], ["show"],
        ["switch", "to"], ["jump", "to"], ["navigate", "to"]]
    private static let places = ["in", "on", "at", "inside", "within"]

    static func parse(_ input: String, places: [AppPlace]? = nil) -> AppPlaceRequest? {
        let saved = places.map(AppPlaces.keyed) ?? AppPlaces.indexed
        guard !saved.isEmpty else { return nil }
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...300).contains(trimmed.utf8.count),
              !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) ||
                  CharacterSet.newlines.contains($0) || $0.properties.generalCategory == .format }) else { return nil }
        var words = trimmed.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ",.!?")) }.filter { !$0.isEmpty }
        var lower = words.map { $0.lowercased() }
        func drop(first count: Int) { words.removeFirst(count); lower.removeFirst(count) }
        func drop(last count: Int) { words.removeLast(count); lower.removeLast(count) }
        if lower.first == "please" { drop(first: 1) }
        if lower.starts(with: ["can", "you"]) || lower.starts(with: ["could", "you"]) { drop(first: 2) }
        if lower.first == "please" { drop(first: 1) }
        if lower.last == "please" { drop(last: 1) }
        if lower.count > 2, lower.suffix(2) == ["for", "me"] { drop(last: 2) }

        /// The app these words name, and how many words its name took.
        func app(_ words: ArraySlice<String>) -> (AppLinkApp, Int)? {
            for app in AppLinkApp.all {
                for alias in app.aliases.map({ $0.split(separator: " ").map(String.init) }) where words.starts(with: alias) {
                    return (app, alias.count)
                }
            }
            return nil
        }
        var named: AppLinkApp?
        // "In Teams, open …" names the app first.
        if let first = lower.first, Self.places.contains(first), let (found, count) = app(lower.dropFirst()),
           openers.contains(where: { Array(lower.dropFirst(count + 1)).starts(with: $0) }) {
            named = found
            drop(first: count + 1)
        }
        guard let opener = openers.first(where: { lower.starts(with: $0) }) else { return nil }
        drop(first: opener.count)
        // "… in Teams" names the app last.
        if named == nil {
            for length in [2, 1] where lower.count > length + 1 && Self.places.contains(lower[lower.count - length - 1]) {
                guard let (found, count) = app(lower.suffix(length)), count == length else { continue }
                named = found
                drop(last: length + 1)
                break
            }
        }
        while let first = lower.first, ["the", "my", "our"].contains(first), lower.count > 1 { drop(first: 1) }
        // "My OneDrive Documents folder" names the app in front of the place.
        if named == nil, let (found, count) = app(lower[...]), lower.count > count {
            named = found
            drop(first: count)
        }
        guard let named, !words.isEmpty else { return nil }
        let said = words.joined(separator: " ")
        let full = AppPlaces.key(said), bare = AppPlaces.bare(said)
        guard !full.isEmpty else { return nil }
        let noun = AppPlaces.kind(lower)
        let own = saved.filter { $0.app == named.id }
        // The whole name first, then the name without the word that says what it is.
        var found = own.filter { $0.key == full }
        if found.isEmpty { found = own.filter { $0.bare == bare && !bare.isEmpty } }
        if found.count > 1, let noun {
            let kind = found.filter { AppPlaces.agrees($0, with: noun) }
            if kind.count == 1 { found = kind }
        }
        if found.count == 1 {
            // A kind word that does not fit the place is shown back to the person to check.
            let fits = noun.map { AppPlaces.agrees(found[0], with: $0) } ?? true
            return AppPlaceRequest(place: found[0].place, written: fits ? nil : said)
        }
        guard found.isEmpty, bare.count >= 5, bare.unicodeScalars.allSatisfy(\.isASCII) else { return nil }
        // A near spelling counts only when it points at exactly one saved place.
        let near = own.filter { entry in
            let target = entry.bare
            guard target.count >= 5, target.first == bare.first, target.unicodeScalars.allSatisfy(\.isASCII) else { return false }
            // One changed letter in a short word is usually another real word.
            if bare.count < 7, target.count == bare.count, zip(target, bare).filter({ $0 != $1 }).count == 1 { return false }
            let distance = WebSite.distance(target, bare)
            return distance >= 1 && distance <= (min(target.count, bare.count) >= 9 ? 2 : 1)
        }
        return near.count == 1 ? AppPlaceRequest(place: near[0].place, written: said) : nil
    }
}

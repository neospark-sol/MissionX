import Foundation

/// Plain-rule checks for "go to a place inside an app": reading a pasted link, writing
/// an address from a pattern, the saved places and the request. Nothing is opened and
/// no model is asked. The only file written is a scratch copy under build/.
@main struct AppLinkTests {
    static func main() {
        setbuf(stdout, nil)
        var checks = 0
        func check(_ condition: Bool, _ what: String, line: UInt = #line) {
            precondition(condition, "line \(line): \(what)")
            checks += 1
        }
        func read(_ link: String) -> AppLink.Reading? {
            if case .success(let reading) = AppLink.read(link) { return reading }
            return nil
        }
        func refusal(_ link: String) -> AppLink.Refusal? {
            if case .failure(let refusal) = AppLink.read(link) { return refusal }
            return nil
        }
        func place(_ name: String, _ link: String, among places: [AppPlace] = []) -> AppPlace? {
            if case .success(let place) = AppPlaces.make(name: name, link: link, among: places) { return place }
            return nil
        }
        func problem(_ name: String, _ link: String, among places: [AppPlace] = []) -> AppPlaces.Problem? {
            if case .failure(let problem) = AppPlaces.make(name: name, link: link, among: places) { return problem }
            return nil
        }
        func web(_ link: String) -> String? { place("x1", link)?.address(native: false)?.absoluteString }
        func native(_ link: String) -> String? { place("x1", link)?.address(native: true)?.absoluteString }

        let group = "11111111-2222-3333-4444-555555555555", tenant = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
        let channelLink = "https://teams.microsoft.com/l/channel/19%3A0123456789abcdef0123456789abcdef%40thread.tacv2/Marketing%20Team?groupId=\(group)&tenantId=\(tenant)"

        // Only the two app schemes in the table exist besides https.
        check(AppLink.schemes == ["msteams", "slack"], "the app schemes are msteams and slack, and nothing else")

        // Teams channel: the link from "Copy link" in Teams.
        if let reading = read(channelLink) {
            check(reading.pattern == "teams.channel", "a Teams channel link is read as one")
            check(reading.values == ["channel": "19:0123456789abcdef0123456789abcdef@thread.tacv2", "label": "Marketing Team",
                                     "group": group, "tenant": tenant.lowercased()], "only the named gaps are kept, decoded")
            check(reading.dropped.isEmpty, "nothing was left out of a plain channel link")
        } else { check(false, "a Teams channel link is read") }
        check(web(channelLink) == "https://teams.microsoft.com/l/channel/19%3A0123456789abcdef0123456789abcdef%40thread.tacv2/Marketing%20Team?groupId=\(group)&tenantId=\(tenant.lowercased())",
              "the web address is written again from the pattern")
        check(native(channelLink) == "msteams:/l/channel/19%3A0123456789abcdef0123456789abcdef%40thread.tacv2/Marketing%20Team?groupId=\(group)&tenantId=\(tenant.lowercased())",
              "the same place in the Teams scheme, with one slash and no host")
        check(read("msteams:/l/channel/19%3Aabc%40thread.tacv2/General?groupId=\(group)&tenantId=\(tenant)")?.pattern == "teams.channel",
              "a link already in the Teams scheme is read too")
        // Private and shared channels keep their two flags. Anything else in the query is left out.
        let flagged = channelLink + "&ngc=true&allowXTenantAccess=true&message=hello%20there&foo=bar"
        check(read(flagged)?.values["private"] == "true" && read(flagged)?.values["shared"] == "true", "the private and shared flags are kept")
        check(read(flagged)?.dropped == ["message", "foo"], "a message and an unknown item are left out, and named")
        check(web(flagged)?.contains("message") == false && web(flagged)?.hasSuffix("&ngc=true&allowXTenantAccess=true") == true, "the written address has the flags and no message")
        check(read(channelLink + "&ngc=false")?.values["private"] == nil && read(channelLink + "&ngc=false")?.dropped == ["ngc"], "a flag with another value is left out")
        check(read(channelLink + "#frag")?.dropped == ["#"], "a fragment is left out")

        // Team, chat and message.
        let team = "https://teams.microsoft.com/l/team/19%3Aabc_DEF-123%40thread.tacv2/conversations?groupId=\(group)&tenantId=\(tenant)"
        check(read(team)?.pattern == "teams.team" && native(team)?.hasPrefix("msteams:/l/team/19%3Aabc_DEF-123%40thread.tacv2/conversations?groupId=") == true, "a Teams team link")
        let chat = "https://teams.microsoft.com/l/chat/19:fedcba9876543210fedcba9876543210@thread.v2/conversations"
        check(read(chat)?.pattern == "teams.chat" && read(chat)?.values == ["chat": "19:fedcba9876543210fedcba9876543210@thread.v2"], "a Teams chat link as Microsoft prints it")
        check(web(chat) == "https://teams.microsoft.com/l/chat/19%3Afedcba9876543210fedcba9876543210%40thread.v2/conversations", "the chat ID is encoded when written")
        check(read(chat + "?context=%7B%22contextType%22%3A%22chat%22%7D")?.dropped == ["context"], "a chat link's context is left out")
        let message = "https://teams.microsoft.com/l/message/19:abc@thread.tacv2/1563480968434?tenantId=\(tenant)&groupId=\(group)&parentMessageId=1563480968434&teamName=Design%20Team&channelName=General&createdTime=1563480968434"
        check(read(message)?.pattern == "teams.message" && read(message)?.values["team"] == "Design Team" && read(message)?.dropped.isEmpty == true, "a Teams channel message link")
        check(web(message) == "https://teams.microsoft.com/l/message/19%3Aabc%40thread.tacv2/1563480968434?tenantId=\(tenant.lowercased())&groupId=\(group)&parentMessageId=1563480968434&teamName=Design%20Team&channelName=General&createdTime=1563480968434", "the message link is written in the pattern's order")
        let chatMessage = "https://teams.microsoft.com/l/message/19:a_b@unq.gbl.spaces/1563480968434?context=%7B%22contextType%22%3A%22chat%22%7D"
        check(web(chatMessage) == "https://teams.microsoft.com/l/message/19%3Aa_b%40unq.gbl.spaces/1563480968434?context=%7B%22contextType%22%3A%22chat%22%7D", "a chat message keeps its one fixed context value")
        check(read("https://teams.microsoft.com/l/message/19:a_b@unq.gbl.spaces/1563480968434?context=%7B%22contextType%22%3A%22channel%22%2C%22x%22%3A1%7D")?.values["chat"] == nil, "any other context is left out")

        // Teams links that do more than go to a place have no pattern.
        for link in ["https://teams.microsoft.com/l/call/0/0?users=a@example.com",
                     "https://teams.microsoft.com/l/call/0/0?users=a@example.com&withVideo=true",
                     "https://teams.microsoft.com/l/meeting/new?subject=Review&attendees=a@example.com",
                     "https://teams.microsoft.com/l/chat/0/0?users=a@example.com&message=hello",
                     "https://teams.microsoft.com/l/chat/0/0?users=a@example.com",
                     "https://teams.microsoft.com/l/app/\(group)?tenantId=\(tenant)",
                     "https://teams.microsoft.com/l/task/\(group)?url=https://example.com",
                     "https://teams.microsoft.com/l/entity/\(group)/tab?webUrl=https://example.com",
                     "https://teams.microsoft.com/l/meeting-share?deeplinkId=\(group)",
                     "msteams:/l/meeting-share?deeplinkId=\(group)", "msteams:/l/call/0/0?users=a@example.com",
                     "https://teams.microsoft.com/", "https://teams.microsoft.com/v2/"] {
            check(refusal(link) == .unknown, "no pattern for \(link)")
        }

        // A wrong scheme.
        for link in ["http://teams.microsoft.com/l/chat/19:abc@thread.v2/conversations", "file:///Users/me/secret.txt",
                     "javascript:alert(1)//x", "ftp://contoso.sharepoint.com/sites/Finance", "tel:+61400000000",
                     "sip:someone@example.com", "web+msteams:/l/chat/19:abc@thread.v2/conversations", "x-apple.systempreferences:com.apple.x",
                     "shortcuts://run-shortcut?name=x", "data:text/html,hello", "mailto:someone@example.com"] {
            check(refusal(link) == .scheme, "the scheme is refused: \(link)")
        }
        check(refusal("msteams:https://teams.microsoft.com/l/call/0/0") == .shape, "the form Microsoft warns against is not read")
        check(refusal("msteams://teams.microsoft.com/l/chat/19:abc@thread.v2/conversations") == .unknown, "the Teams scheme with a host is not a known form")
        check(refusal("slack://share-file?team=T12345&id=F12345") == .unknown, "the Slack share dialog has no pattern")
        check(refusal("slack://open") == .unknown && refusal("slack://app?team=T12345&id=A12345") == .unknown, "other Slack forms have no pattern")

        // A value that tries to change the host.
        for link in ["https://teams.microsoft.com@evil.example/l/chat/19:abc@thread.v2/conversations",
                     "https://user:pw@teams.microsoft.com/l/chat/19:abc@thread.v2/conversations",
                     "https://teams.microsoft.com:8443/l/chat/19:abc@thread.v2/conversations"] {
            check(refusal(link) == .account, "an account or a port is refused: \(link)")
        }
        for link in ["https://teams.microsoft.com.evil.example/l/chat/19:abc@thread.v2/conversations",
                     "https://evil.example/teams.microsoft.com/l/chat/19:abc@thread.v2/conversations",
                     "https://teams.microsoft.co/l/chat/19:abc@thread.v2/conversations",
                     "https://contoso.sharepoint.com.evil.example/sites/Finance",
                     "https://evil.example/sites/Finance", "https://sharepoint.com/sites/Finance",
                     "https://evil.com.sharepoint.com/sites/Finance", "https://a.b.sharepoint.com/sites/Finance",
                     "https://-contoso.sharepoint.com/sites/Finance", "https://xn--contoso.sharepoint.com/sites/Finance",
                     "https://evil.example-my.sharepoint.com/personal/me_contoso_com",
                     "https://evil.example/archives/C12345678", "https://a.b.slack.com/archives/C12345678",
                     "https://slack.com.evil.example/app_redirect?channel=C12345678&team=T12345678",
                     "slack://evil.example/channel?team=T12345678&id=C12345678"] {
            check(read(link) == nil && refusal(link) != .account, "another host is refused: \(link)")
        }
        check(refusal("https://teams.microsoft.com\\@evil.example/l/chat/19:abc@thread.v2/conversations") == .shape, "a backslash is refused")
        check(refusal("https://teams.microsoft.com/l/chat/19:abc@thread.v2/conversations and more") == .shape, "a link with spaces in it is refused")
        check(refusal("https://contoso.sharepoint.com/sites/Fin\u{00E9}ance") == .shape, "a link that is not plain ASCII is refused")
        check(refusal("teams") == .shape && refusal("") == .shape && refusal(String(repeating: "a", count: 2100)) == .shape, "words, nothing and a very long text are not links")

        // A value that tries to change the path.
        for link in ["https://teams.microsoft.com/l/chat/..%2F..%2Fcall%2F0%2F0/conversations",
                     "https://teams.microsoft.com/l/chat/19:abc@thread.v2%2F..%2F..%2Fcall/conversations",
                     "https://teams.microsoft.com/l/channel/19:abc@thread.tacv2/../../call/0/0?groupId=\(group)&tenantId=\(tenant)",
                     "https://teams.microsoft.com/l/channel/19:abc@thread.tacv2/a%2Fb?groupId=\(group)&tenantId=\(tenant)",
                     "https://contoso.sharepoint.com/sites/Finance/..%2F..%2F_api/web",
                     "https://contoso.sharepoint.com/sites/Finance/%2E%2E/%2E%2E/x",
                     "https://contoso.sharepoint.com/sites/Finance//Shared%20Documents",
                     "https://contoso.sharepoint.com/sites/Finance/a%00b", "https://contoso.sharepoint.com/sites/Finance/a%0Ab",
                     "https://contoso.sharepoint.com/sites/Finance/a%5Cb"] {
            check(refusal(link) == .shape, "a path that climbs or hides a slash is refused: \(link)")
        }
        check(refusal("https://teams.microsoft.com/l/chat/20:abc@thread.v2/conversations") == .unknown, "a chat ID must start with 19:")
        check(refusal("https://teams.microsoft.com/l/chat/19:abc@thread.v2@evil/conversations") == .unknown, "a chat ID has one @")
        check(refusal("https://teams.microsoft.com/l/chat/19:a%3Fb@thread.v2/conversations") == .unknown, "a chat ID has no ? in it")
        check(refusal("https://teams.microsoft.com/l/channel/19:abc@thread.tacv2/General?groupId=not-a-guid&tenantId=\(tenant)") == .unknown, "a group must be a GUID")
        check(refusal("https://teams.microsoft.com/l/channel/19:abc@thread.tacv2/General?groupId=\(group)") == .unknown, "a channel needs its tenant")
        check(refusal("https://teams.microsoft.com/l/channel/19:abc@thread.tacv2/General?groupId=\(group)&groupId=\(group)&tenantId=\(tenant)") == .unknown, "an item given twice is refused")
        check(refusal("https://teams.microsoft.com/l/chat/19:abc@thread.v2/conversations/extra") == .unknown, "extra path parts do not fit")

        // A value is always encoded as one value when the address is written.
        let odd = AppPlace(name: "Odd", pattern: "teams.channel", values: ["channel": "19:abc@thread.tacv2", "label": "R&D?x=1#y é",
                                                                           "group": group, "tenant": group])
        check(odd.address(native: false)?.absoluteString == "https://teams.microsoft.com/l/channel/19%3Aabc%40thread.tacv2/R%26D%3Fx%3D1%23y%20%C3%A9?groupId=\(group)&tenantId=\(group)",
              "a name with &, ?, = and # stays one path part")
        // Values from a file that was edited by hand are checked again before anything is written.
        func broken(_ pattern: String, _ values: [String: String]) -> Bool {
            let place = AppPlace(name: "Edited", pattern: pattern, values: values)
            return !place.valid && place.address(native: false) == nil && place.address(native: true) == nil
        }
        check(broken("teams.chat", ["chat": "0/0?users=a@example.com"]), "an edited chat ID with a path in it writes nothing")
        check(broken("teams.chat", ["chat": "19:abc@thread.v2/../../call"]), "an edited chat ID that climbs writes nothing")
        check(broken("teams.channel", ["channel": "19:abc@thread.tacv2", "label": "a/b", "group": group, "tenant": group]), "an edited name with a slash writes nothing")
        check(broken("teams.channel", ["channel": "19:abc@thread.tacv2", "label": "..", "group": group, "tenant": group]), "an edited name of two dots writes nothing")
        check(broken("sharepoint.site", ["tenant": "evil.example/x", "collection": "sites", "path": "Finance"]), "an edited tenant with a host in it writes nothing")
        check(broken("sharepoint.site", ["tenant": "contoso", "collection": "_api", "path": "web"]), "an edited collection writes nothing")
        check(broken("sharepoint.site", ["tenant": "contoso", "collection": "sites", "path": "Finance/../../_api"]), "an edited path that climbs writes nothing")
        check(broken("sharepoint.site", ["tenant": "contoso", "collection": "sites", "path": "Finance/_layouts/15/SignOut.aspx"]), "an edited path to a system page writes nothing")
        check(broken("sharepoint.site", ["tenant": "contoso", "collection": "sites", "path": "Finance", "folder": "/sites/Other/Docs"]), "an edited folder outside the site writes nothing")
        check(broken("onedrive.files", ["tenant": "contoso", "path": "me_contoso_com", "folder": "/personal/other_contoso_com/Documents"]), "an edited folder of another person writes nothing")
        check(!AppPlace(name: "Edited", pattern: "sharepoint.site", values: ["tenant": "contoso", "collection": "sites", "path": "Finance", "extra": "x"]).valid, "a value the pattern does not name is refused")
        check(broken("slack.channel", ["channel": "C123&team=T999", "team": "T12345678"]), "an edited Slack ID with an item in it writes nothing")
        check(broken("nothing.here", ["a": "b"]), "an unknown pattern writes nothing")

        // Slack.
        let slack = "slack://channel?team=T12345678&id=C123ABC456"
        check(read(slack)?.pattern == "slack.channel" && read(slack)?.values == ["team": "T12345678", "channel": "C123ABC456"], "a Slack channel link in its own scheme")
        check(native(slack) == slack && web(slack) == "https://slack.com/app_redirect?channel=C123ABC456&team=T12345678", "a Slack channel has an app address and a web address")
        check(read("https://slack.com/app_redirect?channel=C123ABC456&team=T12345678")?.pattern == "slack.channel", "the Slack web link is the same place")
        check(refusal("https://slack.com/app_redirect?channel=general&team=T12345678") == .unknown, "a channel name is not an ID")
        check(refusal("https://slack.com/app_redirect?app=A123ABC456") == .unknown, "an app link has no pattern")
        check(refusal("slack://channel?team=T12345678&id=c123abc456") == .unknown && refusal("slack://channel?team=X12345678&id=C123ABC456") == .unknown, "a Slack ID has its own letter and capitals")
        let person = "slack://user?team=T12345678&id=U12345678"
        check(read(person)?.pattern == "slack.person" && native(person) == person && web(person) == nil, "a Slack direct message opens only in Slack")
        let archive = "https://ghostbusters.slack.com/archives/C1H9RESGA/p135854651500008"
        check(read(archive)?.pattern == "slack.archive" && web(archive) == archive && native(archive) == nil, "a copied Slack message link, as Slack prints it")
        check(place("x1", archive)?.kind == "Slack message" && place("x1", "https://ghostbusters.slack.com/archives/C1H9RESGA")?.kind == "Slack channel", "a message link and a channel link are named apart")
        let thread = "https://ghostbusters.slack.com/archives/C1H9RESGL/p135854651700023?thread_ts=1358546515.000008&cid=C1H9RESGL"
        check(web(thread) == thread, "a thread link keeps its two items")
        check(read(archive + "?thread_ts=abc")?.dropped == ["thread_ts"], "a thread time that is not a number is left out")

        // SharePoint and OneDrive.
        check(web("https://contoso.sharepoint.com/sites/Finance") == "https://contoso.sharepoint.com/sites/Finance", "a SharePoint site")
        check(web("https://Contoso.SharePoint.com/Sites/Finance/") == "https://contoso.sharepoint.com/sites/Finance", "host and collection are written in lower case")
        check(web("https://contoso.sharepoint.com/teams/ProjectX") == "https://contoso.sharepoint.com/teams/ProjectX", "a site under /teams")
        let folder = "https://contoso.sharepoint.com/sites/Finance/Shared%20Documents/Budget%202027"
        check(web(folder) == folder && place("x1", folder)?.kind == "SharePoint folder or page" && place("x1", "https://contoso.sharepoint.com/sites/Finance")?.kind == "SharePoint site", "a folder inside a site")
        let library = "https://contoso.sharepoint.com/sites/Finance/Shared%20Documents/Forms/AllItems.aspx?id=%2Fsites%2FFinance%2FShared%20Documents%2FBudget&viewid=abc"
        check(web(library) == "https://contoso.sharepoint.com/sites/Finance/Shared%20Documents/Forms/AllItems.aspx?id=%2Fsites%2FFinance%2FShared%20Documents%2FBudget" && read(library)?.dropped == ["viewid"],
              "the folder on show is kept as one checked value, and the rest after ? is left out and named")
        check(place("x1", library)?.kind == "SharePoint folder", "an address with a folder on show is a folder")
        let base = "https://contoso.sharepoint.com/sites/Finance/Shared%20Documents/Forms/AllItems.aspx"
        for outside in ["%2Fsites%2FOther%2FDocs", "%2Fsites%2FFinanceTeam%2FDocs", "%2Fsites%2FFinance%2F..%2FOther", "%2Fsites%2FFinance%2F_api%2Fweb",
                        "sites%2FFinance%2FDocs", "%2F%2Fevil.example%2Fsites%2FFinance", "https%3A%2F%2Fevil.example%2F", "%2Fsites%2FFinance%2Fa%5Cb"] {
            check(web(base + "?id=" + outside) == base && read(base + "?id=" + outside)?.dropped == ["id"], "a folder outside the site is left out: \(outside)")
        }
        check(web(base + "?id=%2FSITES%2Ffinance%2FDocs") == base + "?id=%2FSITES%2Ffinance%2FDocs", "the site's name is compared without regard to case")
        // System pages and forms inside a site are not places.
        for link in ["https://contoso.sharepoint.com/sites/Finance/_layouts/15/SignOut.aspx", "https://contoso.sharepoint.com/sites/Finance/_api/web/lists",
                     "https://contoso.sharepoint.com/sites/Finance/_layouts/15/Upload.aspx", "https://contoso.sharepoint.com/sites/_layouts/15/x.aspx",
                     "https://contoso.sharepoint.com/sites/Finance/Lists/Expenses/NewForm.aspx", "https://contoso.sharepoint.com/sites/Finance/Lists/Expenses/EditForm.aspx?ID=3",
                     "https://contoso.sharepoint.com/sites/Finance/Lists/Expenses/newform.aspx", "https://contoso.sharepoint.com/sites/Finance/_vti_bin/lists.asmx",
                     "https://contoso-my.sharepoint.com/personal/rsimone_contoso_com/_layouts/15/SignOut.aspx", "https://contoso-my.sharepoint.com/personal/_layouts/15/onedrive.aspx",
                     "https://contoso-my.sharepoint.com/personal/rsimone_contoso_com/_layouts/15/onedrive.aspx/more", "https://contoso.sharepoint.com/sites/Finance/_layouts/15/onedrive.aspx"] {
            check(refusal(link) == .unknown, "a system page or a form is not a place: \(link)")
        }
        // A list item on show keeps its number. The number is kept on that page only.
        let shown = "https://contoso.sharepoint.com/sites/Finance/Lists/Expenses/DispForm.aspx"
        check(web(shown + "?ID=3&Source=https%3A%2F%2Fcontoso.sharepoint.com%2Fsites%2FFinance") == shown + "?ID=3" && read(shown + "?ID=3&Source=x")?.dropped == ["Source"]
              && place("x1", shown + "?ID=3")?.kind == "SharePoint list item", "a list item on show keeps its number")
        check(web("https://contoso.sharepoint.com/sites/Finance/Lists/Expenses/AllItems.aspx?ID=3") == "https://contoso.sharepoint.com/sites/Finance/Lists/Expenses/AllItems.aspx"
              && read("https://contoso.sharepoint.com/sites/Finance/Lists/Expenses/AllItems.aspx?ID=3")?.dropped == ["ID"], "an item number on another page is left out, and named")
        for bad in ["?ID=3x", "?ID=-3", "?ID=3%263", "?ID="] { check(web(shown + bad) == shown && read(shown + bad)?.dropped == ["ID"], "an item number that is not a number is left out: \(bad)") }
        check(refusal(shown + "?ID=3&id=%2Fsites%2FFinance%2FDocs") == .unknown && refusal(shown + "?ID=3&ID=4") == .unknown && refusal(shown + "?ID=3&Id=4") == .unknown, "the same name twice, in any capitals, is refused")
        check(broken("sharepoint.site", ["tenant": "contoso", "collection": "sites", "path": "Finance/Lists/Expenses/AllItems.aspx", "item": "3"]), "an edited item number on another page writes nothing")
        check(broken("sharepoint.site", ["tenant": "contoso", "collection": "sites", "path": "Finance/Lists/Expenses/DispForm.aspx", "item": "3", "folder": "/sites/Finance/Docs"]), "an edited item number beside a folder writes nothing")
        check(web("https://contoso.sharepoint.com/sites/Finance/Lists/Expenses/AllItems.aspx") != nil && web("https://contoso.sharepoint.com/sites/Finance/Lists/Expenses/DispForm.aspx") != nil, "a list and an item on show are places")
        check(refusal("https://contoso.sharepoint.com/") == .unknown && refusal("https://contoso.sharepoint.com/sites") == .unknown && refusal("https://contoso.sharepoint.com/_layouts/15/sharepoint.aspx") == .unknown, "a SharePoint address needs a site")
        let drive = "https://contoso-my.sharepoint.com/personal/rsimone_contoso_com/Documents/Projects"
        check(read(drive)?.pattern == "onedrive.files" && read(drive)?.values == ["tenant": "contoso", "path": "rsimone_contoso_com/Documents/Projects"] && web(drive) == drive, "a OneDrive folder")
        check(place("x1", drive)?.kind == "OneDrive folder" && place("x1", "https://contoso-my.sharepoint.com/personal/rsimone_contoso_com")?.kind == "OneDrive files", "OneDrive files and a folder in them are named apart")
        check(refusal("https://contoso-my.sharepoint.com/personal") == .unknown, "a OneDrive address needs the person")
        let view = "https://contoso-my.sharepoint.com/personal/rsimone_contoso_com/_layouts/15/onedrive.aspx"
        check(web(view) == view && place("x1", view)?.kind == "OneDrive files", "the OneDrive files view, as the address bar shows it")
        check(web(view + "?id=%2Fpersonal%2Frsimone_contoso_com%2FDocuments%2FProjects&view=0") == view + "?id=%2Fpersonal%2Frsimone_contoso_com%2FDocuments%2FProjects"
              && place("x1", view + "?id=%2Fpersonal%2Frsimone_contoso_com%2FDocuments%2FProjects&view=0")?.kind == "OneDrive folder", "the folder on show in OneDrive is kept")
        check(web(view + "?id=%2Fpersonal%2Fsomeone_else_com%2FDocuments") == view && read(view + "?id=%2Fpersonal%2Fsomeone_else_com%2FDocuments")?.dropped == ["id"], "another person's folder is left out")
        check(native(drive) == nil && native(folder) == nil, "SharePoint and OneDrive have web addresses only")

        // Every written address has https or one of the two app schemes, and the pattern's own host.
        for link in [channelLink, team, chat, message, slack, person, archive, folder, drive] {
            guard let saved = place("x1", link) else { check(false, "saved: \(link)"); continue }
            for url in [saved.address(native: false), saved.address(native: true)].compactMap({ $0 }) {
                let scheme = url.scheme ?? ""
                check(scheme == "https" || AppLink.schemes.contains(scheme), "a known scheme: \(url.absoluteString)")
                check(url.user == nil && url.password == nil && url.port == nil && url.fragment == nil, "no account, port or fragment: \(url.absoluteString)")
                if scheme == "https" {
                    let host = url.host ?? ""
                    check(host == "teams.microsoft.com" || host == "slack.com" || host.hasSuffix(".slack.com") || host.hasSuffix(".sharepoint.com"), "a known host: \(host)")
                }
                if scheme == "msteams" { check(url.host == nil && url.path.hasPrefix("/l/"), "the Teams scheme has no host: \(url.absoluteString)") }
                if scheme == "slack" { check(["channel", "user"].contains(url.host ?? ""), "the Slack scheme names a channel or a person") }
            }
        }

        // Saving a place.
        check(place("Marketing", channelLink) == AppPlace(name: "Marketing", pattern: "teams.channel", values: read(channelLink)!.values), "a place is a name, a pattern and values")
        check(place("  Marketing   channel ", channelLink)?.name == "Marketing channel", "spaces in a name are tidied")
        check(problem("", channelLink) == .name && problem("---", channelLink) == .name && problem(String(repeating: "a", count: 61), channelLink) == .name, "a name needs a letter or a digit and a sensible length")
        check(problem("Line\nbreak", channelLink) == nil && place("Line\nbreak", channelLink)?.name == "Line break", "a line break in a name becomes a space")
        check(problem("Bad\u{200B}name", channelLink) == .name, "a hidden character in a name is refused")
        check(problem("Marketing", "https://teams.microsoft.com/l/call/0/0?users=a@example.com") == .link(.unknown), "a link with no pattern is not saved")
        let marketing = place("Marketing", channelLink)!
        check(problem("the marketing", chat, among: [marketing]) == .taken("Teams"), "one name per app, whatever the case or a leading the")
        check(place("Marketing", "https://contoso.sharepoint.com/sites/Marketing", among: [marketing]) != nil, "the same name in another app is fine")
        check(problem("Other", chat, among: Array(repeating: marketing, count: AppPlaces.limit)) == .full, "the list has a limit")

        // The file: only places that pass every check are loaded.
        let finance = place("Finance", "https://contoso.sharepoint.com/sites/Finance")!
        let documents = place("Documents", drive)!
        let bytes = AppPlaces.encode([marketing, finance, documents])!
        check(AppPlaces.decode(bytes) == [marketing, finance, documents], "saved places come back as they were")
        let edited = """
        [{"name":"Good","pattern":"teams.chat","values":{"chat":"19:abc@thread.v2"}},
         {"name":"Call","pattern":"teams.chat","values":{"chat":"0/0?users=a@example.com"}},
         {"name":"Elsewhere","pattern":"sharepoint.site","values":{"tenant":"evil.example/x","collection":"sites","path":"a"}},
         {"name":"good","pattern":"teams.chat","values":{"chat":"19:other@thread.v2"}},
         {"name":"Unknown","pattern":"browser.any","values":{"url":"https://evil.example/"}},
         {"name":"","pattern":"teams.chat","values":{"chat":"19:abc@thread.v2"}}]
        """
        check(AppPlaces.decode(Data(edited.utf8))?.map(\.name) == ["Good"], "an edited file keeps only what passes, one per name")
        check(AppPlaces.decode(Data("{\"not\":\"a list\"}".utf8)) == nil && AppPlaces.decode(Data("junk".utf8)) == nil, "a file that is not a list is not read")
        check(!String(decoding: bytes, as: UTF8.self).contains("https://"), "the file holds values, never a link")

        // The file itself, in a scratch folder under build/.
        let scratch = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("build/app-link-tests", isDirectory: true)
        try? FileManager.default.removeItem(at: scratch)
        let file = scratch.appendingPathComponent("places.json")
        check(PlaceFile.load(from: file).places.isEmpty && PlaceFile.load(from: file).readable, "no file yet reads as no places")
        check(PlaceFile.save([marketing, finance], to: file) && PlaceFile.load(from: file).places == [marketing, finance], "saved and read back")
        let mode = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.posixPermissions] as? NSNumber
        check(mode?.intValue == 0o600, "the file is readable by its owner only")
        check(PlaceFile.save([documents], to: file) && PlaceFile.load(from: file).places == [documents], "a second save replaces the first")
        check((try? FileManager.default.contentsOfDirectory(atPath: scratch.path)) == ["places.json"], "nothing else is left in the folder")
        // Something of the person's own beside the list is never removed by a save.
        let beside = scratch.appendingPathComponent("places.json.new", isDirectory: true)
        try? FileManager.default.createDirectory(at: beside, withIntermediateDirectories: true)
        try? Data("keep".utf8).write(to: beside.appendingPathComponent("mine.txt"))
        check(PlaceFile.save([documents], to: file) && (try? Data(contentsOf: beside.appendingPathComponent("mine.txt"))) == Data("keep".utf8), "a folder beside the list is left alone")
        try? FileManager.default.removeItem(at: beside)
        // A file that is too large, or is not a plain file, is not read in.
        try? Data(repeating: 0x20, count: 1_000_001).write(to: file)
        check(!PlaceFile.load(from: file).readable, "a file over the size limit is not read")
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.createSymbolicLink(at: file, withDestinationURL: scratch.appendingPathComponent("elsewhere.json"))
        check(!PlaceFile.load(from: file).readable, "a link in place of the file is not followed")
        try? FileManager.default.removeItem(at: file)
        try? Data("not a list".utf8).write(to: file)
        check(PlaceFile.load(from: file).places.isEmpty && !PlaceFile.load(from: file).readable, "a file that cannot be read is reported, not emptied")
        check((try? Data(contentsOf: file)) == Data("not a list".utf8), "and it is left as it was")
        try? FileManager.default.removeItem(at: scratch)

        // The request.
        let design = place("Design team", team)!
        let general = place("General", slack)!
        let saved = [marketing, finance, documents, design, general]
        func request(_ text: String, _ places: [AppPlace]? = nil) -> AppPlaceRequest? { AppPlaceRequest.parse(text, places: places ?? saved) }
        func name(_ text: String) -> String? { request(text)?.place.name }
        check(request("Open the Marketing channel in Teams") == AppPlaceRequest(place: marketing, written: nil), "the request that started this")
        check(name("open marketing in teams") == "Marketing" && name("Go to Marketing on Microsoft Teams.") == "Marketing" && name("show me the marketing channel in ms teams") == "Marketing", "other wording, and the app's longer names")
        check(name("In Teams, open the Marketing channel") == "Marketing", "the app named first")
        check(name("Go to the Finance site in SharePoint") == "Finance" && name("open finance in share point") == "Finance", "a SharePoint site")
        check(name("Open my OneDrive Documents folder") == "Documents" && name("open the documents folder in onedrive") == "Documents" && name("open one drive documents") == "Documents", "the app named in front of the place")
        check(name("can you please open the general channel in slack for me") == "General", "a polite request")
        check(name("open design team in teams") == "Design team" && name("open design in teams") == "Design team" && name("take me to the design team on teams") == "Design team", "a saved name with its kind word, said with or without it")
        // A kind word that is not what the place is: still found, and shown back to check.
        check(request("open the marketing chat in teams") == AppPlaceRequest(place: marketing, written: "marketing chat"), "a channel asked for as a chat is flagged")
        check(request("open the design channel in teams") == AppPlaceRequest(place: design, written: "design channel"), "a team asked for as a channel is flagged")
        check(request("open the documents library in onedrive")?.written == nil && request("open the general conversation in slack")?.written == "general conversation", "kind words that mean the same thing fit, others are flagged")
        // "List item" is a kind in two words.
        let expenses = AppPlace(name: "Expenses", pattern: "sharepoint.site", values: ["tenant": "contoso", "collection": "sites", "path": "Finance/Lists/Expenses/DispForm.aspx", "item": "3"])
        let items = [expenses, marketing]
        check(AppPlaceRequest.parse("Open the Expenses list item in SharePoint", places: items) == AppPlaceRequest(place: expenses, written: nil)
              && AppPlaceRequest.parse("Open the Expenses item in SharePoint", places: items) == AppPlaceRequest(place: expenses, written: nil)
              && AppPlaceRequest.parse("Open Expenses in SharePoint", places: items)?.written == nil, "a list item is found with and without its kind words")
        check(AppPlaceRequest.parse("Open the Expenses folder in SharePoint", places: items) == AppPlaceRequest(place: expenses, written: "Expenses folder")
              && AppPlaceRequest.parse("Open the list item in SharePoint", places: items) == nil && AppPlaces.bare("Shopping list item") == "shopping" && AppPlaces.bare("list item") == "list",
              "a kind that does not fit is flagged, and the kind words alone are not a name")
        // The app must be named, and the name must be saved for that app.
        check(request("open the marketing channel") == nil && request("open marketing") == nil, "without the app it is not a place request")
        check(request("open marketing in slack") == nil && request("open finance in teams") == nil, "a name saved for another app does not count")
        check(request("open the sales channel in teams") == nil && request("open teams") == nil && request("open the teams") == nil, "an unknown place and a bare app are left to the old rules")
        check(request("marketing in teams") == nil && request("find marketing in teams") == nil && request("close marketing in teams") == nil, "only opening words make a place request")
        check(request("open marketing in teams and send hello") == nil && request("open the marketing channel in teams then call Sam") == nil, "a request with more in it is not a place request")
        check(request("open marketing in teams", []) == nil, "with nothing saved, nothing is a place request")
        check(request(String(repeating: "open marketing in teams ", count: 20)) == nil && request("open marketing\nin teams") == nil, "a very long request and a line break are refused")
        // A near spelling points at one saved place, and the panel will say what was written.
        check(request("open the marketting channel in teams") == AppPlaceRequest(place: marketing, written: "marketting channel"), "one letter out")
        check(request("open markting in teams")?.written == "markting" && request("open finanse in sharepoint")?.place.name == "Finance", "a letter missing or changed in a longer name")
        let codes = [place("Codes", chat)!]
        check(request("open cores in teams", codes) == nil && request("open code in teams", codes) == nil && request("open codess in teams", codes)?.written == "codess",
              "a short name is not matched to another real word")
        check(request("open carpeting in teams") == nil, "another word is not a near spelling")
        let twins = [place("Budget 2026", channelLink)!, place("Budget 2027", chat)!]
        check(request("open budget 2028 in teams", twins) == nil, "a near spelling that fits two places fits none")
        // Two places with the same name and different kind words.
        let pair = [place("Sales channel", channelLink)!, place("Sales team", team)!]
        check(request("open the sales team in teams", pair)?.place.name == "Sales team" && request("open the sales channel in teams", pair)?.place.name == "Sales channel", "the kind word picks between them")
        check(request("open sales in teams", pair) == nil, "without it, two places fit and nothing is chosen")

        print("App link checks passed: \(checks)")
    }
}

import Foundation

@main struct AppLibraryTests {
    static func main() throws {
        var checks = 0
        func check(_ result: Bool, _ name: String) {
            precondition(result,name)
            checks += 1
        }
        let guides = MacAppGuides.entries.merging(ProductivityGuides.entries) { lhs,_ in lhs }
        for (id, guide) in guides {
            check(InstalledLibrary.validID(id),id)
            check(guide.steps.count >= 2 && !guide.summary.isEmpty && !guide.aliases.isEmpty,id)
            check(URL(string:guide.source)?.scheme == "https",id)
        }
        for id in ["", "open /Applications/x.app", "app/../../x","a;id","a\tb",String(repeating:"a",count:181)] {
            check(!InstalledLibrary.validID(id),"invalid app id")
        }
        let apps = InstalledLibrary.scan()
        check(Set(apps.map(\.id)).count == apps.count,"unique IDs")
        check(!apps.contains { $0.url.lastPathComponent == "MissionX.app" },"self excluded")
        for name in ["Calculator","TextEdit","Finder","Safari"] {
            let match = InstalledLibrary.search(apps,name)
            check(match.first?.url.deletingPathExtension().lastPathComponent == name,name)
            check(InstalledLibrary.trusted(match[0]),name+" signature")
        }
        for (appID, actions) in AppNavigation.known {
            check(guides[appID] != nil,appID)
            check(Set(actions.map(\.id)).count == actions.count,appID)
            for action in actions {
                check(action.key == nil || ["com.microsoft.Outlook","com.microsoft.teams2"].contains(appID),"scoped shortcuts")
                check(action.menu.isEmpty == (action.key != nil || (action.teamsTab && appID == "com.microsoft.teams2")),"one dispatch method")
                check(!action.menu.contains(where: { ["Send","Quit","Delete","Erase","Save","Run"].contains($0) }),"navigation")
            }
        }
        let calc = apps.first { $0.id == "com.apple.calculator" }!
        let list = AppNavigation.known[calc.id]!
        check(AppHelp.candidates(list,query:"switch to scientific mode").map(\.id) == ["scientific"],"scientific")
        check(AppHelp.candidates(list,query:"delete everything").isEmpty,"unsupported")
        check(AppHelp.candidates(list,query:" ").isEmpty,"blank")
        let sample = HelpTopic(title:"Use the scientific calculator on Mac",detail:"Trigonometry",source:"Mac Help")
        check(AppHelp.candidates(list,query:"trigonometry",topics:[sample]).map(\.id) == ["scientific"],"trusted help suggestion")
        let tip = HelpTopic(title:"Use scientific",detail:"No commands",source:"Luna")
        check(AppHelp.candidates(list,query:"trigonometry",topics:[tip]).isEmpty,"no executable model output")
        let count = AppHelp.indexedHelp(calc).count
        if count > 0 {
            let hits = AppHelp.find(calc,query:"scientific")
            check(hits.first?.source == "Mac Help" && hits.count <= 5,"English Calculator search")
        }
        for (id,word) in [("com.microsoft.teams2","search"),("com.microsoft.Outlook","calendar")] {
            if let app = apps.first(where: { $0.id == id }) {
                check(InstalledLibrary.trusted(app),id)
                check(!AppHelp.find(app,query:word).isEmpty,"product guide")
                check(AppHelp.candidates(AppNavigation.known[id]!,query:word).map(\.id) == [word],word)
            }
        }
        print("\(checks) app guide, action, discovery and trust checks passed. \(apps.count) installed apps, \(apps.filter { $0.guide != nil }.count) guided, \(count) Calculator Help records.")
    }
}

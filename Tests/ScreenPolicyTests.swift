import Foundation

@main struct ScreenPolicyTests {
    static func main() throws {
        var count = 0
        func check(_ result: Bool) { precondition(result); count += 1 }
        for invalid in ["","  ","\nabc","menu\t","abc\u{202e}",String(repeating:"a",count:301),String(repeating:"🍋",count:76)] {
            check(ScreenPolicy.task(invalid) == nil)
        }
        check(ScreenPolicy.task("  open the history tab ") == "open the history tab")
        for label in ["Inbox — person","a@b.test","payroll.pdf","secret code","Find\nSend","bid 1123","🔑","Unknown","a","bar"] {
            check(!ScreenPolicy.allowed(label,context:"search page toolbar"))
        }
        for label in ["Scientific","Hide Sidebar","View","7","Pro Tools","Choose Colour…"] {
            check(ScreenPolicy.allowed(label,context:"In Pro Tools choose colour and click 7"))
        }
        for app in ["com.apple.Passwords","com.apple.keychainaccess","com.apple.systempreferences","com.bitwarden.desktop","com.hicknhacksoftware.MacPass"] {
            check(ScreenPolicy.protected(app))
        }
        let calc = "com.apple.calculator"
        func automatic(_ app: String,_ path:[String],_ id:String? = nil) -> Bool {
            ScreenPolicy.automatic(appID:app,path:path,buttonID:id)
        }
        check(automatic(calc,["View","Scientific"]))
        check(automatic(calc,["Show Sidebar"]))
        check(automatic(calc,["7"],"Seven"))
        check(!automatic(calc,["7"],"Eight"))
        check(!automatic("example.other",["7"],"Seven"))
        check(!automatic("example.other",["Show Sidebar"]))
        for path in [["File","Save"],["Window","Close"],["File","Send"],["View","Scientific…"],["Allow"],["7"],[],["Scientific"],["View","Delete"]] {
            check(!automatic(calc,path))
        }
        for wrong in ["true","[]","0","{\"index\":0,\"last\":true,\"x\":1}","{\"index\":-1,\"last\":true}","{\"index\":3,\"last\":false}","{\"index\":0,\"last\":1}","{\"index\":0.2,\"last\":true}","{\"index\":0}"] {
            check((try? ScreenPolicy.decode(wrong,count:3)) == nil)
        }
        let result = try ScreenPolicy.decode("{\"index\":2,\"last\":false}",count:3)
        check(result.index == 2 && !result.last)
        // Typed route for a decision model.
        let asked = ScreenPolicy.question(app:"com.apple.calculator",goal:"click 7",help:[],options:["Button 7","Button 8","Menu View"],previous:[])!
        let criteria = asked.questions["control"]?["criteria"] as? [String:Any] ?? [:]
        check(Set(criteria.keys) == ["none","c0","c1","c2"] && criteria["c0"] as? String == "Button 7")
        func render(_ choice: String,_ confidence: Double,_ last: Double) -> String? {
            asked.render(["control":["type":"choice","choice":choice,"confidence":confidence],"last":["type":"noul","noul":last]])
        }
        check(render("c0",0.9,0.8) == "{\"index\":0,\"last\":true}")
        check(render("c2",0.7,0.1) == "{\"index\":2,\"last\":false}")
        check(render("c0",0.3,0.9) == nil)
        check(render("Button 7",0.99,0.9) == nil)
        check(render("c0",87,0.9) == nil)
        check(asked.render(["control":["type":"choice","choice":"c0","confidence":true],"last":["type":"noul","noul":0.9]]) == nil)
        check(asked.render(["control":["type":"choice","choice":"c1","probabilities":["c1":0.8]],"last":["type":"noul","noul":true]]) == "{\"index\":1,\"last\":false}")
        let keys = FileManager.default.temporaryDirectory.appendingPathComponent("missionx-jev-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at:keys,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:keys) }
        let file = keys.appendingPathComponent("jev.key")
        check(ModelProvider.saveJevKey(" fictional-test-key-0001\n",to:file) && ModelProvider.jevKey(file) == "fictional-test-key-0001")
        check(!ModelProvider.saveJevKey("has a space 1234567890",to:file) && ModelProvider.jevKey(file) == "fictional-test-key-0001")
        check((try FileManager.default.attributesOfItem(atPath:file.path)[.posixPermissions] as? Int) == 0o600)
        chmod(file.path,0o644)
        check(ModelProvider.jevKey(file) == nil)
        let link = keys.appendingPathComponent("link.key")
        chmod(file.path,0o600); symlink(file.path,link.path)
        check(ModelProvider.jevKey(link) == nil && ModelProvider.jevKey(file) != nil)
        check((try? ModelProvider.askJev(asked,endpoint:URL(string:"https://example.com/v1/systemone")!,key:"fictional-test-key-0001")) == nil)
        check((try? ScreenPolicy.decode(render("none",0.9,0.9)!,count:3)) == nil)
        check((try? ScreenPolicy.decode(render("c9",0.9,0.9)!,count:3)) == nil)
        check(ScreenPolicy.question(app:"a",goal:"g",help:[],options:[],previous:[]) == nil)
        check(ScreenPolicy.question(app:"a",goal:"g",help:[],options:Array(repeating:"x",count:251),previous:[]) == nil)
        print("\(count) screen policy checks passed")
    }
}

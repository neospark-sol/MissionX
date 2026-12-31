import Foundation

@main struct OfficeInboxTests {
    static func main() async throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: root) }
        let folder = root.appendingPathComponent("MissionX Inbox", isDirectory: true)
        var checks = 0
        func check(_ value: Bool) { precondition(value); checks += 1 }
        func reject(_ action: () throws -> String) {
            do { _ = try action(); preconditionFailure("unexpected save") } catch { checks += 1 }
        }
        let args = ["guideId": "word.create", "title": "Sample", "content": "Harbour sunset"]
        for (key,value) in [("guideId","word.save"),("title","../escape"),("title","a:b"),("title","a\\b"),
                            ("title",".hidden"),("title", "  .hidden"),("title","x\u{202e}y"),("title","x\u{2028}y"),
                            ("title",String(repeating:"雪",count:54)),("content"," \t\n"),("content","a\0b"),
                            ("content",String(repeating:"a",count:10001)),("destination","/tmp/a"),("open","yes")] {
            var bad = args
            bad[key] = value
            check(OfficeInbox(bad) == nil)
        }
        for key in args.keys {
            var missing = args
            missing.removeValue(forKey:key)
            check(OfficeInbox(missing) == nil)
        }
        let sample = OfficeInbox(args)!
        let data = try await OfficeEncoder.shared.encode(sample)
        for state in [ConsoleState.locked,.unavailable,.unlocked] {
            for away in [true,false] {
                for enabled in [true,false] {
                    let allow = enabled && (state == .unlocked || (state == .locked && away))
                    check(state.permits("missionx_save_office",away:away,health:false,queue:false,officeSaving:enabled) == allow)
                    if !allow { reject { try sample.publish(data,state:state,away:away,enabled:enabled,folder:folder) } }
                }
            }
        }
        check(!manager.fileExists(atPath:folder.path))
        check(!ConsoleState.locked.permits("missionx_review_office",away:true,health:true,queue:true,officeSaving:true))
        check(!ConsoleState.locked.permits("missionx_list_windows",away:true,health:true,queue:true,officeSaving:true))
        try manager.createSymbolicLink(at:folder,withDestinationURL:root)
        reject { try sample.publish(data,state:.locked,away:true,enabled:true,folder:folder) }
        try manager.removeItem(at:folder)
        for (app,content) in [(OfficeApp.word,"Report"),(.excel,"A,B\n1,2"),(.powerpoint,"One | Intro\nTwo | End")] {
            let title = "Sample." + app.fileExtension
            let request = OfficeInbox(["guideId":app.rawValue+".create","title":title,"content":content])!
            let encoded = try await OfficeEncoder.shared.encode(request)
            let path = try request.publish(encoded,state:.locked,away:true,enabled:true,folder:folder)
            check(path == "~/MissionX Inbox/" + title)
            let file = folder.appendingPathComponent(title)
            check(try Data(contentsOf:file) == encoded)
            check(try manager.attributesOfItem(atPath:file.path)[.posixPermissions] as? Int == 0o600)
        }
        let original = folder.appendingPathComponent("Sample.docx")
        let before = try Data(contentsOf:original)
        let missing = root.appendingPathComponent("untouched")
        try manager.createSymbolicLink(at:folder.appendingPathComponent("Sample (2).docx"),withDestinationURL:missing)
        check(try sample.publish(data,state:.unlocked,away:false,enabled:true,folder:folder) == "~/MissionX Inbox/Sample (3).docx")
        check(try Data(contentsOf:original) == before)
        check(!manager.fileExists(atPath:missing.path))
        check(try manager.contentsOfDirectory(atPath:folder.path).count == 5)
        check(try manager.attributesOfItem(atPath:folder.path)[.posixPermissions] as? Int == 0o700)
        try manager.setAttributes([.posixPermissions:0o755],ofItemAtPath:folder.path)
        reject { try sample.publish(data,state:.unlocked,away:false,enabled:true,folder:folder) }
        print("\(checks) unattended Office checks passed")
    }
}

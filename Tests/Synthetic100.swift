import Foundation

@main struct Synthetic100 {
    @MainActor static func main() async throws {
        guard CommandLine.arguments.count == 2 else { exit(2) }
        let scratch = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        var labels = Set<String>(), passed = 0, attempted = 0, section = "", count = 0
        var valid = true
        func begin(_ name: String) { section = name; count = 0 }
        func end(_ expected: Int) {
            if count != expected { valid = false; print("Unexpected group count", section, count) }
        }
        func check(_ label: String, _ ok: Bool) {
            count += 1
            attempted += 1
            if !labels.insert(label).inserted { valid = false; print("Duplicate label", label) }
            if ok { passed += 1 }
            print([String(format: "%03d",attempted), ok ? "PASS" : "FAIL", section, label].joined(separator: "\t"))
            fflush(stdout)
        }
        begin("Assistant commands"); syntheticRoutes(check); end(25)
        begin("Workspaces and windows"); syntheticLayouts(check); end(25)
        begin("Search and ranking"); syntheticSearch(check); end(15)
        begin("Spotlight"); try await syntheticSpotlight(check); end(20)
        begin("On-device speech"); await syntheticVoice(scratch, check); end(10)
        begin("Apple Intelligence"); await syntheticModel(check); end(5)
        print("RESULT \(passed)/\(attempted) passed, \(attempted-passed) failed, \(labels.count) unique names")
        if !valid || attempted != 100 || passed != 100 { exit(1) }
    }
}

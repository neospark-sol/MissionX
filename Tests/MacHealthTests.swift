import Foundation

@main struct MacHealthTests {
    static func main() throws {
        var checks = 0
        func check(_ name: String, _ condition: Bool) {
            precondition(condition, name)
            checks += 1
        }
        check("AC mapping", MacHealth.sourceName("AC Power") == "ac")
        check("Battery mapping", MacHealth.sourceName("Battery Power") == "battery")
        check("UPS mapping", MacHealth.sourceName("UPS Power") == "ups")
        check("Unknown power source does not expose raw text", MacHealth.sourceName("Private device name") == "unknown")
        check("Percentage ratio", MacHealth.percentage(current: 50, maximum: 200) == 25)
        check("Percentage bounds", MacHealth.percentage(current: 201, maximum: 200) == 100)
        check("Empty battery", MacHealth.percentage(current: 0, maximum: 100) == 0)
        check("Invalid denominator", MacHealth.percentage(current: 50, maximum: 0) == nil)
        check("Negative reading", MacHealth.percentage(current: -1, maximum: 100) == nil)
        check("Nonfinite reading", MacHealth.percentage(current: .infinity, maximum: 100) == nil)
        check("NaN reading", MacHealth.percentage(current: .nan, maximum: 100) == nil)
        for state: ProcessInfo.ThermalState in [.nominal, .fair, .serious, .critical] {
            check("Thermal mapping", ["nominal", "fair", "serious", "critical"].contains(MacHealth.thermalName(state)))
        }
        let snapshot = MacHealth.snapshot()
        check("Only approved fields", Set(snapshot.keys) == ["powerSource", "batteryPercent", "charging", "freeGB", "thermalState", "uptimeMinutes"])
        check("Safe source", ["ac", "battery", "ups", "unknown"].contains(snapshot["powerSource"] as? String ?? ""))
        check("Safe battery", snapshot["batteryPercent"] is NSNull || (snapshot["batteryPercent"] as? Int).map { (0...100).contains($0) } == true)
        check("Safe charging", snapshot["charging"] is NSNull || snapshot["charging"] is Bool)
        check("Safe free space", snapshot["freeGB"] is NSNull || (snapshot["freeGB"] as? Int).map { $0 >= 0 } == true)
        check("Safe uptime", (snapshot["uptimeMinutes"] as? Int).map { $0 >= 0 } == true)
        check("JSON encodable", JSONSerialization.isValidJSONObject(snapshot))
        _ = try JSONSerialization.data(withJSONObject: snapshot)
        print("\(checks) Mac health checks passed, including the current Mac snapshot.")
    }
}

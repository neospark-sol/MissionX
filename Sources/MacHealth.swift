import Foundation
import IOKit.ps

/// A small system summary suitable for authenticated requests while locked.
/// Raw power-source dictionaries and identifying volume information stay local.
enum MacHealth {
    static func snapshot() -> [String: Any] {
        var powerSource = "unknown"
        var batteryPercent: Any = NSNull()
        var charging: Any = NSNull()
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() {
            if let provider = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() {
                powerSource = sourceName(provider as String)
            }
            let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] ?? []
            for source in sources {
                guard let entry = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                      entry[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                      entry[kIOPSIsPresentKey] as? Bool == true else { continue }
                if let current = entry[kIOPSCurrentCapacityKey] as? NSNumber,
                   let maximum = entry[kIOPSMaxCapacityKey] as? NSNumber,
                   let percent = percentage(current: current.doubleValue, maximum: maximum.doubleValue) {
                    batteryPercent = percent
                }
                if let value = entry[kIOPSIsChargingKey] as? Bool { charging = value }
                break
            }
        }
        var freeGB: Any = NSNull()
        if let values = try? FileManager.default.homeDirectoryForCurrentUser.resourceValues(forKeys: [.volumeAvailableCapacityKey]),
           let capacity = values.volumeAvailableCapacity, capacity >= 0 {
            freeGB = capacity / 1_000_000_000
        }
        let process = ProcessInfo.processInfo
        return ["powerSource": powerSource, "batteryPercent": batteryPercent,
                "charging": charging, "freeGB": freeGB,
                "thermalState": thermalName(process.thermalState),
                "uptimeMinutes": Int(max(0, process.systemUptime) / 60)]
    }

    static func sourceName(_ raw: String) -> String {
        switch raw {
        case kIOPMACPowerKey: return "ac"
        case kIOPMBatteryPowerKey: return "battery"
        case kIOPMUPSPowerKey: return "ups"
        default: return "unknown"
        }
    }

    static func percentage(current: Double, maximum: Double) -> Int? {
        guard current.isFinite, maximum.isFinite, current >= 0, maximum > 0 else { return nil }
        // Clamp before converting, including malformed or over-capacity readings.
        return Int((min(1, current / maximum) * 100).rounded(.down))
    }

    static func thermalName(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }
}

import Foundation
import Network

/// Processor, memory and network readings for the health tools. Everything is
/// read locally with fixed system calls and two fixed commands (`ps`, `warp-cli`).
/// No chat supplies a command, a path or an argument.
enum MacVitals {
    // MARK: Processor

    /// Cumulative user, system, idle and nice ticks across all cores.
    static func ticks() -> [UInt64]? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        return [UInt64(info.cpu_ticks.0), UInt64(info.cpu_ticks.1), UInt64(info.cpu_ticks.2), UInt64(info.cpu_ticks.3)]
    }

    /// Busy share between two readings, 0 to 100. Nil when the readings cannot be compared.
    static func cpuPercent(from old: [UInt64], to new: [UInt64]) -> Int? {
        guard old.count == 4, new.count == 4 else { return nil }
        // The kernel counters are 32-bit and wrap, and one can step back slightly
        // between reads. A wrap is unwound and a step back counts as no change.
        let delta = zip(old, new).map { before, after -> UInt64 in
            let step = UInt32(truncatingIfNeeded: after) &- UInt32(truncatingIfNeeded: before)
            return step > UInt32.max / 2 ? 0 : UInt64(step)
        }
        let total = delta.reduce(0, +)
        guard total > 0 else { return nil }
        return Int((Double(total - delta[2]) / Double(total) * 100).rounded())
    }

    // MARK: Memory

    static func pressureName(_ level: Int32) -> String {
        switch level {
        case 1: return "normal"
        case 2: return "warning"
        case 4: return "critical"
        default: return "unknown"
        }
    }

    static func memory() -> [String: Any] {
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        var result: [String: Any] = ["totalGB": (total / 1_073_741_824).rounded()]
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        if status == KERN_SUCCESS, total > 0 {
            let used = Double(UInt64(stats.active_count) + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * Double(vm_kernel_page_size)
            result["usedGB"] = (min(used, total) / 1_073_741_824 * 10).rounded() / 10
            result["usedPercent"] = Int((min(used, total) / total * 100).rounded())
        }
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 { result["pressure"] = pressureName(level) }
        return result
    }

    // MARK: Busiest apps

    /// Parses `ps -Aceo pcpu=,rss=,comm=`. Helpers of one app are added together by name.
    static func parseProcesses(_ output: String, top: Int = 5) -> (cpu: [[String: Any]], memory: [[String: Any]]) {
        var cpu = [String: Double](), memory = [String: Double]()
        for line in output.split(separator: "\n").prefix(4000) {
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, let share = Double(parts[0]), let kilobytes = Double(parts[1]),
                  share.isFinite, share >= 0, kilobytes >= 0 else { continue }
            var name = String(parts[2]).trimmingCharacters(in: .whitespaces)
            for suffix in [" Helper (Renderer)", " Helper (GPU)", " Helper (Plugin)", " Helper"] where name.hasSuffix(suffix) {
                name = String(name.dropLast(suffix.count))
            }
            name = String(name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.prefix(60))
            guard !name.isEmpty else { continue }
            cpu[name, default: 0] += share
            memory[name, default: 0] += kilobytes
        }
        func ranked(_ values: [String: Double], _ key: String, _ scale: (Double) -> Double) -> [[String: Any]] {
            values.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(top)
                .filter { $0.value > 0 }.map { ["name": $0.key, key: scale($0.value)] }
        }
        return (ranked(cpu, "cpuPercent") { ($0 * 10).rounded() / 10 }, ranked(memory, "memoryGB") { ($0 / 1_048_576 * 10).rounded() / 10 })
    }

    /// Run one fixed system tool with fixed arguments and a hard time limit.
    static func run(_ path: String, _ arguments: [String], seconds: Double = 5) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.environment = ["LC_ALL": "C", "PATH": "/usr/bin:/bin"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        // At the deadline the tool is killed outright and the pipe is closed, so
        // neither a stuck tool nor a helper holding the pipe can block the reply.
        let reader = output.fileHandleForReading
        let timer = DispatchWorkItem {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            try? reader.close()
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: timer)
        defer { timer.cancel() }
        var data = Data()
        while let chunk = try? reader.read(upToCount: 65_536), !chunk.isEmpty {
            data.append(chunk)
            if data.count > 2_097_152 { kill(process.processIdentifier, SIGKILL); return nil }
        }
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Network and Cloudflare WARP

    static func interfaceName(_ path: NWPath) -> String {
        guard path.status == .satisfied else { return "none" }
        if path.usesInterfaceType(.wiredEthernet) { return "ethernet" }
        if path.usesInterfaceType(.wifi) { return "wifi" }
        if path.usesInterfaceType(.cellular) { return "cellular" }
        return "other"
    }

    /// What macOS currently reports for the default route. It is not an internet probe.
    static func path() async -> [String: Any] {
        final class Once: @unchecked Sendable { var done = false; let lock = NSLock() }
        let monitor = NWPathMonitor()
        let once = Once()
        let path: NWPath? = await withCheckedContinuation { continuation in
            @Sendable func finish(_ value: NWPath?) {
                once.lock.lock(); defer { once.lock.unlock() }
                guard !once.done else { return }
                once.done = true
                continuation.resume(returning: value)
            }
            monitor.pathUpdateHandler = { finish($0) }
            monitor.start(queue: .global())
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { finish(nil) }
        }
        monitor.cancel()
        guard let path else { return ["online": NSNull(), "interface": "unknown"] }
        return ["online": path.status == .satisfied, "interface": interfaceName(path),
                "meteredOrHotspot": path.isExpensive, "lowDataMode": path.isConstrained]
    }

    /// The Cloudflare WARP command-line tool, only inside the WARP app in
    /// Applications and only when root owns it, so nothing else can be run in its place.
    static var warpCLI: String? {
        let path = "/Applications/Cloudflare WARP.app/Contents/Resources/warp-cli"
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == 0,
              info.st_mode & 0o022 == 0, FileManager.default.isExecutableFile(atPath: path) else { return nil }
        return path
    }

    static func parseWarp(_ output: String) -> String {
        let text = output.lowercased()
        guard let line = text.split(separator: "\n").first(where: { $0.hasPrefix("status update:") }) else { return "unknown" }
        if line.contains("disconnect") { return "disconnected" }
        if line.contains("connecting") { return "connecting" }
        if line.contains("connected") { return "connected" }
        return "unknown"
    }

    /// installed, and one of connected, connecting, disconnected or unknown.
    static func warpStatus() -> [String: Any] {
        guard let cli = warpCLI else { return ["installed": false, "state": "not_installed"] }
        return ["installed": true, "state": run(cli, ["status"], seconds: 3).map(parseWarp) ?? "unknown"]
    }

    /// Ask WARP to connect or disconnect, then report what it says a moment later.
    /// Nil when warp-cli itself refused or could not run.
    static func warpSet(connect: Bool) -> String? {
        guard let cli = warpCLI, run(cli, [connect ? "connect" : "disconnect"], seconds: 8) != nil else { return nil }
        var state = "unknown"
        for _ in 0..<8 {
            Thread.sleep(forTimeInterval: 0.75)
            state = run(cli, ["status"], seconds: 2).map(parseWarp) ?? "unknown"
            if state == (connect ? "connected" : "disconnected") { break }
        }
        return state
    }

    static func network() async -> [String: Any] {
        var result = await path()
        result["warp"] = await Task.detached { warpStatus() }.value
        return result
    }

    /// Processor and memory now. App names are included only when asked for,
    /// which the caller does only on an unlocked Mac.
    static func system(includeApps: Bool) async -> [String: Any] {
        var result: [String: Any] = ["cores": ProcessInfo.processInfo.activeProcessorCount, "memory": memory()]
        var load = [Double](repeating: 0, count: 3)
        if getloadavg(&load, 3) == 3 { result["loadAverage1Minute"] = (load[0] * 100).rounded() / 100 }
        // macOS refreshes these counters about once a second, so wait for the next
        // refresh (up to two seconds) and measure across it.
        if let first = ticks() {
            for _ in 0..<8 where result["cpuPercent"] == nil {
                try? await Task.sleep(nanoseconds: 250_000_000)
                if let next = ticks(), next != first, let percent = cpuPercent(from: first, to: next) { result["cpuPercent"] = percent }
            }
        }
        // A very busy Mac can refuse to start a process. Try twice, then leave the names out.
        let list: @Sendable () -> String? = {
            run("/bin/ps", ["-Aceo", "pcpu=,rss=,comm="], seconds: 2) ?? run("/bin/ps", ["-Aceo", "pcpu=,rss=,comm="], seconds: 2)
        }
        if includeApps, let listing = await Task.detached(operation: list).value {
            let busiest = parseProcesses(listing)
            result["busiestByCpu"] = busiest.cpu
            result["busiestByMemory"] = busiest.memory
        }
        return result
    }
}

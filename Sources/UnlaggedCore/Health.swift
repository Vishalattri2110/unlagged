import Foundation

public enum MemoryPressure: Int, Sendable {
    case normal = 1, high = 2, critical = 4

    public static func current() -> MemoryPressure {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0
        else { return .normal }
        return MemoryPressure(rawValue: Int(level)) ?? .normal
    }
}

public struct BatteryHealth: Sendable, Equatable {
    public let condition: String
    public let cycles: Int?
    public let capacity: String?

    public var needsService: Bool {
        let text = condition.lowercased()
        return ["service", "poor", "replace", "check"].contains { text.contains($0) }
    }

    public static func load() -> BatteryHealth? {
        Tool.run("/usr/sbin/system_profiler", ["SPPowerDataType", "-json"]).flatMap(parse)
    }

    static func parse(_ data: Data) -> BatteryHealth? {
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let entries = json?["SPPowerDataType"] as? [[String: Any]] ?? []
        for entry in entries {
            guard let info = entry["sppower_battery_health_info"] as? [String: Any],
                  let condition = info["sppower_battery_health"] as? String
            else { continue }
            return BatteryHealth(
                condition: condition, cycles: info["sppower_battery_cycle_count"] as? Int,
                capacity: info["sppower_battery_health_maximum_capacity"] as? String)
        }
        return nil
    }
}

/// One overall answer, always with the reasons behind it.
public struct HealthReport: Sendable {
    public enum Level: Int, Sendable { case good, attention, urgent }

    public let level: Level
    public let reasons: [String]

    public static func judge(
        disk: DiskSpace?, pressure: MemoryPressure, heat: ProcessInfo.ThermalState,
        battery: BatteryHealth?
    ) -> HealthReport {
        var level = Level.good
        var reasons: [String] = []
        func add(_ found: Level, _ reason: String) {
            if found.rawValue > level.rawValue { level = found }
            reasons.append(reason)
        }
        if let disk, disk.total > 0 {
            let share = Double(disk.free) / Double(disk.total)
            if share < 0.05 {
                add(.urgent, "The disk is almost full.")
            } else if share < 0.1 {
                add(.attention, "Less than 10% of the disk is free.")
            }
        }
        switch pressure {
        case .normal: break
        case .high: add(.attention, "Memory is running short.")
        case .critical: add(.urgent, "Memory has nearly run out.")
        }
        switch heat {
        case .serious: add(.attention, "Your Mac is hot and may slow down.")
        case .critical: add(.urgent, "Your Mac is very hot. Let it cool.")
        default: break
        }
        if battery?.needsService == true { add(.attention, "The battery may need service.") }
        return HealthReport(level: level, reasons: reasons)
    }
}

public struct ConnectedDevice: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let kind: String
    public let battery: String?

    public static func load() -> [ConnectedDevice] {
        Tool.run("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"]).map(parse) ?? []
    }

    static func parse(_ data: Data) -> [ConnectedDevice] {
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let controllers = json?["SPBluetoothDataType"] as? [[String: Any]] ?? []
        let connected = controllers.flatMap { $0["device_connected"] as? [[String: Any]] ?? [] }
        return connected.flatMap { entry in
            entry.compactMap { name, value -> ConnectedDevice? in
                guard let details = value as? [String: Any] else { return nil }
                let charge = ["device_batteryLevelMain", "device_batteryLevelLeft"]
                    .compactMap { details[$0] as? String }.first
                return ConnectedDevice(
                    id: details["device_address"] as? String ?? name, name: name,
                    kind: details["device_minorType"] as? String ?? "", battery: charge)
            }
        }
        .sorted { $0.name < $1.name }
    }
}

/// Uses the internet speed test built into macOS, which talks to Apple's servers.
public struct SpeedResult: Sendable, Equatable {
    /// Megabits per second.
    public let down: Double
    public let up: Double

    public static func measure() -> SpeedResult? {
        Tool.run("/usr/bin/networkQuality", ["-c"]).flatMap(parse)
    }

    static func parse(_ data: Data) -> SpeedResult? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let down = (json["dl_throughput"] as? NSNumber)?.doubleValue,
              let up = (json["ul_throughput"] as? NSNumber)?.doubleValue, down > 0
        else { return nil }
        return SpeedResult(down: down / 1_000_000, up: up / 1_000_000)
    }
}

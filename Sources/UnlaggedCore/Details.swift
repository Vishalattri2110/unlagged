import CoreWLAN
import Foundation

/// Everything one app is using, with its helper processes added in.
public struct AppUsage: Identifiable, Sendable, Equatable {
    public let path: String
    public let name: String
    /// 100 is one processor core.
    public let processor: Double
    /// Approximate: memory shared between processes is counted more than once.
    public let memory: Int64
    public var id: String { path }

    public static func load() -> [AppUsage] {
        guard let data = Tool.run("/bin/ps", ["-Axo", "pid=,pcpu=,rss=,comm="]) else { return [] }
        return group(SystemMonitor.parse(String(decoding: data, as: UTF8.self)))
    }

    /// Browsers and editors run many helpers inside one app, so go by the outermost app.
    static func group(_ processes: [BusyProcess]) -> [AppUsage] {
        var totals: [String: (processor: Double, memory: Int64)] = [:]
        for process in processes {
            guard let end = process.name.range(of: ".app/") else { continue }
            let path = String(process.name[..<end.lowerBound]) + ".app"
            let old = totals[path] ?? (0, 0)
            totals[path] = (old.processor + process.processor, old.memory + process.memory)
        }
        return totals.map { path, total in
            let file = (path as NSString).lastPathComponent
            return AppUsage(
                path: path, name: (file as NSString).deletingPathExtension,
                processor: total.processor, memory: total.memory)
        }
        .sorted { $0.memory > $1.memory }
    }
}

public enum MacInfo {
    public static var chip: String { text("machdep.cpu.brand_string") ?? "Processor" }

    /// When the Mac last started, counting time asleep.
    public static var started: Date? {
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0, time.tv_sec > 0
        else { return nil }
        return Date(timeIntervalSince1970: Double(time.tv_sec))
    }

    /// Disk space standing in for memory.
    public static var swapUsed: Int64 {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return 0 }
        return Int64(usage.xsu_used)
    }

    private static func text(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return nil }
        return String(cString: bytes)
    }
}

public enum WiFiSafety: Sendable, Equatable {
    case open, outdated, good, unknown

    /// Nil when Wi-Fi is off or not connected.
    public static func current() -> WiFiSafety? {
        guard let link = CWWiFiClient.shared().interface(), link.powerOn(),
              link.wlanChannel() != nil
        else { return nil }
        return rate(link.security().rawValue)
    }

    /// Numbers are Apple's own codes for each kind of Wi-Fi security.
    static func rate(_ code: Int) -> WiFiSafety {
        switch code {
        case 0: return .open
        case 1, 2, 3, 6, 7, 8: return .outdated
        case 4, 5, 9, 10, 11, 12, 13, 14, 15: return .good
        default: return .unknown
        }
    }
}

public struct DiskShare: Identifiable, Sendable, Equatable {
    public let name: String
    public let bytes: Int64
    public var id: String { name }
}

extension DiskScanner {
    /// Splits used space into familiar folders. Reading them can take a minute.
    public func diskShares(used: Int64) -> [DiskShare] {
        let folders = ["Documents", "Desktop", "Downloads", "Movies", "Music", "Pictures", "Library"]
        var shares = folders.map {
            DiskShare(name: $0, bytes: Self.size(of: home.appendingPathComponent($0)))
        }
        shares.append(DiskShare(name: "Applications", bytes: applications.reduce(Int64(0)) {
            $0 + Self.size(of: $1)
        }))
        let counted = shares.reduce(Int64(0)) { $0 + $1.bytes }
        shares = shares.filter { $0.bytes > 0 }.sorted { $0.bytes > $1.bytes }
        if used > counted {
            shares.append(DiskShare(name: "macOS and everything else", bytes: used - counted))
        }
        return shares
    }
}

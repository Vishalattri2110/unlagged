import Foundation

/// A folder that a build tool can recreate, recognized by a file beside it.
struct BuildRule: Sendable {
    let folder: String
    let markers: [String]

    static let gradle = [
        "build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts",
    ]

    static let all = [
        BuildRule(folder: "node_modules", markers: ["package.json"]),
        BuildRule(folder: ".next", markers: ["package.json"]),
        BuildRule(folder: ".dart_tool", markers: ["pubspec.yaml"]),
        BuildRule(folder: "build", markers: ["pubspec.yaml"] + gradle),
        BuildRule(folder: ".gradle", markers: gradle),
        BuildRule(folder: "Pods", markers: ["Podfile"]),
        BuildRule(folder: ".build", markers: ["Package.swift"]),
        BuildRule(folder: "target", markers: ["Cargo.toml"]),
        BuildRule(folder: "vendor", markers: ["composer.lock"]),
        BuildRule(folder: ".venv", markers: ["requirements.txt", "pyproject.toml"]),
        BuildRule(folder: "venv", markers: ["requirements.txt", "pyproject.toml"]),
    ]

    static let folderNames = Set(all.map(\.folder))

    /// True when the folder has a known name and its project file sits beside it.
    static func matches(name: String, inside parent: String) -> Bool {
        guard folderNames.contains(name) else { return false }
        return all.contains { rule in
            rule.folder == name && rule.markers.contains {
                FileManager.default.fileExists(atPath: "\(parent)/\($0)")
            }
        }
    }
}

public struct DeveloperScan: Codable, Sendable {
    /// Build folders inside projects. `modified` is when the project was last worked on.
    public var projects: [CleanItem] = []
    /// Downloads shared by every project.
    public var shared: [CleanItem] = []

    public init(projects: [CleanItem] = [], shared: [CleanItem] = []) {
        self.projects = projects
        self.shared = shared
    }
}

extension DiskScanner {
    public func scanDeveloper() -> DeveloperScan {
        let guardrail = safety
        var projects: [CleanItem] = []

        func collect(in folder: URL) {
            for name in BuildRule.folderNames {
                let url = folder.appendingPathComponent(name)
                guard BuildRule.matches(name: name, inside: folder.path),
                      FileManager.default.fileExists(atPath: url.path),
                      guardrail.allows(url, scope: .developer)
                else { continue }
                let bytes = Self.size(of: url)
                guard bytes > 0, !isTracked(url) else { continue }
                projects.append(CleanItem(
                    url: url, bytes: bytes, modified: lastWorked(on: folder)))
            }
        }

        for top in children(of: home) {
            let name = top.lastPathComponent
            if name.hasPrefix(".") || name == "Library" || name == "Applications" { continue }
            let isFolder = try? top.resourceValues(forKeys: [.isDirectoryKey]).isDirectory
            guard isFolder == true, !Self.isFlutterSDK(top) else { continue }
            collect(in: top)
            guard let walker = FileManager.default.enumerator(
                at: top, includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in true })
            else { continue }
            for case let url as URL in walker {
                guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
                else { continue }
                let parent = url.deletingLastPathComponent().path
                if url.lastPathComponent == "node_modules" || Self.isFlutterSDK(url)
                    || BuildRule.matches(name: url.lastPathComponent, inside: parent) {
                    walker.skipDescendants()
                    continue
                }
                collect(in: url)
            }
        }

        let shared = SafetyGuard.developerCaches.compactMap { path -> CleanItem? in
            let url = home.appendingPathComponent(path)
            guard guardrail.allows(url, scope: .developer) else { return nil }
            let bytes = Self.size(of: url)
            return bytes > 0 ? CleanItem(url: url, bytes: bytes) : nil
        }
        return DeveloperScan(
            projects: projects.sorted { $0.bytes > $1.bytes },
            shared: shared.sorted { $0.bytes > $1.bytes })
    }

    /// The Flutter SDK is made of projects too. Leave its working files alone.
    private static func isFlutterSDK(_ folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent("bin/flutter").path)
    }

    /// Newest sign of activity: git, the project file, or its main source folders.
    private func lastWorked(on project: URL) -> Date? {
        var signs = ["lib", "src", "app"] + Self.projectMarkers.filter { $0 != ".git" }
        if let repo = repository(containing: project) {
            signs += ["\(repo.path)/.git/index", "\(repo.path)/.git/logs/HEAD"]
        }
        return signs.compactMap { sign -> Date? in
            let path = sign.hasPrefix("/") ? sign : "\(project.path)/\(sign)"
            let details = try? FileManager.default.attributesOfItem(atPath: path)
            return details?[.modificationDate] as? Date
        }.max()
    }

    private func repository(containing folder: URL) -> URL? {
        var current = folder
        while current.pathComponents.count > home.pathComponents.count {
            if FileManager.default.fileExists(atPath: current.appendingPathComponent(".git").path) {
                return current
            }
            current = current.deletingLastPathComponent()
        }
        return nil
    }

    /// Some teams commit folders like Pods or vendor. Those are source, not clutter.
    func isTracked(_ url: URL) -> Bool {
        let parent = url.deletingLastPathComponent()
        guard repository(containing: parent) != nil else { return false }
        guard let git = Tool.git, let output = Tool.run(git, [
            // Stops a project's own git settings from launching a program.
            "-c", "core.fsmonitor=false",
            "-C", parent.path, "ls-files", "--", url.lastPathComponent,
        ]) else { return true }
        return !output.isEmpty
    }
}

enum Tool {
    static let git = [
        "/Library/Developer/CommandLineTools/usr/bin/git",
        "/Applications/Xcode.app/Contents/Developer/usr/bin/git",
        "/opt/homebrew/bin/git",
        "/usr/local/bin/git",
    ].first { FileManager.default.isExecutableFile(atPath: $0) }

    /// Standard output, or nil if the program couldn't start or reported an error.
    static func run(_ path: String, _ arguments: [String]) -> Data? {
        guard let result = execute(path, arguments), result.status == 0 else { return nil }
        return result.output
    }

    static func execute(_ path: String, _ arguments: [String]) -> (status: Int32, output: Data)? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, data)
    }
}

// MARK: Simulators

public struct Simulator: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let system: String
    public let bytes: Int64
    public let lastUsed: Date?
    public let isRunning: Bool
    /// False when the iOS version it needs is no longer installed.
    public let isAvailable: Bool
}

public enum SimulatorStore {
    private struct Listing: Decodable {
        let devices: [String: [Device]]
    }

    private struct Device: Decodable {
        let udid: String
        let name: String
        let state: String
        let isAvailable: Bool?
        let dataPathSize: Int64?
        let lastBootedAt: String?
    }

    public static func load(home: URL) -> [Simulator] {
        let folder = home.appendingPathComponent("Library/Developer/CoreSimulator/Devices")
        guard FileManager.default.fileExists(atPath: folder.path),
              let data = Tool.run("/usr/bin/xcrun", ["simctl", "list", "devices", "-j"])
        else { return [] }
        return parse(data)
    }

    static func parse(_ data: Data) -> [Simulator] {
        guard let listing = try? JSONDecoder().decode(Listing.self, from: data) else { return [] }
        let dates = ISO8601DateFormatter()
        return listing.devices.flatMap { runtime, devices in
            devices.map { device in
                Simulator(
                    id: device.udid, name: device.name, system: systemName(runtime),
                    bytes: device.dataPathSize ?? 0,
                    lastUsed: device.lastBootedAt.flatMap(dates.date(from:)),
                    isRunning: device.state != "Shutdown",
                    isAvailable: device.isAvailable ?? true)
            }
        }
        .sorted { ($0.isAvailable ? 1 : 0, -$0.bytes) < ($1.isAvailable ? 1 : 0, -$1.bytes) }
    }

    /// "com.apple.CoreSimulator.SimRuntime.iOS-17-2" becomes "iOS 17.2".
    static func systemName(_ runtime: String) -> String {
        let parts = (runtime.split(separator: ".").last ?? "").split(separator: "-")
        guard let system = parts.first else { return runtime }
        return "\(system) \(parts.dropFirst().joined(separator: "."))"
    }

    /// Permanent: Apple's tool has no Trash. Returns the ones it deleted.
    public static func delete(_ simulators: [Simulator]) -> Set<String> {
        var deleted = Set<String>()
        for simulator in simulators
        where !simulator.isRunning && UUID(uuidString: simulator.id) != nil {
            if Tool.run("/usr/bin/xcrun", ["simctl", "delete", simulator.id]) != nil {
                deleted.insert(simulator.id)
            }
        }
        return deleted
    }
}

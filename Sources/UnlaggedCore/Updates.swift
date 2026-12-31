import Foundation

public struct AppUpdate: Identifiable, Sendable {
    public let app: InstalledApp
    public let latest: String
    /// Set for App Store apps. Other apps update themselves when opened.
    public let storePage: URL?
    public var id: String { app.id }
}

public struct UpdateReport: Sendable {
    public var updates: [AppUpdate] = []
    public var currentCount = 0
    public var failed: [String] = []
    /// Apps that don't publish an address Unlagged can check.
    public var unsupported: [String] = []

    public init() {}
}

/// Asks the App Store, or the update address inside each app, for its latest version.
/// Sends no information beyond the request itself. Downloads and installs nothing.
public struct UpdateChecker: Sendable {
    enum Source: Equatable {
        case appStore
        case developer(URL)
        case none
    }

    private enum Outcome: Sendable {
        case update(AppUpdate)
        case current
        case failed(String)
        case unsupported(String)
    }

    public init() {}

    public func check(_ apps: [InstalledApp]) async -> UpdateReport {
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 15
        settings.timeoutIntervalForResource = 30
        let session = URLSession(configuration: settings)
        defer { session.finishTasksAndInvalidate() }

        var report = UpdateReport()
        await withTaskGroup(of: Outcome.self) { group in
            var waiting = apps.makeIterator()
            for _ in 0..<6 {
                if let app = waiting.next() { group.addTask { await Self.look(up: app, session) } }
            }
            for await outcome in group {
                switch outcome {
                case .update(let update): report.updates.append(update)
                case .current: report.currentCount += 1
                case .failed(let name): report.failed.append(name)
                case .unsupported(let name): report.unsupported.append(name)
                }
                if let app = waiting.next() { group.addTask { await Self.look(up: app, session) } }
            }
        }
        report.updates.sort {
            $0.app.name.localizedCaseInsensitiveCompare($1.app.name) == .orderedAscending
        }
        report.failed.sort()
        report.unsupported.sort()
        return report
    }

    static func source(of app: InstalledApp) -> Source {
        let receipt = app.url.appendingPathComponent("Contents/_MASReceipt/receipt")
        if FileManager.default.fileExists(atPath: receipt.path) { return .appStore }
        guard let text = info(of: app)["SUFeedURL"] as? String, let url = URL(string: text),
              url.scheme?.lowercased() == "https"
        else { return .none }
        return .developer(url)
    }

    private static func info(of app: InstalledApp) -> [String: Any] {
        guard let data = try? Data(contentsOf: app.url.appendingPathComponent("Contents/Info.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil)
        else { return [:] }
        return plist as? [String: Any] ?? [:]
    }

    private static func look(up app: InstalledApp, _ session: URLSession) async -> Outcome {
        switch source(of: app) {
        case .none:
            return .unsupported(app.name)

        case .appStore:
            var address = URLComponents(string: "https://itunes.apple.com/lookup")!
            address.queryItems = [
                URLQueryItem(name: "bundleId", value: app.bundleID),
                URLQueryItem(name: "entity", value: "macSoftware"),
                URLQueryItem(name: "country", value: Locale.current.region?.identifier ?? "US"),
            ]
            guard let url = address.url, let data = await fetch(url, session),
                  let entry = storeEntry(from: data)
            else { return .failed(app.name) }
            guard isNewer(entry.version, than: app.version) else { return .current }
            return .update(AppUpdate(app: app, latest: entry.version, storePage: entry.page))

        case .developer(let url):
            guard let data = await fetch(url, session), let release = FeedReader.newest(in: data)
            else { return .failed(app.name) }
            let build = info(of: app)["CFBundleVersion"] as? String ?? app.version
            guard isNewer(release.build, than: build) else { return .current }
            return .update(AppUpdate(app: app, latest: release.name, storePage: nil))
        }
    }

    private static func fetch(_ url: URL, _ session: URLSession) async -> Data? {
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count < 20_000_000
        else { return nil }
        return data
    }

    static func storeEntry(from data: Data) -> (version: String, page: URL?)? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entry = (json["results"] as? [[String: Any]])?.first,
              let version = entry["version"] as? String
        else { return nil }
        let page = (entry["trackViewUrl"] as? String).flatMap(URL.init(string:))
        return (version, page?.host == "apps.apple.com" ? page : nil)
    }

    /// Compares "2.10" and "2.9" by number. A test version ranks below its release.
    static func isNewer(_ left: String, than right: String) -> Bool {
        func parts(_ text: String) -> [String] {
            text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        }
        let a = parts(left), b = parts(right)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : "0"
            let y = index < b.count ? b[index] : "0"
            if x == y { continue }
            switch (Int(x), Int(y)) {
            case let (x?, y?): if x != y { return x > y }
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return x.compare(y, options: .numeric) == .orderedDescending
            }
        }
        return false
    }
}

/// Reads the release list format that many Mac apps publish for their updates.
final class FeedReader: NSObject, XMLParserDelegate {
    struct Release {
        var build = ""
        var name = ""
        var minimumSystem = ""
        var skip = false
    }

    private var releases: [Release] = []
    private var current: Release?
    private var text = ""

    static func newest(in data: Data) -> Release? {
        let reader = FeedReader()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        parser.parse()
        let system = ProcessInfo.processInfo.operatingSystemVersion
        let running = "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"
        return reader.releases
            .filter { !$0.skip && !$0.build.isEmpty }
            .filter { !UpdateChecker.isNewer($0.minimumSystem, than: running) }
            .max { UpdateChecker.isNewer($1.build, than: $0.build) }
    }

    func parser(
        _ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
        qualifiedName: String?, attributes: [String: String]
    ) {
        text = ""
        if element == "item" { current = Release() }
        guard element == "enclosure", current != nil else { return }
        if let build = attributes["sparkle:version"] { current?.build = build }
        if let name = attributes["sparkle:shortVersionString"] { current?.name = name }
        if let system = attributes["sparkle:os"], system != "macos" { current?.skip = true }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(
        _ parser: XMLParser, didEndElement element: String, namespaceURI: String?,
        qualifiedName: String?
    ) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch element {
        case "sparkle:version": current?.build = value
        case "sparkle:shortVersionString": current?.name = value
        case "sparkle:minimumSystemVersion": current?.minimumSystem = value
        case "sparkle:channel": current?.skip = true  // Test versions people opt in to.
        case "item":
            if var release = current {
                if release.name.isEmpty { release.name = release.build }
                releases.append(release)
            }
            current = nil
        default: break
        }
        text = ""
    }
}

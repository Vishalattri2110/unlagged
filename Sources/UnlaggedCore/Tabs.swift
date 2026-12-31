import Foundation

public struct BrowserTab: Identifiable, Codable, Sendable, Equatable {
    public let browser: String
    public let window: String
    public let index: Int
    public let title: String
    public let url: String
    public var id: String { "\(browser) \(window) \(index) \(url)" }

    /// Every tab after the first with the same address in the same browser.
    public static func duplicates(_ tabs: [BrowserTab]) -> Set<String> {
        var seen = Set<String>()
        var extra = Set<String>()
        for tab in tabs where !tab.url.isEmpty {
            if !seen.insert("\(tab.browser) \(tab.url)").inserted { extra.insert(tab.id) }
        }
        return extra
    }
}

public struct TabReport: Decodable, Sendable {
    public var tabs: [BrowserTab] = []
    /// Browsers that didn't answer, usually because access wasn't allowed.
    public var failed: [String] = []
    public init() {}
}

/// Asks browsers that are already open. Addresses stay in memory and aren't saved.
public enum TabBridge {
    public static let browsers: [(id: String, name: String)] = [
        ("com.apple.Safari", "Safari"),
        ("com.google.Chrome", "Google Chrome"),
        ("com.brave.Browser", "Brave"),
        ("com.microsoft.edgemac", "Microsoft Edge"),
        ("com.operasoftware.Opera", "Opera"),
        ("com.vivaldi.Vivaldi", "Vivaldi"),
    ]

    static let listScript = """
    function run(argv) {
      const tabs = [], failed = [];
      for (const id of argv) {
        try {
          const app = Application(id), safari = id === "com.apple.Safari";
          for (const win of app.windows()) {
            if (!safari) {
              let mode = "";
              try { mode = win.mode(); } catch (error) {}
              if (mode === "incognito") continue;
            }
            let urls;
            try { urls = win.tabs.url(); } catch (error) { continue; }
            const titles = safari ? win.tabs.name() : win.tabs.title();
            const key = String(win.id());
            urls.forEach((url, i) => tabs.push({
              browser: id, window: key, index: i, title: titles[i] || "", url: url || ""
            }));
          }
        } catch (error) { failed.push(id); }
      }
      return JSON.stringify({tabs: tabs, failed: failed});
    }
    """

    /// Works from the last tab back so positions stay right, and skips any tab
    /// whose address no longer matches.
    static let closeScript = """
    function run(argv) {
      const app = Application(argv[0]), done = [];
      for (const want of JSON.parse(argv[1])) {
        try {
          const win = app.windows().find(item => String(item.id()) === want.window);
          const tab = win.tabs[want.index];
          if (tab.url() === want.url) { tab.close(); done.push(want); }
        } catch (error) {}
      }
      return JSON.stringify(done);
    }
    """

    public static func list(_ browsers: [String]) -> TabReport? {
        guard !browsers.isEmpty else { return TabReport() }
        return script(listScript, browsers)
            .flatMap { try? JSONDecoder().decode(TabReport.self, from: $0) }
    }

    /// Returns the identifiers of tabs that closed.
    public static func close(_ tabs: [BrowserTab]) -> Set<String> {
        var closed = Set<String>()
        for (browser, group) in Dictionary(grouping: tabs, by: \.browser) {
            guard let request = try? JSONEncoder().encode(closingOrder(group)),
                  let output = script(closeScript, [browser, String(decoding: request, as: UTF8.self)]),
                  let done = try? JSONDecoder().decode([BrowserTab].self, from: output)
            else { continue }
            closed.formUnion(done.map(\.id))
        }
        return closed
    }

    static func closingOrder(_ tabs: [BrowserTab]) -> [BrowserTab] {
        tabs.sorted { ($0.window, $1.index) < ($1.window, $0.index) }
    }

    private static func script(_ text: String, _ arguments: [String]) -> Data? {
        Tool.run("/usr/bin/osascript", ["-l", "JavaScript", "-e", text] + arguments)
    }
}

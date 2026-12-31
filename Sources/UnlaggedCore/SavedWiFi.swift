import CoreWLAN
import Foundation

public enum SavedWiFi {
    static let tool = "/usr/sbin/networksetup"

    public static func interface() -> String? { CWWiFiClient.shared().interface()?.interfaceName }

    /// Nil when this Mac has no Wi-Fi or macOS wouldn't share the list.
    public static func list() -> [String]? {
        guard let interface = interface() else { return nil }
        return Tool.run(tool, ["-listpreferredwirelessnetworks", interface]).map(parse)
    }

    /// The first line is a heading. Names may contain spaces, so keep them whole.
    static func parse(_ data: Data) -> [String] {
        String(decoding: data, as: UTF8.self)
            .split(separator: "\n").dropFirst()
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Names reach the shell through "quoted form", so odd characters in a
    /// network's name can't be run as commands.
    static let removeScript = """
    on run argv
        set commands to {}
        repeat with position from 2 to count of argv
            set end of commands to "/usr/sbin/networksetup -removepreferredwirelessnetwork " & ¬
                quoted form of (item 1 of argv) & " " & quoted form of (item position of argv)
        end repeat
        set AppleScript's text item delimiters to " ; "
        do shell script (commands as text) with administrator privileges
    end run
    """

    /// macOS asks for the password once. The caller lists again to see what went.
    public static func remove(_ names: [String]) -> Bool {
        guard let interface = interface(), !names.isEmpty else { return false }
        return Tool.run("/usr/bin/osascript", ["-e", removeScript, interface] + names) != nil
    }
}

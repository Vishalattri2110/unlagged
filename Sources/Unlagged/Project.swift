import Foundation

enum ProjectLinks {
    static let home = URL(string: "https://github.com/snad1/unlagged")!
    static let issues = home.appendingPathComponent("issues")
    static let roadmap = home.appendingPathComponent("blob/main/ROADMAP.md")
}

/// The app was called Tideline until version 0.14. Its history and ignore list
/// are copied once, so nothing is lost with the new name.
enum EarlierVersion {
    static func bringSettingsOver() {
        let settings = UserDefaults.standard
        guard !settings.bool(forKey: "checkedEarlierVersion") else { return }
        settings.set(true, forKey: "checkedEarlierVersion")
        guard let old = settings.persistentDomain(forName: "local.tideline.app") else { return }
        for key in ["history", "ignoredPaths", "lastCheckup", "showMenuBar", "menuBarFreeSpace",
                    "helperTopic", "helperAlerts", "frozenAlerts", "warnLowSpace", "weeklyReminder"] where settings.object(forKey: key) == nil {
            if let value = old[key] { settings.set(value, forKey: key) }
        }
    }
}

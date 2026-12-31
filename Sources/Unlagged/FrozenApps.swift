import AppKit
import ApplicationServices

/// Finds apps that have stopped answering. macOS allows this only for apps
/// with Accessibility access, so it stays off until switched on in Settings.
enum FrozenApps {
    static var isAllowed: Bool { AXIsProcessTrusted() }

    static func askForAccess() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    /// An app counts as frozen only if it misses two checks five seconds apart.
    static func find() async -> Set<pid_t> {
        let ids = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.isFinishedLaunching && $0 != .current }
            .map(\.processIdentifier)
        let suspects = await silent(ids)
        guard !suspects.isEmpty else { return [] }
        try? await Task.sleep(nanoseconds: 5_000_000_000)
        return Set(await silent(suspects))
    }

    private static func silent(_ ids: [pid_t]) async -> [pid_t] {
        await Task.detached {
            ids.filter { id in
                let app = AXUIElementCreateApplication(id)
                AXUIElementSetMessagingTimeout(app, 2)
                var value: CFTypeRef?
                return AXUIElementCopyAttributeValue(
                    app, kAXWindowsAttribute as CFString, &value) == .cannotComplete
            }
        }.value
    }
}

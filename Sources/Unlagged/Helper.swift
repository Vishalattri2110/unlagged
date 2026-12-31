import AppKit
import SwiftUI

/// Keeps the menu bar helper running after the main window closes.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by the first Unlagged view on screen, since only views can open windows.
    @MainActor static var openMain: (() -> Void)?

    private var showsMenuBar: Bool {
        UserDefaults.standard.object(forKey: "showMenuBar") as? Bool ?? true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(windowsChanged),
            name: NSWindow.willCloseNotification, object: nil)
        center.addObserver(
            self, selector: #selector(windowsChanged),
            name: NSWindow.didBecomeKeyNotification, object: nil)
        // macOS may remember that the window was closed last time. Open it anyway.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.showMainIfNeeded() }
    }

    /// Runs when Unlagged is opened again from Finder, Spotlight or the Dock.
    func applicationShouldHandleReopen(
        _ sender: NSApplication, hasVisibleWindows: Bool
    ) -> Bool {
        showMainIfNeeded()
        return true
    }

    private var hasWindow: Bool {
        NSApp.windows.contains {
            $0.styleMask.contains(.titled) && ($0.isVisible || $0.isMiniaturized)
        }
    }

    private func showMainIfNeeded() {
        guard !hasWindow else { return }
        NSApp.setActivationPolicy(.regular)
        MainActor.assumeIsolated { Self.openMain?() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !showsMenuBar
    }

    /// The Dock icon shows only while a Unlagged window is open.
    @objc private func windowsChanged() {
        DispatchQueue.main.async {
            let wanted: NSApplication.ActivationPolicy =
                self.hasWindow || !self.showsMenuBar ? .regular : .accessory
            if NSApp.activationPolicy() != wanted { NSApp.setActivationPolicy(wanted) }
        }
    }
}

/// Blacks out every screen and ignores the keyboard so you can wipe both clean.
@MainActor
final class WipeDown {
    static let shared = WipeDown()

    private final class Cover: NSWindow {
        override var canBecomeKey: Bool { true }
    }

    private var covers: [NSWindow] = []
    private var monitor: Any?
    private var timer: Timer?
    private var oldOptions: NSApplication.PresentationOptions = []

    func start() {
        guard covers.isEmpty else { return }
        oldOptions = NSApp.presentationOptions
        NSApp.activate(ignoringOtherApps: true)
        NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching]
        for screen in NSScreen.screens {
            let cover = Cover(
                contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            cover.isReleasedWhenClosed = false
            cover.level = .screenSaver
            cover.backgroundColor = .black
            cover.contentView = NSHostingView(rootView: ZStack {
                Color.black
                Text("Wipe away. Press Esc when you're done, or wait two minutes.")
                    .foregroundStyle(Color(white: 0.45))
            })
            cover.setFrame(screen.frame, display: true)
            cover.makeKeyAndOrderFront(nil)
            covers.append(cover)
        }
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]
        ) { event in
            if event.type == .keyDown, event.keyCode == 53 {
                Task { @MainActor in WipeDown.shared.stop() }
            }
            return nil
        }
        // A way out even if the keyboard isn't working.
        timer = Timer.scheduledTimer(withTimeInterval: 120, repeats: false) { _ in
            Task { @MainActor in WipeDown.shared.stop() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        covers.forEach { $0.close() }
        covers = []
        NSApp.presentationOptions = oldOptions
    }
}

/// The icon at the top of the screen. It's always present, so it can reopen the window.
struct MenuBarLabel: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @AppStorage("menuBarFreeSpace") private var showsFreeSpace = false

    var body: some View {
        HStack {
            Image(systemName: "water.waves").accessibilityLabel("Unlagged")
            if showsFreeSpace, let disk = model.disk { Text(disk.free.fileSize) }
        }
        .onAppear { AppDelegate.openMain = { openWindow(id: "main") } }
    }
}

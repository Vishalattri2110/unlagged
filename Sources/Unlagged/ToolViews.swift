import AppKit
import SwiftUI
import UnlaggedCore

// MARK: Browser tabs

struct TabsView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirming = false

    private var chosen: [BrowserTab] { model.tabs.filter { model.selection.contains($0.id) } }

    var body: some View {
        let repeated = BrowserTab.duplicates(model.tabs)
        VStack(spacing: 0) {
            if model.tabs.isEmpty {
                EmptyState(title: title, message: message, action: "Look") {
                    Task { await model.scanTabs() }
                }
            } else {
                if !model.tabsFailed.isEmpty {
                    Text("Couldn't read \(model.tabsFailed.joined(separator: ", ")). "
                         + "Allow it in System Settings, Privacy & Security, Automation.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                }
                List {
                    ForEach(TabBridge.browsers, id: \.id) { browser in
                        let tabs = model.tabs.filter { $0.browser == browser.id }
                        if !tabs.isEmpty {
                            SwiftUI.Section("\(browser.name), \(counted(tabs.count, "tab"))") {
                                ForEach(tabs) { row($0, repeated: repeated.contains($0.id)) }
                            }
                        }
                    }
                }
                Divider()
                HStack(spacing: 12) {
                    if let busy = model.busy {
                        ProgressView().controlSize(.small)
                        Text(busy)
                    } else {
                        Text("\(counted(chosen.count, "tab")) selected").monospacedDigit()
                    }
                    Spacer()
                    Button("Select duplicates") { model.selection = repeated }
                        .disabled(repeated.isEmpty)
                    Button("Look again") { Task { await model.scanTabs() } }
                    Button("Close tabs") { confirming = true }
                        .buttonStyle(.borderedProminent).disabled(chosen.isEmpty)
                }
                .disabled(model.busy != nil)
                .padding(14)
            }
        }
        .navigationTitle("Browser tabs")
        .confirmationDialog("Close \(counted(chosen.count, "tab"))?", isPresented: $confirming) {
            Button("Close", role: .destructive) {
                let tabs = chosen
                Task { await model.closeTabs(tabs) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Anything typed into a page and not saved will be lost. "
                 + "You can usually reopen tabs from the browser's History menu.")
        }
    }

    private var title: String {
        if !model.tabsFailed.isEmpty { return "Browsers didn't answer" }
        return model.tabsScanned ? "No open tabs" : "Tidy your browser tabs"
    }

    private var message: String {
        if !model.tabsFailed.isEmpty {
            return "Allow Unlagged to control your browser in System Settings, "
                + "Privacy & Security, Automation."
        }
        if model.tabsScanned { return "Open a browser, then look again." }
        return "Lists tabs in Safari, Chrome, Brave, Edge, Opera and Vivaldi, and finds duplicates. "
            + "Fewer tabs means more free memory."
    }

    private func row(_ tab: BrowserTab, repeated: Bool) -> some View {
        HStack(spacing: 12) {
            Toggle("Select \(tab.title)", isOn: Binding(
                get: { model.selection.contains(tab.id) },
                set: { on in
                    if on { model.selection.insert(tab.id) } else { model.selection.remove(tab.id) }
                }))
                .labelsHidden()
            VStack(alignment: .leading, spacing: 2) {
                Text(tab.title.isEmpty ? "Untitled" : tab.title).lineLimit(1)
                Text(URL(string: tab.url)?.host ?? tab.url)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if repeated { Text("Duplicate").font(.caption).foregroundStyle(Theme.sea) }
        }
        .padding(.vertical, 2)
    }
}

// MARK: Saved Wi-Fi

struct WiFiView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirming = false

    private var chosen: [String] { model.networks.filter { model.selection.contains($0) } }

    var body: some View {
        VStack(spacing: 0) {
            if model.networks.isEmpty {
                EmptyState(
                    title: model.networksScanned ? "No saved networks" : "Forget old Wi-Fi networks",
                    message: model.networksScanned
                        ? "macOS didn't list any. Check System Settings, Wi-Fi, Advanced."
                        : "Your Mac joins saved networks by itself. Removing old public ones is safer.",
                    action: "Show") { Task { await model.loadNetworks() } }
            } else {
                List(model.networks, id: \.self) { name in
                    Toggle(name, isOn: Binding(
                        get: { model.selection.contains(name) },
                        set: { on in
                            if on { model.selection.insert(name) } else { model.selection.remove(name) }
                        }))
                }
                Divider()
                HStack(spacing: 12) {
                    if let busy = model.busy {
                        ProgressView().controlSize(.small)
                        Text(busy)
                    } else if model.networksKept {
                        Text("Some networks weren't removed.")
                    } else {
                        Text("\(counted(chosen.count, "network")) selected").monospacedDigit()
                    }
                    Spacer()
                    Button("Forget…") { confirming = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(chosen.isEmpty || model.busy != nil)
                }
                .padding(14)
            }
        }
        .navigationTitle("Wi-Fi networks")
        .confirmationDialog("Forget \(counted(chosen.count, "network"))?", isPresented: $confirming) {
            Button("Forget", role: .destructive) {
                let names = chosen
                Task { await model.forgetNetworks(names) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You may need the Wi-Fi password to join again. If you use iCloud Keychain, your "
                 + "other devices may forget them too. macOS will ask for your Mac password.")
        }
    }
}

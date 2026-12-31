import AppKit
import SwiftUI
import UnlaggedCore

// MARK: Downloads

struct DownloadsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if model.downloads.isEmpty {
                EmptyState(
                    title: model.downloadsScanned ? "Downloads is tidy" : "Sort through Downloads",
                    message: model.downloadsScanned
                        ? "No installers or files older than 30 days."
                        : "Finds installers, files older than 30 days and opened Mail attachments.",
                    action: "Scan") { Task { await model.scanDownloads() } }
            } else {
                List {
                    ForEach(model.downloads) { group in
                        DisclosureGroup {
                            ForEach(group.items) { ItemRow(item: $0) }
                        } label: { GroupHeader(group: group) }
                    }
                }
                RemovalBar(
                    items: model.downloads.flatMap(\.items)
                        .filter { model.selection.contains($0.id) },
                    scope: .downloads,
                    warning: "Check you don't need these.") {
                    Button("Scan again") { Task { await model.scanDownloads() } }
                }
            }
        }
        .navigationTitle("Downloads")
    }
}

// MARK: Duplicates

struct DuplicatesView: View {
    @EnvironmentObject var model: AppModel

    private var removable: [CleanItem] {
        model.duplicates.flatMap { $0.removable(selected: model.selection) }
    }

    var body: some View {
        VStack(spacing: 0) {
            FolderBar()
            if model.duplicates.isEmpty {
                EmptyState(
                    title: model.duplicatesScanned ? "No duplicates" : "Find duplicate files",
                    message: model.duplicatesScanned
                        ? "No identical files over 1 MB were found."
                        : "Compares the contents of files over 1 MB. Code projects are skipped.",
                    action: "Scan") { Task { await model.scanDuplicates() } }
            } else {
                List {
                    ForEach(model.duplicates) { group in
                        DisclosureGroup {
                            ForEach(group.copies) { ItemRow(item: $0, showsFolder: true) }
                            if group.copies.allSatisfy({ model.selection.contains($0.id) }) {
                                Text("Untick one copy to keep. Nothing here will be moved until you do.")
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                        } label: {
                            HStack {
                                Text(group.copies.first?.name ?? "").lineLimit(1)
                                Text("\(group.copies.count) copies").foregroundStyle(.secondary)
                                Spacer()
                                Text("\(group.extraBytes.fileSize) extra").monospacedDigit()
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                RemovalBar(
                    items: removable, scope: .largeFiles,
                    warning: "One copy of each file stays where it is.") {
                    Button("Select all but the oldest") {
                        model.selection = Set(
                            model.duplicates.flatMap { $0.copies.dropFirst() }.map(\.id))
                    }
                    Button("Scan again") { Task { await model.scanDuplicates() } }
                }
            }
        }
        .navigationTitle("Duplicates")
    }
}

// MARK: Space map

struct SpaceView: View {
    @EnvironmentObject var model: AppModel

    private var largest: Int64 { model.spaceEntries.first?.bytes ?? 1 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { step(to: model.spaceFolder.deletingLastPathComponent()) } label: {
                    Label("Back", systemImage: "chevron.left")
                }
                .disabled(model.spaceFolder.path == model.spaceRoot.path || model.busy != nil)
                Text((model.spaceFolder.path as NSString).abbreviatingWithTildeInPath)
                    .lineLimit(1).truncationMode(.head)
                Spacer()
                Button("Choose folder…") { model.chooseSpaceFolder() }.disabled(model.busy != nil)
                Text(model.spaceEntries.reduce(Int64(0)) { $0 + $1.bytes }.fileSize).monospacedDigit()
            }
            .padding(12)
            Divider()
            if model.busy != nil || model.spaceEntries.isEmpty {
                EmptyState(
                    title: "See what fills your folders",
                    message: "Measuring everything can take a minute or two.",
                    action: "Measure") { step(to: model.spaceFolder) }
            } else {
                List(model.spaceEntries) { entry in
                    Button { if entry.canOpen { step(to: entry.url) } } label: { row(entry) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Show in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([entry.url])
                            }
                        }
                }
            }
        }
        .navigationTitle("Space map")
    }

    private func step(to folder: URL) { Task { await model.measure(folder) } }

    private func row(_ entry: SpaceEntry) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(entry.name).lineLimit(1).truncationMode(.middle)
                GeometryReader { space in
                    Capsule().fill(Theme.sea.opacity(entry.canOpen ? 0.85 : 0.4))
                        .frame(width: max(
                            3, space.size.width * CGFloat(Double(entry.bytes) / Double(largest))))
                }
                .frame(height: 6)
                .accessibilityHidden(true)
            }
            Text(entry.bytes.fileSize).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 80, alignment: .trailing)
            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                .opacity(entry.canOpen ? 1 : 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

// MARK: Leftovers

struct LeftoversView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if model.leftovers.isEmpty {
                EmptyState(
                    title: model.leftoversScanned ? "No leftovers" : "Find app leftovers",
                    message: model.leftoversScanned
                        ? "Nothing seems to belong to an app you removed."
                        : "Looks for data whose app is no longer on this Mac.",
                    action: "Scan") { Task { await model.scanLeftovers() } }
            } else {
                Text("Some of these may belong to command-line tools or apps kept elsewhere. "
                     + "Tick only names you recognize.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                List(model.leftovers) { ItemRow(item: $0) }
                RemovalBar(
                    items: model.leftovers.filter { model.selection.contains($0.id) },
                    scope: .leftovers,
                    warning: "Settings and saved data go too.") {
                    Button("Scan again") { Task { await model.scanLeftovers() } }
                }
            }
        }
        .navigationTitle("Leftovers")
    }
}

// MARK: Background items

struct BackgroundView: View {
    @EnvironmentObject var model: AppModel

    private var chosen: [CleanItem] {
        model.background
            .filter { $0.removable && model.selection.contains($0.id) }
            .map { CleanItem(url: $0.url, bytes: DiskScanner.size(of: $0.url)) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Programs that macOS starts for you in the background.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Open Login Items settings") { model.openLoginItems() }
            }
            .padding(12)
            Divider()
            if model.background.isEmpty {
                Text(model.backgroundLoaded ? "No background items found." : "Loading…")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.background) { row($0) }
                RemovalBar(
                    items: chosen, scope: .backgroundItems,
                    warning: "They stop starting the next time you log in.") { EmptyView() }
            }
        }
        .navigationTitle("Background items")
        .task { await model.loadBackground() }
    }

    private func row(_ item: BackgroundItem) -> some View {
        HStack(spacing: 12) {
            Toggle("Select \(item.label)", isOn: Binding(
                get: { model.selection.contains(item.id) },
                set: { on in
                    if on { model.selection.insert(item.id) } else { model.selection.remove(item.id) }
                }))
                .labelsHidden()
                .disabled(!item.removable)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.label)
                Text(item.program.isEmpty ? "No program listed" : item.program).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if item.programMissing {
                Label("Program not found", systemImage: "exclamationmark.triangle")
            } else if !item.removable {
                Text("View only").foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
    }
}

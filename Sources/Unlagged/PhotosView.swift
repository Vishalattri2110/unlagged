import AppKit
import SwiftUI
import UnlaggedCore

struct PhotosView: View {
    @EnvironmentObject var model: AppModel

    private var removable: [CleanItem] {
        model.photos.flatMap { $0.removable(selected: model.selection) }
    }

    private var chosenPhotos: [CleanItem] {
        model.photos.flatMap(\.copies).filter { model.selection.contains($0.id) }
    }

    /// Says how many photos failed or were skipped, so a partial result never
    /// looks like a complete one.
    private var problems: String {
        let failed = model.photoCopiesFailed.count
        let skipped = model.photoCopiesSkipped.count
        let total = model.photoCopies.count + failed
        var parts: [String] = []
        if failed > 0 {
            parts.append("\(failed) of \(total) \(total == 1 ? "photo" : "photos") failed")
        }
        if skipped > 0 {
            parts.append("\(skipped) animated \(skipped == 1 ? "image was" : "images were") skipped "
                + "(a copy would keep only the first frame)")
        }
        guard !parts.isEmpty else { return "" }
        return parts.joined(separator: "; ") + "."
    }

    private func clearCopies() {
        model.photoCopies = []
        model.photoCopiesSkipped = []
        model.photoCopiesFailed = []
    }

    var body: some View {
        VStack(spacing: 0) {
            FolderBar()
            if !model.photoCopies.isEmpty
                || !model.photoCopiesSkipped.isEmpty || !model.photoCopiesFailed.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: model.photoCopies.isEmpty
                        ? "exclamationmark.triangle" : "checkmark.seal")
                        .foregroundStyle(model.photoCopies.isEmpty ? .orange : Theme.sea)
                    VStack(alignment: .leading, spacing: 2) {
                        if model.photoCopies.isEmpty {
                            Text("No copies were made")
                            Text(problems)
                                .font(.callout).foregroundStyle(.orange)
                        } else {
                            Text("\(model.photoCopies.count) private "
                                + "\(model.photoCopies.count == 1 ? "copy" : "copies") made")
                            Text("No location or camera details remain in the copies. "
                                + "The originals are unchanged. Copies are saved at high quality (95%).")
                                .font(.callout).foregroundStyle(.secondary)
                            if !problems.isEmpty {
                                Text(problems)
                                    .font(.callout).foregroundStyle(.orange)
                            }
                        }
                    }
                    Spacer()
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting(model.photoCopies.map(\.copy))
                    }
                    .disabled(model.photoCopies.isEmpty)
                    Button("Done") { clearCopies() }
                }
                .padding(12)
                Divider()
            }
            if model.photos.isEmpty {
                EmptyState(
                    title: model.photosScanned ? "No similar photos" : "Find similar photos",
                    message: model.photosScanned
                        ? "No near-identical pictures were found in your folders."
                        : "Compares pictures in your folders. Your Apple Photos library isn't touched.",
                    action: "Scan") { Task { await model.scanPhotos() } }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 28) {
                        ForEach(model.photos) { PhotoGroupView(group: $0) }
                    }
                    .padding(16)
                }
                RemovalBar(
                    items: removable, scope: .largeFiles,
                    warning: "At least one photo from each group stays where it is.") {
                    Button("Select all but suggested") {
                        model.selection = Set(
                            model.photos.flatMap { $0.copies.dropFirst() }.map(\.id))
                    }
                    Button("Copy without private details") {
                        Task { await model.cleanPhotos(chosenPhotos) }
                    }
                    .disabled(chosenPhotos.isEmpty)
                    Button("Scan again") { Task { await model.scanPhotos() } }
                }
            }
        }
        .navigationTitle("Similar photos")
    }
}

private struct PhotoGroupView: View {
    @EnvironmentObject var model: AppModel
    let group: DuplicateGroup

    private var heading: String {
        guard let date = group.copies.first?.modified else { return "\(group.copies.count) photos" }
        return "\(group.copies.count) photos, "
            + date.formatted(date: .abbreviated, time: .shortened)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(heading).font(.headline)
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 170, maximum: 220), spacing: 14)],
                alignment: .leading, spacing: 14
            ) {
                ForEach(group.copies) { item in
                    PhotoTile(item: item, suggested: item.id == group.copies.first?.id)
                }
            }
            if group.copies.allSatisfy({ model.selection.contains($0.id) }) {
                Text("Untick one photo to keep. Nothing here will be moved until you do.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

private struct PhotoTile: View {
    @EnvironmentObject var model: AppModel
    let item: CleanItem
    let suggested: Bool

    private var chosen: Binding<Bool> {
        Binding(
            get: { model.selection.contains(item.id) },
            set: { on in
                if on { model.selection.insert(item.id) } else { model.selection.remove(item.id) }
            })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Thumbnail(url: item.url)
                .frame(height: 140)
                .frame(maxWidth: .infinity)
                .background(Color.primary.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay {
                    if chosen.wrappedValue {
                        RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.sea, lineWidth: 3)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { chosen.wrappedValue.toggle() }
            HStack {
                Toggle(isOn: chosen) {
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
                Button { NSWorkspace.shared.open(item.url) } label: {
                    Image(systemName: "arrow.up.forward.square")
                }
                .buttonStyle(.borderless)
                .help("Open full size")
                .accessibilityLabel("Open \(item.name) full size")
            }
            Text([item.note ?? "", item.bytes.fileSize].filter { !$0.isEmpty }.joined(separator: ", "))
                .font(.caption).foregroundStyle(.secondary)
            Text(suggested ? "Suggested to keep" : " ")
                .font(.caption.weight(.semibold)).foregroundStyle(Theme.sea)
        }
        .contextMenu {
            Button("Show in Finder") { model.reveal(item) }
            Button("Copy without private details") { Task { await model.cleanPhotos([item]) } }
            Button("Always ignore") { model.ignore(item) }
        }
    }
}

private struct Thumbnail: View {
    let url: URL
    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            } else if failed {
                Image(systemName: "photo").foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: url) {
            let url = self.url
            let loaded = await Task.detached(priority: .userInitiated) {
                PhotoPreview.load(url, longestSide: 440)
            }.value
            image = loaded
            failed = loaded == nil
        }
    }
}

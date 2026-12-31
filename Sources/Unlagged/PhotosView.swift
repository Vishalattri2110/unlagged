import AppKit
import SwiftUI
import UnlaggedCore

struct PhotosView: View {
    @EnvironmentObject var model: AppModel

    private var removable: [CleanItem] {
        model.photos.flatMap { $0.removable(selected: model.selection) }
    }

    var body: some View {
        VStack(spacing: 0) {
            FolderBar()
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

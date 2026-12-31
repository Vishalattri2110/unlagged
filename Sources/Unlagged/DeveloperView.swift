import SwiftUI
import UnlaggedCore

struct DeveloperView: View {
    private enum Page: String, CaseIterable {
        case projects = "Projects"
        case shared = "Shared caches"
        case simulators = "Simulators"
    }

    @EnvironmentObject var model: AppModel
    @State private var page = Page.projects
    @State private var idleDays = 0

    /// Only what is on screen can be removed, whatever was ticked before.
    private var shown: [CleanItem] {
        guard page == .projects else { return model.developer.shared }
        guard idleDays > 0 else { return model.developer.projects }
        let cutoff = Date().addingTimeInterval(-Double(idleDays) * 86_400)
        return model.developer.projects.filter { ($0.modified ?? .distantFuture) < cutoff }
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.developerScanned {
                HStack {
                    Picker("Show", selection: $page) {
                        ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                    Spacer()
                    if page == .projects {
                        Picker("Not worked on for", selection: $idleDays) {
                            Text("Any time").tag(0)
                            Text("30 days").tag(30)
                            Text("90 days").tag(90)
                            Text("6 months").tag(180)
                        }
                        .fixedSize()
                    }
                }
                .padding(12)
                Divider()
                if page == .simulators { SimulatorList() } else { folders }
            } else {
                EmptyState(
                    title: "Clean up after your projects",
                    message: "Finds dependencies and build folders your tools can recreate, "
                        + "plus shared caches and simulators.",
                    action: "Scan") { Task { await model.scanDeveloper() } }
            }
        }
        .navigationTitle("Developer")
        .onChange(of: page) { _ in model.selection = [] }
    }

    @ViewBuilder private var folders: some View {
        if shown.isEmpty {
            Text(idleDays > 0 && page == .projects
                 ? "No projects have been idle that long." : "Nothing to clear here.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(shown) { item in
                ItemRow(item: item, showsFolder: true, title: title(for: item))
            }
        }
        RemovalBar(
            items: shown.filter { model.selection.contains($0.id) }, scope: .developer,
            warning: page == .projects
                ? "You'll need to reinstall or rebuild. Save any finished app files kept in build folders."
                : "Your next build downloads these again.") {
            Button("Select all shown") { model.selection = Set(shown.map(\.id)) }
                .disabled(shown.isEmpty)
            Button("Scan again") { Task { await model.scanDeveloper() } }
        }
    }

    private func title(for item: CleanItem) -> String {
        guard page == .projects else { return item.name }
        return "\(item.url.deletingLastPathComponent().lastPathComponent): \(item.name)"
    }
}

private struct SimulatorList: View {
    @EnvironmentObject var model: AppModel
    @State private var confirming = false

    private var chosen: [Simulator] {
        model.simulators.filter { !$0.isRunning && model.selection.contains($0.id) }
    }

    private var chosenSize: String {
        chosen.reduce(Int64(0)) { $0 + $1.bytes }.fileSize
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.simulators.isEmpty {
                Text("No simulators found.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.simulators) { row($0) }
            }
            Divider()
            HStack(spacing: 12) {
                if let busy = model.busy {
                    ProgressView().controlSize(.small)
                    Text(busy)
                } else {
                    Text("\(chosen.count) selected, \(chosenSize)").monospacedDigit()
                }
                Spacer()
                Button("Select unusable") {
                    model.selection = Set(model.simulators.filter { !$0.isAvailable }.map(\.id))
                }
                .disabled(model.simulators.allSatisfy(\.isAvailable))
                Button("Delete…") { confirming = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(chosen.isEmpty || model.busy != nil)
            }
            .padding(14)
        }
        .confirmationDialog(
            "Permanently delete \(counted(chosen.count, "simulator")) (\(chosenSize))?",
            isPresented: $confirming
        ) {
            Button("Delete permanently", role: .destructive) {
                let simulators = chosen
                Task { await model.delete(simulators) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Xcode's simulator tool doesn't use the Trash, so this can't be undone. "
                 + "Apps and data inside these simulators go too.")
        }
        .alert("Some simulators weren't deleted", isPresented: $model.simulatorDeleteFailed) {
            Button("OK") {}
        } message: {
            Text("They may be in use. Quit Simulator and Xcode, then try again.")
        }
    }

    private func row(_ simulator: Simulator) -> some View {
        HStack(spacing: 12) {
            Toggle("Select \(simulator.name)", isOn: Binding(
                get: { model.selection.contains(simulator.id) },
                set: { on in
                    if on {
                        model.selection.insert(simulator.id)
                    } else {
                        model.selection.remove(simulator.id)
                    }
                }))
                .labelsHidden()
                .disabled(simulator.isRunning)
            VStack(alignment: .leading, spacing: 2) {
                Text(simulator.name)
                Text(detail(simulator)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if simulator.isRunning { Text("Running").foregroundStyle(.secondary) }
            if !simulator.isAvailable {
                Label("Can't run", systemImage: "exclamationmark.triangle")
            }
            Text(simulator.bytes.fileSize).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
    }

    private func detail(_ simulator: Simulator) -> String {
        guard let date = simulator.lastUsed else { return simulator.system }
        return "\(simulator.system), last used \(date.formatted(date: .abbreviated, time: .omitted))"
    }
}

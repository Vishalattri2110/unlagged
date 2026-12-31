import AppKit
import Charts
import SwiftUI
import UnlaggedCore

// MARK: Health and suggestions

struct Suggestion: Identifiable {
    let section: Section
    let title: String
    let detail: String
    var id: String { section.rawValue }
}

struct HealthLine: View {
    let report: HealthReport

    private var title: String {
        switch report.level {
        case .good: return "Everything looks fine"
        case .attention: return "Worth a look"
        case .urgent: return "Needs action soon"
        }
    }

    private var symbol: String {
        switch report.level {
        case .good: return "checkmark.circle.fill"
        case .attention: return "exclamationmark.circle.fill"
        case .urgent: return "exclamationmark.triangle.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .foregroundStyle(report.level == .good ? Theme.sea : Theme.sand)
            ForEach(report.reasons, id: \.self) { Text($0).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct SuggestionList: View {
    let suggestions: [Suggestion]
    let open: (Section) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Suggestions").font(.headline).padding(.bottom, 6)
            ForEach(suggestions) { item in
                HStack(spacing: 12) {
                    Image(systemName: item.section.symbol)
                        .foregroundStyle(Theme.sea).frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                        Text(item.detail).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Open") { open(item.section) }
                        .accessibilityLabel("Open \(item.section.rawValue)")
                }
                .padding(.vertical, 8)
                if item.id != suggestions.last?.id { Divider() }
            }
        }
    }
}

// MARK: Activity

struct ActivityView: View {
    @EnvironmentObject var model: AppModel

    private var totals: [CleanRecord.Total] { CleanRecord.totals(model.history) }

    /// The last 30 days, or back to the first cleanup if that's longer ago.
    private var days: ClosedRange<Date> {
        let month = Date().addingTimeInterval(-30 * 86_400)
        let first = model.history.map(\.date).min() ?? month
        return min(first.addingTimeInterval(-86_400), month)...Date().addingTimeInterval(86_400)
    }

    var body: some View {
        if model.history.isEmpty {
            VStack(spacing: 10) {
                Text("No cleanups yet").font(.system(.title, design: .serif).weight(.semibold))
                Text("What you move to the Trash with Unlagged is added up here.")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Activity")
        } else {
            List {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.totalMoved.fileSize)
                        .font(.system(size: 40, weight: .semibold, design: .serif))
                    if let first = model.history.map(\.date).min() {
                        Text("moved to the Trash since "
                             + first.formatted(date: .long, time: .omitted))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 12)
                SwiftUI.Section("Cleared each day") {
                    Chart(model.history) { record in
                        BarMark(
                            x: .value("Day", record.date, unit: .day),
                            y: .value("Cleared", Double(record.bytes)), width: .fixed(16))
                            .foregroundStyle(Theme.series[0])
                    }
                    .chartXScale(domain: days)
                    .chartYAxis {
                        AxisMarks(values: .automatic(desiredCount: 3)) { mark in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 1))
                                .foregroundStyle(Theme.track)
                            AxisValueLabel {
                                if let bytes = mark.as(Double.self) { Text(Int64(bytes).fileSize) }
                            }
                        }
                    }
                    .frame(height: 150)
                    .padding(.vertical, 8)
                }
                SwiftUI.Section("By kind") {
                    ForEach(totals) { total in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(total.kind)
                                Spacer()
                                Text(total.bytes.fileSize).monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            ProgressView(
                                value: Double(total.bytes), total: Double(max(model.totalMoved, 1)))
                                .tint(Theme.sea).accessibilityHidden(true)
                        }
                        .padding(.vertical, 4)
                    }
                }
                SwiftUI.Section("Recent cleanups") {
                    ForEach(model.history.suffix(20).reversed()) { record in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.kind ?? "Other")
                                Text(record.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(counted(record.items, "item")), \(record.bytes.fileSize)")
                                .monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Activity")
        }
    }
}

// MARK: Hardware

struct DeviceRows: View {
    let devices: [ConnectedDevice]

    var body: some View {
        ForEach(devices) { device in
            HStack {
                Label(device.name, systemImage: symbol(device.kind))
                Spacer()
                if let battery = device.battery {
                    Text(battery).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
    }

    private func symbol(_ kind: String) -> String {
        let kind = kind.lowercased()
        if kind.contains("head") || kind.contains("audio") { return "headphones" }
        if kind.contains("mouse") { return "computermouse" }
        if kind.contains("keyboard") { return "keyboard" }
        if kind.contains("speaker") { return "hifispeaker" }
        return "dot.radiowaves.left.and.right"
    }
}

struct SpeedTestRow: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Internet speed")
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if model.testingSpeed { ProgressView().controlSize(.small) }
            Button(model.speed == nil ? "Test" : "Test again") {
                Task { await model.testSpeed() }
            }
            .disabled(model.testingSpeed)
        }
    }

    private var detail: String {
        if model.testingSpeed { return "Testing. This takes about 20 seconds." }
        if model.speedFailed { return "The test didn't finish. Check your connection." }
        guard let speed = model.speed else {
            return "Uses Apple's test. It can use a few hundred MB of data."
        }
        return String(format: "%.1f Mbps down, %.1f Mbps up", speed.down, speed.up)
    }
}

// MARK: Where to look

struct FolderBar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Looking in").foregroundStyle(.secondary)
                Text(model.searchFolder.map {
                    ($0.path as NSString).abbreviatingWithTildeInPath
                } ?? "Home folder")
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                if model.searchFolder != nil {
                    Button("Use home folder") { model.setSearchFolder(nil) }
                }
                Button("Choose folder…") { model.chooseSearchFolder() }
            }
            .disabled(model.busy != nil)
            if model.folderRefused {
                Text("Choose a folder inside your home folder, outside Library.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        Divider()
    }
}

import AppKit
import SwiftUI
import UnlaggedCore

/// The six things Unlagged keeps an eye on.
enum Topic: String, CaseIterable, Identifiable {
    case disk = "Disk"
    case memory = "Memory"
    case processor = "Processor"
    case battery = "Battery"
    case network = "Network"
    case devices = "Devices"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .disk: return "internaldrive"
        case .memory: return "memorychip"
        case .processor: return "cpu"
        case .battery: return "battery.75"
        case .network: return "network"
        case .devices: return "cable.connector"
        }
    }

    static func available(_ reading: SystemReading) -> [Topic] {
        allCases.filter { $0 != .battery || reading.battery != nil }
    }

    @MainActor func glance(_ reading: SystemReading, _ disk: DiskSpace?, devices: Int) -> String {
        switch self {
        case .disk: return disk.map { "\($0.free.fileSize) free" } ?? "Unknown"
        case .memory: return "\(Int((share(reading, disk) ?? 0) * 100))%"
        case .processor: return "\(Int(reading.processor * 100))%"
        case .battery: return "\(reading.battery ?? 0)%"
        case .network: return "\(reading.downloading.fileSize)/s"
        case .devices: return "\(devices)"
        }
    }

    /// How full this is, from 0 to 1, where that makes sense.
    func share(_ reading: SystemReading, _ disk: DiskSpace?) -> Double? {
        switch self {
        case .disk: return disk.map { Double($0.used) / Double(max($0.total, 1)) }
        case .memory: return Double(reading.memoryUsed) / Double(max(reading.memoryTotal, 1))
        case .processor: return reading.processor
        case .battery: return reading.battery.map { Double($0) / 100 }
        case .network, .devices: return nil
        }
    }
}

struct TopicDetail: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var monitor: MonitorModel
    let topic: Topic
    let open: (Section) -> Void

    private var reading: SystemReading { monitor.reading }

    var body: some View {
        switch topic {
        case .disk: disk
        case .memory: memory
        case .processor: processor
        case .battery: battery
        case .network: network
        case .devices: devices
        }
    }

    // MARK: Disk

    @ViewBuilder private var disk: some View {
        if let disk = model.disk {
            Headline(value: "\(disk.free.fileSize) free", caption: diskAdvice(disk))
            SplitBar(parts: diskParts(disk), total: Double(disk.total),
                     rest: ("Free", disk.free.fileSize))
            if let trash = model.trashSize { Fact(name: "In the Trash", value: trash.fileSize) }
            HStack {
                if model.measuringDisk {
                    ProgressView().controlSize(.small)
                    Text("Measuring your folders…").foregroundStyle(.secondary)
                } else {
                    Button(model.diskShares.isEmpty ? "Show what's using it" : "Measure again") {
                        Task { await model.measureDisk() }
                    }
                }
                Spacer()
                Button("Free up space") { open(.clutter) }
            }
        }
    }

    private func diskAdvice(_ disk: DiskSpace) -> String {
        let free = Double(disk.free) / Double(max(disk.total, 1))
        if free < 0.05 { return "Almost full. Clear some space soon so macOS can keep working." }
        if free < 0.15 { return "Getting full. Your Mac works best with some room to spare." }
        return "Plenty of room out of \(disk.total.fileSize)."
    }

    /// Each folder keeps its own color, whatever its size.
    private func diskParts(_ disk: DiskSpace) -> [Part] {
        guard !model.diskShares.isEmpty else {
            return [Part(name: "In use", amount: Double(disk.used), label: disk.used.fileSize,
                         color: Theme.series[0])]
        }
        let named = ["Library", "Documents", "Applications", "Movies", "Pictures"]
        var parts: [Part] = []
        for (index, name) in named.enumerated() {
            guard let share = model.diskShares.first(where: { $0.name == name }) else { continue }
            parts.append(Part(name: name, amount: Double(share.bytes), label: share.bytes.fileSize,
                              color: Theme.series[index]))
        }
        let small = model.diskShares
            .filter { ["Desktop", "Downloads", "Music"].contains($0.name) }
            .reduce(Int64(0)) { $0 + $1.bytes }
        if small > 0 {
            parts.append(Part(name: "Desktop, Downloads and Music", amount: Double(small),
                              label: small.fileSize, color: Theme.quiet))
        }
        if let other = model.diskShares.last, other.name.hasPrefix("macOS") {
            parts.append(Part(name: other.name, amount: Double(other.bytes),
                              label: other.bytes.fileSize, color: Theme.quiet.opacity(0.6)))
        }
        return parts
    }

    // MARK: Memory

    @ViewBuilder private var memory: some View {
        let free = max(0, reading.memoryTotal - reading.memoryUsed)
        Headline(value: "\(reading.memoryUsed.memorySize) in use", caption: memoryAdvice)
        SplitBar(parts: [
            Part(name: "Apps", amount: Double(reading.memoryApps),
                 label: reading.memoryApps.memorySize, color: Theme.series[0]),
            Part(name: "Needed by macOS", amount: Double(reading.memoryWired),
                 label: reading.memoryWired.memorySize, color: Theme.series[1]),
            Part(name: "Compressed to save room", amount: Double(reading.memoryCompressed),
                 label: reading.memoryCompressed.memorySize, color: Theme.series[2]),
        ], total: Double(reading.memoryTotal), rest: ("Available", free.memorySize))
        Fact(name: "Borrowed from the disk", value: reading.swap.memorySize,
             note: "Called swap. A large amount means your apps need more memory than you have.")
        apps("Using the most memory", monitor.apps) { "about \($0.memory.memorySize)" }
    }

    private var memoryAdvice: String {
        switch reading.pressure {
        case .normal: return "Your Mac has enough memory for what's open."
        case .high: return "Running short. Quit a large app below to speed things up."
        case .critical: return "Nearly out. Save your work and quit some apps now."
        }
    }

    // MARK: Processor

    @ViewBuilder private var processor: some View {
        Headline(value: "\(Int(reading.processor * 100))% busy", caption: heatAdvice)
        HistoryChart(samples: monitor.samples, lines: [
            .init(name: "Apps", color: Theme.series[0]) { $0.apps },
            .init(name: "macOS", color: Theme.series[1]) { $0.system },
        ], top: 1) { "\(Int(($0 * 100).rounded()))%" }
        Fact(name: "Chip", value: MacInfo.chip)
        if let started = MacInfo.started {
            Fact(name: "Last restarted", value: started.formatted(.relative(presentation: .named)))
        }
        apps("Working hardest", monitor.apps.sorted { $0.processor > $1.processor }) {
            "\(Int($0.processor))%"
        }
        Text("Here, 100% means one processor core, so a busy app can go higher.")
            .font(.caption).foregroundStyle(.secondary)
    }

    private var heatAdvice: String {
        switch reading.heat {
        case .nominal: return "Running at a normal temperature."
        case .fair: return "A little warm, which is fine."
        case .serious: return "Hot. macOS may slow things down until it cools."
        case .critical: return "Very hot. Quit heavy apps and give it some air."
        @unknown default: return "Temperature isn't available."
        }
    }

    // MARK: Battery

    @ViewBuilder private var battery: some View {
        if let percent = reading.battery {
            Headline(value: "\(percent)%", caption: batteryAdvice)
            SplitBar(parts: [Part(name: "Charge", amount: Double(percent), label: "\(percent)%",
                                  color: Theme.series[0])], total: 100)
            if let health = model.battery {
                Fact(name: "Condition", value: health.condition)
                if let capacity = health.capacity {
                    Fact(name: "Compared with new", value: capacity,
                         note: "How much charge it holds next to the day it was made.")
                }
                if let cycles = health.cycles {
                    Fact(name: "Full charges used", value: "\(cycles)",
                         note: "Most recent MacBooks are designed for 1,000.")
                }
            }
        } else {
            Text("This Mac doesn't have a battery.").foregroundStyle(.secondary)
        }
    }

    private var batteryAdvice: String {
        if reading.charging { return "Charging." }
        guard let minutes = reading.minutesLeft else { return "Not charging." }
        return "About \(minutes / 60) hr \(minutes % 60) min left at this pace."
    }

    // MARK: Network

    @ViewBuilder private var network: some View {
        Headline(value: "\(reading.downloading.fileSize)/s", caption: "Coming in right now.")
        HistoryChart(samples: monitor.samples, lines: [
            .init(name: "Download", color: Theme.series[0]) { $0.down },
            .init(name: "Upload", color: Theme.series[1]) { $0.up },
        ]) { "\(Int64($0).fileSize)/s" }
        if let safety = monitor.wifi {
            Fact(name: "Wi-Fi security", value: wifi(safety).value, note: wifi(safety).note)
        }
        SpeedTestRow()
    }

    private func wifi(_ safety: WiFiSafety) -> (value: String, note: String) {
        switch safety {
        case .open: return ("None", "Anyone nearby could join. Avoid banking and private work here.")
        case .outdated: return ("Older type", "If it's your router, switch it to WPA2 or WPA3.")
        case .good: return ("Good", "This network uses an up-to-date type of protection.")
        case .unknown: return ("Unknown", "macOS didn't say which type of protection this is.")
        }
    }

    // MARK: Devices

    @ViewBuilder private var devices: some View {
        if model.devices.isEmpty && monitor.disks.isEmpty {
            Headline(value: "Nothing connected",
                     caption: "Bluetooth devices and external disks show up here.")
        } else {
            Headline(value: "\(model.devices.count + monitor.disks.count) connected",
                     caption: "A battery level shows if the device shares it.")
            DeviceRows(devices: model.devices)
            ForEach(monitor.disks) { disk in
                VStack(alignment: .leading, spacing: 6) {
                    Label(disk.name, systemImage: "externaldrive")
                    let used = disk.total - disk.free
                    SplitBar(parts: [Part(name: "In use", amount: Double(used), label: used.fileSize,
                                          color: Theme.series[0])],
                             total: Double(disk.total), rest: ("Free", disk.free.fileSize))
                }
            }
        }
    }

    // MARK: Apps

    @ViewBuilder private func apps(
        _ title: String, _ list: [AppUsage], value: @escaping (AppUsage) -> String
    ) -> some View {
        if !list.isEmpty {
            Divider()
            Text(title).font(.headline)
            ForEach(list.prefix(5)) { app in
                HStack(spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                        .resizable().frame(width: 20, height: 20).accessibilityHidden(true)
                    Text(app.name).lineLimit(1)
                    Spacer()
                    Text(value(app)).monospacedDigit().foregroundStyle(.secondary)
                    if let running = quittable(app) {
                        Button("Quit") { running.terminate() }.controlSize(.small)
                            .accessibilityLabel("Quit \(app.name)")
                    }
                }
            }
        }
    }

    /// Ordinary apps only. They can still ask about unsaved work.
    private func quittable(_ app: AppUsage) -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first {
            $0.bundleURL?.path == app.path && $0.activationPolicy == .regular
                && $0 != .current && $0.bundleIdentifier != "com.apple.finder"
        }
    }
}

// MARK: Monitor

struct MonitorView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var monitor = MonitorModel()

    var body: some View {
        ScrollView {
            // Two columns when there's room, otherwise one.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    column([.memory, .battery, .devices]).frame(minWidth: 360)
                    column([.processor, .network, .disk]).frame(minWidth: 360)
                }
                column(Topic.allCases)
            }
            .padding(20)
        }
        .redacted(reason: monitor.ready ? [] : .placeholder)
        .navigationTitle("Monitor")
        .task { await model.refreshHealth() }
        .task { await monitor.watch() }
    }

    private func column(_ topics: [Topic]) -> some View {
        VStack(spacing: 16) {
            ForEach(topics.filter { Topic.available(monitor.reading).contains($0) }) { topic in
                Card {
                    Label(topic.rawValue, systemImage: topic.symbol)
                        .font(.headline).foregroundStyle(.secondary)
                    TopicDetail(monitor: monitor, topic: topic) { model.requestedSection = $0 }
                }
            }
        }
    }
}

/// Four live numbers for the Overview.
struct GlanceRow: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var monitor = MonitorModel()
    let open: (Section) -> Void

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Topic.available(monitor.reading).filter { $0 != .disk && $0 != .devices }) { topic in
                Button { open(.monitor) } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(topic.rawValue, systemImage: topic.symbol)
                            .font(.callout).foregroundStyle(.secondary)
                        Text(topic.glance(monitor.reading, model.disk, devices: 0))
                            .font(.title2.weight(.semibold)).monospacedDigit().lineLimit(1)
                            .minimumScaleFactor(0.7)
                        GaugeLine(share: topic.share(monitor.reading, model.disk))
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens Monitor")
            }
        }
        .redacted(reason: monitor.ready ? [] : .placeholder)
        .task { await monitor.watch() }
    }
}

struct GaugeLine: View {
    let share: Double?

    var body: some View {
        GeometryReader { space in
            if let share {
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.track)
                    Capsule().fill(Theme.series[0])
                        .frame(width: space.size.width * CGFloat(min(max(share, 0), 1)))
                }
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

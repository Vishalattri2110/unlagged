import AppKit
import Charts
import SwiftUI

// MARK: Colors

extension Theme {
    /// Chart colors in fixed order, checked for color blindness in light and dark.
    static let series = [
        pair(0x008E97, 0x1F9EA3), pair(0xC8602A, 0xD4703A), pair(0x4F5FD0, 0x7A83E6),
        pair(0xA88208, 0xB08A1A), pair(0xBF4A80, 0xD1608C),
    ]
    static let quiet = Color.secondary.opacity(0.45)
    static let track = Color.primary.opacity(0.08)

    private static func pair(_ light: Int, _ dark: Int) -> Color {
        func color(_ hex: Int) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        return Color(nsColor: NSColor(name: nil) { appearance in
            color(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        })
    }
}

// MARK: Building blocks

struct Card<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct Headline: View {
    let value: String
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 28, weight: .semibold, design: .serif)).monospacedDigit()
            Text(caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

struct Fact: View {
    let name: String
    let value: String
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(name)
                Spacer()
                Text(value).monospacedDigit().foregroundStyle(.secondary)
            }
            if let note {
                Text(note).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: Charts

struct Part: Identifiable {
    let name: String
    let amount: Double
    let label: String
    let color: Color
    var id: String { name }
}

/// One bar split into parts, with a key that gives every value in words.
struct SplitBar: View {
    let parts: [Part]
    let total: Double
    var rest: (name: String, label: String)?
    @State private var hovered: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { space in
                let shown = parts.filter { $0.amount > 0 }
                let room = max(space.size.width - CGFloat(shown.count) * 2, 1)
                HStack(spacing: 2) {
                    ForEach(shown) { part in
                        Rectangle().fill(part.color)
                            .frame(width: max(2, room * CGFloat(part.amount / max(total, 1))))
                            .opacity(hovered == nil || hovered == part.id ? 1 : 0.35)
                            .onHover { hovered = $0 ? part.id : nil }
                            .help("\(part.name): \(part.label)")
                    }
                    Rectangle().fill(Theme.track)
                }
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .frame(height: 18)
            .accessibilityHidden(true)
            VStack(spacing: 6) {
                ForEach(parts) { key($0.name, $0.label, $0.color, id: $0.id) }
                if let rest { key(rest.name, rest.label, Theme.track, id: "rest") }
            }
        }
    }

    private func key(_ name: String, _ label: String, _ color: Color, id: String) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(name).fontWeight(hovered == id ? .semibold : .regular)
            Spacer()
            Text(label).monospacedDigit().foregroundStyle(.secondary)
        }
        .onHover { hovered = $0 ? id : nil }
    }
}

struct Sample: Identifiable {
    let date: Date
    let apps: Double
    let system: Double
    let down: Double
    let up: Double
    var id: Date { date }
}

/// Recent readings. Point at the chart to read any moment.
struct HistoryChart: View {
    struct Line: Identifiable {
        let name: String
        let color: Color
        let value: (Sample) -> Double
        var id: String { name }
    }

    let samples: [Sample]
    let lines: [Line]
    /// Fixed top of the scale, or nil to fit the data.
    var top: Double?
    let format: (Double) -> String
    @State private var pointed: Date?

    private var focus: Sample? {
        guard let pointed else { return samples.last }
        return samples.min {
            abs($0.date.timeIntervalSince(pointed)) < abs($1.date.timeIntervalSince(pointed))
        }
    }

    private var ceiling: Double {
        if let top { return top }
        let highest = samples.flatMap { sample in lines.map { $0.value(sample) } }.max() ?? 0
        return max(highest * 1.1, 1_000)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                ForEach(lines) { line in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 1).fill(line.color).frame(width: 12, height: 3)
                        Text(line.name)
                        Text(focus.map { format(line.value($0)) } ?? "").monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(pointed == nil
                     ? "Now" : focus?.date.formatted(date: .omitted, time: .standard) ?? "")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            chart.frame(height: 96)
        }
    }

    private var chart: some View {
        Chart {
            ForEach(lines) { line in marks(line) }
            if pointed != nil, let focus {
                RuleMark(x: .value("Time", focus.date))
                    .foregroundStyle(Color.secondary).lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartLegend(.hidden)
        .chartYScale(domain: 0...ceiling)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0, ceiling / 2, ceiling]) { mark in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Theme.track)
                AxisValueLabel {
                    if let value = mark.as(Double.self) { Text(format(value)) }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { space in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let point):
                            let left = space[proxy.plotAreaFrame].minX
                            pointed = proxy.value(atX: point.x - left, as: Date.self)
                        case .ended:
                            pointed = nil
                        }
                    }
            }
        }
        .accessibilityLabel(lines.map(\.name).joined(separator: " and ") + " over the last few minutes")
    }

    @ChartContentBuilder private func marks(_ line: Line) -> some ChartContent {
        ForEach(samples) { sample in
            AreaMark(
                x: .value("Time", sample.date), yStart: .value("Start", 0.0),
                yEnd: .value("Amount", line.value(sample)), series: .value("Line", line.name))
                .foregroundStyle(line.color.opacity(0.1))
        }
        ForEach(samples) { sample in
            LineMark(
                x: .value("Time", sample.date), y: .value("Amount", line.value(sample)),
                series: .value("Line", line.name))
                .foregroundStyle(line.color)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: Start screens

private struct ScreenKey: EnvironmentKey {
    static let defaultValue = Section.overview
}

extension EnvironmentValues {
    var screen: Section {
        get { self[ScreenKey.self] }
        set { self[ScreenKey.self] = newValue }
    }
}

extension Section {
    /// What each tool covers, shown before the first scan.
    var covers: [String] {
        switch self {
        case .clutter: return [
            "App caches and logs, ticked for you because apps rebuild them",
            "Package caches, AI models, device backups and Xcode archives, never ticked for you"]
        case .downloads: return [
            "Installers you've finished with", "Files older than 30 days",
            "Downloads that stopped partway", "Attachments you opened in Mail"]
        case .email: return ["Inbox, Junk and Drafts", "Newsletters you can unsubscribe from"]
        case .developer: return [
            "Build folders and dependencies, by project age", "Caches shared between projects",
            "Simulators and the space each one takes"]
        case .leftovers: return ["Settings, caches and saved data with no matching app"]
        case .space: return ["Every folder by size, including hidden ones", "Any other folder or disk you choose"]
        case .largeFiles: return ["Files over the size you pick", "Where each one is and when it last changed"]
        case .duplicates: return ["Files with exactly the same contents", "One copy is always kept"]
        case .photos: return ["Resized copies and burst shots", "A suggested photo to keep in each group"]
        case .cloud: return ["Files that stay in the cloud when the local copy goes"]
        case .updates: return ["App Store apps", "Apps that publish their own updates"]
        case .tabs: return ["Every open tab, grouped by browser", "Pages you have open more than once"]
        case .safety: return [
            "Apps without a confirmed developer", "Programs that start from unusual places",
            "Downloads, if you have ClamAV"]
        case .privacy: return [
            "Browser history and cookies", "Recent files, apps and servers in menus"]
        case .wifi: return ["Every network your Mac would join by itself"]
        default: return []
        }
    }
}

/// Gentle water along the bottom of a start screen.
struct Shoreline: View {
    var body: some View {
        Canvas { context, size in
            for layer in 0..<3 {
                var water = Path()
                water.move(to: CGPoint(x: 0, y: size.height))
                for step in 0...60 {
                    let x = size.width * CGFloat(step) / 60
                    let swell = sin(Double(step) / 7 + Double(layer) * 1.7) * 7
                    water.addLine(to: CGPoint(
                        x: x, y: size.height * (0.25 + 0.22 * CGFloat(layer)) + CGFloat(swell)))
                }
                water.addLine(to: CGPoint(x: size.width, y: size.height))
                water.closeSubpath()
                context.fill(water, with: .color(Theme.sea.opacity(0.13)))
            }
        }
        .accessibilityHidden(true)
    }
}

struct EmptyState: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.screen) private var screen
    let title: String
    let message: String
    let action: String
    let perform: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: screen.symbol)
                .font(.system(size: 30, weight: .medium)).foregroundStyle(Theme.sea)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.system(size: 30, weight: .semibold, design: .serif))
                Text(message).font(.title3).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !screen.covers.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(screen.covers, id: \.self) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Image(systemName: "checkmark").font(.callout.weight(.semibold))
                                .foregroundStyle(Theme.sea).accessibilityHidden(true)
                            Text(item).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            if let busy = model.busy {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(busy).foregroundStyle(.secondary)
                }
                .frame(height: 30)
            } else {
                Button(action: perform) { Text(action).frame(minWidth: 90) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
            }
        }
        .frame(maxWidth: 500, alignment: .leading)
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(alignment: .bottom) { Shoreline().frame(height: 130) }
    }
}

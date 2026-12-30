//
//  PanelSections.swift
//  PulseBar
//
//  The five content sections of the dropdown panel. Each renders one
//  subsystem from the view model and quietly disappears (or shows a
//  placeholder) when its data is absent.
//

import SwiftUI
import MonitorKit

// MARK: - CPU

struct CPUSection: View {
    let snapshot: CPUSnapshot?
    let series: [Double]
    let capacity: Int
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(
                title: "CPU",
                value: snapshot.map { PanelFormat.percent($0.totalUsage) } ?? "—"
            )

            HistoryChart(values: series, capacity: capacity, color: color)

            if let snapshot {
                HStack(spacing: 14) {
                    StatItem(label: "User", value: PanelFormat.percent(snapshot.userFraction))
                    StatItem(label: "System", value: PanelFormat.percent(snapshot.systemFraction))
                    StatItem(label: "Idle", value: PanelFormat.percent(snapshot.idleFraction))
                    Spacer()
                    StatItem(label: "Cores", value: "\(snapshot.coreCount)")
                }

                CoreBars(values: snapshot.perCoreUsage, color: color)
            }
        }
    }
}

// MARK: - GPU

struct GPUSection: View {
    let snapshot: GPUSnapshot?
    let series: [Double]
    let capacity: Int
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(
                title: snapshot.map { "GPU — \($0.name)" } ?? "GPU",
                value: snapshot?.utilization.map { PanelFormat.percent($0) } ?? "—"
            )

            HistoryChart(values: series, capacity: capacity, color: color)

            if let snapshot {
                HStack(spacing: 14) {
                    if let renderer = snapshot.rendererUtilization {
                        StatItem(label: "Renderer", value: PanelFormat.percent(renderer))
                    }
                    if let tiler = snapshot.tilerUtilization {
                        StatItem(label: "Tiler", value: PanelFormat.percent(tiler))
                    }
                    Spacer()
                    if let used = snapshot.usedMemoryBytes {
                        StatItem(
                            label: "Memory",
                            value: snapshot.totalMemoryBytes.map {
                                "\(PanelFormat.bytes(used)) / \(PanelFormat.bytes($0))"
                            } ?? PanelFormat.bytes(used)
                        )
                    }
                }
            }
        }
    }
}

// MARK: - Memory

struct MemorySection: View {
    let snapshot: MemorySnapshot?

    private static let appColor = Color.green
    private static let wiredColor = Color.orange
    private static let compressedColor = Color.purple

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(
                title: "Memory",
                value: snapshot.map {
                    "\(PanelFormat.bytes($0.usedBytes)) / \(PanelFormat.bytes($0.totalBytes))"
                } ?? "—"
            )

            if let snapshot {
                SegmentedBar(segments: [
                    .init(
                        fraction: fraction(snapshot.appBytes, of: snapshot),
                        color: Self.appColor
                    ),
                    .init(
                        fraction: fraction(snapshot.wiredBytes, of: snapshot),
                        color: Self.wiredColor
                    ),
                    .init(
                        fraction: fraction(snapshot.compressedBytes, of: snapshot),
                        color: Self.compressedColor
                    ),
                ])

                HStack(spacing: 14) {
                    legend("App", PanelFormat.bytes(snapshot.appBytes), Self.appColor)
                    legend("Wired", PanelFormat.bytes(snapshot.wiredBytes), Self.wiredColor)
                    legend("Compressed", PanelFormat.bytes(snapshot.compressedBytes), Self.compressedColor)
                    Spacer()
                }
            }
        }
    }

    private func fraction(_ bytes: UInt64, of snapshot: MemorySnapshot) -> Double {
        guard snapshot.totalBytes > 0 else { return 0 }
        return Double(bytes) / Double(snapshot.totalBytes)
    }

    private func legend(_ label: String, _ value: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            StatItem(label: label, value: value)
        }
    }
}

// MARK: - Network

struct NetworkSection: View {
    let snapshot: NetworkSnapshot?
    let downloadSeries: [Double]
    let uploadSeries: [Double]
    let capacity: Int

    private static let downColor = Color.blue
    private static let upColor = Color.red

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(
                title: "Network",
                value: snapshot.map {
                    "↓ \(PanelFormat.rate($0.downloadBytesPerSecond))   ↑ \(PanelFormat.rate($0.uploadBytesPerSecond))"
                } ?? "—"
            )

            // Shared y-scale so relative magnitude of ↓ vs ↑ is honest.
            let peak = max(downloadSeries.max() ?? 0, uploadSeries.max() ?? 0)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HistoryChart(
                        values: downloadSeries, capacity: capacity,
                        color: Self.downColor, yMax: peak > 0 ? peak * 1.15 : nil
                    )
                    Text("Download")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HistoryChart(
                        values: uploadSeries, capacity: capacity,
                        color: Self.upColor, yMax: peak > 0 ? peak * 1.15 : nil
                    )
                    Text("Upload")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }
}

// MARK: - Battery

struct BatterySection: View {
    let snapshot: BatterySnapshot
    /// Watts in/out; nil when the Mac reports none.
    var power: PowerSnapshot?
    /// The charging cable, or the one to a device; nil when unknown.
    var cable: ChargingCable?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: "Battery", value: PanelFormat.percent(snapshot.level))

            SegmentedBar(segments: [
                .init(fraction: snapshot.level, color: levelColor),
            ])

            HStack(spacing: 14) {
                StatItem(label: "Power", value: snapshot.isPluggedIn ? "AC" : "Battery")
                if snapshot.isCharging, let toFull = snapshot.minutesToFull {
                    StatItem(label: "Full In", value: PanelFormat.minutes(toFull))
                } else if !snapshot.isPluggedIn, let toEmpty = snapshot.minutesToEmpty {
                    StatItem(label: "Remaining", value: PanelFormat.minutes(toEmpty))
                }
                // Shares this row so the panel keeps its height when a
                // cable comes or goes.
                if let cable {
                    StatItem(label: "Cable", value: cable.text)
                        .help(cable.explanation)
                }
                Spacer()
            }

            if let power {
                HStack(spacing: 14) {
                    ForEach(PowerReadout.rows(for: power)) { row in
                        StatItem(label: row.label.capitalized, value: row.value)
                    }
                    Spacer()
                }
            }
        }
    }

    private var levelColor: Color {
        if snapshot.level <= 0.2 { return .red }
        if snapshot.isCharging { return .green }
        return .accentColor
    }
}

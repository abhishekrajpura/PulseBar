//
//  PanelComponents.swift
//  PulseBar
//
//  Shared building blocks for the dropdown panel: section headers, the
//  60-second history chart, labeled stats, and capacity bars. Kept small
//  and dumb — all data arrives pre-formatted or as plain numbers.
//

import Charts
import SwiftUI

// MARK: - Section scaffolding

/// Header row: bold title on the left, live headline value on the right.
struct SectionHeader: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
    }
}

/// One small labeled statistic (e.g. "System 3%").
struct StatItem: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - History chart

/// 60-sample area+line chart, newest sample at the right edge. The x-domain
/// is pinned to the buffer capacity so a young history grows in from the
/// right instead of stretching.
struct HistoryChart: View {
    let values: [Double]
    let capacity: Int
    let color: Color
    /// Fixed y-domain top; nil auto-scales to the data (used for network).
    var yMax: Double? = 1.0

    private var resolvedMax: Double {
        if let yMax { return yMax }
        let peak = values.max() ?? 0
        return peak > 0 ? peak * 1.15 : 1
    }

    var body: some View {
        // Right-align: pad the front so the newest point lands at capacity-1.
        let offset = capacity - values.count

        Chart(Array(values.enumerated()), id: \.offset) { index, value in
            AreaMark(
                x: .value("Sample", index + offset),
                y: .value("Value", value)
            )
            .foregroundStyle(
                LinearGradient(
                    colors: [color.opacity(0.32), color.opacity(0.02)],
                    startPoint: .top, endPoint: .bottom
                )
            )
            .interpolationMethod(.monotone)

            LineMark(
                x: .value("Sample", index + offset),
                y: .value("Value", value)
            )
            .foregroundStyle(color)
            .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            .interpolationMethod(.monotone)
        }
        .chartXScale(domain: 0...max(capacity - 1, 1))
        .chartYScale(domain: 0...resolvedMax)
        .chartXAxis(.hidden)
        .chartYAxis {
            // Faint reference lines on fixed percentage charts only; an
            // auto-scaled (network) chart would jump around.
            if yMax != nil {
                AxisMarks(values: [0.25, 0.5, 0.75]) { _ in
                    AxisGridLine().foregroundStyle(.quaternary.opacity(0.6))
                }
            }
        }
        .frame(height: 46)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(color.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(.quaternary, lineWidth: 1)
        )
    }
}

// MARK: - Bars

/// Per-core vertical bars.
struct CoreBars: View {
    let values: [Double]
    let color: Color

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                GeometryReader { proxy in
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(color.opacity(0.12))
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [color, color.opacity(0.65)],
                                    startPoint: .top, endPoint: .bottom
                                )
                            )
                            .frame(height: max(2, proxy.size.height * value))
                    }
                }
            }
        }
        .frame(height: 26)
    }
}

/// Horizontal capacity bar with colored segments (memory breakdown).
struct SegmentedBar: View {
    struct Segment: Identifiable {
        let id = UUID()
        let fraction: Double
        let color: Color
    }

    let segments: [Segment]

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 1) {
                ForEach(segments) { segment in
                    Rectangle()
                        .fill(segment.color)
                        .frame(width: max(0, proxy.size.width * segment.fraction))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 6)
        .background(Color.primary.opacity(0.08))
        .clipShape(Capsule())
    }
}

// MARK: - Formatting helpers

enum PanelFormat {
    static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    static func bytes(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .memory)
    }

    /// Adaptive B/s → KB/s → MB/s rate.
    static func rate(_ bytesPerSecond: Double) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .binary
        return formatter.string(fromByteCount: Int64(bytesPerSecond)) + "/s"
    }

    static func minutes(_ minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        return hours > 0 ? "\(hours)h \(rest)m" : "\(rest)m"
    }
}

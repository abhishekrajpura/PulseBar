//
//  PanelFormat.swift
//  PulseBar
//
//  Turns raw numbers into the short texts shown in the dropdown panel.
//  Foundation only, so it is unit-tested without the panel.
//

import Foundation

enum PanelFormat {
    static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    static func bytes(_ bytes: UInt64) -> String {
        byteText(Int64(clamping: bytes), style: .memory)
    }

    /// Adaptive B/s → KB/s → MB/s rate.
    static func rate(_ bytesPerSecond: Double) -> String {
        guard bytesPerSecond.isFinite, bytesPerSecond > 0 else { return byteText(0, style: .binary) + "/s" }
        let wholeBytes = Int64(exactly: bytesPerSecond.rounded(.down)) ?? .max
        return byteText(wholeBytes, style: .binary) + "/s"
    }

    /// The system formatter spells nothing out as "Zero KB"; next to live
    /// numbers a plain 0 reads better.
    private static func byteText(_ bytes: Int64, style: ByteCountFormatter.CountStyle) -> String {
        guard bytes != 0 else { return "0 KB" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: style)
    }

    static func minutes(_ minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        return hours > 0 ? "\(hours)h \(rest)m" : "\(rest)m"
    }
}

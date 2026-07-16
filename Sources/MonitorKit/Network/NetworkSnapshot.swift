//
//  NetworkSnapshot.swift
//  MonitorKit
//
//  Value types for network throughput, plus the pure rate calculator.
//
//  The kernel reports per-interface cumulative byte counters as 32-bit
//  values (`if_data.ifi_ibytes/ifi_obytes`), which wrap every 4 GiB — a
//  couple of minutes on a fast link. Rates are therefore computed per
//  interface with wrapping subtraction and only for interfaces present in
//  both readings (so a VPN appearing or vanishing between beats can't
//  produce a spike).
//

import Foundation

/// Cumulative byte counters for one network interface.
public struct InterfaceCounters: Equatable, Sendable {
    public var receivedBytes: UInt32
    public var sentBytes: UInt32

    public init(receivedBytes: UInt32, sentBytes: UInt32) {
        self.receivedBytes = receivedBytes
        self.sentBytes = sentBytes
    }
}

/// One computed throughput measurement.
public struct NetworkSnapshot: Equatable, Sendable {
    public var timestamp: Date
    /// Aggregate inbound rate across active interfaces, bytes per second.
    public var downloadBytesPerSecond: Double
    /// Aggregate outbound rate across active interfaces, bytes per second.
    public var uploadBytesPerSecond: Double

    public init(
        timestamp: Date,
        downloadBytesPerSecond: Double,
        uploadBytesPerSecond: Double
    ) {
        self.timestamp = timestamp
        self.downloadBytesPerSecond = downloadBytesPerSecond
        self.uploadBytesPerSecond = uploadBytesPerSecond
    }
}

/// Pure delta→rate conversion. Unit-tested.
public enum NetworkRateCalculator {

    /// Computes aggregate rates between two per-interface readings.
    ///
    /// - Parameters:
    ///   - previous: Counters keyed by interface name, one interval ago.
    ///   - current: Counters keyed by interface name, now.
    ///   - elapsedSeconds: Wall-clock time between the readings (monotonic).
    /// - Returns: (download, upload) in bytes/second, or `nil` when
    ///   `elapsedSeconds` is not positive.
    public static func rates(
        previous: [String: InterfaceCounters],
        current: [String: InterfaceCounters],
        elapsedSeconds: Double
    ) -> (download: Double, upload: Double)? {
        guard elapsedSeconds > 0 else { return nil }

        var received: UInt64 = 0
        var sent: UInt64 = 0

        for (name, now) in current {
            // Interfaces without a previous reading contribute nothing this
            // beat; they'll be counted from the next one.
            guard let before = previous[name] else { continue }
            received &+= UInt64(now.receivedBytes &- before.receivedBytes)
            sent &+= UInt64(now.sentBytes &- before.sentBytes)
        }

        return (
            download: Double(received) / elapsedSeconds,
            upload: Double(sent) / elapsedSeconds
        )
    }
}

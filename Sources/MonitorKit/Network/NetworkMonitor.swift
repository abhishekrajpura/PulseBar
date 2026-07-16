//
//  NetworkMonitor.swift
//  MonitorKit
//
//  Samples aggregate network throughput using `getifaddrs()` (official BSD
//  API). Each AF_LINK entry carries cumulative `if_data` byte counters;
//  like CPU ticks these only mean something as deltas, so the first sample
//  returns nil and elapsed time is measured with a monotonic clock (immune
//  to wall-clock changes).
//
//  Interface filter: loopback (`lo*`) is always excluded; everything else
//  that is up and running counts. That includes VPN tunnels — matching
//  what iStat-style tools report as machine throughput.
//

import Darwin
import Foundation

/// Actor that produces ``NetworkSnapshot`` values on demand.
public actor NetworkMonitor {

    /// Previous per-interface counters; `nil` until the first sample.
    private var previous: [String: InterfaceCounters]?

    /// Monotonic timestamp of the previous reading.
    private var previousInstant: ContinuousClock.Instant?

    public init() {}

    /// Discards the baseline so the next sample starts fresh — used after
    /// system wake, where the sleep gap would otherwise skew one reading.
    public func resetBaseline() {
        previous = nil
        previousInstant = nil
    }

    /// Takes a reading and returns throughput since the last call.
    ///
    /// - Returns: A snapshot, or `nil` on the first call (no baseline yet).
    /// - Throws: ``MonitorError/machCallFailed(call:code:)`` if
    ///   `getifaddrs` fails (errno in the code field).
    public func sample(timestamp: Date = Date()) throws -> NetworkSnapshot? {
        let current = try Self.readCounters()
        let now = ContinuousClock.now
        defer {
            previous = current
            previousInstant = now
        }

        guard let previous, let previousInstant else { return nil }

        let elapsed = previousInstant.duration(to: now)
        let elapsedSeconds = Double(elapsed.components.seconds)
            + Double(elapsed.components.attoseconds) * 1e-18

        guard let rates = NetworkRateCalculator.rates(
            previous: previous,
            current: current,
            elapsedSeconds: elapsedSeconds
        ) else { return nil }

        return NetworkSnapshot(
            timestamp: timestamp,
            downloadBytesPerSecond: rates.download,
            uploadBytesPerSecond: rates.upload
        )
    }

    // MARK: - BSD plumbing

    /// Reads cumulative counters for every active non-loopback interface.
    private static func readCounters() throws -> [String: InterfaceCounters] {
        var addressList: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addressList) == 0 else {
            throw MonitorError.machCallFailed(call: "getifaddrs", code: errno)
        }
        defer { freeifaddrs(addressList) }

        var counters: [String: InterfaceCounters] = [:]

        var cursor = addressList
        while let entry = cursor?.pointee {
            defer { cursor = entry.ifa_next }

            // AF_LINK entries carry the interface-level statistics.
            guard let address = entry.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_LINK),
                  let rawData = entry.ifa_data else { continue }

            let name = String(cString: entry.ifa_name)
            let flags = Int32(bitPattern: entry.ifa_flags)

            // Skip loopback and interfaces that are down.
            guard !name.hasPrefix("lo"),
                  flags & IFF_UP != 0,
                  flags & IFF_RUNNING != 0 else { continue }

            let data = rawData.assumingMemoryBound(to: if_data.self).pointee
            counters[name] = InterfaceCounters(
                receivedBytes: data.ifi_ibytes,
                sentBytes: data.ifi_obytes
            )
        }
        return counters
    }
}

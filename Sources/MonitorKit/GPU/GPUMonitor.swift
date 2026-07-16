//
//  GPUMonitor.swift
//  MonitorKit
//
//  Samples GPU utilization and memory from the IOKit registry.
//
//  How it works: every GPU driver publishes an IOAccelerator service in the
//  IO registry (AGXAccelerator on Apple Silicon) carrying a
//  "PerformanceStatistics" property the driver refreshes continuously.
//  Reading registry properties is public IOKit API and needs no special
//  entitlements; the *contents* of the dictionary are vendor-defined, which
//  is why parsing (GPUStatisticsParser) is defensive and every metric is
//  optional.
//
//  Device identity and the memory budget come from Metal — fully official:
//    - name:  MTLDevice.name
//    - total: MTLDevice.recommendedMaxWorkingSetSize
//
//  Not available without private interfaces (fields stay nil, UI hides
//  them): GPU frequency, power draw, and temperature. Those would require
//  the IOReport SPI (used by `powermetrics`; undocumented, parts
//  root-only) or model-specific SMC keys through AppleSMC. See
//  GPUSnapshot.swift for the full note.
//

import Darwin
import Foundation
import IOKit
import Metal

/// Actor that produces ``GPUSnapshot`` values on demand.
public actor GPUMonitor {

    /// Metal device handle, created once on first use.
    private var device: (any MTLDevice)?

    /// Whether the "no accelerator statistics" condition was already
    /// logged, so a machine without readable stats logs once, not 1/s.
    private var loggedUnavailable = false

    public init() {}

    /// Takes a reading.
    ///
    /// - Returns: A snapshot, or `nil` when no accelerator in the registry
    ///   exposes usable statistics (seen in some VMs and future driver
    ///   changes — callers treat GPU data as optional).
    public func sample(timestamp: Date = Date()) -> GPUSnapshot? {
        guard let statistics = Self.copyAcceleratorStatistics() else {
            if !loggedUnavailable {
                loggedUnavailable = true
                Log.monitor.notice("No IOAccelerator performance statistics available; GPU metrics disabled")
            }
            return nil
        }

        let parsed = GPUStatisticsParser.parse(statistics)

        if device == nil {
            device = MTLCreateSystemDefaultDevice()
        }

        return GPUSnapshot(
            timestamp: timestamp,
            name: device?.name ?? "GPU",
            utilization: parsed.utilization,
            rendererUtilization: parsed.rendererUtilization,
            tilerUtilization: parsed.tilerUtilization,
            usedMemoryBytes: parsed.usedMemoryBytes,
            totalMemoryBytes: device.map { $0.recommendedMaxWorkingSetSize }
        )
    }

    // MARK: - IOKit plumbing

    /// Finds the first IOAccelerator entry with a usable
    /// "PerformanceStatistics" dictionary and returns it.
    private static func copyAcceleratorStatistics() -> [String: Any]? {
        var iterator: io_iterator_t = 0
        let result = IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOAccelerator"),
            &iterator
        )
        guard result == KERN_SUCCESS else {
            Log.monitor.error("IOServiceGetMatchingServices failed: \(result)")
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            let statistics = copyStatistics(from: entry)
            IOObjectRelease(entry)

            if let statistics, !GPUStatisticsParser.parse(statistics).isEmpty {
                return statistics
            }
            entry = IOIteratorNext(iterator)
        }
        return nil
    }

    /// Copies the "PerformanceStatistics" property from one registry entry.
    private static func copyStatistics(from entry: io_registry_entry_t) -> [String: Any]? {
        guard let property = IORegistryEntryCreateCFProperty(
            entry,
            "PerformanceStatistics" as CFString,
            kCFAllocatorDefault,
            0
        ) else { return nil }

        return property.takeRetainedValue() as? [String: Any]
    }
}

//
//  MemoryMonitor.swift
//  MonitorKit
//
//  Samples system memory using the official Mach API
//  `host_statistics64(HOST_VM_INFO64)`. Unlike CPU ticks these counters are
//  instantaneous gauges, so a single reading is a complete measurement —
//  no baseline needed.
//

import Darwin
import Foundation

/// Actor that produces ``MemorySnapshot`` values on demand.
public actor MemoryMonitor {

    /// Kernel page size, fetched once (16 KiB on Apple Silicon, 4 KiB Intel).
    private var cachedPageSize: UInt64?

    public init() {}

    /// Takes a reading.
    ///
    /// - Throws: ``MonitorError/machCallFailed(call:code:)`` if the kernel
    ///   call fails.
    public func sample(timestamp: Date = Date()) throws -> MemorySnapshot {
        var statistics = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )

        let result = withUnsafeMutablePointer(to: &statistics) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            throw MonitorError.machCallFailed(call: "host_statistics64", code: result)
        }

        return MemoryUsageCalculator.snapshot(
            counts: MemoryPageCounts(
                internalPages: UInt64(statistics.internal_page_count),
                purgeablePages: UInt64(statistics.purgeable_count),
                wiredPages: UInt64(statistics.wire_count),
                compressedPages: UInt64(statistics.compressor_page_count)
            ),
            pageSize: try pageSize(),
            totalBytes: ProcessInfo.processInfo.physicalMemory,
            timestamp: timestamp
        )
    }

    /// Fetches and caches the kernel page size.
    private func pageSize() throws -> UInt64 {
        if let cachedPageSize { return cachedPageSize }

        var size: vm_size_t = 0
        let result = host_page_size(mach_host_self(), &size)
        guard result == KERN_SUCCESS, size > 0 else {
            throw MonitorError.machCallFailed(call: "host_page_size", code: result)
        }
        let pageSize = UInt64(size)
        cachedPageSize = pageSize
        return pageSize
    }
}

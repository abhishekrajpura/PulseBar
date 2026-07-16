//
//  MemorySnapshot.swift
//  MonitorKit
//
//  Value types for memory measurements, plus the pure calculator that
//  converts kernel page counts into bytes. The formula mirrors Activity
//  Monitor's "Memory Used":
//
//      used = app memory (internal − purgeable) + wired + compressed
//
//  Free/cached file pages are intentionally NOT counted as used — macOS
//  keeps RAM full of reclaimable file cache by design.
//

import Foundation

/// Raw page counts from `host_statistics64(HOST_VM_INFO64)`.
public struct MemoryPageCounts: Equatable, Sendable {
    /// Anonymous (app) pages, including purgeable ones.
    public var internalPages: UInt64
    /// Purgeable pages — reclaimable at any moment, so not "used".
    public var purgeablePages: UInt64
    /// Wired (unswappable kernel) pages.
    public var wiredPages: UInt64
    /// Pages held compressed by the memory compressor.
    public var compressedPages: UInt64

    public init(
        internalPages: UInt64,
        purgeablePages: UInt64,
        wiredPages: UInt64,
        compressedPages: UInt64
    ) {
        self.internalPages = internalPages
        self.purgeablePages = purgeablePages
        self.wiredPages = wiredPages
        self.compressedPages = compressedPages
    }
}

/// One fully computed memory measurement. All byte values, fractions in `0...1`.
public struct MemorySnapshot: Equatable, Sendable {
    public var timestamp: Date
    /// Physical RAM installed.
    public var totalBytes: UInt64
    /// Activity-Monitor-style "Memory Used".
    public var usedBytes: UInt64
    /// App (anonymous, non-purgeable) memory.
    public var appBytes: UInt64
    /// Wired kernel memory.
    public var wiredBytes: UInt64
    /// Compressed memory.
    public var compressedBytes: UInt64

    /// RAM not counted as used (free + file cache + purgeable).
    public var availableBytes: UInt64 { totalBytes &- min(usedBytes, totalBytes) }

    /// Used fraction in `0...1`.
    public var usageFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(Double(usedBytes) / Double(totalBytes), 1)
    }

    public init(
        timestamp: Date,
        totalBytes: UInt64,
        usedBytes: UInt64,
        appBytes: UInt64,
        wiredBytes: UInt64,
        compressedBytes: UInt64
    ) {
        self.timestamp = timestamp
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.appBytes = appBytes
        self.wiredBytes = wiredBytes
        self.compressedBytes = compressedBytes
    }
}

/// Pure conversion from page counts to a snapshot. Unit-tested.
public enum MemoryUsageCalculator {

    /// Builds a snapshot from raw kernel counters.
    ///
    /// - Parameters:
    ///   - counts: Page counts from `host_statistics64`.
    ///   - pageSize: Kernel page size in bytes (16 KiB on Apple Silicon).
    ///   - totalBytes: Physical RAM.
    public static func snapshot(
        counts: MemoryPageCounts,
        pageSize: UInt64,
        totalBytes: UInt64,
        timestamp: Date = Date()
    ) -> MemorySnapshot {
        // Purgeable is a subset of internal, but clamp defensively — the
        // two counters are read non-atomically by the kernel.
        let appPages = counts.internalPages &- min(counts.purgeablePages, counts.internalPages)
        let appBytes = appPages &* pageSize
        let wiredBytes = counts.wiredPages &* pageSize
        let compressedBytes = counts.compressedPages &* pageSize

        return MemorySnapshot(
            timestamp: timestamp,
            totalBytes: totalBytes,
            usedBytes: appBytes &+ wiredBytes &+ compressedBytes,
            appBytes: appBytes,
            wiredBytes: wiredBytes,
            compressedBytes: compressedBytes
        )
    }
}

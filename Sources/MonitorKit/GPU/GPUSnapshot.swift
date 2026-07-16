//
//  GPUSnapshot.swift
//  MonitorKit
//
//  One GPU measurement. Every metric is optional because the underlying
//  data comes from vendor-populated driver statistics that differ between
//  Apple Silicon, AMD, and Intel GPUs — the UI shows what exists and hides
//  what doesn't.
//
//  Fields that are ALWAYS nil today (documented limitation, not a bug):
//  GPU frequency, power draw, and temperature have no public API on macOS.
//  They are exposed only through the private IOReport SPI (what
//  `powermetrics` uses; some channels require root) and model-specific,
//  undocumented SMC keys via the AppleSMC user client. PulseBar sticks to
//  official interfaces, so these stay nil and the UI omits them.
//

import Foundation

/// One fully assembled GPU measurement.
public struct GPUSnapshot: Equatable, Sendable {
    /// When the measurement was taken.
    public var timestamp: Date

    /// Marketing name of the device (from Metal), e.g. "Apple M2 Pro".
    public var name: String

    /// Overall device utilization in `0...1`, if the driver reports it.
    public var utilization: Double?

    /// Renderer (shader core) utilization in `0...1` (Apple Silicon).
    public var rendererUtilization: Double?

    /// Tiler (geometry) utilization in `0...1` (Apple Silicon).
    public var tilerUtilization: Double?

    /// Bytes of memory the GPU currently has in use, if reported.
    /// On Apple Silicon this is unified memory attributed to the GPU.
    public var usedMemoryBytes: UInt64?

    /// The GPU's working-set budget in bytes (Metal's
    /// `recommendedMaxWorkingSetSize`), used as the denominator for
    /// memory-fraction displays.
    public var totalMemoryBytes: UInt64?

    /// Used-memory fraction in `0...1` when both sides are known.
    public var memoryFraction: Double? {
        guard let used = usedMemoryBytes,
              let total = totalMemoryBytes,
              total > 0 else { return nil }
        return min(Double(used) / Double(total), 1)
    }

    public init(
        timestamp: Date,
        name: String,
        utilization: Double? = nil,
        rendererUtilization: Double? = nil,
        tilerUtilization: Double? = nil,
        usedMemoryBytes: UInt64? = nil,
        totalMemoryBytes: UInt64? = nil
    ) {
        self.timestamp = timestamp
        self.name = name
        self.utilization = utilization
        self.rendererUtilization = rendererUtilization
        self.tilerUtilization = tilerUtilization
        self.usedMemoryBytes = usedMemoryBytes
        self.totalMemoryBytes = totalMemoryBytes
    }
}

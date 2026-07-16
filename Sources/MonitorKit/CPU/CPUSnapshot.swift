//
//  CPUSnapshot.swift
//  MonitorKit
//
//  Immutable value types describing one CPU measurement. These are the only
//  things that cross from the sampling actor to the main thread, so they are
//  Sendable by construction.
//

import Foundation

/// Cumulative CPU tick counters for a single core, as reported by
/// `host_processor_info(PROCESSOR_CPU_LOAD_INFO)`.
///
/// The kernel reports these as monotonically increasing 32-bit counters that
/// wrap around; they are meaningless in isolation and only become a usage
/// percentage when two readings are diffed (see ``CPUUsageCalculator``).
public struct CoreTicks: Equatable, Sendable {
    public var user: UInt32
    public var system: UInt32
    public var idle: UInt32
    public var nice: UInt32

    public init(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }
}

/// One fully computed CPU measurement, derived from the delta between two
/// consecutive tick readings.
///
/// All fractions are in `0.0...1.0`.
public struct CPUSnapshot: Equatable, Sendable {
    /// When the measurement was taken.
    public var timestamp: Date

    /// Overall busy fraction across all cores (user + system + nice).
    public var totalUsage: Double

    /// Busy fraction per core, in kernel core order.
    public var perCoreUsage: [Double]

    /// Fraction of total ticks spent in user mode (includes nice).
    public var userFraction: Double

    /// Fraction of total ticks spent in system (kernel) mode.
    public var systemFraction: Double

    /// Fraction of total ticks spent idle.
    public var idleFraction: Double

    /// Number of logical cores observed.
    public var coreCount: Int { perCoreUsage.count }

    public init(
        timestamp: Date,
        totalUsage: Double,
        perCoreUsage: [Double],
        userFraction: Double,
        systemFraction: Double,
        idleFraction: Double
    ) {
        self.timestamp = timestamp
        self.totalUsage = totalUsage
        self.perCoreUsage = perCoreUsage
        self.userFraction = userFraction
        self.systemFraction = systemFraction
        self.idleFraction = idleFraction
    }
}

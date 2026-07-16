//
//  CPUUsageCalculator.swift
//  MonitorKit
//
//  Pure functions turning two consecutive tick readings into usage
//  percentages. Kept free of any system calls so the arithmetic — including
//  counter wraparound and division-by-zero edge cases — is unit-testable.
//

import Foundation

/// Converts raw cumulative tick counters into ``CPUSnapshot`` values.
public enum CPUUsageCalculator {

    /// Computes a snapshot from two consecutive per-core tick readings.
    ///
    /// - Parameters:
    ///   - previous: The reading taken one interval ago.
    ///   - current: The reading taken just now.
    ///   - timestamp: Timestamp to stamp on the resulting snapshot.
    /// - Returns: A snapshot, or `nil` when the readings are not comparable
    ///   (core counts differ — e.g. across a sampler restart) or no time has
    ///   passed (all deltas zero).
    public static func snapshot(
        previous: [CoreTicks],
        current: [CoreTicks],
        timestamp: Date = Date()
    ) -> CPUSnapshot? {
        guard !current.isEmpty, previous.count == current.count else { return nil }

        var perCoreUsage: [Double] = []
        perCoreUsage.reserveCapacity(current.count)

        var totalUser: UInt64 = 0
        var totalSystem: UInt64 = 0
        var totalIdle: UInt64 = 0
        var totalAll: UInt64 = 0

        for (prev, curr) in zip(previous, current) {
            // Wrapping subtraction is correct across a single 32-bit counter
            // wrap, which is the only realistic case between two samples.
            let user = UInt64(curr.user &- prev.user) &+ UInt64(curr.nice &- prev.nice)
            let system = UInt64(curr.system &- prev.system)
            let idle = UInt64(curr.idle &- prev.idle)
            let total = user &+ system &+ idle

            totalUser &+= user
            totalSystem &+= system
            totalIdle &+= idle
            totalAll &+= total

            if total == 0 {
                perCoreUsage.append(0)
            } else {
                perCoreUsage.append(Double(user &+ system) / Double(total))
            }
        }

        guard totalAll > 0 else { return nil }

        let all = Double(totalAll)
        return CPUSnapshot(
            timestamp: timestamp,
            totalUsage: Double(totalUser &+ totalSystem) / all,
            perCoreUsage: perCoreUsage,
            userFraction: Double(totalUser) / all,
            systemFraction: Double(totalSystem) / all,
            idleFraction: Double(totalIdle) / all
        )
    }
}

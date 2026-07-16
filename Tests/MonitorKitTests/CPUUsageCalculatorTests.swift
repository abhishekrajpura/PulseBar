//
//  CPUUsageCalculatorTests.swift
//  MonitorKitTests
//
//  Unit tests for the pure tick-delta arithmetic. The sampler itself is a
//  thin actor around one mach call; all the logic that can actually be
//  wrong lives here.
//

import Foundation
import Testing
@testable import MonitorKit

@Suite("CPUUsageCalculator")
struct CPUUsageCalculatorTests {

    // MARK: - Helpers

    /// One core's reading advanced by the given deltas.
    private func advanced(
        _ base: CoreTicks,
        user: UInt32 = 0, system: UInt32 = 0, idle: UInt32 = 0, nice: UInt32 = 0
    ) -> CoreTicks {
        CoreTicks(
            user: base.user &+ user,
            system: base.system &+ system,
            idle: base.idle &+ idle,
            nice: base.nice &+ nice
        )
    }

    private let zero = CoreTicks(user: 0, system: 0, idle: 0, nice: 0)

    // MARK: - Basic math

    @Test("Fully idle core reports 0% usage")
    func idleCore() throws {
        let prev = [zero]
        let curr = [advanced(zero, idle: 100)]

        let snap = try #require(CPUUsageCalculator.snapshot(previous: prev, current: curr))
        #expect(snap.totalUsage == 0)
        #expect(snap.perCoreUsage == [0])
        #expect(snap.idleFraction == 1)
    }

    @Test("Fully busy core reports 100% usage")
    func busyCore() throws {
        let prev = [zero]
        let curr = [advanced(zero, user: 60, system: 40)]

        let snap = try #require(CPUUsageCalculator.snapshot(previous: prev, current: curr))
        #expect(snap.totalUsage == 1)
        #expect(snap.userFraction == 0.6)
        #expect(snap.systemFraction == 0.4)
        #expect(snap.idleFraction == 0)
    }

    @Test("Half-busy core reports 50% and splits user/system/idle fractions")
    func mixedLoad() throws {
        let prev = [zero]
        let curr = [advanced(zero, user: 25, system: 25, idle: 50)]

        let snap = try #require(CPUUsageCalculator.snapshot(previous: prev, current: curr))
        #expect(snap.totalUsage == 0.5)
        #expect(snap.userFraction == 0.25)
        #expect(snap.systemFraction == 0.25)
        #expect(snap.idleFraction == 0.5)
    }

    @Test("Nice ticks count as user time")
    func niceCountsAsUser() throws {
        let prev = [zero]
        let curr = [advanced(zero, idle: 50, nice: 50)]

        let snap = try #require(CPUUsageCalculator.snapshot(previous: prev, current: curr))
        #expect(snap.totalUsage == 0.5)
        #expect(snap.userFraction == 0.5)
    }

    // MARK: - Multi-core aggregation

    @Test("Total usage is the tick-weighted aggregate across cores")
    func multiCoreAggregation() throws {
        let prev = [zero, zero]
        let curr = [
            advanced(zero, user: 100),            // core 0: 100% busy
            advanced(zero, idle: 100),            // core 1: idle
        ]

        let snap = try #require(CPUUsageCalculator.snapshot(previous: prev, current: curr))
        #expect(snap.perCoreUsage == [1, 0])
        #expect(snap.totalUsage == 0.5)
        #expect(snap.coreCount == 2)
    }

    // MARK: - Edge cases

    @Test("Counter wraparound near UInt32.max still yields the correct delta")
    func counterWraparound() throws {
        let nearMax = CoreTicks(user: UInt32.max - 10, system: 0, idle: 0, nice: 0)
        // User counter wraps past UInt32.max: 11 more user ticks land at 0.
        let wrapped = CoreTicks(user: 0, system: 0, idle: 11, nice: 0)

        let snap = try #require(
            CPUUsageCalculator.snapshot(previous: [nearMax], current: [wrapped])
        )
        // 11 user ticks (wrapped) + 11 idle ticks = 50% busy.
        #expect(snap.totalUsage == 0.5)
    }

    @Test("Zero elapsed ticks yields nil instead of NaN")
    func zeroDelta() {
        let reading = [advanced(zero, user: 5, idle: 5)]
        #expect(CPUUsageCalculator.snapshot(previous: reading, current: reading) == nil)
    }

    @Test("Mismatched core counts yield nil")
    func mismatchedCoreCounts() {
        #expect(CPUUsageCalculator.snapshot(previous: [zero], current: [zero, zero]) == nil)
    }

    @Test("Empty readings yield nil")
    func emptyReadings() {
        #expect(CPUUsageCalculator.snapshot(previous: [], current: []) == nil)
    }

    @Test("Per-core usage stays within 0...1 under random loads")
    func perCoreBounds() throws {
        var generator = SystemRandomNumberGenerator()
        let prev = (0..<8).map { _ in
            CoreTicks(
                user: .random(in: 0...1_000_000, using: &generator),
                system: .random(in: 0...1_000_000, using: &generator),
                idle: .random(in: 0...1_000_000, using: &generator),
                nice: .random(in: 0...1_000_000, using: &generator)
            )
        }
        let curr = prev.map {
            CoreTicks(
                user: $0.user &+ .random(in: 0...10_000, using: &generator),
                system: $0.system &+ .random(in: 0...10_000, using: &generator),
                idle: $0.idle &+ .random(in: 1...10_000, using: &generator),
                nice: $0.nice &+ .random(in: 0...10_000, using: &generator)
            )
        }

        let snap = try #require(CPUUsageCalculator.snapshot(previous: prev, current: curr))
        for usage in snap.perCoreUsage {
            #expect(usage >= 0 && usage <= 1)
        }
        #expect(snap.totalUsage >= 0 && snap.totalUsage <= 1)
        #expect(abs(snap.userFraction + snap.systemFraction + snap.idleFraction - 1) < 1e-9)
    }
}

@Suite("CPUMonitor (live)")
struct CPUMonitorLiveTests {

    @Test("First sample has no baseline; second sample produces a plausible snapshot")
    func liveSampling() async throws {
        let monitor = CPUMonitor()

        // First call establishes the baseline.
        _ = try await monitor.sample()

        // Give the counters a moment to advance.
        try await Task.sleep(for: .milliseconds(100))

        let snap = try #require(try await monitor.sample())
        #expect(snap.coreCount > 0)
        #expect(snap.totalUsage >= 0 && snap.totalUsage <= 1)
        #expect(snap.perCoreUsage.count == snap.coreCount)
    }

    @Test("resetBaseline makes the next sample return nil again")
    func baselineReset() async throws {
        let monitor = CPUMonitor()
        _ = try await monitor.sample()
        await monitor.resetBaseline()
        let snap = try await monitor.sample()
        #expect(snap == nil)
    }
}

//
//  MemoryUsageCalculatorTests.swift
//  MonitorKitTests
//

import Foundation
import Testing
@testable import MonitorKit

@Suite("MemoryUsageCalculator")
struct MemoryUsageCalculatorTests {

    private let pageSize: UInt64 = 16_384 // Apple Silicon

    @Test("Used = (internal − purgeable) + wired + compressed, in bytes")
    func usedFormula() {
        let snapshot = MemoryUsageCalculator.snapshot(
            counts: MemoryPageCounts(
                internalPages: 1_000,
                purgeablePages: 200,
                wiredPages: 300,
                compressedPages: 100
            ),
            pageSize: pageSize,
            totalBytes: 16 * 1_073_741_824
        )

        #expect(snapshot.appBytes == 800 * pageSize)
        #expect(snapshot.wiredBytes == 300 * pageSize)
        #expect(snapshot.compressedBytes == 100 * pageSize)
        #expect(snapshot.usedBytes == 1_200 * pageSize)
    }

    @Test("Purgeable exceeding internal clamps app memory to zero")
    func purgeableClamp() {
        let snapshot = MemoryUsageCalculator.snapshot(
            counts: MemoryPageCounts(
                internalPages: 100,
                purgeablePages: 500, // non-atomic kernel counters can race
                wiredPages: 0,
                compressedPages: 0
            ),
            pageSize: pageSize,
            totalBytes: 1_073_741_824
        )
        #expect(snapshot.appBytes == 0)
        #expect(snapshot.usedBytes == 0)
    }

    @Test("Usage fraction is used/total and stays within 0...1")
    func usageFraction() {
        let total: UInt64 = 1_000 * pageSize
        let snapshot = MemoryUsageCalculator.snapshot(
            counts: MemoryPageCounts(
                internalPages: 500,
                purgeablePages: 0,
                wiredPages: 0,
                compressedPages: 0
            ),
            pageSize: pageSize,
            totalBytes: total
        )
        #expect(snapshot.usageFraction == 0.5)
        #expect(snapshot.availableBytes == 500 * pageSize)
    }

    @Test("Zero total memory yields fraction 0, not NaN")
    func zeroTotal() {
        let snapshot = MemoryUsageCalculator.snapshot(
            counts: MemoryPageCounts(internalPages: 10, purgeablePages: 0, wiredPages: 0, compressedPages: 0),
            pageSize: pageSize,
            totalBytes: 0
        )
        #expect(snapshot.usageFraction == 0)
    }
}

@Suite("MemoryMonitor (live)")
struct MemoryMonitorLiveTests {

    @Test("A live sample reports plausible values")
    func liveSampling() async throws {
        let monitor = MemoryMonitor()
        let snapshot = try await monitor.sample()

        #expect(snapshot.totalBytes > 0)
        #expect(snapshot.usedBytes > 0)          // a running macOS uses memory
        #expect(snapshot.usageFraction > 0 && snapshot.usageFraction <= 1)
        #expect(snapshot.wiredBytes > 0)         // the kernel always wires some
    }
}

//
//  GPUStatisticsParserTests.swift
//  MonitorKitTests
//
//  The parser consumes an undocumented, vendor-defined dictionary, so the
//  tests pin down exactly how it behaves for each known shape and for
//  garbage input.
//

import Foundation
import Testing
@testable import MonitorKit

@Suite("GPUStatisticsParser")
struct GPUStatisticsParserTests {

    @Test("Parses the Apple Silicon (AGX) key set")
    func appleSiliconKeys() {
        let statistics: [String: Any] = [
            "Device Utilization %": 42,
            "Renderer Utilization %": 40,
            "Tiler Utilization %": 12,
            "In use system memory": 1_073_741_824,
            "Alloc system memory": 2_147_483_648,
        ]

        let parsed = GPUStatisticsParser.parse(statistics)
        #expect(parsed.utilization == 0.42)
        #expect(parsed.rendererUtilization == 0.40)
        #expect(parsed.tilerUtilization == 0.12)
        #expect(parsed.usedMemoryBytes == 1_073_741_824)
        #expect(!parsed.isEmpty)
    }

    @Test("Falls back to AMD-style keys")
    func amdKeys() {
        let statistics: [String: Any] = [
            "GPU Activity(%)": 77,
            "vramUsedBytes": 512_000_000,
        ]

        let parsed = GPUStatisticsParser.parse(statistics)
        #expect(parsed.utilization == 0.77)
        #expect(parsed.usedMemoryBytes == 512_000_000)
    }

    @Test("Preferred key wins over fallback key")
    func keyPrecedence() {
        let statistics: [String: Any] = [
            "Device Utilization %": 10,
            "GPU Activity(%)": 90,
        ]
        #expect(GPUStatisticsParser.parse(statistics).utilization == 0.10)
    }

    @Test("Out-of-range percentages are clamped to 0...1")
    func clamping() {
        #expect(GPUStatisticsParser.parse(["Device Utilization %": 250]).utilization == 1)
        #expect(GPUStatisticsParser.parse(["Device Utilization %": -5]).utilization == 0)
    }

    @Test("NSNumber-bridged values parse (how the registry actually vends them)")
    func nsNumberValues() {
        let statistics: [String: Any] = [
            "Device Utilization %": NSNumber(value: 33),
            "In use system memory": NSNumber(value: 8_589_934_592 as Int64),
        ]

        let parsed = GPUStatisticsParser.parse(statistics)
        #expect(parsed.utilization == 0.33)
        #expect(parsed.usedMemoryBytes == 8_589_934_592)
    }

    @Test("Garbage values and empty dictionaries yield an empty result")
    func garbage() {
        #expect(GPUStatisticsParser.parse([:]).isEmpty)
        #expect(GPUStatisticsParser.parse([
            "Device Utilization %": "not a number",
            "In use system memory": ["nested": true],
        ]).isEmpty)
    }

    @Test("Negative byte counts are rejected")
    func negativeBytes() {
        let parsed = GPUStatisticsParser.parse(["In use system memory": -1024])
        #expect(parsed.usedMemoryBytes == nil)
    }
}

@Suite("GPUMonitor (live)")
struct GPUMonitorLiveTests {

    @Test("Sampling doesn't crash; when a snapshot exists its fields are sane")
    func liveSampling() async {
        let monitor = GPUMonitor()
        guard let snapshot = await monitor.sample() else {
            // Machines/VMs without readable accelerator stats are a
            // supported configuration — nil is a valid outcome.
            return
        }

        #expect(!snapshot.name.isEmpty)
        if let utilization = snapshot.utilization {
            #expect(utilization >= 0 && utilization <= 1)
        }
        if let fraction = snapshot.memoryFraction {
            #expect(fraction >= 0 && fraction <= 1)
        }
    }
}

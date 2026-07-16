//
//  NetworkRateCalculatorTests.swift
//  MonitorKitTests
//

import Foundation
import Testing
@testable import MonitorKit

@Suite("NetworkRateCalculator")
struct NetworkRateCalculatorTests {

    @Test("Simple delta over one second")
    func simpleRate() throws {
        let previous = ["en0": InterfaceCounters(receivedBytes: 1_000, sentBytes: 500)]
        let current = ["en0": InterfaceCounters(receivedBytes: 3_000, sentBytes: 1_500)]

        let rates = try #require(
            NetworkRateCalculator.rates(previous: previous, current: current, elapsedSeconds: 1)
        )
        #expect(rates.download == 2_000)
        #expect(rates.upload == 1_000)
    }

    @Test("Rates scale by elapsed time")
    func elapsedScaling() throws {
        let previous = ["en0": InterfaceCounters(receivedBytes: 0, sentBytes: 0)]
        let current = ["en0": InterfaceCounters(receivedBytes: 1_000, sentBytes: 0)]

        let rates = try #require(
            NetworkRateCalculator.rates(previous: previous, current: current, elapsedSeconds: 2)
        )
        #expect(rates.download == 500)
    }

    @Test("Aggregates across multiple interfaces")
    func multipleInterfaces() throws {
        let previous = [
            "en0": InterfaceCounters(receivedBytes: 100, sentBytes: 0),
            "utun3": InterfaceCounters(receivedBytes: 50, sentBytes: 0),
        ]
        let current = [
            "en0": InterfaceCounters(receivedBytes: 300, sentBytes: 0),
            "utun3": InterfaceCounters(receivedBytes: 150, sentBytes: 0),
        ]

        let rates = try #require(
            NetworkRateCalculator.rates(previous: previous, current: current, elapsedSeconds: 1)
        )
        #expect(rates.download == 300)
    }

    @Test("32-bit counter wraparound yields the true delta, not a spike")
    func counterWraparound() throws {
        let previous = ["en0": InterfaceCounters(receivedBytes: UInt32.max - 999, sentBytes: 0)]
        let current = ["en0": InterfaceCounters(receivedBytes: 1_000, sentBytes: 0)]

        let rates = try #require(
            NetworkRateCalculator.rates(previous: previous, current: current, elapsedSeconds: 1)
        )
        // max-999 → wrap → 1000 is exactly 2000 bytes.
        #expect(rates.download == 2_000)
    }

    @Test("An interface appearing mid-flight contributes nothing that beat")
    func newInterfaceIgnored() throws {
        let previous = ["en0": InterfaceCounters(receivedBytes: 0, sentBytes: 0)]
        let current = [
            "en0": InterfaceCounters(receivedBytes: 100, sentBytes: 0),
            "utun9": InterfaceCounters(receivedBytes: 5_000_000, sentBytes: 0), // VPN just connected
        ]

        let rates = try #require(
            NetworkRateCalculator.rates(previous: previous, current: current, elapsedSeconds: 1)
        )
        #expect(rates.download == 100)
    }

    @Test("Non-positive elapsed time yields nil, not infinity")
    func zeroElapsed() {
        let counters = ["en0": InterfaceCounters(receivedBytes: 0, sentBytes: 0)]
        #expect(NetworkRateCalculator.rates(previous: counters, current: counters, elapsedSeconds: 0) == nil)
        #expect(NetworkRateCalculator.rates(previous: counters, current: counters, elapsedSeconds: -1) == nil)
    }
}

@Suite("NetworkMonitor (live)")
struct NetworkMonitorLiveTests {

    @Test("First sample is baseline-only; second reports non-negative rates")
    func liveSampling() async throws {
        let monitor = NetworkMonitor()

        let first = try await monitor.sample()
        #expect(first == nil)

        try await Task.sleep(for: .milliseconds(100))

        // A machine can legitimately have zero active non-loopback
        // interfaces; only assert when a snapshot exists.
        if let snapshot = try await monitor.sample() {
            #expect(snapshot.downloadBytesPerSecond >= 0)
            #expect(snapshot.uploadBytesPerSecond >= 0)
        }
    }
}

//
//  PanelFormatTests.swift
//  PulseBarTests
//

import Testing
#if canImport(PulseBar)
@testable import PulseBar
#endif

@Suite("Panel formatting")
struct PanelFormatTests {

    @Test("No traffic reads as a number, not the word Zero")
    func zeroRate() {
        #expect(PanelFormat.rate(0) == "0 KB/s")
        #expect(PanelFormat.rate(0.4) == "0 KB/s")
    }

    @Test("Real traffic keeps its adaptive units")
    func rates() {
        #expect(PanelFormat.rate(2_048) == "2 KB/s")
        #expect(PanelFormat.rate(3 * 1_048_576) == "3 MB/s")
    }

    @Test("Impossible rates don't crash the panel", arguments: [
        Double.nan, .infinity, -.infinity, -5,
    ])
    func impossibleRates(value: Double) {
        #expect(PanelFormat.rate(value) == "0 KB/s")
    }

    @Test("A rate too large for a whole number is capped, not a crash")
    func hugeRate() {
        #expect(PanelFormat.rate(1e30).hasSuffix("/s"))
    }

    @Test("An empty memory figure reads as a number too")
    func zeroBytes() {
        #expect(PanelFormat.bytes(0) == "0 KB")
    }
}

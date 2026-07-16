//
//  BatteryDescriptionParserTests.swift
//  MonitorKitTests
//

import Foundation
import Testing
@testable import MonitorKit

@Suite("BatteryDescriptionParser")
struct BatteryDescriptionParserTests {

    private func description(
        type: String = "InternalBattery",
        current: Int? = 80,
        max: Int? = 100,
        charging: Bool = false,
        state: String = "Battery Power",
        timeToEmpty: Int? = nil,
        timeToFull: Int? = nil
    ) -> [String: Any] {
        var dict: [String: Any] = ["Type": type, "Is Present": true]
        if let current { dict["Current Capacity"] = current }
        if let max { dict["Max Capacity"] = max }
        dict["Is Charging"] = charging
        dict["Power Source State"] = state
        if let timeToEmpty { dict["Time to Empty"] = timeToEmpty }
        if let timeToFull { dict["Time to Full Charge"] = timeToFull }
        return dict
    }

    @Test("Parses a discharging battery")
    func discharging() throws {
        let snapshot = try #require(BatteryDescriptionParser.parse(
            description(current: 80, max: 100, timeToEmpty: 312)
        ))
        #expect(snapshot.level == 0.8)
        #expect(!snapshot.isCharging)
        #expect(!snapshot.isPluggedIn)
        #expect(snapshot.minutesToEmpty == 312)
        #expect(snapshot.minutesToFull == nil)
    }

    @Test("Parses a charging battery on AC")
    func charging() throws {
        let snapshot = try #require(BatteryDescriptionParser.parse(
            description(current: 50, max: 100, charging: true, state: "AC Power", timeToFull: 45)
        ))
        #expect(snapshot.level == 0.5)
        #expect(snapshot.isCharging)
        #expect(snapshot.isPluggedIn)
        #expect(snapshot.minutesToFull == 45)
    }

    @Test("IOKit's -1 'still calculating' time becomes nil")
    func calculatingTime() throws {
        let snapshot = try #require(BatteryDescriptionParser.parse(
            description(timeToEmpty: -1)
        ))
        #expect(snapshot.minutesToEmpty == nil)
    }

    @Test("Non-battery power sources are rejected")
    func upsRejected() {
        #expect(BatteryDescriptionParser.parse(description(type: "UPS")) == nil)
    }

    @Test("Missing or zero capacity yields nil, not a crash or NaN")
    func badCapacity() {
        #expect(BatteryDescriptionParser.parse(description(current: nil)) == nil)
        #expect(BatteryDescriptionParser.parse(description(max: nil)) == nil)
        #expect(BatteryDescriptionParser.parse(description(max: 0)) == nil)
    }

    @Test("Level is clamped even if the kernel over-reports")
    func levelClamp() throws {
        let snapshot = try #require(BatteryDescriptionParser.parse(
            description(current: 105, max: 100)
        ))
        #expect(snapshot.level == 1)
    }
}

@Suite("BatteryMonitor (live)")
struct BatteryMonitorLiveTests {

    @Test("Sampling doesn't crash; a MacBook reports a plausible level")
    func liveSampling() async {
        let monitor = BatteryMonitor()
        // Desktops legitimately return nil.
        if let snapshot = await monitor.sample() {
            #expect(snapshot.level > 0 && snapshot.level <= 1)
        }
    }
}

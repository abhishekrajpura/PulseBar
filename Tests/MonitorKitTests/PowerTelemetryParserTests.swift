//
//  PowerTelemetryParserTests.swift
//  MonitorKitTests
//

import Foundation
import Testing
@testable import MonitorKit

@Suite("PowerTelemetryParser")
struct PowerTelemetryParserTests {

    /// Registry properties shaped like a real AppleSmartBattery entry.
    private func properties(
        external: Bool? = true,
        voltage: Any? = 11_518,
        instantAmperage: Any? = 2_440,
        amperage: Any? = nil,
        adapterWatts: Any? = 70,
        systemPowerIn: Any? = 66_331,
        systemLoad: Any? = 32_929
    ) -> [String: Any] {
        var dict: [String: Any] = [:]
        if let external { dict["ExternalConnected"] = external }
        if let voltage { dict["Voltage"] = voltage }
        if let instantAmperage { dict["InstantAmperage"] = instantAmperage }
        if let amperage { dict["Amperage"] = amperage }
        if let adapterWatts { dict["AdapterDetails"] = ["Watts": adapterWatts] }

        var telemetry: [String: Any] = [:]
        if let systemPowerIn { telemetry["SystemPowerIn"] = systemPowerIn }
        if let systemLoad { telemetry["SystemLoad"] = systemLoad }
        if !telemetry.isEmpty { dict["PowerTelemetryData"] = telemetry }
        return dict
    }

    @Test("Charging on a 70 W charger reports every figure in watts")
    func charging() throws {
        let snapshot = try #require(PowerTelemetryParser.parse(properties()))

        #expect(snapshot.isExternalConnected)
        #expect(snapshot.adapterRatedWatts == 70)
        let adapterInputWatts = try #require(snapshot.adapterInputWatts)
        #expect(abs(adapterInputWatts - 66.331) < 0.001)
        let systemLoadWatts = try #require(snapshot.systemLoadWatts)
        #expect(abs(systemLoadWatts - 32.929) < 0.001)
        // 11.518 V × 2.440 A
        let batteryWatts = try #require(snapshot.batteryWatts)
        #expect(abs(batteryWatts - 28.104) < 0.001)
    }

    @Test("On battery the battery figure is negative and charger figures are absent")
    func discharging() throws {
        let snapshot = try #require(PowerTelemetryParser.parse(properties(
            external: false,
            voltage: 12_000,
            instantAmperage: -1_500,
            adapterWatts: nil,
            systemPowerIn: 0,
            systemLoad: 18_000
        )))

        #expect(!snapshot.isExternalConnected)
        let batteryWatts = try #require(snapshot.batteryWatts)
        #expect(abs(batteryWatts + 18.0) < 0.001)
        #expect(snapshot.adapterInputWatts == nil)
        #expect(snapshot.adapterRatedWatts == nil)
        let systemLoadWatts = try #require(snapshot.systemLoadWatts)
        #expect(abs(systemLoadWatts - 18.0) < 0.001)
    }

    @Test("A stale charger reading is dropped once the charger is unplugged")
    func staleAdapterReadingIgnored() throws {
        let snapshot = try #require(PowerTelemetryParser.parse(properties(
            external: false, instantAmperage: -900
        )))

        #expect(snapshot.adapterInputWatts == nil)
        #expect(snapshot.adapterRatedWatts == nil)
    }

    @Test("A negative current stored as an unsigned 64-bit number is read as negative")
    func unsignedTwosComplementCurrent() throws {
        // The registry prints -1095 mA as 18446744073709550521.
        let raw = UInt64(bitPattern: -1_095)
        let snapshot = try #require(PowerTelemetryParser.parse(properties(
            external: false, voltage: 12_000, instantAmperage: raw
        )))

        let batteryWatts = try #require(snapshot.batteryWatts)

        #expect(abs(batteryWatts + 13.14) < 0.001)
    }

    @Test("Numbers bridged from IOKit as NSNumber are understood")
    func nsNumberValues() throws {
        let snapshot = try #require(PowerTelemetryParser.parse(properties(
            voltage: NSNumber(value: 12_000),
            instantAmperage: NSNumber(value: -2_000 as Int64),
            adapterWatts: NSNumber(value: 96),
            systemPowerIn: NSNumber(value: 50_000),
            systemLoad: NSNumber(value: 20_000)
        )))

        let batteryWatts = try #require(snapshot.batteryWatts)

        #expect(abs(batteryWatts + 24.0) < 0.001)
        #expect(snapshot.adapterRatedWatts == 96)
        #expect(snapshot.adapterInputWatts == 50)
        #expect(snapshot.systemLoadWatts == 20)
    }

    @Test("The averaged current is used when the instant reading is missing")
    func fallsBackToAveragedCurrent() throws {
        let snapshot = try #require(PowerTelemetryParser.parse(properties(
            voltage: 10_000, instantAmperage: nil, amperage: 1_000
        )))

        let batteryWatts = try #require(snapshot.batteryWatts)

        #expect(abs(batteryWatts - 10.0) < 0.001)
    }

    @Test("Missing voltage or current leaves the battery figure empty, not zero")
    func missingGaugeValues() throws {
        let noVoltage = try #require(PowerTelemetryParser.parse(properties(voltage: nil)))
        #expect(noVoltage.batteryWatts == nil)

        let noCurrent = try #require(PowerTelemetryParser.parse(properties(instantAmperage: nil)))
        #expect(noCurrent.batteryWatts == nil)
    }

    @Test("Impossible readings are discarded instead of shown")
    func implausibleValuesRejected() throws {
        let snapshot = try #require(PowerTelemetryParser.parse(properties(
            voltage: 12_000,
            instantAmperage: 900_000,
            adapterWatts: 5_000,
            systemPowerIn: 9_000_000,
            systemLoad: 15_000
        )))

        #expect(snapshot.batteryWatts == nil)
        #expect(snapshot.adapterRatedWatts == nil)
        #expect(snapshot.adapterInputWatts == nil)
        // The one believable figure survives.
        #expect(snapshot.systemLoadWatts == 15)
    }

    @Test("A negative system load is discarded")
    func negativeLoadRejected() throws {
        let snapshot = try #require(PowerTelemetryParser.parse(properties(systemLoad: -5)))

        #expect(snapshot.systemLoadWatts == nil)
    }

    @Test("When every figure is unusable there is no snapshot at all")
    func allImplausibleYieldsNil() {
        #expect(PowerTelemetryParser.parse(properties(
            voltage: 12_000,
            instantAmperage: 900_000,
            systemPowerIn: 9_000_000,
            systemLoad: -5
        )) == nil)
    }

    @Test("A flag where a number belongs is ignored, and zero current reads as zero watts")
    func booleansAreNotNumbers() throws {
        let flagged = try #require(PowerTelemetryParser.parse(properties(voltage: true)))
        #expect(flagged.batteryWatts == nil)

        let idle = try #require(PowerTelemetryParser.parse(properties(
            instantAmperage: NSNumber(value: 0)
        )))
        #expect(idle.batteryWatts == 0)
    }

    @Test("Wrongly typed values are ignored without crashing")
    func wrongTypes() throws {
        let snapshot = try #require(PowerTelemetryParser.parse([
            "ExternalConnected": true,
            "Voltage": "twelve",
            "InstantAmperage": 2_000,
            "AdapterDetails": "pd charger",
            "PowerTelemetryData": ["SystemPowerIn": "lots", "SystemLoad": 15_000],
        ]))

        #expect(snapshot.batteryWatts == nil)
        #expect(snapshot.adapterRatedWatts == nil)
        #expect(snapshot.adapterInputWatts == nil)
        #expect(snapshot.systemLoadWatts == 15)
    }

    @Test("A dictionary with no power figures at all yields nil")
    func emptyYieldsNil() {
        #expect(PowerTelemetryParser.parse([:]) == nil)
        #expect(PowerTelemetryParser.parse(["ExternalConnected": true]) == nil)
    }
}

@Suite("PowerMonitor (live)")
struct PowerMonitorLiveTests {

    @Test("Readings asked for within the same second reuse one sensor read")
    func readingsAreThrottled() async {
        let monitor = PowerMonitor()
        let start = Date()
        // Desktops without a battery legitimately return nil.
        guard let first = await monitor.sample(timestamp: start) else { return }
        let soonAfter = await monitor.sample(timestamp: start.addingTimeInterval(0.5))

        // Reused, not re-read: identical, including the original timestamp.
        #expect(soonAfter == first)
        #expect(soonAfter?.timestamp == start)
    }

    @Test("If the clock moves backwards the old reading is not reused")
    func backwardsClockTakesAFreshReading() async throws {
        let monitor = PowerMonitor()
        let start = Date()
        guard await monitor.sample(timestamp: start) != nil else { return }

        let earlier = start.addingTimeInterval(-10)
        let fresh = try #require(await monitor.sample(timestamp: earlier))
        #expect(fresh.timestamp == earlier)
    }

    @Test("A reading asked for a second later is taken fresh")
    func readingsRefreshAfterTheInterval() async throws {
        let monitor = PowerMonitor()
        let start = Date()
        // Desktops without a battery legitimately return nil.
        guard await monitor.sample(timestamp: start) != nil else { return }

        let later = start.addingTimeInterval(PowerMonitor.minimumInterval * 2)
        let fresh = try #require(await monitor.sample(timestamp: later))
        #expect(fresh.timestamp == later)
    }

    @Test("Sampling doesn't crash; any figures it reports are plausible")
    func liveSampling() async {
        let monitor = PowerMonitor()
        // Desktops without a battery legitimately return nil.
        guard let snapshot = await monitor.sample() else { return }

        if let battery = snapshot.batteryWatts {
            #expect(abs(battery) <= PowerTelemetryParser.maximumPlausibleWatts)
        }
        if let input = snapshot.adapterInputWatts {
            #expect(snapshot.isExternalConnected)
            #expect(input > 0 && input <= PowerTelemetryParser.maximumPlausibleWatts)
        }
    }
}

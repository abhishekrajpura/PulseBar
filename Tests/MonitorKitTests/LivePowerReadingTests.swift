//
//  LivePowerReadingTests.swift
//  MonitorKitTests
//

import Foundation
import Testing
@testable import MonitorKit

@Suite("Live power overlay")
struct LivePowerReadingTests {

    /// Slow once-a-minute figures, as the battery registry entry gives them.
    private func slow(
        external: Bool = true,
        battery: Double? = 28.1,
        input: Double? = 66.3,
        load: Double? = 32.9,
        rated: Int? = 70
    ) -> PowerSnapshot {
        PowerSnapshot(
            timestamp: Date(timeIntervalSince1970: 0),
            isExternalConnected: external,
            batteryWatts: battery,
            adapterInputWatts: input,
            systemLoadWatts: load,
            adapterRatedWatts: rated
        )
    }

    @Test("Live sensor figures replace the slow ones and mark the snapshot live")
    func liveFiguresWin() throws {
        let merged = slow().applying(LivePowerReading(
            adapterInputWatts: 66.38,
            systemLoadWatts: 24.1,
            batteryMilliamps: 3_600,
            batteryMillivolts: 11_700
        ))

        #expect(merged.isLive)
        #expect(merged.isExternalConnected)
        #expect(merged.adapterInputWatts == 66.38)
        #expect(merged.systemLoadWatts == 24.1)
        let batteryWatts = try #require(merged.batteryWatts)
        #expect(abs(batteryWatts - 42.12) < 0.001)
        #expect(merged.adapterRatedWatts == 70)
    }

    @Test("An empty live reading changes nothing and is not marked live")
    func emptyReadingIsNoOp() {
        let original = slow()

        #expect(original.applying(LivePowerReading()) == original)
        #expect(!original.applying(LivePowerReading()).isLive)
    }

    @Test("The original snapshot is left untouched")
    func originalUnchanged() {
        let original = slow()
        _ = original.applying(LivePowerReading(systemLoadWatts: 5))

        #expect(original.systemLoadWatts == 32.9)
        #expect(!original.isLive)
    }

    @Test("Live power arriving from a charger means a charger is connected")
    func liveInputImpliesConnected() {
        let merged = slow(external: false, battery: -12, input: nil, rated: nil)
            .applying(LivePowerReading(adapterInputWatts: 45.2))

        #expect(merged.isExternalConnected)
        #expect(merged.adapterInputWatts == 45.2)
    }

    @Test("On battery a zero charger reading stays absent")
    func noChargerNoInput() {
        let merged = slow(external: false, battery: -12, input: nil, rated: nil)
            .applying(LivePowerReading(adapterInputWatts: 0, systemLoadWatts: 14))

        #expect(!merged.isExternalConnected)
        #expect(merged.adapterInputWatts == nil)
        #expect(merged.systemLoadWatts == 14)
    }

    @Test("A connected charger delivering nothing reads as zero, not as missing")
    func connectedButIdleCharger() {
        let merged = slow().applying(LivePowerReading(adapterInputWatts: 0))

        #expect(merged.isExternalConnected)
        #expect(merged.adapterInputWatts == 0)
    }

    @Test("No power arriving plus a draining battery means unplugged, even if the slow source still says connected")
    func liveSensorsNoticeAnUnplugFirst() throws {
        let merged = slow().applying(LivePowerReading(
            adapterInputWatts: 0.0002,
            systemLoadWatts: 21,
            batteryMilliamps: -1_800,
            batteryMillivolts: 11_500
        ))

        #expect(!merged.isExternalConnected)
        #expect(merged.adapterInputWatts == nil)
        #expect(merged.adapterRatedWatts == nil)
        let battery = try #require(merged.batteryWatts)
        #expect(abs(battery + 20.7) < 0.001)
        #expect(PowerReadout.state(of: merged) == .onBattery)
        #expect(PowerReadout.menuBarText(for: merged) == "21W")
    }

    @Test("A weak charger that can't keep up still counts as connected")
    func weakChargerStaysConnected() {
        let merged = slow(rated: 30).applying(LivePowerReading(
            adapterInputWatts: 28,
            batteryMilliamps: -500,
            batteryMillivolts: 12_000
        ))

        #expect(merged.isExternalConnected)
        #expect(merged.adapterInputWatts == 28)
        #expect(merged.adapterRatedWatts == 30)
    }

    @Test("Sensor readings become whole numbers; unusable ones become nil instead of crashing")
    func wholeUnits() {
        #expect(LivePowerReading.wholeUnits(2_981.6) == 2_982)
        #expect(LivePowerReading.wholeUnits(-1_095.2) == -1_095)
        #expect(LivePowerReading.wholeUnits(nil) == nil)
        #expect(LivePowerReading.wholeUnits(1e30) == nil)
        #expect(LivePowerReading.wholeUnits(-1e30) == nil)
        #expect(LivePowerReading.wholeUnits(.nan) == nil)
        #expect(LivePowerReading.wholeUnits(.infinity) == nil)
    }

    @Test("A draining battery gives a negative live figure")
    func drainingBattery() throws {
        let merged = slow(external: false, battery: -10, input: nil, rated: nil)
            .applying(LivePowerReading(batteryMilliamps: -1_500, batteryMillivolts: 12_000))

        let batteryWatts = try #require(merged.batteryWatts)

        #expect(abs(batteryWatts + 18.0) < 0.001)
    }

    @Test("Live battery power needs both current and voltage; otherwise the slow figure stays")
    func partialBatteryReading() {
        let onlyCurrent = slow().applying(LivePowerReading(batteryMilliamps: 3_000))
        let onlyVoltage = slow().applying(LivePowerReading(batteryMillivolts: 11_700))

        #expect(onlyCurrent.batteryWatts == 28.1)
        #expect(onlyVoltage.batteryWatts == 28.1)
        #expect(!onlyCurrent.isLive)
    }

    @Test("Impossible live readings are ignored in favour of the slow figures")
    func implausibleLiveValuesIgnored() {
        let merged = slow().applying(LivePowerReading(
            adapterInputWatts: 9_000,
            systemLoadWatts: -3,
            batteryMilliamps: 30_000,
            batteryMillivolts: 60_000
        ))

        #expect(merged == slow())
    }
}

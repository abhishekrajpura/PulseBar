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
        let batteryWatts = try #require(merged.batteryWatts)
        #expect(abs(batteryWatts - 42.12) < 0.001)
        let load = try #require(merged.systemLoadWatts)
        #expect(abs(load - 24.26) < 0.001)
        #expect(merged.adapterRatedWatts == 70)
    }

    // MARK: - What the Mac is using

    @Test("On a charger, what the Mac is using is what arrives minus what goes into the battery")
    func loadBalancesOnCharger() throws {
        // The sensor's own figure (32.4) is one reading late; the other
        // two are current, and 53.6 in with 28.8 stored leaves 24.8.
        let merged = slow().applying(LivePowerReading(
            adapterInputWatts: 53.6,
            systemLoadWatts: 32.4,
            batteryMilliamps: 2_400,
            batteryMillivolts: 12_000
        ))

        let charger = try #require(merged.adapterInputWatts)
        let battery = try #require(merged.batteryWatts)
        let load = try #require(merged.systemLoadWatts)
        #expect(abs(load - 24.8) < 0.001)
        #expect(abs(charger - battery - load) < 0.001)
    }

    @Test("On battery, what the Mac is using is what the battery is giving")
    func loadBalancesOnBattery() throws {
        let merged = slow(external: false, battery: -10, input: nil, rated: nil)
            .applying(LivePowerReading(
                adapterInputWatts: 0,
                systemLoadWatts: 27.5,
                batteryMilliamps: -1_500,
                batteryMillivolts: 12_000
            ))

        let load = try #require(merged.systemLoadWatts)
        #expect(abs(load - 18.0) < 0.001)
        #expect(PowerReadout.rows(for: merged).map(\.value) == ["Not connected", "18.0 W", "18.0 W"])
    }

    @Test("On battery without a charger sensor the sensor's own load figure is used")
    func loadNeedsChargerSensorOnBattery() {
        // With no charger sensor, a charger plugged in since the last slow
        // refresh can't be seen, so "nothing is arriving" is not known.
        let merged = slow(external: false, battery: -10, input: nil, rated: nil)
            .applying(LivePowerReading(
                systemLoadWatts: 27.5,
                batteryMilliamps: -1_500,
                batteryMillivolts: 12_000
            ))

        #expect(merged.systemLoadWatts == 27.5)
    }

    @Test("Just unplugged, while the slow source still says connected, the load is what the battery gives")
    func loadRightAfterUnplugging() throws {
        let merged = slow().applying(LivePowerReading(
            adapterInputWatts: 0,
            systemLoadWatts: 30,
            batteryMilliamps: -1_500,
            batteryMillivolts: 12_000
        ))

        #expect(!merged.isExternalConnected)
        let load = try #require(merged.systemLoadWatts)
        #expect(abs(load - 18.0) < 0.001)
    }

    @Test("Just plugged in, while the slow source still says unplugged, the load is balanced from the charger")
    func loadRightAfterPluggingIn() throws {
        let merged = slow(external: false, battery: -12, input: nil, rated: nil)
            .applying(LivePowerReading(
                adapterInputWatts: 60,
                systemLoadWatts: 14,
                batteryMilliamps: 2_400,
                batteryMillivolts: 12_000
            ))

        #expect(merged.isExternalConnected)
        let load = try #require(merged.systemLoadWatts)
        #expect(abs(load - 31.2) < 0.001)
    }

    @Test("With a full battery taking nothing, the Mac is using all that arrives")
    func loadWithFullBattery() throws {
        let merged = slow().applying(LivePowerReading(
            adapterInputWatts: 20,
            systemLoadWatts: 26,
            batteryMilliamps: 0,
            batteryMillivolts: 12_900
        ))

        let load = try #require(merged.systemLoadWatts)
        #expect(abs(load - 20.0) < 0.001)
    }

    @Test("A weak charger and a draining battery add together")
    func loadBalancesWithWeakCharger() throws {
        let merged = slow(rated: 30).applying(LivePowerReading(
            adapterInputWatts: 28,
            systemLoadWatts: 30,
            batteryMilliamps: -500,
            batteryMillivolts: 12_000
        ))

        let load = try #require(merged.systemLoadWatts)
        #expect(abs(load - 34.0) < 0.001)
    }

    @Test("Without a live battery figure the sensor's own load figure is used, never the slow battery figure")
    func loadNeedsLiveBattery() {
        let merged = slow().applying(LivePowerReading(
            adapterInputWatts: 45.2,
            systemLoadWatts: 24.1
        ))

        #expect(merged.systemLoadWatts == 24.1)
    }

    @Test("On a charger without a live charger figure the sensor's own load figure is used")
    func loadNeedsLiveCharger() {
        let merged = slow().applying(LivePowerReading(
            systemLoadWatts: 24.1,
            batteryMilliamps: 2_400,
            batteryMillivolts: 12_000
        ))

        #expect(merged.systemLoadWatts == 24.1)
    }

    @Test("A balance of zero or less is not a load; the sensor's own figure is used")
    func impossibleBalanceFallsBack() {
        // 20 W arriving cannot put 28.8 W into the battery.
        let merged = slow().applying(LivePowerReading(
            adapterInputWatts: 20,
            systemLoadWatts: 12,
            batteryMilliamps: 2_400,
            batteryMillivolts: 12_000
        ))

        #expect(merged.systemLoadWatts == 12)
    }

    @Test("With no usable balance and no sensor figure the slow load figure stays")
    func noBalanceNoSensorKeepsSlowFigure() {
        let merged = slow().applying(LivePowerReading(
            adapterInputWatts: 20,
            batteryMilliamps: 2_400,
            batteryMillivolts: 12_000
        ))

        #expect(merged.systemLoadWatts == 32.9)
    }

    @Test("The balance rule itself: missing figures and impossible sums give nil")
    func balancedLoadRule() throws {
        let charging = try #require(PowerSnapshot.balancedLoadWatts(arrivingWatts: 60.5, batteryWatts: 28.1))
        #expect(abs(charging - 32.4) < 0.001)
        let draining = try #require(PowerSnapshot.balancedLoadWatts(arrivingWatts: 0, batteryWatts: -17.3))
        #expect(abs(draining - 17.3) < 0.001)

        #expect(PowerSnapshot.balancedLoadWatts(arrivingWatts: nil, batteryWatts: 28.1) == nil)
        #expect(PowerSnapshot.balancedLoadWatts(arrivingWatts: 60.5, batteryWatts: nil) == nil)
        #expect(PowerSnapshot.balancedLoadWatts(arrivingWatts: 30, batteryWatts: 30) == nil)
        #expect(PowerSnapshot.balancedLoadWatts(arrivingWatts: 20, batteryWatts: 28.8) == nil)
        #expect(PowerSnapshot.balancedLoadWatts(arrivingWatts: 300, batteryWatts: -300) == nil)
        #expect(PowerSnapshot.balancedLoadWatts(arrivingWatts: 30, batteryWatts: 29.8) == nil)
        #expect(PowerSnapshot.balancedLoadWatts(arrivingWatts: Double.nan, batteryWatts: 10) == nil)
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

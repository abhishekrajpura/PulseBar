//
//  PowerReadoutTests.swift
//  MonitorKitTests
//

import Foundation
import Testing
@testable import MonitorKit

@Suite("PowerReadout")
struct PowerReadoutTests {

    private func snapshot(
        external: Bool = true,
        battery: Double? = 28.1,
        input: Double? = 66.33,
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

    // MARK: - State

    @Test("Plugged in with power flowing into the battery is charging")
    func stateCharging() {
        #expect(PowerReadout.state(of: snapshot()) == .charging)
    }

    @Test("Plugged in with an idle battery is plugged in, not charging")
    func statePluggedIn() {
        #expect(PowerReadout.state(of: snapshot(battery: 0.2)) == .pluggedIn)
        #expect(PowerReadout.state(of: snapshot(battery: nil)) == .pluggedIn)
    }

    @Test("No charger means on battery")
    func stateOnBattery() {
        #expect(PowerReadout.state(of: snapshot(external: false, battery: -18, input: nil, rated: nil)) == .onBattery)
    }

    // MARK: - Menu bar text

    @Test("On a charger the menu bar shows the watts coming from the charger")
    func menuBarTextOnCharger() {
        #expect(PowerReadout.menuBarText(for: snapshot()) == "66W")
    }

    @Test("Without charger telemetry the menu bar falls back to the battery charge rate")
    func menuBarTextFallsBackToBatteryRate() {
        #expect(PowerReadout.menuBarText(for: snapshot(input: nil)) == "28W")
    }

    @Test("On a charger with no charger figure and a full battery, the menu bar shows what the Mac is using, not 0W")
    func menuBarTextFullBatteryUsesLoad() {
        #expect(PowerReadout.menuBarText(for: snapshot(battery: 0.0, input: nil, load: 14.4)) == "14W")
    }

    @Test("On a charger with no charger figure and a draining battery, the menu bar shows the drain, not 0W")
    func menuBarTextDrainingOnChargerUsesDrain() {
        #expect(PowerReadout.menuBarText(for: snapshot(battery: -12.0, input: nil, load: 30.0)) == "12W")
        #expect(PowerReadout.state(of: snapshot(battery: -12.0, input: nil, load: 30.0)) == .pluggedIn)
    }

    @Test("On a charger with no charger figure, an idle battery and no load figure, there is nothing to show")
    func menuBarTextIdleNoLoad() {
        #expect(PowerReadout.menuBarText(for: snapshot(battery: 0.1, input: nil, load: nil)) == nil)
    }

    @Test("On battery the menu bar shows the drain as a plain positive number")
    func menuBarTextOnBattery() {
        let onBattery = snapshot(external: false, battery: -17.6, input: nil, rated: nil)
        #expect(PowerReadout.menuBarText(for: onBattery) == "18W")
    }

    @Test("On battery with no gauge reading the system load is shown instead")
    func menuBarTextOnBatteryUsesLoad() {
        let onBattery = snapshot(external: false, battery: nil, input: nil, load: 12.4, rated: nil)
        #expect(PowerReadout.menuBarText(for: onBattery) == "12W")
    }

    @Test("With nothing to show the menu bar text is nil")
    func menuBarTextNil() {
        #expect(PowerReadout.menuBarText(for: snapshot(battery: nil, input: nil, load: nil)) == nil)
    }

    // MARK: - Detail rows

    @Test("Charging lists charger, battery and system figures in that order")
    func rowsCharging() {
        #expect(PowerReadout.rows(for: snapshot()) == [
            PowerReadout.Row(label: "From charger", value: "66.3 W of 70 W"),
            PowerReadout.Row(label: "Into battery", value: "28.1 W"),
            PowerReadout.Row(label: "Mac is using", value: "32.9 W"),
        ])
    }

    @Test("A charger with no known rating shows just the live figure")
    func rowsWithoutRating() {
        let rows = PowerReadout.rows(for: snapshot(rated: nil))
        #expect(rows.first == PowerReadout.Row(label: "From charger", value: "66.3 W"))
    }

    @Test("A full battery on a charger reads as not charging")
    func rowsNotCharging() {
        let rows = PowerReadout.rows(for: snapshot(battery: 0.0, input: 14.2, load: 13.9))
        #expect(rows == [
            PowerReadout.Row(label: "From charger", value: "14.2 W of 70 W"),
            PowerReadout.Row(label: "Into battery", value: "Not charging"),
            PowerReadout.Row(label: "Mac is using", value: "13.9 W"),
        ])
    }

    @Test("On battery the charger row says not connected and the drain is positive")
    func rowsOnBattery() {
        let onBattery = snapshot(external: false, battery: -17.64, input: nil, load: 17.2, rated: nil)
        #expect(PowerReadout.rows(for: onBattery) == [
            PowerReadout.Row(label: "From charger", value: "Not connected"),
            PowerReadout.Row(label: "From battery", value: "17.6 W"),
            PowerReadout.Row(label: "Mac is using", value: "17.2 W"),
        ])
    }

    @Test("A weak charger that can't keep up shows the battery still draining")
    func rowsDrainingWhilePluggedIn() {
        let rows = PowerReadout.rows(for: snapshot(battery: -6.5, input: 28.0, load: 34.0, rated: 30))
        #expect(rows == [
            PowerReadout.Row(label: "From charger", value: "28.0 W of 30 W"),
            PowerReadout.Row(label: "From battery", value: "6.5 W"),
            PowerReadout.Row(label: "Mac is using", value: "34.0 W"),
        ])
    }

    @Test("Figures the Mac didn't report show a dash, keeping three rows")
    func rowsWithMissingFigures() {
        let rows = PowerReadout.rows(for: snapshot(battery: nil, input: nil, load: nil))
        #expect(rows == [
            PowerReadout.Row(label: "From charger", value: "—"),
            PowerReadout.Row(label: "Into battery", value: "—"),
            PowerReadout.Row(label: "Mac is using", value: "—"),
        ])
    }
}

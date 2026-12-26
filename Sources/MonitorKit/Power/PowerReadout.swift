//
//  PowerReadout.swift
//  MonitorKit
//
//  Turns a PowerSnapshot into the words and numbers shown to the user:
//  the short menu bar text and the three detail rows. Pure, unit-tested,
//  and shared by the menu bar readout and the dropdown panel so both
//  always say the same thing.
//

import Foundation

/// Presentation of a ``PowerSnapshot``.
public enum PowerReadout {

    /// The situation the Mac is in, used to pick an icon.
    public enum State: Equatable, Sendable {
        /// Charger connected and power is going into the battery.
        case charging
        /// Charger connected, battery not gaining (full or held).
        case pluggedIn
        /// Running from the battery.
        case onBattery
    }

    /// One labelled figure ("From charger" / "66.3 W of 70 W").
    public struct Row: Equatable, Sendable, Identifiable {
        public var label: String
        public var value: String

        public var id: String { label }

        public init(label: String, value: String) {
            self.label = label
            self.value = value
        }
    }

    /// Battery power smaller than this either way counts as idle; the
    /// gauge always reads a few hundredths of a watt of noise.
    static let idleBatteryWatts = 0.5

    /// Shown for a figure the Mac didn't report.
    static let missing = "—"

    // MARK: - State

    public static func state(of snapshot: PowerSnapshot) -> State {
        guard snapshot.isExternalConnected else { return .onBattery }
        return (snapshot.batteryWatts ?? 0) >= idleBatteryWatts ? .charging : .pluggedIn
    }

    // MARK: - Menu bar

    /// The one number for the menu bar, as whole watts ("66W"). On a
    /// charger: what the charger is delivering. On battery: what is being
    /// drawn. Nil when there is nothing to show.
    public static func menuBarText(for snapshot: PowerSnapshot) -> String? {
        headlineWatts(for: snapshot).map { "\(Int($0.rounded()))W" }
    }

    private static func headlineWatts(for snapshot: PowerSnapshot) -> Double? {
        guard snapshot.isExternalConnected else {
            return snapshot.batteryWatts.map(abs) ?? snapshot.systemLoadWatts
        }
        // Without a charger figure, fall back to real battery flow, then
        // to what the Mac is using. An idle battery is skipped: "0W"
        // would hide a figure that actually says something.
        return snapshot.adapterInputWatts
            ?? flowingBatteryWatts(snapshot.batteryWatts)
            ?? snapshot.systemLoadWatts
    }

    /// The size of the battery's power flow, or nil when it is idle or
    /// unknown.
    private static func flowingBatteryWatts(_ batteryWatts: Double?) -> Double? {
        guard let batteryWatts, abs(batteryWatts) >= idleBatteryWatts else { return nil }
        return abs(batteryWatts)
    }

    // MARK: - Detail rows

    /// Always exactly three rows (charger, battery, system) so the layout
    /// that shows them never changes height.
    public static func rows(for snapshot: PowerSnapshot) -> [Row] {
        [chargerRow(for: snapshot), batteryRow(for: snapshot), systemRow(for: snapshot)]
    }

    private static func chargerRow(for snapshot: PowerSnapshot) -> Row {
        let label = "From charger"
        guard snapshot.isExternalConnected else {
            return Row(label: label, value: "Not connected")
        }
        guard let input = snapshot.adapterInputWatts else {
            return Row(label: label, value: missing)
        }
        let rating = snapshot.adapterRatedWatts.map { " of \($0) W" } ?? ""
        return Row(label: label, value: watts(input) + rating)
    }

    private static func batteryRow(for snapshot: PowerSnapshot) -> Row {
        guard let battery = snapshot.batteryWatts else {
            return Row(label: "Into battery", value: missing)
        }
        if battery <= -idleBatteryWatts {
            return Row(label: "From battery", value: watts(-battery))
        }
        if battery >= idleBatteryWatts {
            return Row(label: "Into battery", value: watts(battery))
        }
        return Row(
            label: "Into battery",
            value: snapshot.isExternalConnected ? "Not charging" : watts(0)
        )
    }

    private static func systemRow(for snapshot: PowerSnapshot) -> Row {
        Row(label: "Mac is using", value: snapshot.systemLoadWatts.map(watts) ?? missing)
    }

    /// "66.3 W" — one decimal, fixed, so the digits don't jump around.
    static func watts(_ value: Double) -> String {
        String(format: "%.1f W", value)
    }
}

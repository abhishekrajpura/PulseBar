//
//  PowerSnapshot.swift
//  MonitorKit
//
//  Value type for electrical power flow (watts): what the charger is
//  delivering, what is going into or out of the battery, and what the Mac
//  itself is using. Plus the pure parser for the slow source of those
//  figures, the AppleSmartBattery entry in the IOKit registry.
//
//  Two sources feed a snapshot:
//    - The registry entry (read with public IOKit calls). Complete, but
//      the driver only refreshes it about once a minute.
//    - The live sensors (see PowerMonitor / SMCConnection), overlaid with
//      `applying(_:)` when available, which refresh every second.
//

import Foundation

/// One power-flow measurement, in watts.
public struct PowerSnapshot: Equatable, Sendable {
    public var timestamp: Date

    /// True when a charger is connected.
    public var isExternalConnected: Bool

    /// Battery power, signed: positive while charging, negative while
    /// draining. Nil when the gauge reported nothing usable.
    public var batteryWatts: Double?

    /// Power arriving from the charger. Nil when no charger is connected
    /// or the Mac doesn't report it.
    public var adapterInputWatts: Double?

    /// Power the Mac itself is using (battery charging not included).
    /// With live sensors this is the balance of the charger and battery
    /// figures, so all three describe the same moment.
    public var systemLoadWatts: Double?

    /// The charger's rated maximum (for example 70). Nil when unknown or
    /// no charger is connected.
    public var adapterRatedWatts: Int?

    /// True when the figures come from the once-a-second sensors rather
    /// than the once-a-minute registry entry.
    public var isLive: Bool

    public init(
        timestamp: Date,
        isExternalConnected: Bool,
        batteryWatts: Double? = nil,
        adapterInputWatts: Double? = nil,
        systemLoadWatts: Double? = nil,
        adapterRatedWatts: Int? = nil,
        isLive: Bool = false
    ) {
        self.timestamp = timestamp
        self.isExternalConnected = isExternalConnected
        self.batteryWatts = batteryWatts
        self.adapterInputWatts = adapterInputWatts
        self.systemLoadWatts = systemLoadWatts
        self.adapterRatedWatts = adapterRatedWatts
        self.isLive = isLive
    }

    /// Whether any watt figure is present at all.
    public var hasFigures: Bool {
        batteryWatts != nil || adapterInputWatts != nil || systemLoadWatts != nil
    }
}

/// Decodes the AppleSmartBattery registry properties. Pure, unit-tested.
/// The dictionary's contents are vendor-defined, so every field is
/// optional and every number is range-checked before it is believed.
public enum PowerTelemetryParser {

    /// Anything above this is a garbage reading, not a laptop.
    public static let maximumPlausibleWatts = 400.0

    /// Property names published by the battery driver.
    enum Key {
        static let externalConnected = "ExternalConnected"
        static let voltage = "Voltage"
        static let instantAmperage = "InstantAmperage"
        static let amperage = "Amperage"
        static let adapterDetails = "AdapterDetails"
        static let adapterWatts = "Watts"
        static let telemetry = "PowerTelemetryData"
        static let systemPowerIn = "SystemPowerIn"
        static let systemLoad = "SystemLoad"

        /// Everything the monitor needs to copy out of the registry.
        static let all = [
            externalConnected, voltage, instantAmperage, amperage,
            adapterDetails, telemetry,
        ]
    }

    /// Parses one set of properties. Returns nil when they carry no watt
    /// figure at all.
    public static func parse(
        _ properties: [String: Any],
        timestamp: Date = Date()
    ) -> PowerSnapshot? {
        let isConnected = properties[Key.externalConnected] as? Bool ?? false
        let adapter = properties[Key.adapterDetails] as? [String: Any]
        let telemetry = properties[Key.telemetry] as? [String: Any]

        let current = signedInteger(properties[Key.instantAmperage])
            ?? signedInteger(properties[Key.amperage])

        let snapshot = PowerSnapshot(
            timestamp: timestamp,
            isExternalConnected: isConnected,
            batteryWatts: batteryWatts(
                milliamps: current,
                millivolts: signedInteger(properties[Key.voltage])
            ),
            adapterInputWatts: isConnected
                ? watts(fromMilliwatts: telemetry?[Key.systemPowerIn])
                : nil,
            systemLoadWatts: watts(fromMilliwatts: telemetry?[Key.systemLoad]),
            adapterRatedWatts: isConnected ? ratedWatts(adapter?[Key.adapterWatts]) : nil
        )
        return snapshot.hasFigures ? snapshot : nil
    }

    // MARK: - Shared conversions

    /// Signed battery power from gauge current and voltage. Nil unless
    /// both are present and the product is plausible.
    static func batteryWatts(milliamps: Int?, millivolts: Int?) -> Double? {
        guard let milliamps, let millivolts, millivolts > 0 else { return nil }
        let watts = Double(milliamps) * Double(millivolts) / 1_000_000
        return plausible(abs(watts)) ? watts : nil
    }

    /// Whether a non-negative watt figure is believable.
    static func plausible(_ watts: Double) -> Bool {
        watts.isFinite && watts >= 0 && watts <= maximumPlausibleWatts
    }

    // MARK: - Private helpers

    private static func watts(fromMilliwatts value: Any?) -> Double? {
        guard let milliwatts = signedInteger(value), milliwatts > 0 else { return nil }
        let watts = Double(milliwatts) / 1_000
        return plausible(watts) ? watts : nil
    }

    private static func ratedWatts(_ value: Any?) -> Int? {
        guard let watts = signedInteger(value), watts > 0,
              plausible(Double(watts)) else { return nil }
        return watts
    }

    /// Reads an integer however it arrived (IOKit hands back CFNumbers;
    /// tests pass Swift integers). The registry stores negative currents
    /// as unsigned 64-bit two's-complement numbers, so the 64 bits are
    /// reinterpreted as signed rather than rejected. Booleans are not
    /// numbers here: a flag in a number's place is ignored.
    private static func signedInteger(_ value: Any?) -> Int? {
        guard let value, let number = value as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID()
        else { return nil }
        return Int(truncatingIfNeeded: number.int64Value)
    }
}

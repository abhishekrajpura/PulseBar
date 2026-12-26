//
//  LivePowerReading.swift
//  MonitorKit
//
//  The once-a-second sensor figures, and the pure rule for laying them
//  over a slower registry-based snapshot. Kept separate from the sensor
//  plumbing so the merge rules are unit-tested without hardware.
//

import Foundation

/// Raw live sensor values. Every field is optional: a sensor a given Mac
/// doesn't have simply stays nil and the slower figure is kept.
public struct LivePowerReading: Equatable, Sendable {
    /// Power arriving from the charger, watts.
    public var adapterInputWatts: Double?

    /// Power the Mac itself is using, watts.
    public var systemLoadWatts: Double?

    /// Battery current, milliamps: positive charging, negative draining.
    public var batteryMilliamps: Int?

    /// Battery voltage, millivolts.
    public var batteryMillivolts: Int?

    public init(
        adapterInputWatts: Double? = nil,
        systemLoadWatts: Double? = nil,
        batteryMilliamps: Int? = nil,
        batteryMillivolts: Int? = nil
    ) {
        self.adapterInputWatts = adapterInputWatts
        self.systemLoadWatts = systemLoadWatts
        self.batteryMilliamps = batteryMilliamps
        self.batteryMillivolts = batteryMillivolts
    }

    /// Rounds a sensor reading to a whole number of units. Nil for a
    /// missing reading and for one no integer can hold (a garbage value
    /// must degrade to "no figure", never crash the conversion).
    static func wholeUnits(_ reading: Double?) -> Int? {
        reading.flatMap { Int(exactly: $0.rounded()) }
    }
}

extension PowerSnapshot {

    /// Below this, charger input counts as "nothing arriving".
    static let minimumChargerWatts = 0.5

    /// A live watt figure, or nil when it is missing or not believable.
    private static func believable(_ watts: Double?) -> Double? {
        guard let watts, PowerTelemetryParser.plausible(watts) else { return nil }
        return watts
    }

    /// Returns a copy with any believable live figures laid over this
    /// snapshot's slower ones. Figures the live reading lacks (or reports
    /// implausibly) keep their existing values.
    public func applying(_ live: LivePowerReading) -> PowerSnapshot {
        let liveInput: Double? = Self.believable(live.adapterInputWatts)
        let liveLoad: Double? = Self.believable(live.systemLoadWatts)
        let liveBattery: Double? = PowerTelemetryParser.batteryWatts(
            milliamps: live.batteryMilliamps,
            millivolts: live.batteryMillivolts
        )

        // The live sensors notice plugging and unplugging before the
        // slower registry entry does. Real power arriving proves a charger
        // is there; nothing arriving while the battery drains means it was
        // just pulled (or is delivering nothing, which reads the same).
        let nothingArriving = liveInput.map { $0 < Self.minimumChargerWatts } ?? false
        let isDraining = liveBattery.map { $0 <= -PowerReadout.idleBatteryWatts } ?? false
        let isConnected = (isExternalConnected && !(nothingArriving && isDraining))
            || (liveInput ?? 0) >= Self.minimumChargerWatts

        return PowerSnapshot(
            timestamp: timestamp,
            isExternalConnected: isConnected,
            batteryWatts: liveBattery ?? batteryWatts,
            adapterInputWatts: isConnected ? (liveInput ?? adapterInputWatts) : nil,
            systemLoadWatts: liveLoad ?? systemLoadWatts,
            adapterRatedWatts: isConnected ? adapterRatedWatts : nil,
            isLive: isLive || liveInput != nil || liveLoad != nil || liveBattery != nil
        )
    }
}

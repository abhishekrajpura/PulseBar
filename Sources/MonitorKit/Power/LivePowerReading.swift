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

    /// Power the Mac itself is using, watts, as its own sensor reports
    /// it. That sensor runs one reading behind the others, so this is
    /// only the fallback for the balanced figure.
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

    /// A running Mac always uses more than this. A smaller (or negative)
    /// balance means the two figures behind it disagree, not a real load.
    static let minimumLoadWatts = 0.5

    /// A live watt figure, or nil when it is missing or not believable.
    private static func believable(_ watts: Double?) -> Double? {
        guard let watts, PowerTelemetryParser.plausible(watts) else { return nil }
        return watts
    }

    /// What the Mac is using, worked out from the charger and battery
    /// figures of one sensor reading: what arrives, minus what goes into
    /// the battery (a draining battery adds to it instead).
    ///
    /// Why not simply the sensor's own figure: that one runs a reading
    /// behind the charger and battery sensors. Measured on an M4 Pro
    /// (29 Dec 2026, 150 one-second readings), the three figures of one
    /// reading were 4.6 W apart on average and up to 18 W apart when the
    /// load changed; with the sensor's figure taken one reading later
    /// they were 0.3 W apart. This balance is that same number without
    /// the delay, so the three rows always describe the same moment.
    ///
    /// - Returns: Nil when either figure is missing or the result is not
    ///   a believable load; the caller then keeps the sensor's figure.
    static func balancedLoadWatts(arrivingWatts: Double?, batteryWatts: Double?) -> Double? {
        guard let arrivingWatts, let batteryWatts else { return nil }
        let load = arrivingWatts - batteryWatts
        guard load >= minimumLoadWatts, PowerTelemetryParser.plausible(load) else { return nil }
        return load
    }

    /// Returns a copy with any believable live figures laid over this
    /// snapshot's slower ones. Figures the live reading lacks (or reports
    /// implausibly) keep their existing values. What the Mac is using is
    /// balanced from the live charger and battery figures when both are
    /// there (see ``balancedLoadWatts(arrivingWatts:batteryWatts:)``).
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

        // Only live figures go into the balance: a slow figure can be a
        // minute old and would not belong to this reading. On battery
        // what arrives counts as zero, but only when the charger sensor
        // is there to say so: without it, a charger plugged in since the
        // last slow refresh could not be seen.
        let liveBalance = Self.balancedLoadWatts(
            arrivingWatts: isConnected ? liveInput : liveInput.map { _ in 0 },
            batteryWatts: liveBattery
        )

        return PowerSnapshot(
            timestamp: timestamp,
            isExternalConnected: isConnected,
            batteryWatts: liveBattery ?? batteryWatts,
            adapterInputWatts: isConnected ? (liveInput ?? adapterInputWatts) : nil,
            systemLoadWatts: liveBalance ?? liveLoad ?? systemLoadWatts,
            adapterRatedWatts: isConnected ? adapterRatedWatts : nil,
            isLive: isLive || liveInput != nil || liveLoad != nil || liveBattery != nil
        )
    }
}

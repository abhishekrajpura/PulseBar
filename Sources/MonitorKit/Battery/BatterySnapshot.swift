//
//  BatterySnapshot.swift
//  MonitorKit
//
//  Value type for battery state, plus the pure parser that decodes the
//  power-source description dictionary from IOKit's IOPowerSources API
//  (fully public). Desktops without a battery simply produce no snapshot.
//

import Foundation

/// One battery measurement.
public struct BatterySnapshot: Equatable, Sendable {
    public var timestamp: Date

    /// Charge level in `0...1`.
    public var level: Double

    /// True when actively charging (plugged in and not yet full).
    public var isCharging: Bool

    /// True when on AC power (charging or full).
    public var isPluggedIn: Bool

    /// Estimated minutes until empty (on battery), when the power manager
    /// has an estimate.
    public var minutesToEmpty: Int?

    /// Estimated minutes until fully charged (on AC), when available.
    public var minutesToFull: Int?

    public init(
        timestamp: Date,
        level: Double,
        isCharging: Bool,
        isPluggedIn: Bool,
        minutesToEmpty: Int? = nil,
        minutesToFull: Int? = nil
    ) {
        self.timestamp = timestamp
        self.level = level
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
        self.minutesToEmpty = minutesToEmpty
        self.minutesToFull = minutesToFull
    }
}

/// Decodes an IOPowerSources description dictionary. Pure, unit-tested.
public enum BatteryDescriptionParser {

    /// Key spellings from IOPSKeys.h (public constants, inlined here so
    /// the parser stays a pure function over a plain dictionary).
    enum Key {
        static let type = "Type"
        static let internalBattery = "InternalBattery"
        static let isPresent = "Is Present"
        static let currentCapacity = "Current Capacity"
        static let maxCapacity = "Max Capacity"
        static let isCharging = "Is Charging"
        static let powerSourceState = "Power Source State"
        static let acPower = "AC Power"
        static let timeToEmpty = "Time to Empty"
        static let timeToFull = "Time to Full Charge"
    }

    /// Parses one description. Returns nil unless it describes a present
    /// internal battery with sane capacity values.
    public static func parse(
        _ description: [String: Any],
        timestamp: Date = Date()
    ) -> BatterySnapshot? {
        guard description[Key.type] as? String == Key.internalBattery,
              description[Key.isPresent] as? Bool ?? true,
              let current = description[Key.currentCapacity] as? Int,
              let maximum = description[Key.maxCapacity] as? Int,
              maximum > 0
        else { return nil }

        return BatterySnapshot(
            timestamp: timestamp,
            level: min(max(Double(current) / Double(maximum), 0), 1),
            isCharging: description[Key.isCharging] as? Bool ?? false,
            isPluggedIn: description[Key.powerSourceState] as? String == Key.acPower,
            minutesToEmpty: positiveMinutes(description[Key.timeToEmpty]),
            minutesToFull: positiveMinutes(description[Key.timeToFull])
        )
    }

    /// IOKit reports -1 for "still calculating"; treat that (and garbage)
    /// as no estimate.
    private static func positiveMinutes(_ value: Any?) -> Int? {
        guard let minutes = value as? Int, minutes > 0 else { return nil }
        return minutes
    }
}

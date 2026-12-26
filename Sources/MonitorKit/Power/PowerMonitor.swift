//
//  PowerMonitor.swift
//  MonitorKit
//
//  Samples power flow in watts: charger input, battery charge/drain, and
//  what the Mac itself is using.
//
//  Two layers, slow then live:
//    1. The AppleSmartBattery registry entry, read with public IOKit
//       calls. Always the base: it knows whether a charger is connected
//       and the charger's rated watts. The driver refreshes it only about
//       once a minute, though.
//    2. The sensor controller (SMCConnection), which refreshes every
//       second. Its figures are laid over the base when available. If it
//       can't be opened, the base figures are used as they are.
//

import Darwin
import Foundation
import IOKit

/// Actor that produces ``PowerSnapshot`` values on demand.
public actor PowerMonitor {

    /// Live sensor session, opened on first use.
    private var sensors: SMCConnection?

    /// Set after a failed open so it isn't retried (and logged) every beat.
    private var sensorsUnavailable = false

    /// The sensors refresh about once a second, and reading the four of
    /// them takes about 0.7 ms of round trips to the sensor controller,
    /// so asking more often only costs energy. Slightly under a second so
    /// a 1 s sampling loop with timer jitter still gets a fresh reading
    /// every beat.
    public static let minimumInterval: TimeInterval = 0.9

    /// The most recent reading, reused within ``minimumInterval``.
    private var latest: PowerSnapshot?

    public init() {}

    /// Takes a reading, or returns the previous one if it is less than
    /// ``minimumInterval`` old.
    ///
    /// - Returns: A snapshot, or `nil` on Macs without an internal battery
    ///   (desktops) or when no watt figure is available at all.
    public func sample(timestamp: Date = Date()) -> PowerSnapshot? {
        if let latest {
            let age = timestamp.timeIntervalSince(latest.timestamp)
            if age >= 0, age < Self.minimumInterval { return latest }
        }
        latest = read(timestamp: timestamp)
        return latest
    }

    private func read(timestamp: Date) -> PowerSnapshot? {
        guard let properties = Self.copyBatteryProperties() else { return nil }

        let base = PowerTelemetryParser.parse(properties, timestamp: timestamp)
            ?? PowerSnapshot(
                timestamp: timestamp,
                isExternalConnected:
                    properties[PowerTelemetryParser.Key.externalConnected] as? Bool ?? false
            )

        let snapshot = liveReading().map(base.applying) ?? base
        return snapshot.hasFigures ? snapshot : nil
    }

    // MARK: - Live sensors

    /// Reads the live sensors, or nil when they can't be reached.
    private func liveReading() -> LivePowerReading? {
        guard let sensors = openSensors() else { return nil }

        return LivePowerReading(
            adapterInputWatts: sensors.number(for: SMCConnection.Sensor.chargerInputWatts),
            systemLoadWatts: sensors.number(for: SMCConnection.Sensor.systemTotalWatts),
            batteryMilliamps: LivePowerReading.wholeUnits(
                sensors.number(for: SMCConnection.Sensor.batteryMilliamps)
            ),
            batteryMillivolts: LivePowerReading.wholeUnits(
                sensors.number(for: SMCConnection.Sensor.batteryMillivolts)
            )
        )
    }

    private func openSensors() -> SMCConnection? {
        if let sensors { return sensors }
        guard !sensorsUnavailable else { return nil }

        guard let opened = SMCConnection() else {
            sensorsUnavailable = true
            Log.monitor.notice(
                "Live power sensors unavailable; watt figures will refresh about once a minute"
            )
            return nil
        }
        sensors = opened
        return opened
    }

    // MARK: - IOKit plumbing

    /// Copies the handful of battery properties the parser needs. Nil when
    /// the Mac has no battery entry.
    private static func copyBatteryProperties() -> [String: Any]? {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("AppleSmartBattery")
        )
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        let properties = Dictionary(
            uniqueKeysWithValues: PowerTelemetryParser.Key.all.compactMap { key in
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)
                    .map { (key, $0.takeRetainedValue() as Any) }
            }
        )
        return properties.isEmpty ? nil : properties
    }
}

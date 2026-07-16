//
//  BatteryMonitor.swift
//  MonitorKit
//
//  Samples battery state via the official IOPowerSources API
//  (IOKit/ps/IOPowerSources.h). Instantaneous gauge — no baseline needed.
//

import Foundation
import IOKit.ps

/// Actor that produces ``BatterySnapshot`` values on demand.
public actor BatteryMonitor {

    public init() {}

    /// Takes a reading.
    ///
    /// - Returns: A snapshot, or `nil` on machines without an internal
    ///   battery (desktops) or if the power-sources blob is unavailable.
    public func sample(timestamp: Date = Date()) -> BatterySnapshot? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(blob, source)?
                .takeUnretainedValue() as? [String: Any] else { continue }

            if let snapshot = BatteryDescriptionParser.parse(description, timestamp: timestamp) {
                return snapshot
            }
        }
        return nil
    }
}

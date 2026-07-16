//
//  GPUStatisticsParser.swift
//  MonitorKit
//
//  Turns a driver "PerformanceStatistics" dictionary into typed values.
//
//  The dictionary shape is not API: keys and value types vary by GPU vendor
//  and macOS release. Parsing is therefore strictly best-effort — every
//  value is optional, unknown types are ignored, and out-of-range
//  percentages are clamped. Pure code, fully unit-tested.
//
//  Known key spellings by vendor (observed, not documented):
//    Apple Silicon (AGX):  "Device Utilization %", "Renderer Utilization %",
//                          "Tiler Utilization %", "In use system memory",
//                          "Alloc system memory"
//    AMD:                  "Device Utilization %", "GPU Activity(%)",
//                          "vramUsedBytes", "gartUsedBytes"
//

import Foundation

/// Best-effort decoder for IOAccelerator performance statistics.
public enum GPUStatisticsParser {

    /// The typed result of parsing one statistics dictionary.
    public struct Parsed: Equatable, Sendable {
        public var utilization: Double?
        public var rendererUtilization: Double?
        public var tilerUtilization: Double?
        public var usedMemoryBytes: UInt64?

        public init(
            utilization: Double? = nil,
            rendererUtilization: Double? = nil,
            tilerUtilization: Double? = nil,
            usedMemoryBytes: UInt64? = nil
        ) {
            self.utilization = utilization
            self.rendererUtilization = rendererUtilization
            self.tilerUtilization = tilerUtilization
            self.usedMemoryBytes = usedMemoryBytes
        }

        /// True when the dictionary yielded nothing usable — the caller
        /// should try the next accelerator entry.
        public var isEmpty: Bool {
            utilization == nil && rendererUtilization == nil
                && tilerUtilization == nil && usedMemoryBytes == nil
        }
    }

    /// Keys tried in order for overall device utilization.
    static let utilizationKeys = ["Device Utilization %", "GPU Activity(%)"]

    /// Keys tried in order for GPU memory in use (bytes).
    static let usedMemoryKeys = ["In use system memory", "vramUsedBytes", "gartUsedBytes"]

    /// Parses one statistics dictionary. Never throws: missing or malformed
    /// entries simply produce nil fields.
    public static func parse(_ statistics: [String: Any]) -> Parsed {
        Parsed(
            utilization: firstPercentage(in: statistics, keys: utilizationKeys),
            rendererUtilization: percentage(statistics["Renderer Utilization %"]),
            tilerUtilization: percentage(statistics["Tiler Utilization %"]),
            usedMemoryBytes: firstByteCount(in: statistics, keys: usedMemoryKeys)
        )
    }

    // MARK: - Value coercion

    private static func firstPercentage(in statistics: [String: Any], keys: [String]) -> Double? {
        for key in keys {
            if let value = percentage(statistics[key]) { return value }
        }
        return nil
    }

    private static func firstByteCount(in statistics: [String: Any], keys: [String]) -> UInt64? {
        for key in keys {
            if let value = byteCount(statistics[key]) { return value }
        }
        return nil
    }

    /// Coerces a 0–100 driver percentage into a clamped `0...1` fraction.
    private static func percentage(_ value: Any?) -> Double? {
        guard let number = doubleValue(value) else { return nil }
        return min(max(number / 100.0, 0), 1)
    }

    /// Coerces a byte count, rejecting negatives.
    private static func byteCount(_ value: Any?) -> UInt64? {
        guard let number = doubleValue(value), number >= 0 else { return nil }
        return UInt64(number)
    }

    /// The registry bridges values as NSNumber (or occasionally as Swift
    /// numeric types in tests); accept any of them, reject everything else.
    private static func doubleValue(_ value: Any?) -> Double? {
        switch value {
        case let number as NSNumber: return number.doubleValue
        case let number as Double: return number
        case let number as Int: return Double(number)
        case let number as UInt64: return Double(number)
        default: return nil
        }
    }
}

//
//  CableMonitor.swift
//  MonitorKit
//
//  Looks up the cable charging the Mac, or connecting a device to it. Reading registry
//  properties is public IOKit API; the entries themselves are not
//  documented, so on a Mac (or a future macOS) without them the answer is
//  simply nil. Decoding lives in ChargingCableParser.
//

import Foundation
import IOKit

/// Actor that produces ``ChargingCable`` values on demand.
public actor CableMonitor {

    private static let powerSourceClass = "IOPortFeaturePowerSource"
    /// The cable's chip, as opposed to the charger at the far end.
    private static let cableChipClass = "IOPortTransportComponentCCUSBPDSOPp"

    public init() {}

    /// Takes a reading. Nil when nothing is known about any cable.
    public func sample() -> ChargingCable? {
        let sources = Self.entries(
            ofClass: Self.powerSourceClass,
            keys: [
                ChargingCableParser.Key.portType, ChargingCableParser.Key.portNumber,
                ChargingCableParser.Key.sourceName, ChargingCableParser.Key.winningOption,
            ]
        )
        let chips = Self.entries(
            ofClass: Self.cableChipClass,
            keys: [
                ChargingCableParser.Key.portType, ChargingCableParser.Key.portNumber,
                ChargingCableParser.Key.metadata, ChargingCableParser.Key.revision,
            ]
        )
        return ChargingCableParser.parse(powerSources: sources, chips: chips)
    }

    // MARK: - IOKit plumbing

    /// The chosen properties of every registry entry of one class.
    private static func entries(ofClass name: String, keys: [String]) -> [[String: Any]] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault, IOServiceMatching(name), &iterator
        ) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        return sequence(state: iterator) { iterator -> io_object_t? in
            let service = IOIteratorNext(iterator)
            return service == 0 ? nil : service
        }.map { service in
            defer { IOObjectRelease(service) }
            return Dictionary(uniqueKeysWithValues: keys.compactMap { key in
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)
                    .map { (key, $0.takeRetainedValue() as Any) }
            })
        }
    }
}

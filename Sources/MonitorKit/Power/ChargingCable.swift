//
//  ChargingCable.swift
//  MonitorKit
//
//  What the cable the Mac is charging through can carry, and the pure
//  parser that works it out from the registry entries of the USB-C ports.
//
//  A USB-C cable made for more than 60 W must contain a small chip that
//  states its limits (the "e-marker", defined by the USB Power Delivery
//  standard). The Mac asks that chip when the cable is plugged in and
//  publishes the raw answer. This is the cable's own claim: nothing here
//  measures the wire.
//

import Foundation

/// The cable charging the Mac or, when none is, the one connecting a device.
public enum ChargingCable: Equatable, Sendable {
    /// The cable's chip states this limit.
    case rated(watts: Int)

    /// The chip wasn't read, but the charger agreed to more than 3 A. It
    /// may only do that over a 5 A cable, so the cable is at least this.
    case atLeast(watts: Int)

    /// Charging over USB-C, but the Mac has no answer from the cable. Says
    /// nothing about the cable: only the side that powers the chip can talk
    /// to it, and some chargers keep that role to themselves.
    case unread

    /// Short text for the dropdown.
    public var text: String {
        switch self {
        case .rated(let watts): "Up to \(watts) W"
        case .atLeast(let watts): "\(watts) W or more"
        case .unread: "Not readable"
        }
    }

    /// Longer explanation, shown when hovering over the line.
    public var explanation: String {
        switch self {
        case .rated: "What the cable's own chip says it can carry."
        case .atLeast: "The charger only offers this much current over a 5 A cable."
        case .unread:
            "The Mac got no usable answer from this cable. Some chargers block it, and basic "
                + "60 W cables have no chip. To check, connect a USB-C phone with it instead."
        }
    }
}

/// Decodes the port entries. Pure, unit-tested. The entries are not
/// documented by Apple, so anything unexpected gives nil (no claim).
enum ChargingCableParser {

    static let threeAmpWatts = 60
    static let fiveAmpWatts = 100
    static let extendedPowerWatts = 240

    /// The current every USB-C cable can carry. A charger may only offer
    /// more after reading a 5 A rating from the cable's chip.
    static let anyCableMilliamps = 3_000

    /// Property names published for ports, power sources and cable chips.
    enum Key {
        static let portType = "ParentPortType"
        static let portNumber = "ParentPortNumber"
        static let sourceName = "PowerSourceName"
        static let winningOption = "WinningPowerSourceOption"
        static let maxCurrent = "Max Current (mA)"
        static let maxPower = "Max Power (mW)"
        static let metadata = "Metadata"
        static let revision = "Specification Revision"
        static let productType = "Product Type"
        static let words = "VDOs"
    }

    private static let powerDelivery = "USB-PD"
    private static let usbCPortType = 2

    /// Which physical port an entry belongs to.
    private struct Port: Equatable {
        let type: Int
        let number: Int

        init?(_ entry: [String: Any]) {
            guard let type = entry[Key.portType] as? Int,
                  let number = entry[Key.portNumber] as? Int else { return nil }
            self.type = type
            self.number = number
        }
    }

    /// - Parameters:
    ///   - powerSources: What each port could charge from. A port that
    ///     agreed on power has an entry with a winning option.
    ///   - chips: The cable chips that answered, on any port.
    /// - Returns: Nil when nothing reliable can be said about any cable.
    static func parse(powerSources: [[String: Any]], chips: [[String: Any]]) -> ChargingCable? {
        let agreed = powerSources.filter { $0[Key.winningOption] != nil }
        guard !agreed.isEmpty else { return deviceCable(chips) }
        guard let source = strongest(of: agreed), let port = Port(source) else { return nil }

        let watts = chips.first { Port($0) == port }.flatMap(ratedWatts(ofChip:))
        if let watts { return .rated(watts: watts) }

        // MagSafe has no cable data of its own, so a USB-C cable to a
        // device is the only one there is to talk about.
        return port.type == usbCPortType ? unreadCable(chargingFrom: source) : deviceCable(chips)
    }

    /// The cable to a phone, drive or screen, when exactly one answered.
    private static func deviceCable(_ chips: [[String: Any]]) -> ChargingCable? {
        let ratings = chips.compactMap(ratedWatts(ofChip:))
        return ratings.count == 1 ? .rated(watts: ratings[0]) : nil
    }

    /// The source the Mac is charging from. With chargers in two ports
    /// that is the stronger one; between equals on different ports there
    /// is no telling, so neither is claimed.
    private static func strongest(of agreed: [[String: Any]]) -> [String: Any]? {
        let negotiated = agreed.filter { $0[Key.sourceName] as? String == powerDelivery }
        let candidates = negotiated.isEmpty ? agreed : negotiated

        guard let strongest = candidates.max(by: { milliwatts($0) < milliwatts($1) }) else { return nil }
        let isAmbiguous = candidates.contains {
            milliwatts($0) == milliwatts(strongest) && Port($0) != Port(strongest)
        }
        return isAmbiguous ? nil : strongest
    }

    private static func milliwatts(_ source: [String: Any]) -> Int {
        (source[Key.winningOption] as? [String: Any])?[Key.maxPower] as? Int ?? 0
    }

    /// What the agreed current says about a cable whose chip wasn't read.
    /// Nil for old-style chargers, which agree nothing with the Mac.
    private static func unreadCable(chargingFrom source: [String: Any]) -> ChargingCable? {
        guard source[Key.sourceName] as? String == powerDelivery,
              let option = source[Key.winningOption] as? [String: Any],
              let milliamps = option[Key.maxCurrent] as? Int else { return nil }
        return milliamps > anyCableMilliamps ? .atLeast(watts: fiveAmpWatts) : .unread
    }

    // MARK: - Cable chip

    private enum ProductType {
        static let passiveCable = 3
        static let activeCable = 4
    }

    /// Bit positions in the chip's capability word (USB Power Delivery,
    /// "Passive Cable VDO" and "Active Cable VDO 1").
    private enum Capability {
        static let index = 3
        static let carriesPower: UInt32 = 1 << 4
        static let currentShift: UInt32 = 5
        static let voltageShift: UInt32 = 9
        static let twoBits: UInt32 = 0b11
        static let threeAmps: UInt32 = 0b01
        static let fiveAmps: UInt32 = 0b10
        static let fiftyVolts: UInt32 = 0b11
        static let extendedPower: UInt32 = 1 << 17
        /// Older chips use the voltage and extended power bits for
        /// something else.
        static let extendedPowerRevision = 3
    }

    private static func ratedWatts(ofChip chip: [String: Any]) -> Int? {
        guard let metadata = chip[Key.metadata] as? [String: Any],
              let productType = metadata[Key.productType] as? Int,
              let words = metadata[Key.words] as? [Data],
              words.count > Capability.index,
              let word = littleEndianWord(words[Capability.index]) else { return nil }

        switch productType {
        case ProductType.passiveCable: break
        case ProductType.activeCable where word & Capability.carriesPower != 0: break
        default: return nil
        }

        switch (word >> Capability.currentShift) & Capability.twoBits {
        case Capability.threeAmps:
            return threeAmpWatts
        case Capability.fiveAmps:
            let revision = chip[Key.revision] as? Int ?? 0
            let isExtended = revision >= Capability.extendedPowerRevision
                && word & Capability.extendedPower != 0
                && (word >> Capability.voltageShift) & Capability.twoBits == Capability.fiftyVolts
            return isExtended ? extendedPowerWatts : fiveAmpWatts
        default:
            return nil
        }
    }

    private static func littleEndianWord(_ data: Data) -> UInt32? {
        guard data.count == MemoryLayout<UInt32>.size else { return nil }
        return data.reversed().reduce(0) { $0 << 8 | UInt32($1) }
    }
}

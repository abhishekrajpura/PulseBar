//
//  ChargingCableParserTests.swift
//  MonitorKitTests
//

import Foundation
import Testing
@testable import MonitorKit

@Suite("ChargingCableParser")
struct ChargingCableParserTests {

    private static let usbC = 2
    private static let magSafe = 17

    /// The capability word a real 100 W cable reported on an M4 Pro.
    private static let realCable100W: UInt32 = 0x0008_2042

    /// A power source shaped like a real IOPortFeaturePowerSource entry.
    private func source(
        name: String = "USB-PD",
        port: Int = 1,
        type: Int = usbC,
        winningMilliamps: Int? = 2_250,
        milliwatts: Int = 45_000
    ) -> [String: Any] {
        var entry: [String: Any] = [
            "PowerSourceName": name, "ParentPortType": type, "ParentPortNumber": port,
        ]
        if let winningMilliamps {
            entry["WinningPowerSourceOption"] = [
                "Max Current (mA)": winningMilliamps, "Max Power (mW)": milliwatts,
            ]
        }
        return entry
    }

    /// A cable chip shaped like a real IOPortTransportComponentCCUSBPDSOPp entry.
    private func chip(
        word: UInt32 = realCable100W,
        port: Int = 1,
        type: Int = usbC,
        productType: Any = 3,
        revision: Int = 3
    ) -> [String: Any] {
        let words: [UInt32] = [0x1800_0000, 0, 0, word]
        return [
            "ParentPortType": type,
            "ParentPortNumber": port,
            "Specification Revision": revision,
            "Metadata": [
                "Product Type": productType,
                "VDOs": words.map { word in withUnsafeBytes(of: word.littleEndian) { Data($0) } },
            ] as [String: Any],
        ]
    }

    @Test("The real cable's chip data reads as 100 W")
    func realCable() {
        #expect(chip()["Metadata"].flatMap { ($0 as? [String: Any])?["VDOs"] as? [Data] }?.last
            == Data([0x42, 0x20, 0x08, 0x00]))
        #expect(ChargingCableParser.parse(powerSources: [source()], chips: [chip()]) == .rated(watts: 100))
    }

    private static let threeAmps: UInt32 = 0x0_0020
    private static let fiveAmps: UInt32 = 0x0_0040
    /// 5 A, 50 V and the extended power flag.
    private static let extendedPower: UInt32 = 0x2_0640

    private static let ratingCases: [(UInt32, Int)] = [
        (threeAmps, 60),
        (fiveAmps, 100),
        (extendedPower, 240),
        (0x0_0640, 100), // 50 V but no extended power flag
        (0x2_0040, 100), // extended power flag, but only 20 V
        (0x2_0620, 60), // extended power needs 5 A
    ]

    @Test("Current and voltage fields decide the rating", arguments: ratingCases)
    func ratings(word: UInt32, watts: Int) {
        #expect(ChargingCableParser.parse(powerSources: [source()], chips: [chip(word: word)])
            == .rated(watts: watts))
    }

    @Test("Reserved current codes give no rating instead of a guess", arguments: [
        UInt32(0x00), UInt32(0x60),
    ])
    func reservedCurrent(word: UInt32) {
        #expect(ChargingCableParser.parse(powerSources: [source()], chips: [chip(word: word)]) == .unread)
    }

    @Test("Extended power is only believed from revision 3 chips")
    func oldRevision() {
        #expect(ChargingCableParser.parse(powerSources: [source()], chips: [chip(word: Self.extendedPower, revision: 2)])
            == .rated(watts: 100))
    }

    @Test("An active cable counts only when it carries power through")
    func activeCable() {
        #expect(ChargingCableParser.parse(
            powerSources: [source()], chips: [chip(word: Self.fiveAmps | 0x10, productType: 4)]
        ) == .rated(watts: 100))
        #expect(ChargingCableParser.parse(
            powerSources: [source()], chips: [chip(word: Self.fiveAmps, productType: 4)]
        ) == .unread)
    }

    @Test("Something that is not a cable gives no rating")
    func notACable() {
        #expect(ChargingCableParser.parse(powerSources: [source()], chips: [chip(productType: 6)]) == .unread)
    }

    @Test("Only the cable on the port that is charging counts")
    func matchesPort() {
        let other = chip(word: Self.threeAmps, port: 2)
        #expect(ChargingCableParser.parse(powerSources: [source(port: 1)], chips: [other, chip()])
            == .rated(watts: 100))
        #expect(ChargingCableParser.parse(powerSources: [source(port: 1)], chips: [other]) == .unread)
    }

    @Test("A source that was offered but not chosen is ignored")
    func losingSource() {
        let idle = source(port: 2, winningMilliamps: nil)
        #expect(ChargingCableParser.parse(powerSources: [idle, source()], chips: [chip()])
            == .rated(watts: 100))
    }

    @Test("With two chargers connected, the stronger one's cable is shown, in any order")
    func twoChargers() {
        let strong = source(port: 1, winningMilliamps: 5_000, milliwatts: 100_000)
        let weak = source(port: 2, winningMilliamps: 3_000, milliwatts: 15_000)
        for sources in [[strong, weak], [weak, strong]] {
            #expect(ChargingCableParser.parse(powerSources: sources, chips: [chip()])
                == .rated(watts: 100))
        }
    }

    @Test("Two equal chargers give no claim, since either may be in use")
    func equalChargers() {
        let sources = [source(port: 1), source(port: 2)]
        #expect(ChargingCableParser.parse(powerSources: sources, chips: [chip()]) == nil)
    }

    @Test("Negotiated USB-C power wins over other entries of the same port")
    func prefersPowerDelivery() {
        let sources = [source(name: "TypeC"), source()]
        #expect(ChargingCableParser.parse(powerSources: sources, chips: []) == .unread)
    }

    @Test("USB-C charging without a chip answer says so, not that the cable is weak")
    func unread() {
        #expect(ChargingCableParser.parse(powerSources: [source(winningMilliamps: 3_000)], chips: [])
            == .unread)
    }

    @Test("More than 3 A agreed proves a 5 A cable, even without a chip answer")
    func provenByCurrent() {
        #expect(ChargingCableParser.parse(powerSources: [source(winningMilliamps: 3_500)], chips: [])
            == .atLeast(watts: 100))
        // An answer from the chip is still the better source.
        #expect(ChargingCableParser.parse(powerSources: [source(winningMilliamps: 5_000)], chips: [chip()])
            == .rated(watts: 100))
    }

    @Test("On battery, a cable to a phone or drive is read too")
    func cableToDevice() {
        #expect(ChargingCableParser.parse(powerSources: [], chips: [chip()]) == .rated(watts: 100))
        let offeredOnly = source(winningMilliamps: nil)
        #expect(ChargingCableParser.parse(powerSources: [offeredOnly], chips: [chip()]) == .rated(watts: 100))
    }

    @Test("Charging through MagSafe leaves USB-C free for checking a cable")
    func magSafeWhileChecking() {
        #expect(ChargingCableParser.parse(powerSources: [source(type: Self.magSafe)], chips: [chip()])
            == .rated(watts: 100))
    }

    @Test("Two device cables at once give no claim, since the line can't say which")
    func twoDeviceCables() {
        #expect(ChargingCableParser.parse(powerSources: [], chips: [chip(), chip(port: 2)]) == nil)
    }

    @Test("Of two device cables, the one whose chip gives a rating is shown")
    func oneRatedDeviceCable() {
        #expect(ChargingCableParser.parse(powerSources: [], chips: [chip(word: 0, port: 2), chip()])
            == .rated(watts: 100))
    }

    @Test("A useless chip answer still leaves the agreed current as proof")
    func uselessAnswerAboveThreeAmps() {
        #expect(ChargingCableParser.parse(
            powerSources: [source(winningMilliamps: 5_000)], chips: [chip(word: 0)]
        ) == .atLeast(watts: 100))
    }

    @Test("MagSafe and USB-C chargers together: the stronger decides, equals give no claim")
    func magSafeAndUSBC() {
        let magSafe = source(type: Self.magSafe, winningMilliamps: 3_500, milliwatts: 70_000)
        let weaker = source(winningMilliamps: 2_250, milliwatts: 45_000)
        let equal = source(winningMilliamps: 3_500, milliwatts: 70_000)
        let stronger = source(winningMilliamps: 5_000, milliwatts: 100_000)
        #expect(ChargingCableParser.parse(powerSources: [magSafe, weaker], chips: []) == nil)
        #expect(ChargingCableParser.parse(powerSources: [magSafe, equal], chips: []) == nil)
        #expect(ChargingCableParser.parse(powerSources: [magSafe, stronger], chips: [])
            == .atLeast(watts: 100))
    }

    @Test("Nothing connected, nothing claimed")
    func nothingConnected() {
        #expect(ChargingCableParser.parse(powerSources: [], chips: []) == nil)
    }

    @Test("No claim for MagSafe or old-style chargers without a chip")
    func noClaim() {
        #expect(ChargingCableParser.parse(powerSources: [source(type: Self.magSafe)], chips: []) == nil)
        #expect(ChargingCableParser.parse(powerSources: [source(name: "Brick ID")], chips: []) == nil)
    }

    @Test("Damaged chip data gives no rating and doesn't crash")
    func damaged() {
        let port: [String: Any] = ["ParentPortType": Self.usbC, "ParentPortNumber": 1]
        let bad: [[String: Any]] = [
            port,
            port.merging(["Metadata": ["Product Type": 3]]) { $1 },
            port.merging(["Metadata": ["Product Type": 3, "VDOs": [Data([1])]]]) { $1 },
            port.merging(["Metadata": ["Product Type": 3, "VDOs": [Data(), Data(), Data(), Data([0x42])]]]) { $1 },
        ]
        for entry in bad {
            #expect(ChargingCableParser.parse(powerSources: [source()], chips: [entry]) == .unread)
            #expect(ChargingCableParser.parse(powerSources: [], chips: [entry]) == nil)
        }
    }

    @Test("Wording shown in the dropdown")
    func wording() {
        #expect(ChargingCable.rated(watts: 100).text == "Up to 100 W")
        #expect(ChargingCable.unread.text == "Not readable")
        #expect(ChargingCable.atLeast(watts: 100).text == "100 W or more")
    }
}

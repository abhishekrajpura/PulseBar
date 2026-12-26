//
//  SMCCodecTests.swift
//  MonitorKitTests
//

import Foundation
import Testing
@testable import MonitorKit

@Suite("SMCCodec")
struct SMCCodecTests {

    private func littleEndianBytes<T: FixedWidthInteger>(_ value: T) -> [UInt8] {
        withUnsafeBytes(of: value.littleEndian) { Array($0) }
    }

    /// A reply buffer as the sensor controller would fill it in.
    private func reply(
        result: UInt8 = 0,
        dataSize: UInt32 = 4,
        dataType: String = "flt ",
        payload: [UInt8] = []
    ) throws -> [UInt8] {
        let type = try #require(SMCCodec.fourCC(dataType))
        var buffer = [UInt8](repeating: 0, count: SMCCodec.messageSize)
        buffer.replaceSubrange(28..<32, with: littleEndianBytes(dataSize))
        buffer.replaceSubrange(32..<36, with: littleEndianBytes(type))
        buffer[40] = result
        buffer.replaceSubrange(48..<(48 + payload.count), with: payload)
        return buffer
    }

    // MARK: - Key codes

    @Test("A four-letter key becomes its four-character code")
    func fourCC() {
        #expect(SMCCodec.fourCC("PDTR") == 0x5044_5452)
        #expect(SMCCodec.fourCC("flt ") == 0x666C_7420)
    }

    @Test("Keys that aren't exactly four ASCII characters are rejected")
    func fourCCRejectsBadKeys() {
        #expect(SMCCodec.fourCC("PDT") == nil)
        #expect(SMCCodec.fourCC("PDTRX") == nil)
        #expect(SMCCodec.fourCC("PDTé") == nil)
        #expect(SMCCodec.fourCC("") == nil)
    }

    // MARK: - Requests

    @Test("A key-info request carries the key and the key-info command, nothing else")
    func keyInfoRequest() {
        let request = SMCCodec.keyInfoRequest(key: 0x5044_5452)

        #expect(request.count == 80)
        #expect(Array(request[0..<4]) == [0x52, 0x54, 0x44, 0x50])
        #expect(request[42] == 9)
        #expect(request.enumerated().allSatisfy { index, byte in
            (0..<4).contains(index) || index == 42 || byte == 0
        })
    }

    @Test("A read request carries the key, the value size and the read command")
    func readRequest() {
        let request = SMCCodec.readRequest(key: 0x5044_5452, dataSize: 4)

        #expect(request.count == 80)
        #expect(Array(request[0..<4]) == [0x52, 0x54, 0x44, 0x50])
        #expect(Array(request[28..<32]) == [4, 0, 0, 0])
        #expect(request[42] == 5)
    }

    // MARK: - Replies

    @Test("Key info is read out of a successful reply")
    func keyInfoFromReply() throws {
        let buffer = try reply(dataSize: 2, dataType: "si16")
        let info = try #require(SMCCodec.keyInfo(fromReply: buffer))

        #expect(info.dataSize == 2)
        #expect(info.dataType == SMCCodec.fourCC("si16"))
    }

    @Test("A reply reporting an error (such as key not found) yields nothing")
    func errorReply() throws {
        let failed = try reply(result: 0x84)

        #expect(SMCCodec.keyInfo(fromReply: failed) == nil)
        #expect(SMCCodec.payload(fromReply: failed, dataSize: 4) == nil)
    }

    @Test("Truncated replies and impossible sizes yield nothing instead of crashing")
    func malformedReplies() throws {
        let emptySize = try reply(dataSize: 0)
        let oversized = try reply(dataSize: 33)
        let normal = try reply()

        #expect(SMCCodec.keyInfo(fromReply: [0, 1, 2]) == nil)
        #expect(SMCCodec.payload(fromReply: [0, 1, 2], dataSize: 4) == nil)
        #expect(SMCCodec.keyInfo(fromReply: emptySize) == nil)
        #expect(SMCCodec.keyInfo(fromReply: oversized) == nil)
        #expect(SMCCodec.payload(fromReply: normal, dataSize: 33) == nil)
    }

    @Test("The payload is the first dataSize bytes of the value area")
    func payloadFromReply() throws {
        let buffer = try reply(payload: [0xDE, 0xAD, 0xBE, 0xEF, 0x99])

        #expect(SMCCodec.payload(fromReply: buffer, dataSize: 4) == [0xDE, 0xAD, 0xBE, 0xEF])
    }

    // MARK: - Values

    @Test("A float value decodes to its number")
    func decodesFloat() throws {
        let bytes = littleEndianBytes(Float(66.375).bitPattern)
        let flt = try #require(SMCCodec.fourCC("flt "))
        let value = try #require(SMCCodec.number(type: flt, bytes: bytes))

        #expect(abs(value - 66.375) < 0.0001)
    }

    @Test("Signed and unsigned integers decode with their sign")
    func decodesIntegers() throws {
        let si16 = try #require(SMCCodec.fourCC("si16"))
        let ui16 = try #require(SMCCodec.fourCC("ui16"))
        let si8 = try #require(SMCCodec.fourCC("si8 "))
        let ui8 = try #require(SMCCodec.fourCC("ui8 "))
        let si32 = try #require(SMCCodec.fourCC("si32"))
        let ui32 = try #require(SMCCodec.fourCC("ui32"))

        #expect(SMCCodec.number(type: si16, bytes: littleEndianBytes(Int16(-1_095))) == -1_095)
        #expect(SMCCodec.number(type: ui16, bytes: littleEndianBytes(UInt16(11_692))) == 11_692)
        #expect(SMCCodec.number(type: si8, bytes: [0xFF]) == -1)
        #expect(SMCCodec.number(type: ui8, bytes: [0xFF]) == 255)
        #expect(SMCCodec.number(type: si32, bytes: littleEndianBytes(Int32(-70_000))) == -70_000)
        #expect(SMCCodec.number(type: ui32, bytes: littleEndianBytes(UInt32(70_000))) == 70_000)
    }

    @Test("Unknown types, wrong byte counts and non-finite floats decode to nothing")
    func rejectsUndecodableValues() throws {
        let flt = try #require(SMCCodec.fourCC("flt "))
        let si16 = try #require(SMCCodec.fourCC("si16"))
        let unknown = try #require(SMCCodec.fourCC("ch8*"))

        #expect(SMCCodec.number(type: unknown, bytes: [1, 2, 3, 4]) == nil)
        #expect(SMCCodec.number(type: flt, bytes: [1, 2]) == nil)
        #expect(SMCCodec.number(type: si16, bytes: [1, 2, 3, 4]) == nil)
        #expect(SMCCodec.number(type: flt, bytes: littleEndianBytes(Float.nan.bitPattern)) == nil)
        #expect(SMCCodec.number(type: flt, bytes: littleEndianBytes(Float.infinity.bitPattern)) == nil)
    }
}

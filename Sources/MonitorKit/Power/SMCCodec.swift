//
//  SMCCodec.swift
//  MonitorKit
//
//  Pure encoding/decoding for the messages exchanged with the Mac's
//  sensor controller (the SMC). No IOKit here: this file only builds and
//  reads byte buffers, so it is fully unit-tested.
//
//  The message is an 80-byte record. Rather than mirror its C layout with
//  a Swift struct (whose field packing the language doesn't promise), the
//  handful of fields used are written and read at explicit offsets.
//  Apple Silicon is little-endian and so are these fields.
//

import Foundation

/// Size and type of one sensor value, as the controller describes it.
struct SMCKeyInfo: Equatable, Sendable {
    var dataSize: UInt32
    var dataType: UInt32
}

/// Builds requests for, and reads replies from, the sensor controller.
enum SMCCodec {

    /// Size of every request and reply.
    static let messageSize = 80

    /// Largest value a reply can carry.
    static let maximumDataSize = 32

    /// Byte offsets of the fields used.
    private enum Offset {
        static let key = 0
        static let dataSize = 28
        static let dataType = 32
        static let result = 40
        static let command = 42
        static let payload = 48
    }

    /// Controller commands.
    private enum Command {
        static let readBytes: UInt8 = 5
        static let readKeyInfo: UInt8 = 9
    }

    // MARK: - Key codes

    /// Packs a four-character sensor name ("PDTR") into its numeric code.
    /// Nil unless the name is exactly four ASCII characters.
    static func fourCC(_ name: String) -> UInt32? {
        let bytes = Array(name.utf8)
        guard bytes.count == 4, bytes.allSatisfy({ $0 < 0x80 }) else { return nil }
        return bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    }

    // MARK: - Requests

    /// Request asking how large a sensor's value is and what type it has.
    static func keyInfoRequest(key: UInt32) -> [UInt8] {
        message(key: key, dataSize: 0, command: Command.readKeyInfo)
    }

    /// Request asking for a sensor's value.
    static func readRequest(key: UInt32, dataSize: UInt32) -> [UInt8] {
        message(key: key, dataSize: dataSize, command: Command.readBytes)
    }

    private static func message(key: UInt32, dataSize: UInt32, command: UInt8) -> [UInt8] {
        let prefix = bytes(of: key)
            + [UInt8](repeating: 0, count: Offset.dataSize - 4)
            + bytes(of: dataSize)
        let untilCommand = prefix + [UInt8](repeating: 0, count: Offset.command - prefix.count)
        let withCommand = untilCommand + [command]
        return withCommand + [UInt8](repeating: 0, count: messageSize - withCommand.count)
    }

    // MARK: - Replies

    /// Reads the size/type description out of a key-info reply. Nil when
    /// the controller reported an error (unknown sensor) or the reply is
    /// malformed.
    static func keyInfo(fromReply reply: [UInt8]) -> SMCKeyInfo? {
        guard succeeded(reply),
              let dataSize = uint32(in: reply, at: Offset.dataSize),
              let dataType = uint32(in: reply, at: Offset.dataType),
              dataSize > 0, dataSize <= UInt32(maximumDataSize)
        else { return nil }
        return SMCKeyInfo(dataSize: dataSize, dataType: dataType)
    }

    /// Reads the value bytes out of a read reply.
    static func payload(fromReply reply: [UInt8], dataSize: UInt32) -> [UInt8]? {
        guard succeeded(reply), dataSize > 0, dataSize <= UInt32(maximumDataSize)
        else { return nil }
        return Array(reply[Offset.payload..<(Offset.payload + Int(dataSize))])
    }

    private static func succeeded(_ reply: [UInt8]) -> Bool {
        reply.count == messageSize && reply[Offset.result] == 0
    }

    // MARK: - Values

    /// Decodes a sensor value to a number. Nil for types this app doesn't
    /// use, for a byte count that doesn't match the type, and for
    /// non-finite floats.
    static func number(type: UInt32, bytes: [UInt8]) -> Double? {
        switch type {
        case ValueType.float:
            guard let pattern = integer(UInt32.self, from: bytes) else { return nil }
            let value = Double(Float(bitPattern: pattern))
            return value.isFinite ? value : nil
        case ValueType.signed8:
            return integer(Int8.self, from: bytes).map(Double.init)
        case ValueType.unsigned8:
            return integer(UInt8.self, from: bytes).map(Double.init)
        case ValueType.signed16:
            return integer(Int16.self, from: bytes).map(Double.init)
        case ValueType.unsigned16:
            return integer(UInt16.self, from: bytes).map(Double.init)
        case ValueType.signed32:
            return integer(Int32.self, from: bytes).map(Double.init)
        case ValueType.unsigned32:
            return integer(UInt32.self, from: bytes).map(Double.init)
        default:
            return nil
        }
    }

    /// Type codes of the values this app reads ("flt ", "si16", …).
    private enum ValueType {
        static let float: UInt32 = 0x666C_7420
        static let signed8: UInt32 = 0x7369_3820
        static let unsigned8: UInt32 = 0x7569_3820
        static let signed16: UInt32 = 0x7369_3136
        static let unsigned16: UInt32 = 0x7569_3136
        static let signed32: UInt32 = 0x7369_3332
        static let unsigned32: UInt32 = 0x7569_3332
    }

    // MARK: - Byte helpers

    private static func bytes(of value: UInt32) -> [UInt8] {
        withUnsafeBytes(of: value.littleEndian) { Array($0) }
    }

    private static func uint32(in buffer: [UInt8], at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= buffer.count else { return nil }
        return integer(UInt32.self, from: Array(buffer[offset..<(offset + 4)]))
    }

    /// Little-endian integer from exactly `MemoryLayout<T>.size` bytes.
    private static func integer<T: FixedWidthInteger>(_ type: T.Type, from bytes: [UInt8]) -> T? {
        guard bytes.count == MemoryLayout<T>.size else { return nil }
        return bytes.withUnsafeBytes { T(littleEndian: $0.loadUnaligned(as: T.self)) }
    }
}

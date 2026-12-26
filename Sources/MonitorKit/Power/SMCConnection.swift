//
//  SMCConnection.swift
//  MonitorKit
//
//  Read-only connection to the Mac's sensor controller (the SMC), used
//  for the once-a-second power figures.
//
//  Honest note on API status: opening the service and calling it use
//  public IOKit functions (IOServiceOpen, IOConnectCallStructMethod) and
//  need no special permission, but the message format and the sensor
//  names are not documented by Apple. They have been stable for many
//  years and are what every Mac monitoring tool relies on, yet a future
//  macOS could change them. That is why this connection is optional
//  everywhere: any failure returns nil and the app falls back to the
//  slower, registry-based figures instead of breaking.
//
//  Only reads are ever sent. Apple Silicon only: Intel Macs use different
//  sensor names and number formats, so there the connection is simply
//  never opened.
//

import Darwin
import Foundation
import IOKit

/// An open, read-only session with the sensor controller. Closed when
/// the object is released.
final class SMCConnection {

    /// Sensors read for the power readout.
    enum Sensor {
        /// Power arriving from the charger, watts.
        static let chargerInputWatts = "PDTR"
        /// Power the whole system is using, watts.
        static let systemTotalWatts = "PSTR"
        /// Battery current, milliamps (signed).
        static let batteryMilliamps = "B0AC"
        /// Battery voltage, millivolts.
        static let batteryMillivolts = "B0AV"
    }

    /// Selector of the controller's one general-purpose call.
    private static let handleEventSelector: UInt32 = 2

    private let connection: io_connect_t

    /// Opens a session. Nil when the controller can't be reached, or on
    /// Intel Macs.
    init?() {
        #if arch(arm64)
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("AppleSMC")
        )
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var opened: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &opened) == KERN_SUCCESS else {
            return nil
        }
        connection = opened
        #else
        return nil
        #endif
    }

    deinit {
        IOServiceClose(connection)
    }

    /// Reads one sensor as a number. Nil when the sensor doesn't exist on
    /// this Mac or its value isn't a plain number.
    func number(for sensor: String) -> Double? {
        guard let key = SMCCodec.fourCC(sensor),
              let infoReply = send(SMCCodec.keyInfoRequest(key: key)),
              let info = SMCCodec.keyInfo(fromReply: infoReply),
              let valueReply = send(SMCCodec.readRequest(key: key, dataSize: info.dataSize)),
              let payload = SMCCodec.payload(fromReply: valueReply, dataSize: info.dataSize)
        else { return nil }

        return SMCCodec.number(type: info.dataType, bytes: payload)
    }

    /// Sends one request and returns the controller's reply.
    private func send(_ request: [UInt8]) -> [UInt8]? {
        var reply = [UInt8](repeating: 0, count: SMCCodec.messageSize)
        var replySize = reply.count

        let result = request.withUnsafeBytes { requestBytes in
            reply.withUnsafeMutableBytes { replyBytes in
                IOConnectCallStructMethod(
                    connection,
                    Self.handleEventSelector,
                    requestBytes.baseAddress,
                    requestBytes.count,
                    replyBytes.baseAddress,
                    &replySize
                )
            }
        }
        guard result == KERN_SUCCESS, replySize == SMCCodec.messageSize else { return nil }
        return reply
    }
}

//
//  MonitorError.swift
//  MonitorKit
//
//  Errors surfaced by the monitoring engine. Every failing system call is
//  reported with the call name and its kernel return code so failures are
//  diagnosable from logs alone.
//

import Darwin
import Foundation

/// Errors thrown by MonitorKit samplers.
public enum MonitorError: Error, Equatable, Sendable {
    /// A Mach kernel call failed (e.g. `host_processor_info`).
    /// Carries the call name and the `kern_return_t` code it returned.
    case machCallFailed(call: String, code: kern_return_t)

    /// An IOKit lookup failed (used by the GPU sampler in later steps).
    case ioKitCallFailed(call: String, code: kern_return_t)

    /// A required data source is not available on this machine
    /// (e.g. no IOAccelerator entry exposing utilization).
    case unavailable(String)
}

extension MonitorError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .machCallFailed(let call, let code):
            return "Mach call \(call) failed with kern_return_t \(code)"
        case .ioKitCallFailed(let call, let code):
            return "IOKit call \(call) failed with kern_return_t \(code)"
        case .unavailable(let what):
            return "\(what) is not available on this machine"
        }
    }
}

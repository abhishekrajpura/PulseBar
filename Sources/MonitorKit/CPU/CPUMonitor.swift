//
//  CPUMonitor.swift
//  MonitorKit
//
//  Samples per-core CPU load using the official Mach API
//  `host_processor_info(PROCESSOR_CPU_LOAD_INFO)`.
//
//  The kernel exposes cumulative tick counters per core; a single reading is
//  meaningless, so the monitor keeps the previous reading and emits a usage
//  snapshot computed from the delta. The first call after creation therefore
//  returns `nil` — callers simply skip that beat.
//
//  Modeled as an actor: the mutable `previous` state is isolated, sampling
//  can be awaited from any context, and the mach call itself runs off the
//  main thread. One sample costs microseconds; at a 1 s cadence the overhead
//  is unmeasurable.
//

import Darwin
import Foundation

/// Actor that produces ``CPUSnapshot`` values on demand.
public actor CPUMonitor {

    /// The previous raw reading; `nil` until the first sample.
    private var previous: [CoreTicks]?

    public init() {}

    /// Takes a reading and returns the usage since the last call.
    ///
    /// - Returns: A snapshot, or `nil` on the first call (no baseline yet).
    /// - Throws: ``MonitorError/machCallFailed(call:code:)`` if the kernel
    ///   call fails — which on a healthy system it does not.
    public func sample(timestamp: Date = Date()) throws -> CPUSnapshot? {
        let current = try Self.readTicks()
        defer { previous = current }

        guard let previous else { return nil }
        return CPUUsageCalculator.snapshot(
            previous: previous,
            current: current,
            timestamp: timestamp
        )
    }

    /// Discards the baseline so the next sample starts fresh.
    /// Useful after the machine wakes from sleep, where a huge idle delta
    /// would otherwise produce one misleading data point.
    public func resetBaseline() {
        previous = nil
    }

    // MARK: - Mach plumbing

    /// Reads cumulative tick counters for every logical core.
    private static func readTicks() throws -> [CoreTicks] {
        var processorCount: natural_t = 0
        var infoArray: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0

        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &processorCount,
            &infoArray,
            &infoCount
        )

        guard result == KERN_SUCCESS, let infoArray else {
            throw MonitorError.machCallFailed(call: "host_processor_info", code: result)
        }

        // The kernel vends this buffer; we must return it or leak ~64 B/s.
        defer {
            vm_deallocate(
                mach_task_self_,
                vm_address_t(UInt(bitPattern: infoArray)),
                vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)
            )
        }

        let stateCount = Int(CPU_STATE_MAX)
        var ticks: [CoreTicks] = []
        ticks.reserveCapacity(Int(processorCount))

        for core in 0..<Int(processorCount) {
            let base = core * stateCount
            ticks.append(
                CoreTicks(
                    user: UInt32(bitPattern: infoArray[base + Int(CPU_STATE_USER)]),
                    system: UInt32(bitPattern: infoArray[base + Int(CPU_STATE_SYSTEM)]),
                    idle: UInt32(bitPattern: infoArray[base + Int(CPU_STATE_IDLE)]),
                    nice: UInt32(bitPattern: infoArray[base + Int(CPU_STATE_NICE)])
                )
            )
        }
        return ticks
    }
}

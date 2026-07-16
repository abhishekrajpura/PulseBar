//
//  HistoryStore.swift
//  MonitorKit
//
//  Rolling history of every metric, one ring buffer each. The coordinator
//  appends one SystemSnapshot per tick; consumers (menu bar sparkline,
//  dropdown panel graphs) read the series they need.
//
//  Value type: the coordinator hands copies to the UI, so renderers can
//  never mutate shared history and there is no locking anywhere.
//
//  A metric absent from a snapshot (first beat, unavailable sampler) is
//  simply not appended — series stay aligned "per available sample", which
//  is the right shape for sparklines.
//

import Foundation

/// Rolling per-metric history.
public struct HistoryStore: Sendable {

    /// Default number of retained samples (60 ≙ one minute at 1 Hz).
    public static let defaultCapacity = 60

    /// Overall CPU busy fraction per sample, `0...1`.
    public private(set) var cpuUsage: RingBuffer<Double>

    /// GPU device utilization per sample, `0...1`.
    public private(set) var gpuUtilization: RingBuffer<Double>

    /// Memory used fraction per sample, `0...1`.
    public private(set) var memoryUsage: RingBuffer<Double>

    /// Download rate per sample, bytes/second.
    public private(set) var downloadRate: RingBuffer<Double>

    /// Upload rate per sample, bytes/second.
    public private(set) var uploadRate: RingBuffer<Double>

    public init(capacity: Int = HistoryStore.defaultCapacity) {
        cpuUsage = RingBuffer(capacity: capacity)
        gpuUtilization = RingBuffer(capacity: capacity)
        memoryUsage = RingBuffer(capacity: capacity)
        downloadRate = RingBuffer(capacity: capacity)
        uploadRate = RingBuffer(capacity: capacity)
    }

    /// Appends whichever sections of the snapshot are present.
    public mutating func append(_ snapshot: SystemSnapshot) {
        if let cpu = snapshot.cpu {
            cpuUsage.append(cpu.totalUsage)
        }
        if let utilization = snapshot.gpu?.utilization {
            gpuUtilization.append(utilization)
        }
        if let memory = snapshot.memory {
            memoryUsage.append(memory.usageFraction)
        }
        if let network = snapshot.network {
            downloadRate.append(network.downloadBytesPerSecond)
            uploadRate.append(network.uploadBytesPerSecond)
        }
    }

    /// Adjusts every buffer's capacity, keeping the most recent samples.
    public mutating func setCapacity(_ capacity: Int) {
        cpuUsage.setCapacity(capacity)
        gpuUtilization.setCapacity(capacity)
        memoryUsage.setCapacity(capacity)
        downloadRate.setCapacity(capacity)
        uploadRate.setCapacity(capacity)
    }
}

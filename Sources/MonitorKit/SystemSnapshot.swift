//
//  SystemSnapshot.swift
//  MonitorKit
//
//  One combined measurement across all subsystems — what the coordinator
//  publishes to the UI each tick. Every section is optional: a sampler that
//  has no baseline yet (first beat) or no data source on this machine
//  simply contributes nothing, and the UI renders what's present.
//

import Foundation

/// Everything PulseBar knows about the machine at one instant.
public struct SystemSnapshot: Equatable, Sendable {
    public var timestamp: Date
    public var cpu: CPUSnapshot?
    public var gpu: GPUSnapshot?
    public var memory: MemorySnapshot?
    public var network: NetworkSnapshot?
    public var battery: BatterySnapshot?
    public var power: PowerSnapshot?
    public var cable: ChargingCable?

    public init(
        timestamp: Date = Date(),
        cpu: CPUSnapshot? = nil,
        gpu: GPUSnapshot? = nil,
        memory: MemorySnapshot? = nil,
        network: NetworkSnapshot? = nil,
        battery: BatterySnapshot? = nil,
        power: PowerSnapshot? = nil,
        cable: ChargingCable? = nil
    ) {
        self.timestamp = timestamp
        self.cpu = cpu
        self.gpu = gpu
        self.memory = memory
        self.network = network
        self.battery = battery
        self.power = power
        self.cable = cable
    }
}

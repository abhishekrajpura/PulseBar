//
//  MonitorCoordinator.swift
//  PulseBar
//
//  The ViewModel of the MVVM triad. Owns the MonitorKit samplers, runs one
//  cancellable async loop at the configured refresh interval, and publishes
//  Sendable snapshots to the UI via callbacks on the main actor.
//
//  Design notes:
//    - A single structured Task instead of a Timer: trivially cancellable,
//      naturally coalesces if a sample ever runs long, and sleeps with zero
//      CPU cost between beats.
//    - The mach sampling itself happens inside the CPUMonitor actor, i.e.
//      off the main thread; only the tiny snapshot struct hops to the UI.
//

import Foundation
import MonitorKit

@MainActor
final class MonitorCoordinator {

    // MARK: - Configuration

    /// Time between samples. Will become user-configurable in the
    /// Preferences step; 1 s is the iStat-style default.
    var refreshInterval: Duration = .seconds(1) {
        didSet {
            // Restart the loop so the new cadence takes effect immediately
            // rather than after the current (possibly long) sleep.
            if samplingTask != nil { start() }
        }
    }

    // MARK: - Outputs

    /// Called on the main actor with each combined snapshot plus a copy of
    /// the rolling history (value type — consumers can't mutate the
    /// original). Sections a sampler couldn't fill are nil.
    var onUpdate: ((SystemSnapshot, HistoryStore) -> Void)?

    /// Rolling per-metric history, appended every beat.
    private(set) var history = HistoryStore()

    // MARK: - Private state

    private let cpuMonitor = CPUMonitor()
    private let gpuMonitor = GPUMonitor()
    private let memoryMonitor = MemoryMonitor()
    private let networkMonitor = NetworkMonitor()
    private let batteryMonitor = BatteryMonitor()
    private let powerMonitor = PowerMonitor()
    private let cableMonitor = CableMonitor()
    private var samplingTask: Task<Void, Never>?

    // MARK: - Lifecycle

    /// Starts (or restarts) the sampling loop.
    func start() {
        samplingTask?.cancel()
        Log.monitor.info("Sampling loop starting (interval: \(String(describing: self.refreshInterval)))")

        samplingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }

                let snapshot = await self.takeSnapshot()
                self.history.append(snapshot)
                self.onUpdate?(snapshot, self.history)

                let interval = self.refreshInterval
                do {
                    // 10% tolerance lets the kernel coalesce our wakeup
                    // with other timers — measurably better on battery.
                    try await Task.sleep(for: interval, tolerance: interval * 0.1)
                } catch {
                    return // Cancelled while sleeping.
                }
            }
        }
    }

    /// Samples every subsystem into one combined snapshot. Individual
    /// failures degrade to a nil section (logged) rather than killing the
    /// beat — a readout that keeps updating with partial data beats one
    /// that freezes.
    private func takeSnapshot() async -> SystemSnapshot {
        var snapshot = SystemSnapshot(timestamp: Date())

        do {
            // First sample after launch returns nil (no baseline yet).
            snapshot.cpu = try await cpuMonitor.sample()
        } catch {
            Log.monitor.error("CPU sample failed: \(error.localizedDescription, privacy: .public)")
        }

        // Nil when no accelerator exposes statistics; logged once inside.
        snapshot.gpu = await gpuMonitor.sample()

        do {
            snapshot.memory = try await memoryMonitor.sample()
        } catch {
            Log.monitor.error("Memory sample failed: \(error.localizedDescription, privacy: .public)")
        }

        do {
            snapshot.network = try await networkMonitor.sample()
        } catch {
            Log.monitor.error("Network sample failed: \(error.localizedDescription, privacy: .public)")
        }

        // Nil on desktops without an internal battery.
        snapshot.battery = await batteryMonitor.sample()

        // Watts in/out. Nil on desktops, or when the Mac reports no figures.
        snapshot.power = await powerMonitor.sample()

        // Also on battery: a cable to a phone or drive can be read too.
        snapshot.cable = await cableMonitor.sample()

        return snapshot
    }

    /// Stops the sampling loop.
    func stop() {
        samplingTask?.cancel()
        samplingTask = nil
        Log.monitor.info("Sampling loop stopped")
    }

    /// Adjusts how many samples every history series retains.
    func setHistoryCapacity(_ samples: Int) {
        history.setCapacity(samples)
    }

    /// Resumes after system wake. Delta-based samplers (CPU ticks, network
    /// counters) discard their baselines first, otherwise the hours-long
    /// sleep gap would render one wildly wrong data point.
    func resumeAfterWake() {
        Task { [cpuMonitor, networkMonitor] in
            await cpuMonitor.resetBaseline()
            await networkMonitor.resetBaseline()
        }
        start()
        Log.monitor.info("Resumed after wake; baselines reset")
    }
}

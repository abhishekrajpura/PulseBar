//
//  PanelViewModel.swift
//  PulseBar
//
//  Observable model behind the dropdown panel. The status item controller
//  pushes fresh data into it only while the popover is visible, so a
//  closed panel costs nothing.
//
//  @Observable (macOS 14 Observation framework): SwiftUI views track
//  exactly the properties they read, so a tick that only changes CPU
//  numbers re-renders only the CPU section.
//

import Observation
import SwiftUI
import MonitorKit

@Observable
@MainActor
final class PanelViewModel {

    /// Latest combined measurement.
    var snapshot = SystemSnapshot()

    /// Rolling history (value-type copy; safe to read freely).
    var history = HistoryStore()

    /// Accent colors mirrored from settings.
    var cpuColor: Color = MetricColor.blue.color
    var gpuColor: Color = MetricColor.orange.color

    /// Pushes a fresh beat into the panel.
    func apply(snapshot: SystemSnapshot, history: HistoryStore) {
        self.snapshot = snapshot
        self.history = history
    }

    /// Mirrors appearance settings (called on change and at startup).
    func applyColors(cpu: MetricColor, gpu: MetricColor) {
        cpuColor = cpu.color
        gpuColor = gpu.color
    }
}

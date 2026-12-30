//
//  PanelView.swift
//  PulseBar
//
//  Root view of the dropdown popover: stacked metric sections with a
//  footer for options and quitting. Width is fixed; height hugs content.
//  The NSPopover chrome supplies the vibrancy material, so the view keeps
//  a transparent background per HIG.
//

import SwiftUI
import MonitorKit

struct PanelView: View {

    let model: PanelViewModel

    /// Opens the options menu (wired to the status item's NSMenu).
    var onOptions: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            card {
                CPUSection(
                    snapshot: model.snapshot.cpu,
                    series: model.history.cpuUsage.elements,
                    capacity: model.history.cpuUsage.capacity,
                    color: model.cpuColor
                )
            }

            card {
                GPUSection(
                    snapshot: model.snapshot.gpu,
                    series: model.history.gpuUtilization.elements,
                    capacity: model.history.gpuUtilization.capacity,
                    color: model.gpuColor
                )
            }

            card {
                MemorySection(snapshot: model.snapshot.memory)
            }

            card {
                NetworkSection(
                    snapshot: model.snapshot.network,
                    downloadSeries: model.history.downloadRate.elements,
                    uploadSeries: model.history.uploadRate.elements,
                    capacity: model.history.downloadRate.capacity
                )
            }

            if let battery = model.snapshot.battery {
                card {
                    BatterySection(
                        snapshot: battery,
                        power: model.snapshot.power,
                        cable: model.snapshot.cable
                    )
                }
            }

            footer
                .padding(.horizontal, 4)
        }
        .padding(10)
        .frame(width: 332)
    }

    /// Grouped-card backdrop for one section — reads as a widget stack on
    /// the popover material.
    private func card(@ViewBuilder content: () -> some View) -> some View {
        content()
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
    }

    private var footer: some View {
        HStack {
            Text("PulseBar")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.tertiary)
            Spacer()
            Button(action: onOptions) {
                Image(systemName: "gearshape")
                    .font(.system(size: 11))
            }
            .buttonStyle(.borderless)
            .help("Options")
            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 11))
            }
            .buttonStyle(.borderless)
            .help("Quit PulseBar")
        }
    }
}

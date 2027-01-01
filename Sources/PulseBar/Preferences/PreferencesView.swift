//
//  PreferencesView.swift
//  PulseBar
//
//  The Settings window content: General (login item, cadence, history)
//  and Appearance (style with live preview, compact mode, colors). Binds
//  straight to the @Observable SettingsStore; every control takes effect
//  immediately, matching macOS settings conventions (no Apply button).
//

import AppKit
import SwiftUI
import MonitorKit

struct PreferencesView: View {

    @Bindable var settings: SettingsStore
    let loginItems: LoginItemManager

    /// Local mirror of the launchd state (LoginItemManager isn't
    /// observable; synced on appear and after every toggle).
    @State private var launchAtLogin = false
    @State private var loginItemError: String?

    var body: some View {
        TabView {
            general
                .tabItem { Label("General", systemImage: "gearshape") }
            appearance
                .tabItem { Label("Appearance", systemImage: "paintpalette") }
        }
        .frame(width: 420, height: 420)
        .onAppear { launchAtLogin = loginItems.isEnabled }
    }

    // MARK: - General

    private var general: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .disabled(!loginItems.isAvailable)
                    .onChange(of: launchAtLogin) { _, enable in
                        setLaunchAtLogin(enable)
                    }
                if !loginItems.isAvailable {
                    Text("Available when running the packaged app (Scripts/package.sh --install).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let loginItemError {
                    Text(loginItemError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section {
                Picker("Refresh rate", selection: $settings.refreshIntervalSeconds) {
                    ForEach(SettingsStore.availableIntervals, id: \.self) { seconds in
                        Text(SettingsStore.intervalLabel(seconds)).tag(seconds)
                    }
                }
                Picker("History length", selection: $settings.historySamples) {
                    ForEach(SettingsStore.historyOptions, id: \.self) { samples in
                        Text(SettingsStore.historyLabel(
                            samples: samples,
                            refreshSeconds: settings.refreshIntervalSeconds
                        )).tag(samples)
                    }
                }
            } footer: {
                Text("History length sets how much data the dropdown graphs keep. Lower refresh rates use less energy.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func setLaunchAtLogin(_ enable: Bool) {
        guard enable != loginItems.isEnabled else { return }
        do {
            try loginItems.setEnabled(enable)
            loginItemError = nil
        } catch {
            loginItemError = error.localizedDescription
            launchAtLogin = loginItems.isEnabled // revert the toggle
        }
    }

    // MARK: - Appearance

    private var appearance: some View {
        Form {
            Section("Menu Bar") {
                preview
                Picker("Style", selection: $settings.menuBarStyle) {
                    ForEach(MenuBarStyle.allCases, id: \.self) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                Toggle("Compact mode", isOn: $settings.compactMode)
                Text("Compact mode hides the CPU/GPU captions.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Show charging watts", isOn: $settings.showPowerReadout)
                Text("Live watts from the charger when plugged in, or the watts being drawn on battery.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Colors") {
                Toggle(
                    "Adaptive monochrome",
                    isOn: Binding(
                        get: { !settings.useColor },
                        set: { settings.useColor = !$0 }
                    )
                )
                swatchRow("CPU color", selection: $settings.cpuColor)
                    .disabled(!settings.useColor)
                    .opacity(settings.useColor ? 1 : 0.4)
                swatchRow("GPU color", selection: $settings.gpuColor)
                    .disabled(!settings.useColor)
                    .opacity(settings.useColor ? 1 : 0.4)
            }
        }
        .formStyle(.grouped)
    }

    /// Live preview of the menu bar item with the current settings,
    /// rendered by the real renderer on a menu-bar-dark backdrop.
    private var preview: some View {
        HStack {
            Spacer()
            Group {
                if settings.menuBarStyle == .text {
                    HStack(spacing: 3) {
                        Image(systemName: "cpu")
                        Text(" 47%  GPU 82%" + (settings.showPowerReadout ? "  \(Self.samplePowerText)" : ""))
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                    }
                    .foregroundStyle(.white)
                } else if let image = previewImage {
                    Image(nsImage: image)
                }
            }
            Spacer()
        }
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(white: 0.12))
        )
        .environment(\.colorScheme, .dark)
    }

    private var previewImage: NSImage? {
        var content = Self.sampleContent
        content.showCaptions = !settings.compactMode
        if settings.useColor {
            content.cpuColor = settings.cpuColor.nsColor
            content.gpuColor = settings.gpuColor.nsColor
        }
        if settings.showPowerReadout {
            content.powerText = Self.samplePowerText
        }
        return MenuBarRenderer.image(for: content, style: settings.menuBarStyle)
            .map(Self.forDarkBackdrop)
    }

    /// Color images pick their text color from the system appearance, which
    /// is black in light mode and unreadable on the preview's dark backdrop.
    /// Template images follow the view's color scheme instead.
    private static func forDarkBackdrop(_ source: NSImage) -> NSImage {
        guard !source.isTemplate else { return source }
        return NSImage(size: source.size, flipped: false) { rect in
            NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
                source.draw(in: rect)
            }
            return true
        }
    }

    /// Sample watts for the preview.
    private static let samplePowerText = "66W"

    /// Fixed sample data so the preview is stable while settings change.
    private static let sampleContent = MenuBarRenderer.Content(
        cpuText: "47%",
        cpuSeries: (0..<28).map { 0.25 + 0.18 * sin(Double($0) / 3) + ($0 > 20 ? 0.4 : 0) },
        cpuSeriesCapacity: 28,
        cpuPerCore: [0.9, 0.7, 0.5, 0.4, 0.3, 0.25, 0.2, 0.15, 0.1, 0.08, 0.05, 0.02],
        gpuText: "82%",
        gpuSeries: (0..<28).map { min(0.15 + Double($0) / 30, 0.85) },
        gpuSeriesCapacity: 28,
        gpuValue: 0.82
    )

    // MARK: - Color swatches

    private func swatchRow(_ title: String, selection: Binding<MetricColor>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 7) {
                ForEach(MetricColor.allCases, id: \.self) { color in
                    Button {
                        selection.wrappedValue = color
                    } label: {
                        Circle()
                            .fill(color.color)
                            .frame(width: 16, height: 16)
                            .overlay(
                                Circle()
                                    .strokeBorder(
                                        Color.primary.opacity(selection.wrappedValue == color ? 0.9 : 0),
                                        lineWidth: 2
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .help(color.displayName)
                    .accessibilityLabel("\(title): \(color.displayName)")
                }
            }
        }
    }
}

//
//  SettingsStore.swift
//  PulseBar
//
//  Single source of truth for user preferences, backed by UserDefaults.
//  @Observable so the Preferences window binds directly; the menu and
//  other AppKit components observe via typed callbacks wired in
//  AppDelegate. Values are validated on the way in, so a hand-edited
//  defaults database can't put the app in a bad state.
//

import Foundation
import Observation
import MonitorKit

@Observable
@MainActor
final class SettingsStore {

    // MARK: - Keys & bounds

    private enum Key {
        static let refreshIntervalSeconds = "refreshIntervalSeconds"
        static let menuBarStyle = "menuBarStyle"
        static let useColor = "menuBarUseColor"
        static let cpuColor = "cpuColor"
        static let gpuColor = "gpuColor"
        static let historySamples = "historySamples"
        static let compactMode = "compactMode"
        static let showPowerReadout = "showPowerReadout"
    }

    /// Sampling cadences offered in the UI.
    static let availableIntervals: [Double] = [0.5, 1, 2, 5]

    /// History lengths offered in the UI, in samples. How long each one lasts
    /// depends on the refresh rate: see `historyLabel`.
    static let historyOptions = [60, 120, 300]

    private static let intervalBounds = 0.5...10.0
    private static let historyBounds = 30...600
    private static let defaultInterval = 1.0
    private static let defaultHistory = 60

    /// "1 second" / "0.5 seconds" / "2 seconds" labels, shared by the
    /// menu and the Preferences window.
    static func intervalLabel(_ seconds: Double) -> String {
        if seconds == 1 { return "1 second" }
        if seconds.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(seconds)) seconds"
        }
        return String(format: "%.1f seconds", seconds)
    }

    /// "30 seconds" / "1 minute" / "2.5 minutes": how much time `samples`
    /// readings cover at the given refresh rate.
    static func historyLabel(samples: Int, refreshSeconds: Double) -> String {
        let seconds = Double(samples) * refreshSeconds
        if seconds < 60 { return intervalLabel(seconds) }
        let minutes = seconds / 60
        if minutes == 1 { return "1 minute" }
        let isWhole = minutes.truncatingRemainder(dividingBy: 1) == 0
        return String(format: isWhole ? "%.0f minutes" : "%.1f minutes", minutes)
    }

    // MARK: - Storage

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let storedInterval = defaults.double(forKey: Key.refreshIntervalSeconds)
        refreshIntervalSeconds = Self.intervalBounds.contains(storedInterval)
            ? storedInterval
            : Self.defaultInterval

        let storedStyle = defaults.string(forKey: Key.menuBarStyle)
        menuBarStyle = storedStyle.flatMap(MenuBarStyle.init(rawValue:)) ?? .graphAndText

        // Color on by default; "Adaptive Monochrome" is the opt-out.
        useColor = defaults.object(forKey: Key.useColor) as? Bool ?? true
        cpuColor = defaults.string(forKey: Key.cpuColor)
            .flatMap(MetricColor.init(rawValue:)) ?? .blue
        gpuColor = defaults.string(forKey: Key.gpuColor)
            .flatMap(MetricColor.init(rawValue:)) ?? .orange

        let storedHistory = defaults.integer(forKey: Key.historySamples)
        historySamples = Self.historyBounds.contains(storedHistory)
            ? storedHistory
            : Self.defaultHistory

        compactMode = defaults.bool(forKey: Key.compactMode)

        // On by default: the watt readout is the point of having it.
        showPowerReadout = defaults.object(forKey: Key.showPowerReadout) as? Bool ?? true
    }

    // MARK: - Observers (AppKit side)

    @ObservationIgnored var onRefreshIntervalChange: ((Duration) -> Void)?
    @ObservationIgnored var onMenuBarStyleChange: ((MenuBarStyle) -> Void)?
    /// Fired when any color/appearance setting (colors, compact, watts
    /// readout) changes.
    @ObservationIgnored var onAppearanceChange: (() -> Void)?
    @ObservationIgnored var onHistoryCapacityChange: ((Int) -> Void)?

    // MARK: - Settings

    /// Sampling cadence in seconds, clamped to sane bounds.
    var refreshIntervalSeconds: Double {
        didSet {
            let clamped = min(max(refreshIntervalSeconds, Self.intervalBounds.lowerBound),
                              Self.intervalBounds.upperBound)
            if clamped != refreshIntervalSeconds {
                refreshIntervalSeconds = clamped
                return // didSet re-fires with the clamped value
            }
            guard refreshIntervalSeconds != oldValue else { return }
            defaults.set(refreshIntervalSeconds, forKey: Key.refreshIntervalSeconds)
            Log.app.info("Refresh interval set to \(self.refreshIntervalSeconds, privacy: .public)s")
            onRefreshIntervalChange?(.seconds(refreshIntervalSeconds))
        }
    }

    /// Menu bar rendering style.
    var menuBarStyle: MenuBarStyle {
        didSet {
            guard menuBarStyle != oldValue else { return }
            defaults.set(menuBarStyle.rawValue, forKey: Key.menuBarStyle)
            Log.app.info("Menu bar style set to \(self.menuBarStyle.rawValue, privacy: .public)")
            onMenuBarStyleChange?(menuBarStyle)
        }
    }

    /// Whether graphs use accent colors (false = adaptive monochrome
    /// template rendering).
    var useColor: Bool {
        didSet {
            guard useColor != oldValue else { return }
            defaults.set(useColor, forKey: Key.useColor)
            onAppearanceChange?()
        }
    }

    /// Accent color for CPU graphs.
    var cpuColor: MetricColor {
        didSet {
            guard cpuColor != oldValue else { return }
            defaults.set(cpuColor.rawValue, forKey: Key.cpuColor)
            onAppearanceChange?()
        }
    }

    /// Accent color for GPU graphs.
    var gpuColor: MetricColor {
        didSet {
            guard gpuColor != oldValue else { return }
            defaults.set(gpuColor.rawValue, forKey: Key.gpuColor)
            onAppearanceChange?()
        }
    }

    /// Retained history samples (drives panel charts).
    var historySamples: Int {
        didSet {
            let clamped = min(max(historySamples, Self.historyBounds.lowerBound),
                              Self.historyBounds.upperBound)
            if clamped != historySamples {
                historySamples = clamped
                return
            }
            guard historySamples != oldValue else { return }
            defaults.set(historySamples, forKey: Key.historySamples)
            onHistoryCapacityChange?(historySamples)
        }
    }

    /// Whether the menu bar item shows the live charging/drain watts.
    var showPowerReadout: Bool {
        didSet {
            guard showPowerReadout != oldValue else { return }
            defaults.set(showPowerReadout, forKey: Key.showPowerReadout)
            Log.app.info("Power readout \(self.showPowerReadout ? "shown" : "hidden", privacy: .public)")
            onAppearanceChange?()
        }
    }

    /// Compact menu bar: hides the "CPU"/"GPU" captions.
    var compactMode: Bool {
        didSet {
            guard compactMode != oldValue else { return }
            defaults.set(compactMode, forKey: Key.compactMode)
            onAppearanceChange?()
        }
    }
}

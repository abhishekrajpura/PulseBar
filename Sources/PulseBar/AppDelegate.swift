//
//  AppDelegate.swift
//  PulseBar
//
//  Owns the app's top-level objects: the status item controller (View) and
//  the monitor coordinator (ViewModel). Wires them together and manages
//  their lifetime with the app's.
//

import AppKit
import MonitorKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    /// The menu bar item and its rendering. Created at launch, lives for
    /// the app's lifetime.
    private var statusItemController: StatusItemController?

    /// Drives the sampling loop and publishes snapshots to the UI.
    private let coordinator = MonitorCoordinator()

    /// Launch-at-login registration (SMAppService).
    private let loginItemManager = LoginItemManager()

    /// User preferences (UserDefaults-backed).
    private let settings = SettingsStore()

    /// Settings window, created lazily on first open.
    private var preferencesController: PreferencesWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.app.info("PulseBar launching")

        // First run of the packaged app registers itself as a login item;
        // after that the user's choice (menu or System Settings) wins.
        loginItemManager.autoEnableOnFirstLaunch()

        let controller = StatusItemController(
            loginItemManager: loginItemManager,
            settings: settings
        )
        statusItemController = controller

        // Settings drive the coordinator and the renderer.
        coordinator.refreshInterval = .seconds(settings.refreshIntervalSeconds)
        settings.onRefreshIntervalChange = { [weak self] interval in
            self?.coordinator.refreshInterval = interval
        }
        settings.onMenuBarStyleChange = { [weak controller] style in
            controller?.style = style
        }
        settings.onAppearanceChange = { [weak controller] in
            controller?.appearanceDidChange()
        }
        settings.onHistoryCapacityChange = { [weak self] samples in
            self?.coordinator.setHistoryCapacity(samples)
        }
        coordinator.setHistoryCapacity(settings.historySamples)

        controller.onOpenSettings = { [weak self] in
            self?.showPreferences()
        }

        coordinator.onUpdate = { [weak controller] snapshot, history in
            controller?.update(system: snapshot, history: history)
        }
        coordinator.start()

        registerWorkspaceNotifications()
    }

    // MARK: - Preferences

    private func showPreferences() {
        if preferencesController == nil {
            preferencesController = PreferencesWindowController(
                settings: settings,
                loginItems: loginItemManager
            )
        }
        preferencesController?.show()
    }

    // MARK: - Sleep/wake

    /// Pause sampling while the machine sleeps (zero work during sleep,
    /// and no garbage first sample at wake).
    private func registerWorkspaceNotifications() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(
            self, selector: #selector(workspaceWillSleep(_:)),
            name: NSWorkspace.willSleepNotification, object: nil
        )
        center.addObserver(
            self, selector: #selector(workspaceDidWake(_:)),
            name: NSWorkspace.didWakeNotification, object: nil
        )
    }

    @objc private func workspaceWillSleep(_ notification: Notification) {
        coordinator.stop()
        Log.app.info("System sleeping; sampling paused")
    }

    @objc private func workspaceDidWake(_ notification: Notification) {
        coordinator.resumeAfterWake()
        Log.app.info("System woke; sampling resumed")
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.stop()
        statusItemController?.invalidate()
        statusItemController = nil
        Log.app.info("PulseBar terminating")
    }
}

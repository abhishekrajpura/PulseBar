//
//  LoginItemManager.swift
//  PulseBar
//
//  Launch-at-login via the official ServiceManagement API
//  (SMAppService.mainApp, macOS 13+).
//
//  Constraint: launchd registers *app bundles*, not bare executables. When
//  PulseBar runs unbundled (swift run / Scripts/build.sh output) the feature
//  reports itself unavailable and the menu item explains why; the packaged
//  app from Scripts/package.sh has full support.
//

import Foundation
import MonitorKit
import ServiceManagement

/// Owns the app's login item registration.
@MainActor
final class LoginItemManager {

    /// UserDefaults key remembering that we already auto-enabled once, so a
    /// user who later turns the login item off doesn't have it forced back
    /// on at every launch.
    private static let autoEnableKey = "didAutoEnableLaunchAtLogin"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Whether login item registration can work at all — i.e. the process
    /// is running from a real .app bundle.
    var isAvailable: Bool {
        Bundle.main.bundlePath.hasSuffix(".app")
    }

    /// Current registration state as reported by launchd.
    var isEnabled: Bool {
        guard isAvailable else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    /// Registers or unregisters the app as a login item.
    func setEnabled(_ enabled: Bool) throws {
        guard isAvailable else {
            throw MonitorError.unavailable(
                "Launch at Login (requires the packaged PulseBar.app — run Scripts/package.sh --install)"
            )
        }
        if enabled {
            try SMAppService.mainApp.register()
            Log.app.notice("Login item registered")
        } else {
            try SMAppService.mainApp.unregister()
            Log.app.notice("Login item unregistered")
        }
    }

    /// Enables launch-at-login the first time the packaged app runs, then
    /// never overrides the user's choice again. Called at every launch;
    /// idempotent and safe when unbundled (does nothing).
    func autoEnableOnFirstLaunch() {
        guard isAvailable, !defaults.bool(forKey: Self.autoEnableKey) else {
            Log.app.notice("Login item status: \(self.isEnabled ? "enabled" : "disabled", privacy: .public)")
            return
        }
        do {
            try setEnabled(true)
            defaults.set(true, forKey: Self.autoEnableKey)
            Log.app.notice("Login item status: auto-enabled on first launch")
        } catch {
            // Non-fatal: the app still works, the user can retry from the menu.
            Log.app.error("Failed to auto-enable login item: \(error.localizedDescription, privacy: .public)")
        }
    }
}

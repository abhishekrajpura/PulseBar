//
//  PreferencesWindowController.swift
//  PulseBar
//
//  Hosts the SwiftUI settings view in a standard titled window. One
//  instance lives on the AppDelegate; showing it again just brings the
//  existing window forward. Because PulseBar is an accessory app (no
//  Dock icon), showing the window explicitly activates the app so the
//  window actually comes to the front.
//

import AppKit
import SwiftUI
import MonitorKit

@MainActor
final class PreferencesWindowController: NSWindowController {

    convenience init(settings: SettingsStore, loginItems: LoginItemManager) {
        let hosting = NSHostingController(
            rootView: PreferencesView(settings: settings, loginItems: loginItems)
        )
        let window = NSWindow(contentViewController: hosting)
        window.title = "PulseBar Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        self.init(window: window)
    }

    /// Brings the settings window to the front (creating it on first use).
    func show() {
        guard let window else { return }
        if !window.isVisible {
            window.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        Log.ui.info("Settings window opened")
    }
}

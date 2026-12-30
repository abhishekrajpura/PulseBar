//
//  StatusItemController.swift
//  PulseBar
//
//  Owns the NSStatusItem, its rendering, the dropdown panel (NSPopover +
//  SwiftUI), and the options menu.
//
//  Interaction model (iStat convention):
//    - Left-click  → toggles the panel popover
//    - Right-click → opens the options menu
//  The menu is deliberately NOT assigned to statusItem.menu — that would
//  hijack every click; instead it's popped up explicitly on right-click
//  and from the panel's gear button.
//

import AppKit
import SwiftUI
import MonitorKit

@MainActor
final class StatusItemController: NSObject {

    // MARK: - Constants

    @MainActor
    private enum Style {
        /// Monospaced digits so the item width doesn't jitter as values change.
        static let font = NSFont.monospacedDigitSystemFont(
            ofSize: NSFont.systemFontSize(for: .small),
            weight: .medium
        )
        static let placeholder = " --%"
        static let iconSymbolName = "cpu"
    }

    // MARK: - State

    private let statusItem: NSStatusItem
    private let loginItemManager: LoginItemManager
    private let settings: SettingsStore

    /// Model behind the dropdown panel; fed only while the panel is open.
    let panelModel = PanelViewModel()

    /// Opens the Settings window (owned by the app delegate).
    var onOpenSettings: (() -> Void)?

    private lazy var optionsMenu: NSMenu = makeMenu()
    private let launchAtLoginItem: NSMenuItem
    private var styleItems: [NSMenuItem] = []
    private var intervalItems: [NSMenuItem] = []
    private var monochromeItem: NSMenuItem?
    private var powerReadoutItem: NSMenuItem?
    private var cpuColorItems: [NSMenuItem] = []
    private var gpuColorItems: [NSMenuItem] = []

    /// Cached SF Symbol for the `.text` style.
    private let textStyleIcon: NSImage?

    /// Latest data, kept so a style change re-renders without waiting for
    /// the next sampling beat, and so the panel opens with fresh content.
    private var latestSnapshot: SystemSnapshot?
    private var latestHistory: HistoryStore?

    /// Current rendering style; changing it re-renders immediately.
    var style: MenuBarStyle {
        didSet {
            guard style != oldValue else { return }
            render()
        }
    }

    // MARK: - Panel

    private lazy var panelController: NSHostingController<PanelView> = {
        let controller = NSHostingController(
            rootView: PanelView(model: panelModel) { [weak self] in
                self?.showMenuFromPanel()
            }
        )
        // Lets the popover follow the panel if its height changes.
        controller.sizingOptions = .preferredContentSize
        return controller
    }()

    private lazy var popover: NSPopover = {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = panelController
        return popover
    }()

    // MARK: - Init

    init(loginItemManager: LoginItemManager, settings: SettingsStore) {
        self.loginItemManager = loginItemManager
        self.settings = settings
        self.style = settings.menuBarStyle
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.launchAtLoginItem = NSMenuItem(
            title: "Launch at Login",
            action: #selector(toggleLaunchAtLogin(_:)),
            keyEquivalent: ""
        )

        let icon = NSImage(systemSymbolName: Style.iconSymbolName, accessibilityDescription: "CPU usage")
        icon?.isTemplate = true
        self.textStyleIcon = icon

        super.init()

        if let button = statusItem.button {
            button.font = Style.font
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        panelModel.applyColors(cpu: settings.cpuColor, gpu: settings.gpuColor)
        render()
        Log.ui.info("Status item installed")
    }

    /// Removes the item from the menu bar. NSStatusBar keeps items alive
    /// until explicitly removed, and a nonisolated deinit can't touch
    /// main-actor state under Swift 6 — so teardown is explicit, called
    /// from the app delegate at termination.
    func invalidate() {
        popover.performClose(nil)
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    // MARK: - Updates

    /// Receives the latest combined snapshot plus rolling history.
    func update(system snapshot: SystemSnapshot, history: HistoryStore) {
        latestSnapshot = snapshot
        latestHistory = history
        render()

        // Feed the panel only while it's visible — a closed panel is free.
        if popover.isShown {
            panelModel.apply(snapshot: snapshot, history: history)
        }
    }

    /// Re-applies appearance settings (colors) to the menu bar and panel.
    func appearanceDidChange() {
        panelModel.applyColors(cpu: settings.cpuColor, gpu: settings.gpuColor)
        render()
    }

    /// Draws the current state in the current style.
    private func render() {
        guard let button = statusItem.button else { return }

        if style == .text {
            button.image = textStyleIcon
            button.imagePosition = .imageLeading
            button.title = Self.title(
                cpu: latestSnapshot?.cpu,
                gpu: latestSnapshot?.gpu,
                powerText: shownPower.flatMap(PowerReadout.menuBarText(for:))
            )
            return
        }

        var content = Self.content(snapshot: latestSnapshot, history: latestHistory)
        content.showCaptions = !settings.compactMode
        if settings.useColor {
            content.cpuColor = settings.cpuColor.nsColor
            content.gpuColor = settings.gpuColor.nsColor
        }
        if let power = shownPower {
            content.powerText = PowerReadout.menuBarText(for: power)
            content.powerState = PowerReadout.state(of: power)
        }

        if let image = MenuBarRenderer.image(for: content, style: style) {
            // Offscreen-composed frame swapped in one assignment — the
            // menu bar never sees a partial draw.
            button.image = image
            button.imagePosition = .imageOnly
            button.title = ""
        }
    }

    /// The power reading to draw: nil when the user turned the readout
    /// off or the Mac reports no watts (desktops).
    private var shownPower: PowerSnapshot? {
        settings.showPowerReadout ? latestSnapshot?.power : nil
    }

    /// Assembles renderer input from the latest data. Static + pure-ish
    /// for testability.
    static func content(snapshot: SystemSnapshot?, history: HistoryStore?) -> MenuBarRenderer.Content {
        MenuBarRenderer.Content(
            cpuText: snapshot?.cpu.map { percentText($0.totalUsage) },
            cpuSeries: history?.cpuUsage.elements ?? [],
            cpuSeriesCapacity: history?.cpuUsage.capacity ?? HistoryStore.defaultCapacity,
            cpuPerCore: snapshot?.cpu?.perCoreUsage ?? [],
            gpuText: snapshot?.gpu?.utilization.map { percentText($0) },
            gpuSeries: history?.gpuUtilization.elements ?? [],
            gpuSeriesCapacity: history?.gpuUtilization.capacity ?? HistoryStore.defaultCapacity,
            gpuValue: snapshot?.gpu?.utilization
        )
    }

    /// Formats the `.text` style title.
    static func title(cpu: CPUSnapshot?, gpu: GPUSnapshot?, powerText: String? = nil) -> String {
        var text: String
        if let cpu {
            text = String(format: " %3.0f%%", (cpu.totalUsage * 100).rounded())
        } else {
            text = Style.placeholder
        }
        if let utilization = gpu?.utilization {
            text += String(format: "  GPU %3.0f%%", (utilization * 100).rounded())
        }
        if let powerText {
            text += "  \(powerText)"
        }
        return text
    }

    private static func percentText(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    // MARK: - Click handling

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
        } else {
            togglePanel()
        }
    }

    private static let unlimitedSize = NSSize(
        width: CGFloat.greatestFiniteMagnitude,
        height: CGFloat.greatestFiniteMagnitude
    )

    private func togglePanel() {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        guard let button = statusItem.button else { return }

        // Open with the freshest data instead of waiting for the next beat.
        if let latestSnapshot, let latestHistory {
            panelModel.apply(snapshot: latestSnapshot, history: latestHistory)
        }
        // The popover is placed using the size it has at this moment. Left
        // to find its size after opening, it grew around its middle and its
        // top half ended up above the screen.
        popover.contentSize = panelController.sizeThatFits(in: Self.unlimitedSize)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        Log.ui.debug("Panel opened")
    }

    private func showMenu() {
        guard let button = statusItem.button else { return }
        refreshMenuState()
        optionsMenu.popUp(
            positioning: nil,
            at: NSPoint(x: 0, y: button.bounds.height + 4),
            in: button
        )
    }

    private func showMenuFromPanel() {
        popover.performClose(nil)
        showMenu()
    }

    // MARK: - Menu construction

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        launchAtLoginItem.target = self
        if !loginItemManager.isAvailable {
            launchAtLoginItem.isEnabled = false
            launchAtLoginItem.toolTip =
                "Available in the packaged app — run Scripts/package.sh --install"
        }
        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(openSettings(_:)),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(launchAtLoginItem)

        let powerReadout = NSMenuItem(
            title: "Show Charging Watts",
            action: #selector(togglePowerReadout(_:)),
            keyEquivalent: ""
        )
        powerReadout.target = self
        menu.addItem(powerReadout)
        powerReadoutItem = powerReadout
        menu.addItem(.separator())

        // Menu Bar Style ▸
        let styleMenu = NSMenu()
        styleMenu.autoenablesItems = false
        styleItems = MenuBarStyle.allCases.map { style in
            let item = NSMenuItem(
                title: style.displayName,
                action: #selector(selectStyle(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = style.rawValue
            styleMenu.addItem(item)
            return item
        }
        menu.addItem(submenuItem(title: "Menu Bar Style", submenu: styleMenu))

        // Colors ▸
        let colorsMenu = NSMenu()
        colorsMenu.autoenablesItems = false

        let monochrome = NSMenuItem(
            title: "Adaptive Monochrome",
            action: #selector(toggleMonochrome(_:)),
            keyEquivalent: ""
        )
        monochrome.target = self
        colorsMenu.addItem(monochrome)
        monochromeItem = monochrome
        colorsMenu.addItem(.separator())

        let cpuColorMenu = NSMenu()
        cpuColorMenu.autoenablesItems = false
        cpuColorItems = makeColorItems(in: cpuColorMenu, action: #selector(selectCPUColor(_:)))
        colorsMenu.addItem(submenuItem(title: "CPU Color", submenu: cpuColorMenu))

        let gpuColorMenu = NSMenu()
        gpuColorMenu.autoenablesItems = false
        gpuColorItems = makeColorItems(in: gpuColorMenu, action: #selector(selectGPUColor(_:)))
        colorsMenu.addItem(submenuItem(title: "GPU Color", submenu: gpuColorMenu))

        menu.addItem(submenuItem(title: "Colors", submenu: colorsMenu))

        // Refresh Rate ▸
        let intervalMenu = NSMenu()
        intervalMenu.autoenablesItems = false
        intervalItems = SettingsStore.availableIntervals.map { seconds in
            let item = NSMenuItem(
                title: SettingsStore.intervalLabel(seconds),
                action: #selector(selectInterval(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = seconds
            intervalMenu.addItem(item)
            return item
        }
        menu.addItem(submenuItem(title: "Refresh Rate", submenu: intervalMenu))

        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Quit PulseBar",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )

        refreshMenuState()
        return menu
    }

    private func submenuItem(title: String, submenu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        return item
    }

    /// Builds one palette submenu with a color swatch per item.
    private func makeColorItems(in menu: NSMenu, action: Selector) -> [NSMenuItem] {
        MetricColor.allCases.map { color in
            let item = NSMenuItem(title: color.displayName, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = color.rawValue
            item.image = Self.swatch(for: color.nsColor)
            menu.addItem(item)
            return item
        }
    }

    /// Small rounded color swatch for palette menu items.
    private static func swatch(for color: NSColor) -> NSImage {
        let size = NSSize(width: 14, height: 14)
        let image = NSImage(size: size, flipped: false) { rect in
            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3)
            color.setFill()
            path.fill()
            return true
        }
        return image
    }

    /// Syncs every checkmark with its source of truth.
    private func refreshMenuState() {
        launchAtLoginItem.state = loginItemManager.isEnabled ? .on : .off
        monochromeItem?.state = settings.useColor ? .off : .on
        powerReadoutItem?.state = settings.showPowerReadout ? .on : .off

        for item in styleItems {
            let raw = item.representedObject as? String
            item.state = (raw == settings.menuBarStyle.rawValue) ? .on : .off
        }
        for item in intervalItems {
            let seconds = item.representedObject as? Double
            item.state = (seconds == settings.refreshIntervalSeconds) ? .on : .off
        }
        for item in cpuColorItems {
            let raw = item.representedObject as? String
            item.state = (raw == settings.cpuColor.rawValue) ? .on : .off
        }
        for item in gpuColorItems {
            let raw = item.representedObject as? String
            item.state = (raw == settings.gpuColor.rawValue) ? .on : .off
        }
    }

    // MARK: - Actions

    @objc private func toggleLaunchAtLogin(_ sender: NSMenuItem) {
        do {
            try loginItemManager.setEnabled(!loginItemManager.isEnabled)
        } catch {
            Log.app.error("Login item toggle failed: \(error.localizedDescription, privacy: .public)")

            let alert = NSAlert()
            alert.messageText = "Couldn't Change Launch at Login"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.runModal()
        }
        refreshMenuState()
    }

    @objc private func selectStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let selected = MenuBarStyle(rawValue: raw) else { return }
        settings.menuBarStyle = selected
        refreshMenuState()
    }

    @objc private func selectInterval(_ sender: NSMenuItem) {
        guard let seconds = sender.representedObject as? Double else { return }
        settings.refreshIntervalSeconds = seconds
        refreshMenuState()
    }

    @objc private func openSettings(_ sender: NSMenuItem) {
        onOpenSettings?()
    }

    @objc private func togglePowerReadout(_ sender: NSMenuItem) {
        settings.showPowerReadout.toggle()
        refreshMenuState()
    }

    @objc private func toggleMonochrome(_ sender: NSMenuItem) {
        settings.useColor.toggle()
        refreshMenuState()
    }

    @objc private func selectCPUColor(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let color = MetricColor(rawValue: raw) else { return }
        settings.cpuColor = color
        refreshMenuState()
    }

    @objc private func selectGPUColor(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let color = MetricColor(rawValue: raw) else { return }
        settings.gpuColor = color
        refreshMenuState()
    }
}

// MARK: - NSMenuDelegate

extension StatusItemController: NSMenuDelegate {

    /// Refreshes checkmarks right before the menu is shown, so they stay
    /// truthful even if state changed elsewhere (e.g. login item toggled
    /// in System Settings).
    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshMenuState()
    }
}

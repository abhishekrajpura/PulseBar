//
//  main.swift
//  PulseBar
//
//  Entry point. PulseBar is a menu bar utility, so it runs with the
//  `.accessory` activation policy: no Dock icon, no app menu, just the
//  status item. Using an explicit main.swift (instead of @main on a SwiftUI
//  App) keeps full control over the AppKit lifecycle, which we need for
//  NSStatusItem custom rendering in later steps.
//

import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate

// Menu bar utility: never appears in the Dock or the Cmd-Tab switcher.
app.setActivationPolicy(.accessory)

app.run()

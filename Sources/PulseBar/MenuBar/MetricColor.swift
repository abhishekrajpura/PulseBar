//
//  MetricColor.swift
//  PulseBar
//
//  The user-selectable color palette for graphs, shared by the menu bar
//  renderer and the dropdown panel. Built on NSColor.system* dynamic
//  colors, which adapt automatically to light/dark appearance and accent
//  settings — resolved at draw time, not at selection time.
//
//  Raw string values are the persisted representation in UserDefaults.
//

import AppKit
import SwiftUI

/// A named accent color for one metric's graphs.
enum MetricColor: String, CaseIterable, Sendable {
    case blue
    case green
    case orange
    case red
    case purple
    case pink
    case teal
    case yellow
    case graphite

    /// AppKit dynamic color (menu bar renderer).
    var nsColor: NSColor {
        switch self {
        case .blue: return .systemBlue
        case .green: return .systemGreen
        case .orange: return .systemOrange
        case .red: return .systemRed
        case .purple: return .systemPurple
        case .pink: return .systemPink
        case .teal: return .systemTeal
        case .yellow: return .systemYellow
        case .graphite: return .systemGray
        }
    }

    /// SwiftUI color (dropdown panel charts).
    var color: Color { Color(nsColor: nsColor) }

    /// Human-readable name for menus and preferences.
    var displayName: String { rawValue.capitalized }
}

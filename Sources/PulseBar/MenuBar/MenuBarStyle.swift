//
//  MenuBarStyle.swift
//  PulseBar
//
//  How the status item renders its content. Raw string values are the
//  persisted representation in UserDefaults, so renaming a case is a
//  migration — don't.
//

import Foundation

/// Rendering style for the menu bar item.
enum MenuBarStyle: String, CaseIterable, Sendable {
    /// SF Symbol icon + percentages as plain text (Step 1/2 look).
    case text
    /// Sparkline graphs only — the most compact live view.
    case graph
    /// Sparkline graphs with percentage labels (default).
    case graphAndText
    /// Vertical bars: one per CPU core, one for the GPU.
    case bars
    /// Per-core bars with percentage labels.
    case barsAndText

    /// Human-readable name for menus and preferences.
    var displayName: String {
        switch self {
        case .text: return "Text Only"
        case .graph: return "Graph"
        case .graphAndText: return "Graph and Text"
        case .bars: return "Core Bars"
        case .barsAndText: return "Core Bars and Text"
        }
    }

    /// Whether percentage labels are drawn.
    var showsText: Bool {
        switch self {
        case .text, .graphAndText, .barsAndText: return true
        case .graph, .bars: return false
        }
    }

    /// Whether a graph (sparkline or bars) is drawn.
    var showsGraph: Bool { self != .text }
}

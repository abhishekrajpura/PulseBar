//
//  Log.swift
//  MonitorKit
//
//  Central os.log loggers. Using the unified logging system keeps runtime
//  cost near zero when nothing is streaming the logs, which matters for a
//  utility that runs 24/7. View live output with:
//
//      log stream --predicate 'subsystem == "dev.pulsebar"' --level debug
//

import os

/// Namespaced loggers for the whole app.
public enum Log {
    /// Reverse-DNS subsystem shared by every logger in the app.
    public static let subsystem = "dev.pulsebar"

    /// Engine-level events: sampler lifecycle, system call failures.
    public static let monitor = Logger(subsystem: subsystem, category: "monitor")

    /// App lifecycle: launch, termination, settings changes.
    public static let app = Logger(subsystem: subsystem, category: "app")

    /// UI events: status item updates, panel open/close.
    public static let ui = Logger(subsystem: subsystem, category: "ui")
}

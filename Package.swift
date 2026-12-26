// swift-tools-version: 6.2
//
//  Package.swift
//  PulseBar
//
//  A lightweight macOS menu bar CPU/GPU monitor.
//
//  Targets:
//    - MonitorKit:      UI-free monitoring engine (CPU, GPU, memory, network).
//    - PulseBar:        The menu bar application (AppKit + SwiftUI).
//    - MonitorKitTests: Unit tests for the engine's pure computation code.
//
import PackageDescription

let package = Package(
    name: "PulseBar",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        // The monitoring engine. Deliberately has no AppKit/SwiftUI
        // dependency so it stays testable and reusable.
        .target(
            name: "MonitorKit",
            path: "Sources/MonitorKit"
        ),

        // The menu bar app.
        .executableTarget(
            name: "PulseBar",
            dependencies: ["MonitorKit"],
            path: "Sources/PulseBar"
        ),

        // Engine unit tests (pure functions: tick deltas, ring buffers, formatting).
        .testTarget(
            name: "MonitorKitTests",
            dependencies: ["MonitorKit"],
            path: "Tests/MonitorKitTests"
        ),
        .testTarget(
            name: "PulseBarTests",
            dependencies: ["PulseBar"],
            path: "Tests/PulseBarTests"
        ),
    ]
)

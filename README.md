# PulseBar

A lightweight, native macOS menu bar CPU/GPU monitor in the spirit of iStat Menus.
Swift 6 · AppKit + SwiftUI · MVVM · no third-party dependencies.

**Features**: live CPU/GPU sparklines or per-core bars in the menu bar (colored or
adaptive monochrome), a dropdown panel with 60s–5min history charts (CPU, GPU,
memory, network, battery), a Settings window, launch at login, sleep/wake-aware
sampling, configurable refresh rate — at ~0.3% CPU and 13 MB of memory.

**Using it**: left-click the menu bar item for the panel; right-click for options
(style, colors, refresh rate, Settings…, quit).

## Requirements

- macOS 14+ (Apple Silicon or Intel)
- Swift 6 toolchain (Xcode 16+, or Command Line Tools with Swift 6)

## Build & run

```bash
swift build                      # standard SwiftPM build
swift run PulseBar               # run unbundled (dev loop)
Scripts/spm-test.sh              # swift test (adds Testing framework paths for CLT-only machines)
Scripts/package.sh --install     # package PulseBar.app, install to ~/Applications, launch
```

Alternative swiftc-direct path (no SwiftPM needed at all):
`Scripts/build.sh`, `Scripts/test.sh`.

Quit from the status item menu (⌘Q) or Ctrl-C in the terminal.

## Launch at login

The packaged app registers itself with launchd via the official
`SMAppService` API the first time it runs, so it starts with the Mac.
Toggle it from the status item menu ("Launch at Login") or in
System Settings › General › Login Items — the menu checkmark reflects
launchd's live state either way. After the first run, the user's choice
is never overridden. The unbundled dev binary can't register (launchd
registers bundles), so the menu item is disabled there with an
explanatory tooltip.

## Toolchain note (fixed 2026-07-09)

This machine's Command Line Tools had stale Feb-2024
`*.private.swiftinterface` files (PackageDescription, PackagePlugin) next
to Apr-2025 dylibs — an in-place CLT upgrade leftover that broke SwiftPM
manifest loading for every package ("Invalid manifest … undefined
symbols"). Fixed by moving the four stale files to
`/Library/Developer/CommandLineTools/usr/lib/swift/pm/.stale-backup/`,
letting the compiler fall back to the correct public `.swiftinterface`
files. A future CLT update or reinstall replaces all of this cleanly.

Remaining CLT-only quirk: bare `swift test` can't find the bundled Swift
Testing framework — use `Scripts/spm-test.sh`, which passes the paths
explicitly (plain `swift test` works once full Xcode is installed).

## Architecture

```
PulseBar/
├── Package.swift
├── Sources/
│   ├── MonitorKit/               # engine library — no UI imports
│   │   ├── SystemSnapshot.swift          # one combined per-tick measurement
│   │   ├── History/
│   │   │   └── HistoryStore.swift        # per-metric rolling history (value type)
│   │   ├── CPU/
│   │   │   ├── CPUSnapshot.swift         # Sendable value types (CoreTicks, CPUSnapshot)
│   │   │   ├── CPUUsageCalculator.swift  # pure tick-delta math (unit-tested)
│   │   │   └── CPUMonitor.swift          # actor wrapping host_processor_info
│   │   ├── GPU/
│   │   │   ├── GPUSnapshot.swift         # value types (+ private-API limitations note)
│   │   │   ├── GPUStatisticsParser.swift # defensive vendor-dict decoding (unit-tested)
│   │   │   └── GPUMonitor.swift          # actor: IOAccelerator registry + Metal identity
│   │   ├── Memory/
│   │   │   ├── MemorySnapshot.swift      # value types + Activity-Monitor formula (tested)
│   │   │   └── MemoryMonitor.swift       # actor wrapping host_statistics64
│   │   ├── Network/
│   │   │   ├── NetworkSnapshot.swift     # value types + wrap-safe rate math (tested)
│   │   │   └── NetworkMonitor.swift      # actor wrapping getifaddrs
│   │   ├── Battery/
│   │   │   ├── BatterySnapshot.swift     # value types + IOPS dict parser (tested)
│   │   │   └── BatteryMonitor.swift      # actor wrapping IOPowerSources
│   │   └── Support/
│   │       ├── Log.swift                 # os.log loggers (subsystem dev.pulsebar)
│   │       ├── MonitorError.swift        # typed errors with kern_return_t codes
│   │       └── RingBuffer.swift          # O(1)-append circular buffer (unit-tested)
│   └── PulseBar/                 # the app (AppKit lifecycle)
│       ├── main.swift                    # NSApplication bootstrap, .accessory policy
│       ├── AppDelegate.swift             # wires ViewModel ↔ View, owns lifetimes
│       ├── MonitorCoordinator.swift      # ViewModel: async sampling loop
│       ├── LoginItem/
│       │   └── LoginItemManager.swift    # SMAppService launch-at-login
│       ├── Settings/
│       │   └── SettingsStore.swift       # @Observable, UserDefaults-backed preferences
│       ├── Preferences/
│       │   ├── PreferencesWindowController.swift # settings window host
│       │   └── PreferencesView.swift     # General + Appearance tabs, live preview
│       ├── MenuBar/
│       │   ├── StatusItemController.swift # NSStatusItem, click routing, menus, popover
│       │   ├── MenuBarStyle.swift         # text / graph / bars rendering styles
│       │   ├── MetricColor.swift          # user-selectable accent palette
│       │   └── MenuBarRenderer.swift      # offscreen image composition (color/template)
│       └── Panel/
│           ├── PanelViewModel.swift       # @Observable model, fed only while open
│           ├── PanelView.swift            # popover root: sections + footer
│           ├── PanelSections.swift        # CPU / GPU / Memory / Network / Battery
│           └── PanelComponents.swift      # Swift Charts history chart, bars, stats
├── Resources/
│   └── Info.plist                # bundle identity, LSUIElement
├── Scripts/
│   ├── build.sh                  # direct-swiftc build (CLT workaround)
│   ├── test.sh                   # standalone Swift Testing runner
│   ├── TestRunnerMain.swift      # @main for the test runner
│   └── package.sh                # .app bundle + codesign + install
└── Tests/
    └── MonitorKitTests/
        └── CPUUsageCalculatorTests.swift
```

**MVVM mapping**

- **Model** — `MonitorKit`: samplers (actors) emitting immutable `Sendable` snapshots.
- **ViewModel** — `MonitorCoordinator`: owns the refresh cadence, runs one cancellable
  `Task` loop, publishes snapshots on the main actor.
- **View** — `StatusItemController` (and, in later steps, the SwiftUI dropdown panel
  and preferences window).

**Concurrency model (Swift 6 strict)**

- Sampling happens inside actors (`CPUMonitor`), off the main thread.
- Only small value types (`CPUSnapshot`) cross isolation boundaries.
- All UI is `@MainActor`.

**Performance principles**

- One structured `Task` loop per app, sleeping between beats with 10% timer
  tolerance so the kernel coalesces wakeups (battery-friendly).
- Sampling pauses during system sleep (`NSWorkspace` notifications); delta-based
  samplers reset their baselines at wake so the sleep gap never produces a
  garbage data point.
- The dropdown panel's model is fed only while the popover is visible — a
  closed panel costs nothing.
- Ring-buffer history: O(1) appends, zero steady-state allocation.
- `os.log` unified logging (near-zero cost unless streamed).
- Fixed-width value slots so the status item never re-layouts as digits change.

**Measured** (M4 Pro, release build, 1 s refresh): 0.3–0.5% CPU, 13 MB memory
footprint, flat over time; `leaks` reports only one-time framework XPC noise
(~14 KB), no app-code leaks.

## How CPU usage is measured

`host_processor_info(PROCESSOR_CPU_LOAD_INFO)` returns cumulative user/system/
idle/nice tick counters per logical core. PulseBar diffs two consecutive readings:

```
busy% = Δ(user + system + nice) / Δ(user + system + nice + idle)
```

The 32-bit counters wrap; deltas use wrapping subtraction, which is exact across
a single wrap. A zero total delta (no time passed) yields no sample rather than NaN.

## How GPU usage is measured (and what can't be)

Every GPU driver publishes an `IOAccelerator` service in the IO registry
(`AGXAccelerator` on Apple Silicon) with a continuously refreshed
`PerformanceStatistics` property. Reading registry properties is public IOKit
API; the dictionary *contents* are vendor-defined, so parsing is defensive
(`GPUStatisticsParser`, unit-tested against Apple/AMD key sets and garbage).
Device name and the memory budget come from Metal (`MTLDevice.name`,
`recommendedMaxWorkingSetSize`) — fully official.

**Not exposed by any public API** — these stay nil and the UI hides them:
GPU frequency, power draw, and temperature. Reading them would require the
private IOReport SPI (what `powermetrics` uses; undocumented, parts root-only)
or model-specific SMC keys via the AppleSMC user client. PulseBar deliberately
sticks to official interfaces.

## Memory & network

- **Memory**: `host_statistics64(HOST_VM_INFO64)` with Activity Monitor's
  formula — used = (internal − purgeable) + wired + compressed. File cache is
  not "used"; macOS keeps RAM full of reclaimable cache by design.
- **Network**: `getifaddrs()` per-interface cumulative counters, diffed per
  interface with 32-bit wraparound handling against a monotonic clock.
  Loopback and down interfaces are excluded; an interface appearing mid-flight
  (VPN connect) contributes nothing on its first beat instead of a spike.

## Roadmap

All steps complete:

- [x] Step 1 — scaffold, CPU engine, live menu bar text
- [x] Step 1.5 — menu bar icon (SF Symbol), launch at login, .app packaging
- [x] Step 2 — GPU engine (IOKit), memory & network monitors, GPU% in menu bar
- [x] Step 3 — sparkline/bar-graph menu bar rendering, history buffer, style & refresh menus
- [x] Step 4 — SwiftUI dropdown panel (60 s charts, memory, network, battery), color themes
- [x] Step 5 — Settings window (login item, refresh rate, history length, style
      + live preview, compact mode, colors), sleep/wake handling
- [x] Step 6 — performance audit (0.3% CPU / 13 MB / leak-free), timer
      tolerance, XcodeGen spec, docs

# PulseBar

<img src="docs/icon.png" alt="PulseBar icon" width="96">

A lightweight, native macOS menu bar CPU/GPU monitor in the spirit of iStat Menus.
Swift 6 · AppKit + SwiftUI · MVVM · no third-party dependencies.

**Features**: live CPU/GPU sparklines or per-core bars in the menu bar (colored or
adaptive monochrome), a dropdown panel with 60s–5min history charts (CPU, GPU,
memory, network, battery), live charging watts in the menu bar (what the
charger is delivering, or what the Mac is drawing on battery), a Settings window,
launch at login, sleep/wake-aware
sampling, configurable refresh rate. It uses about 1.5% of one CPU core at the
default refresh rate.

**Using it**: left-click the menu bar item for the panel; right-click for options
(style, colors, refresh rate, Settings…, quit).

<img src="docs/panel.png" alt="PulseBar's dropdown with CPU, GPU, memory, network and battery cards" width="358">

## Install

Needs macOS 14 or later on an Apple Silicon Mac (M1 or newer).

1. [Download PulseBar.dmg](https://github.com/abhishekrajpura/PulseBar/releases/latest/download/PulseBar.dmg),
   open it and drag PulseBar into Applications.
2. Open PulseBar. macOS will say it can't verify the app. Close that warning
   (don't choose Move to Trash).
3. Go to **System Settings › Privacy & Security**, scroll down, click
   **Open Anyway** next to PulseBar and confirm with your password. You only do
   this once.

Step 3 is needed because the app isn't notarized by Apple, which takes a paid
developer account. If you'd rather not allow it, build it from source below.

There is no Dock icon: look for it in the menu bar. It turns on launch at login
the first time it runs; switch that off in the right-click menu. To remove it,
turn off launch at login, quit it and drag it to the Trash.

## Build requirements

- macOS 14+ on Apple Silicon. The code also compiles for Intel, but it has
  never been run on an Intel Mac, and the scripts build for Apple Silicon only.
- Swift 6 toolchain (Xcode 16+, or Command Line Tools with Swift 6)

## Build & run

```bash
swift build                      # standard SwiftPM build
swift run PulseBar               # run unbundled (dev loop)
Scripts/spm-test.sh              # swift test (adds Testing framework paths for CLT-only machines)
Scripts/package.sh --install     # package PulseBar.app, install to ~/Applications, launch
Scripts/release.sh               # build and check build/PulseBar.dmg for download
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
│   │   ├── Power/
│   │   │   ├── PowerSnapshot.swift       # watts value type + registry parser (tested)
│   │   │   ├── LivePowerReading.swift    # live sensor figures + merge rules (tested)
│   │   │   ├── SMCCodec.swift            # sensor message encode/decode, pure (tested)
│   │   │   ├── SMCConnection.swift       # read-only session with the sensor controller
│   │   │   ├── PowerMonitor.swift        # actor: registry base + live overlay
│   │   │   └── PowerReadout.swift        # menu bar text + detail rows (tested)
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
│   ├── Info.plist                # bundle identity, version, LSUIElement
│   └── AppIcon.icns              # drawn by Scripts/make-icon.swift
├── Scripts/
│   ├── build.sh                  # direct-swiftc build (CLT workaround)
│   ├── test.sh                   # standalone Swift Testing runner
│   ├── TestRunnerMain.swift      # @main for the test runner
│   ├── package.sh                # .app bundle + codesign + install
│   ├── make-icon.swift           # draws the app icon
│   └── release.sh                # PulseBar.dmg for download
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

**Measured** (version 0.2.0, M4 Pro, dropdown closed, 25 s each, 30 Dec 2026):
about 1.5% of one CPU core at the default 1 s refresh and 3% at 0.5 s. Memory
footprint is 17 MB after launch and about 40 MB once the dropdown has been
opened. Before the live watts and cable readings were added it measured 0.3–0.5%
CPU and 13 MB.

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
or model-specific SMC keys via the AppleSMC user client. For GPU metrics
PulseBar sticks to official interfaces.

## How charging watts are measured (the one exception to "official only")

The menu bar shows one number: watts arriving from the charger when plugged
in, or watts being drawn when on battery. The Battery card in the panel breaks
it down: from charger (with the charger's rated watts), into/from battery, and
what the Mac itself is using. Turn it off with "Show Charging Watts" in the
right-click menu or in Settings › Appearance.

Two sources, slow then live (`PowerMonitor`):

1. **The `AppleSmartBattery` registry entry**, read with public IOKit calls.
   Always the base: it knows whether a charger is connected and the charger's
   rating. But the driver refreshes it only about **once a minute** (measured),
   which is useless as a live readout.
2. **The sensor controller (SMC)**, which refreshes every second. Four values
   are read: `PDTR` (charger watts), `PSTR` (system watts), `B0AC` / `B0AV`
   (battery current and voltage). These are laid over the base figures.

"Mac is using" is not shown straight from `PSTR`: that sensor runs one reading
behind the other three (measured: the three figures of one reading were 4.6 W
apart on average, 0.3 W apart with `PSTR` taken a second later). It is worked
out as charger watts minus battery watts from the same reading, so the three
rows describe the same moment and add up (to the rounding of one decimal).
`PSTR` is the fallback when either of those is missing or the balance comes out
below 0.5 W; the rows may then be a second apart, as before.

The SMC part is a deliberate, contained exception to the app's official-API
rule, because nothing official gives a live number. The calls themselves are
public IOKit (`IOServiceOpen`, `IOConnectCallStructMethod`) and need no special
permission, but the message format and sensor names are undocumented. So:
read-only, Apple Silicon only, every value range-checked, and any failure falls
back to the once-a-minute registry figures instead of breaking anything. If a
future macOS changes the sensors, the number just gets slower to update.

Each sensor read is a ~165 µs round trip to the controller (measured), so a
reading is reused for 0.9 s: about 0.7 ms of work per second however fast the
refresh rate is set.

## What the cable can carry

The Battery card shows what the USB-C cable is rated for, for example
"Cable: Up to 100 W". Cables made for more than 60 W carry a small chip (the
"e-marker") that states their limits; macOS publishes its answer in the IO
registry (`IOPortTransportComponentCCUSBPDSOPp`). `ChargingCableParser` decodes
it by the USB Power Delivery standard: 3 A = 60 W, 5 A = 100 W, 5 A at 50 V with
extended power = 240 W. It covers the charging cable or, when not charging over
USB-C, the cable to a phone or drive.

- **"Not readable"** means the Mac got no answer, which doesn't settle whether
  the cable has a chip. Basic 60 W cables have none, but also: only the side that powers
  the chip can talk to it, and some chargers never hand that role to the Mac
  (WhatCable found the same: github.com/darrylmorley/whatcable/issues/578). To
  check such a cable, unplug the charger and connect a phone with it.
- **"100 W or more"** means the chip wasn't read, but the charger agreed to more
  than 3 A, which it may only do over a 5 A cable.
- A rating is the cable's own claim, not a measurement.
- The line is hidden when there is nothing to say: no cable, two device cables
  whose chips both answer, or an old-style charger.
- Reading the registry is public IOKit API, but these entries are not
  documented by Apple. If a future macOS changes them, the line disappears.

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
- [x] Step 6 — live charging watts in the menu bar and the Battery card
- [x] Step 6 — performance audit, timer
      tolerance, XcodeGen spec, docs

## License

[MIT](LICENSE)

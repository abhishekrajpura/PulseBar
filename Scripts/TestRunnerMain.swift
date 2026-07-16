//
//  TestRunnerMain.swift
//  PulseBar test harness
//
//  Entry point for the standalone Swift Testing runner used by
//  Scripts/test.sh (needed because SwiftPM's `swift test` is unavailable
//  while the CLT manifest loader is broken — see Scripts/build.sh).
//
//  `__swiftPMEntryPoint` is the same discovery-and-run entry point SwiftPM
//  itself calls: it finds every @Test in the binary, runs them, and returns
//  the process exit code.
//

import Darwin
import Testing

@main
struct TestRunnerMain {
    static func main() async {
        let exitCode: Int32 = await Testing.__swiftPMEntryPoint(passing: nil)
        exit(exitCode)
    }
}

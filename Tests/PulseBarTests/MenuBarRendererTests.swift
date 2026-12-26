//
//  MenuBarRendererTests.swift
//  PulseBarTests
//

import AppKit
import Testing
#if canImport(PulseBar)
@testable import PulseBar
#endif

@MainActor
@Suite("Menu bar renderer")
struct MenuBarRendererTests {

    @Test("Compact graph and text stacks CPU over GPU in a narrow item")
    func compactGraphAndTextIsStacked() throws {
        var content = Self.sampleContent
        content.showCaptions = false

        let image = try #require(MenuBarRenderer.image(for: content, style: .graphAndText))

        #expect(image.size.width <= 75)
        #expect(image.size.height == 18)
        #expect(image.accessibilityDescription == "CPU 47%, GPU 82%")

        let bitmap = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        #expect(!Self.hasVisiblePixel(onRow: 0, in: bitmap))
        #expect(!Self.hasVisiblePixel(onRow: bitmap.pixelsHigh - 1, in: bitmap))
    }

    @Test("Regular graph and text remains a single horizontal row")
    func regularGraphAndTextStaysHorizontal() throws {
        var content = Self.sampleContent
        content.showCaptions = true

        let image = try #require(MenuBarRenderer.image(for: content, style: .graphAndText))

        #expect(image.size.width > 100)
        #expect(image.size.height == 17)
    }

    @Test("Compact CPU-only graph keeps the standard menu-bar height")
    func compactCPUOnlyStaysSingleRow() throws {
        var content = Self.sampleContent
        content.showCaptions = false
        content.gpuText = nil
        content.gpuSeries = []
        content.gpuValue = nil

        let image = try #require(MenuBarRenderer.image(for: content, style: .graphAndText))

        #expect(image.size.width <= 75)
        #expect(image.size.height == 17)
    }

    private static let sampleContent = MenuBarRenderer.Content(
        cpuText: "47%",
        cpuSeries: [0.2, 0.35, 0.5, 0.4],
        cpuSeriesCapacity: 28,
        cpuPerCore: [0.2, 0.4, 0.6, 0.8],
        gpuText: "82%",
        gpuSeries: [0.5, 0.7, 0.8, 0.82],
        gpuSeriesCapacity: 28,
        gpuValue: 0.82
    )

    private static func hasVisiblePixel(onRow row: Int, in bitmap: NSBitmapImageRep) -> Bool {
        guard row >= 0, row < bitmap.pixelsHigh else { return false }
        return (0..<bitmap.pixelsWide).contains { column in
            (bitmap.colorAt(x: column, y: row)?.alphaComponent ?? 0) > 0.01
        }
    }
}

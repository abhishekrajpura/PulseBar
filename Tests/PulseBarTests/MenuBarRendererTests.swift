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

    // MARK: - Power readout

    @Test("Compact layout gains a narrow watts column: glyph above, number below")
    func compactLayoutShowsWatts() throws {
        var content = Self.sampleContent
        content.showCaptions = false
        let plain = try #require(MenuBarRenderer.image(for: content, style: .graphAndText))

        content.powerText = "66W"
        content.powerState = .charging
        let withPower = try #require(MenuBarRenderer.image(for: content, style: .graphAndText))

        #expect(withPower.size.height == 18)
        #expect(withPower.size.width > plain.size.width)
        // Menu bar width is scarce: the column must stay small.
        #expect(withPower.size.width - plain.size.width <= 20)
        #expect(withPower.accessibilityDescription == "CPU 47%, GPU 82%, charging at 66W")

        let bitmap = try #require(withPower.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        let scale = CGFloat(bitmap.pixelsWide) / withPower.size.width
        let column = Int((plain.size.width * scale).rounded(.up))..<bitmap.pixelsWide
        let topRow = 0..<(bitmap.pixelsHigh / 2)
        let bottomRow = (bitmap.pixelsHigh / 2)..<bitmap.pixelsHigh

        #expect(Self.hasVisiblePixel(columns: column, rows: topRow, in: bitmap))
        #expect(Self.hasVisiblePixel(columns: column, rows: bottomRow, in: bitmap))
    }

    @Test("Without a power reading the compact layout is exactly as wide as before")
    func compactLayoutUnchangedWithoutWatts() throws {
        var content = Self.sampleContent
        content.showCaptions = false
        content.powerText = nil

        let image = try #require(MenuBarRenderer.image(for: content, style: .graphAndText))

        #expect(image.size.width <= 75)
        #expect(image.accessibilityDescription == "CPU 47%, GPU 82%")
    }

    @Test("The description says what the watts figure means in each state")
    func powerDescriptionPerState() throws {
        var content = Self.sampleContent
        content.showCaptions = false
        content.powerText = "18W"

        content.powerState = .onBattery
        let onBattery = try #require(MenuBarRenderer.image(for: content, style: .graphAndText))
        #expect(onBattery.accessibilityDescription == "CPU 47%, GPU 82%, battery use 18W")

        content.powerState = .pluggedIn
        let pluggedIn = try #require(MenuBarRenderer.image(for: content, style: .graphAndText))
        #expect(pluggedIn.accessibilityDescription == "CPU 47%, GPU 82%, charger 18W")
    }

    @Test(
        "Every single-row style gains a watts section and keeps its height",
        arguments: [MenuBarStyle.graph, .graphAndText, .bars, .barsAndText]
    )
    func singleRowStylesShowWatts(style: MenuBarStyle) throws {
        var content = Self.sampleContent
        content.showCaptions = true
        let plain = try #require(MenuBarRenderer.image(for: content, style: style))

        content.powerText = "66W"
        content.powerState = .charging
        let withPower = try #require(MenuBarRenderer.image(for: content, style: style))

        #expect(withPower.size.height == 17)
        #expect(withPower.size.width > plain.size.width)

        let bitmap = try #require(withPower.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        let scale = CGFloat(bitmap.pixelsWide) / withPower.size.width
        let added = Int((plain.size.width * scale).rounded(.up))..<bitmap.pixelsWide
        #expect(Self.hasVisiblePixel(columns: added, rows: 0..<bitmap.pixelsHigh, in: bitmap))
    }

    @Test("Single-row styles also say the watts in their description")
    func singleRowDescriptionIncludesWatts() throws {
        var content = Self.sampleContent
        content.showCaptions = true
        let plain = try #require(MenuBarRenderer.image(for: content, style: .graphAndText))
        #expect(plain.accessibilityDescription == "CPU and GPU usage")

        content.powerText = "66W"
        content.powerState = .charging
        let withPower = try #require(MenuBarRenderer.image(for: content, style: .graphAndText))
        #expect(withPower.accessibilityDescription == "CPU and GPU usage, charging at 66W")
    }

    @Test("In color mode the watts column is still drawn, and the image is not a template")
    func colorModeDrawsWatts() throws {
        var content = Self.sampleContent
        content.showCaptions = false
        content.cpuColor = .systemBlue
        content.gpuColor = .systemOrange
        let plain = try #require(MenuBarRenderer.image(for: content, style: .graphAndText))

        content.powerText = "18W"
        content.powerState = .onBattery
        let withPower = try #require(MenuBarRenderer.image(for: content, style: .graphAndText))

        #expect(!withPower.isTemplate)
        let bitmap = try #require(withPower.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        let scale = CGFloat(bitmap.pixelsWide) / withPower.size.width
        let column = Int((plain.size.width * scale).rounded(.up))..<bitmap.pixelsWide
        #expect(Self.hasVisiblePixel(columns: column, rows: 0..<(bitmap.pixelsHigh / 2), in: bitmap))
        #expect(Self.hasVisiblePixel(columns: column, rows: (bitmap.pixelsHigh / 2)..<bitmap.pixelsHigh, in: bitmap))
    }

    @Test("A three-digit reading gets a wider slot than a two-digit one, never a clipped one")
    func wattsSlotGrowsWithDigits() throws {
        var content = Self.sampleContent
        content.showCaptions = false
        content.powerState = .charging

        content.powerText = "66W"
        let twoDigits = try #require(MenuBarRenderer.image(for: content, style: .graphAndText))
        content.powerText = "99W"
        let otherTwoDigits = try #require(MenuBarRenderer.image(for: content, style: .graphAndText))
        content.powerText = "140W"
        let threeDigits = try #require(MenuBarRenderer.image(for: content, style: .graphAndText))

        // Same digit count: same width, so the item doesn't jitter.
        #expect(twoDigits.size.width == otherTwoDigits.size.width)
        #expect(threeDigits.size.width > twoDigits.size.width)
    }

    private static func hasVisiblePixel(
        columns: Range<Int>, rows: Range<Int>, in bitmap: NSBitmapImageRep
    ) -> Bool {
        rows.contains { row in
            columns.contains { column in
                (bitmap.colorAt(x: column, y: row)?.alphaComponent ?? 0) > 0.01
            }
        }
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

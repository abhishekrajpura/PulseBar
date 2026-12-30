// make-icon.swift: draws the app icon and writes it as an .iconset folder.
//
// The icon is drawn in code so it can be changed without a design tool.
// Regenerate Resources/AppIcon.icns with:
//
//   swiftc Scripts/make-icon.swift -o build/make-icon
//   build/make-icon build/AppIcon.iconset
//   iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns

import AppKit

/// Everything is laid out on a 1024-point canvas and scaled to each size.
private enum Layout {
    static let canvas: CGFloat = 1024
    /// Apple's icon grid: the rounded square leaves a margin on every side.
    static let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
    static let plateRadius: CGFloat = 185
    static let barWidth: CGFloat = 92
    static let barGap: CGFloat = 44
    static let barBaseline: CGFloat = 270
    static let barHeights: [CGFloat] = [170, 300, 480, 360, 220]
}

private enum Palette {
    static let plateTop = NSColor(srgbRed: 0.17, green: 0.20, blue: 0.26, alpha: 1)
    static let plateBottom = NSColor(srgbRed: 0.06, green: 0.07, blue: 0.10, alpha: 1)
    static let barTop = NSColor(srgbRed: 0.36, green: 0.92, blue: 0.70, alpha: 1)
    static let barBottom = NSColor(srgbRed: 0.10, green: 0.56, blue: 0.90, alpha: 1)
}

private func drawIcon() {
    let plate = NSBezierPath(
        roundedRect: Layout.plate, xRadius: Layout.plateRadius, yRadius: Layout.plateRadius
    )
    NSGradient(starting: Palette.plateBottom, ending: Palette.plateTop)?.draw(in: plate, angle: 90)

    let count = CGFloat(Layout.barHeights.count)
    let totalWidth = count * Layout.barWidth + (count - 1) * Layout.barGap
    let left = (Layout.canvas - totalWidth) / 2
    let bars = NSBezierPath()
    for (index, height) in Layout.barHeights.enumerated() {
        let x = left + CGFloat(index) * (Layout.barWidth + Layout.barGap)
        let bar = CGRect(x: x, y: Layout.barBaseline, width: Layout.barWidth, height: height)
        bars.appendRoundedRect(bar, xRadius: Layout.barWidth / 2, yRadius: Layout.barWidth / 2)
    }
    NSGradient(starting: Palette.barBottom, ending: Palette.barTop)?.draw(in: bars, angle: 90)
}

private func pngData(pixels: Int) -> Data? {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    let scale = CGFloat(pixels) / Layout.canvas
    context.cgContext.scaleBy(x: scale, y: scale)
    drawIcon()
    return bitmap.representation(using: .png, properties: [:])
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("Usage: make-icon <output.iconset>\n".utf8))
    exit(64)
}

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
do {
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    for points in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            guard let data = pngData(pixels: points * scale) else {
                throw CocoaError(.fileWriteUnknown)
            }
            let suffix = scale == 2 ? "@2x" : ""
            try data.write(to: output.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
        }
    }
} catch {
    FileHandle.standardError.write(Data("Could not write the icon: \(error)\n".utf8))
    exit(1)
}

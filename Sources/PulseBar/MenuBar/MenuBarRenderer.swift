//
//  MenuBarRenderer.swift
//  PulseBar
//
//  Draws the status item content — sparklines, per-core bars, percentage
//  labels — into a single offscreen NSImage.
//
//  Rendering model (the "double buffer"): each tick a complete image is
//  composed offscreen and then swapped onto the status button in one
//  assignment, so the menu bar never shows a partially drawn frame.
//
//  Theming — two modes:
//    - Monochrome: the image is a *template* (monochrome + alpha); AppKit
//      recolors it automatically for light/dark menu bars, vibrancy, and
//      the highlighted state.
//    - Color: graphs draw in the user's accent colors, labels in dynamic
//      label colors. Not a template — but every color used is an AppKit
//      *dynamic* color resolved inside the drawing handler, which runs at
//      actual draw time in the button's appearance context, so light/dark
//      switching stays correct without any appearance-observing code.
//

import AppKit
import MonitorKit

/// Stateless drawing of menu bar content.
@MainActor
enum MenuBarRenderer {

    // MARK: - Input

    /// Everything one frame needs. Plain values — the renderer never
    /// touches live stores.
    struct Content {
        /// CPU percentage label ("47%"), nil before the first sample.
        var cpuText: String?
        /// CPU usage history, oldest first, `0...1`.
        var cpuSeries: [Double]
        /// Capacity of the CPU series buffer (fixes the x-scale so the
        /// sparkline grows in from the right instead of stretching).
        var cpuSeriesCapacity: Int
        /// Current per-core usage for bar styles, `0...1` each.
        var cpuPerCore: [Double]
        /// GPU percentage label, nil when the driver reports nothing.
        var gpuText: String?
        /// GPU utilization history, oldest first, `0...1`.
        var gpuSeries: [Double]
        var gpuSeriesCapacity: Int
        /// Current GPU utilization for bar styles.
        var gpuValue: Double?
        /// Accent colors; nil means adaptive monochrome (template image).
        var cpuColor: NSColor?
        var gpuColor: NSColor?
        /// Compact mode hides the "CPU"/"GPU" captions.
        var showCaptions: Bool = true
    }

    // MARK: - Layout constants

    @MainActor
    private enum Layout {
        /// Full image height; menu bar buttons give ~22 pt, content sits
        /// comfortably at 17.
        static let height: CGFloat = 17
        /// Sparkline plot box.
        static let graphWidth: CGFloat = 36
        static let graphHeight: CGFloat = 14
        static let graphCornerRadius: CGFloat = 3.5
        /// Plot inset inside the box so the line never kisses the border.
        static let plotInset: CGFloat = 2
        /// Samples shown in the menu bar sparkline. Fewer than the full
        /// 60-sample history: at this width more points render as noise;
        /// ~28 reads as a trend.
        static let sparklineSamples = 28
        /// Per-core bar geometry.
        static let barWidth: CGFloat = 2.5
        static let barGap: CGFloat = 1
        static let barCornerRadius: CGFloat = 0.75
        /// Space between elements within a section / between sections.
        static let elementGap: CGFloat = 4
        static let sectionGap: CGFloat = 10
        /// Vertical offset of the plot from the bottom.
        static let graphBaseline: CGFloat = 1.5

        /// Two-row compact layout: CPU on top, GPU below. Keeping both
        /// rows inside the normal status-bar height trades vertical space
        /// for a much narrower item without dropping graphs or values.
        static let stackedHeight: CGFloat = 18
        static let stackedRowHeight: CGFloat = 9
        static let stackedRowGap: CGFloat = 0
        static let stackedGraphWidth: CGFloat = 27
        static let stackedGraphHeight: CGFloat = 7
        static let stackedLabelGap: CGFloat = 2
        static let stackedValueGap: CGFloat = 3

        static let captionFont = NSFont.systemFont(ofSize: 7, weight: .semibold)
        static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        static let stackedCaptionFont = NSFont.systemFont(ofSize: 6.5, weight: .bold)
        static let stackedValueFont = NSFont.monospacedDigitSystemFont(ofSize: 6.5, weight: .medium)
    }

    // MARK: - Public API

    /// Composes one frame. Returns nil for the `.text` style (the
    /// controller renders that as a plain title + SF Symbol instead).
    static func image(for content: Content, style: MenuBarStyle) -> NSImage? {
        guard style.showsGraph else { return nil }

        // Monochrome unless both accents are provided.
        let monochrome = content.cpuColor == nil && content.gpuColor == nil

        // Compact graph + text uses the menu bar's height instead of its
        // scarce width: CPU is the upper row and GPU the lower row.
        if style == .graphAndText,
           !content.showCaptions,
           (content.gpuText != nil || !content.gpuSeries.isEmpty) {
            return renderStackedGraphAndText(content: content, monochrome: monochrome)
        }

        var sections: [[Element]] = []

        var cpuSection: [Element] = content.showCaptions ? [.caption("CPU")] : []
        switch style {
        case .bars, .barsAndText:
            cpuSection.append(.bars(content.cpuPerCore, tint: content.cpuColor))
        default:
            cpuSection.append(.sparkline(
                content.cpuSeries, capacity: content.cpuSeriesCapacity, tint: content.cpuColor
            ))
        }
        if style.showsText, let cpuText = content.cpuText {
            cpuSection.append(.value(cpuText))
        }
        sections.append(cpuSection)

        // GPU section only when the machine reports GPU data at all.
        if content.gpuText != nil || !content.gpuSeries.isEmpty {
            var gpuSection: [Element] = content.showCaptions ? [.caption("GPU")] : []
            switch style {
            case .bars, .barsAndText:
                gpuSection.append(.bars([content.gpuValue ?? 0], tint: content.gpuColor))
            default:
                gpuSection.append(.sparkline(
                    content.gpuSeries, capacity: content.gpuSeriesCapacity, tint: content.gpuColor
                ))
            }
            if style.showsText, let gpuText = content.gpuText {
                gpuSection.append(.value(gpuText))
            }
            sections.append(gpuSection)
        }

        return render(sections: sections, monochrome: monochrome)
    }

    /// Renders two tiny but legible metric rows in one status item:
    /// `C [graph] 47%` above `G [graph] 82%`.
    private static func renderStackedGraphAndText(
        content: Content,
        monochrome: Bool
    ) -> NSImage {
        let labelWidth = max(
            attributed("C", font: Layout.stackedCaptionFont, color: .black).size().width,
            attributed("G", font: Layout.stackedCaptionFont, color: .black).size().width
        )
        let valueWidth = attributed(
            "100%", font: Layout.stackedValueFont, color: .black
        ).size().width
        let width = ceil(
            labelWidth + Layout.stackedLabelGap
                + Layout.stackedGraphWidth + Layout.stackedValueGap
                + valueWidth
        )
        let size = NSSize(width: width, height: Layout.stackedHeight)

        let image = NSImage(size: size, flipped: false) { _ in
            drawStackedRow(
                label: "C",
                value: content.cpuText ?? "--%",
                series: content.cpuSeries,
                capacity: content.cpuSeriesCapacity,
                tint: content.cpuColor,
                originY: Layout.stackedRowHeight + Layout.stackedRowGap,
                labelWidth: labelWidth,
                valueWidth: valueWidth,
                monochrome: monochrome
            )
            drawStackedRow(
                label: "G",
                value: content.gpuText ?? "--%",
                series: content.gpuSeries,
                capacity: content.gpuSeriesCapacity,
                tint: content.gpuColor,
                originY: 0,
                labelWidth: labelWidth,
                valueWidth: valueWidth,
                monochrome: monochrome
            )
            return true
        }
        image.isTemplate = monochrome
        image.accessibilityDescription = [
            "CPU \(content.cpuText ?? "unknown")",
            "GPU \(content.gpuText ?? "unknown")",
        ].joined(separator: ", ")
        return image
    }

    private static func drawStackedRow(
        label: String,
        value: String,
        series: [Double],
        capacity: Int,
        tint: NSColor?,
        originY: CGFloat,
        labelWidth: CGFloat,
        valueWidth: CGFloat,
        monochrome: Bool
    ) {
        let rowInk = ink(monochrome: monochrome)
        let labelString = attributed(
            label,
            font: Layout.stackedCaptionFont,
            color: rowInk.withAlphaComponent(monochrome ? 0.8 : 0.65)
        )
        labelString.draw(at: NSPoint(
            x: (labelWidth - labelString.size().width) / 2,
            y: originY + (Layout.stackedRowHeight - labelString.size().height) / 2
        ))

        let graphX = labelWidth + Layout.stackedLabelGap
        drawSparkline(
            series,
            capacity: capacity,
            color: tint ?? rowInk,
            in: NSRect(
                x: graphX,
                y: originY + (Layout.stackedRowHeight - Layout.stackedGraphHeight) / 2,
                width: Layout.stackedGraphWidth,
                height: Layout.stackedGraphHeight
            ),
            plotInset: 0.75,
            lineWidth: 0.8,
            cornerRadius: 2
        )

        let valueString = attributed(value, font: Layout.stackedValueFont, color: rowInk)
        let valueX = graphX + Layout.stackedGraphWidth + Layout.stackedValueGap
        valueString.draw(at: NSPoint(
            x: valueX + valueWidth - valueString.size().width,
            y: originY + (Layout.stackedRowHeight - valueString.size().height) / 2
        ))
    }

    // MARK: - Elements

    /// One drawable unit with an intrinsic width.
    @MainActor
    private enum Element {
        case caption(String)
        case value(String)
        case sparkline([Double], capacity: Int, tint: NSColor?)
        case bars([Double], tint: NSColor?)

        var width: CGFloat {
            switch self {
            case .caption(let text):
                return attributed(text, font: Layout.captionFont, color: .black).size().width
            case .value:
                // Fixed slot sized for the widest value so the item width
                // doesn't jitter as numbers change.
                return attributed("100%", font: Layout.valueFont, color: .black).size().width
            case .sparkline:
                return Layout.graphWidth
            case .bars(let values, _):
                let count = max(values.count, 1)
                return CGFloat(count) * Layout.barWidth + CGFloat(count - 1) * Layout.barGap
            }
        }
    }

    private static func attributed(
        _ text: String,
        font: NSFont,
        color: NSColor
    ) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: color,
        ])
    }

    /// Ink for text/tracks: plain black in template mode (AppKit recolors),
    /// dynamic label color in color mode (resolved at draw time).
    private static func ink(monochrome: Bool) -> NSColor {
        monochrome ? .black : .labelColor
    }

    // MARK: - Composition

    private static func render(sections: [[Element]], monochrome: Bool) -> NSImage {
        let sectionWidths = sections.map { section in
            section.map(\.width).reduce(0, +) + CGFloat(section.count - 1) * Layout.elementGap
        }
        let totalWidth = sectionWidths.reduce(0, +)
            + CGFloat(max(sections.count - 1, 0)) * Layout.sectionGap

        let size = NSSize(width: ceil(totalWidth), height: Layout.height)

        let image = NSImage(size: size, flipped: false) { _ in
            var x: CGFloat = 0
            for section in sections {
                for (index, element) in section.enumerated() {
                    draw(element, atX: x, monochrome: monochrome)
                    x += element.width
                    if index < section.count - 1 { x += Layout.elementGap }
                }
                x += Layout.sectionGap
            }
            return true
        }
        image.isTemplate = monochrome
        image.accessibilityDescription = "CPU and GPU usage"
        return image
    }

    private static func draw(_ element: Element, atX x: CGFloat, monochrome: Bool) {
        let ink = ink(monochrome: monochrome)

        switch element {
        case .caption(let text):
            let string = attributed(
                text, font: Layout.captionFont,
                color: ink.withAlphaComponent(monochrome ? 0.8 : 0.55)
            )
            let y = (Layout.height - string.size().height) / 2
            string.draw(at: NSPoint(x: x, y: y))

        case .value(let text):
            let string = attributed(text, font: Layout.valueFont, color: ink)
            let slotWidth = Element.value(text).width
            let y = (Layout.height - string.size().height) / 2
            // Right-align inside the fixed slot.
            string.draw(at: NSPoint(x: x + slotWidth - string.size().width, y: y))

        case .sparkline(let values, let capacity, let tint):
            drawSparkline(
                values,
                capacity: capacity,
                color: tint ?? ink,
                in: NSRect(x: x, y: Layout.graphBaseline,
                           width: Layout.graphWidth, height: Layout.graphHeight)
            )

        case .bars(let values, let tint):
            drawBars(values, color: tint ?? ink, atX: x)
        }
    }

    // MARK: - Plot primitives

    /// Boxed sparkline: faint rounded backdrop, gradient fill under a
    /// smoothed line, latest sample anchored to the right edge. The x-step
    /// derives from the sample budget, so a young history draws in from
    /// the right instead of stretching across the full width.
    private static func drawSparkline(
        _ values: [Double],
        capacity: Int,
        color: NSColor,
        in rect: NSRect,
        plotInset: CGFloat = Layout.plotInset,
        lineWidth: CGFloat = 1.2,
        cornerRadius: CGFloat = Layout.graphCornerRadius
    ) {
        // The box: keeps an idle/empty graph visibly a graph, and gives
        // the plot a crisp frame (iStat look).
        let box = NSBezierPath(
            roundedRect: rect,
            xRadius: cornerRadius,
            yRadius: cornerRadius
        )
        color.withAlphaComponent(0.12).setFill()
        box.fill()

        // Menu-bar-width budget of newest samples, lightly smoothed —
        // 60 raw samples at this width render as noise, not a trend.
        let window = smoothed(Array(values.suffix(Layout.sparklineSamples)))
        guard window.count >= 2 else { return }

        let plot = rect.insetBy(dx: plotInset, dy: plotInset)
        let sampleBudget = min(Layout.sparklineSamples, capacity)
        let step = plot.width / CGFloat(max(sampleBudget - 1, 1))
        let startX = plot.maxX - step * CGFloat(window.count - 1)

        func point(_ index: Int) -> NSPoint {
            NSPoint(
                x: startX + CGFloat(index) * step,
                y: plot.minY + CGFloat(window[index].clamped01) * plot.height
            )
        }

        let line = NSBezierPath()
        line.move(to: point(0))
        for index in 1..<window.count {
            line.line(to: point(index))
        }

        // Gradient fill under the curve (clipped to the box), line on top.
        if let fill = line.copy() as? NSBezierPath {
            fill.line(to: NSPoint(x: point(window.count - 1).x, y: rect.minY))
            fill.line(to: NSPoint(x: point(0).x, y: rect.minY))
            fill.close()

            NSGraphicsContext.current?.saveGraphicsState()
            box.addClip()
            NSGradient(
                starting: color.withAlphaComponent(0.38),
                ending: color.withAlphaComponent(0.04)
            )?.draw(in: fill, angle: -90)
            NSGraphicsContext.current?.restoreGraphicsState()
        }

        line.lineWidth = lineWidth
        line.lineJoinStyle = .round
        line.lineCapStyle = .round
        color.setStroke()
        line.stroke()
    }

    /// 3-point moving average: keeps the shape, drops single-beat jitter.
    private static func smoothed(_ values: [Double]) -> [Double] {
        guard values.count >= 3 else { return values }
        var result = values
        for index in 1..<(values.count - 1) {
            result[index] = (values[index - 1] + values[index] + values[index + 1]) / 3
        }
        return result
    }

    /// One rounded vertical bar per value (per CPU core, or one GPU bar).
    private static func drawBars(_ values: [Double], color: NSColor, atX x: CGFloat) {
        let plotHeight = Layout.graphHeight

        for (index, value) in values.enumerated() {
            let barX = x + CGFloat(index) * (Layout.barWidth + Layout.barGap)

            // Faint track so idle cores remain visible.
            let track = NSBezierPath(
                roundedRect: NSRect(x: barX, y: Layout.graphBaseline,
                                    width: Layout.barWidth, height: plotHeight),
                xRadius: Layout.barCornerRadius, yRadius: Layout.barCornerRadius
            )
            color.withAlphaComponent(0.14).setFill()
            track.fill()

            let barHeight = max(1.5, CGFloat(value.clamped01) * plotHeight)
            let bar = NSBezierPath(
                roundedRect: NSRect(x: barX, y: Layout.graphBaseline,
                                    width: Layout.barWidth, height: barHeight),
                xRadius: Layout.barCornerRadius, yRadius: Layout.barCornerRadius
            )
            color.setFill()
            bar.fill()
        }
    }
}

private extension Double {
    /// Clamped to `0...1` — belt-and-braces for driver-supplied values.
    var clamped01: Double { min(max(self, 0), 1) }
}

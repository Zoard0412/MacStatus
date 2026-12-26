import AppKit
import CoreText

/// Turns a snapshot + settings into the menu bar image.
struct BarCell: Hashable {
    enum Level: Hashable { case normal, warn, critical }
    struct Line: Hashable {
        var prefix: String?
        var value: String
        var template: String      // widest expected value → fixed width, no jitter
        var level: Level = .normal
    }
    var label: String
    var lines: [Line]
}

enum BarRenderer {
    /// Label strength: 5 steps from faint to strong (index 2 = the original look).
    private static let labelWeights: [NSFont.Weight] = [.regular, .medium, .semibold, .bold, .heavy]
    private static let labelGreyDark: [CGFloat] = [0.55, 0.68, 0.80, 0.90, 1.0]    // dark menu bar
    private static let labelGreyLight: [CGFloat] = [0.55, 0.45, 0.34, 0.18, 0.0]   // light menu bar
    static func strengthStep(_ strength: Double) -> Int { max(0, min(4, Int((strength * 4).rounded()))) }
    private static let smallValueFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .regular)

    private static var widthCache: [String: CGFloat] = [:]
    private static func width(_ s: String, _ font: NSFont) -> CGFloat {
        let key = "\(font.pointSize)|\(font.fontName)|\(s)"
        if let w = widthCache[key] { return w }
        let w = ceil((s as NSString).size(withAttributes: [.font: font]).width)
        if widthCache.count > 500 { widthCache.removeAll() }
        widthCache[key] = w
        return w
    }

    // MARK: Cell building

    static func cells(for s: Snapshot, settings st: Settings) -> [BarCell] {
        st.metrics.filter(\.enabled).compactMap { cell(for: $0, s, st) }
    }

    private static func level(_ v: Double?, warn: Double, crit: Double) -> BarCell.Level {
        guard let v else { return .normal }
        return v >= crit ? .critical : v >= warn ? .warn : .normal
    }

    private static func cell(for cfg: MetricConfig, _ s: Snapshot, _ st: Settings) -> BarCell? {
        let label = cfg.label.isEmpty ? cfg.kind.defaultLabel : cfg.shownLabel
        func one(_ v: String, _ t: String, _ l: BarCell.Level = .normal) -> BarCell {
            BarCell(label: label, lines: [.init(value: v, template: t, level: l)])
        }
        let uWarn = st.usageWarn, uCrit = min(100, st.usageWarn + (100 - st.usageWarn) / 2)
        let tWarn = st.tempWarn, tCrit = st.tempWarn + 10
        // Templates use the widest possible form (M is wider than K) so values never outgrow their slot.
        let rateT = st.networkBits ? "999Mb/s" : "999MB/s"

        switch cfg.kind {
        case .cpuUsage:
            return one(Fmt.percent(s.cpuUsage), "100%", level(s.cpuUsage, warn: uWarn, crit: uCrit))
        case .cpuTemp:
            let t = cfg.option == 1 ? s.cpuTempMax : s.cpuTempAvg
            return one(Fmt.tempShort(t, fahrenheit: st.fahrenheit), "188°", level(t, warn: tWarn, crit: tCrit))
        case .gpuUsage:
            return one(Fmt.percent(s.gpuUsage), "100%", level(s.gpuUsage, warn: uWarn, crit: uCrit))
        case .gpuTemp:
            return one(Fmt.tempShort(s.gpuTemp, fahrenheit: st.fahrenheit), "188°", level(s.gpuTemp, warn: tWarn, crit: tCrit))
        case .memory:
            let pl: BarCell.Level = (s.memPressureLevel ?? 1) >= 4 ? .critical : (s.memPressureLevel ?? 1) >= 2 ? .warn : .normal
            switch cfg.option {
            case 1: return one(Fmt.bytes(s.memUsed, binary: true, compact: true), "88,8GB", pl)
            case 2: return one(Fmt.percent(s.memPressure), "100%", pl)
            default: return one(Fmt.percent(s.memUsedPercent), "100%", pl)
            }
        case .network:
            let down = BarCell.Line(prefix: "↓", value: Fmt.rate(s.netIn, bits: st.networkBits, compact: true), template: rateT)
            let up = BarCell.Line(prefix: "↑", value: Fmt.rate(s.netOut, bits: st.networkBits, compact: true), template: rateT)
            let lines = cfg.option == 1 ? [down] : cfg.option == 2 ? [up] : [up, down]
            return BarCell(label: label, lines: lines)
        case .diskUsage:
            let lvl = level(s.diskUsedPercent, warn: 90, crit: 95)
            return cfg.option == 1 ? one(Fmt.bytes(s.diskFree, compact: true), "88,8GB", lvl) : one(Fmt.percent(s.diskUsedPercent), "100%", lvl)
        case .diskIO:
            if cfg.option == 1 {
                let sum = (s.diskRead ?? 0) + (s.diskWrite ?? 0)
                return one(Fmt.rate(s.diskRead == nil ? nil : sum, bits: false, compact: true), "999MB/s")
            }
            return BarCell(label: label, lines: [
                .init(prefix: "R", value: Fmt.rate(s.diskRead, bits: false, compact: true), template: "999MB/s"),
                .init(prefix: "W", value: Fmt.rate(s.diskWrite, bits: false, compact: true), template: "999MB/s"),
            ])
        case .battery:
            guard let b = s.battery else { return nil }  // desktop Mac: nothing to show
            let pctLevel: BarCell.Level = b.state == .discharging ? (b.percent <= 10 ? .critical : b.percent <= 20 ? .warn : .normal) : .normal
            let pct = BarCell.Line(value: "\(b.percent)%", template: "100%", level: pctLevel)
            let time: String
            switch b.state {
            case .discharging: time = Fmt.duration(minutes: b.minutesRemaining)
            case .charging: time = "⚡︎" + Fmt.duration(minutes: b.minutesRemaining)
            case .charged, .acNotCharging: time = "AC"
            }
            // Reserve room for the ⚡ only while charging (keeps the cell narrow otherwise).
            let tLine = BarCell.Line(value: time, template: b.state == .charging ? "⚡︎88:88" : "88:88")
            switch cfg.option {
            case 1: return BarCell(label: label, lines: [tLine])
            case 2: return BarCell(label: label, lines: [pct])
            default: return BarCell(label: label, lines: [pct, tLine])
            }
        }
    }

    // MARK: Drawing

    /// Resolved colours for one drawing pass (depends on the menu bar's light/dark appearance).
    struct Ink {
        var color: NSColor
        var halo: NSColor?
        var style: ContrastStyle
    }

    private struct Palette {
        let primary: NSColor
        let secondary: NSColor
        let warn: NSColor
        let critical: NSColor
        let style: ContrastStyle
        let template: Bool

        init(appearance: NSAppearance, style: ContrastStyle, template: Bool, labelStep: Int) {
            self.style = style
            self.template = template
            if template {
                // Template image: only alpha matters, macOS tints it.
                primary = .black
                secondary = .black.withAlphaComponent([0.4, 0.5, 0.6, 0.8, 1.0][labelStep])
                warn = .black; critical = .black
                return
            }
            let dark = BarRenderer.isDark(appearance)
            primary = dark ? .white : .black
            // Opaque greys (not alpha) so the halo can't show through the letters.
            secondary = NSColor(white: dark ? BarRenderer.labelGreyDark[labelStep] : BarRenderer.labelGreyLight[labelStep], alpha: 1)
            var w = NSColor.systemOrange, c = NSColor.systemRed
            appearance.performAsCurrentDrawingAppearance {
                w = NSColor.systemOrange.usingColorSpace(.sRGB) ?? w
                c = NSColor.systemRed.usingColorSpace(.sRGB) ?? c
            }
            warn = w; critical = c
        }

        func ink(_ color: NSColor) -> Ink {
            guard !template, style != .off else { return Ink(color: color, halo: nil, style: .off) }
            // Opposite lightness; mid-tones (≥ 45 % L*) get the dark halo as they read better that way.
            let halo = BarRenderer.lightness(color) >= 0.45
                ? NSColor(white: 0, alpha: style == .outline ? 0.85 : 0.9)
                : NSColor(white: 1, alpha: style == .outline ? 0.85 : 0.9)
            return Ink(color: color, halo: halo, style: style)
        }
    }

    /// Drawing phase for the shared-layer shadow (drawing happens on the main thread only).
    private enum Phase { case direct, halo(NSColor), fill }
    private static var phase: Phase = .direct

    private static func sameColor(_ a: NSColor, _ b: NSColor) -> Bool {
        guard let x = a.usingColorSpace(.sRGB), let y = b.usingColorSpace(.sRGB) else { return a == b }
        return abs(x.redComponent - y.redComponent) < 0.01 && abs(x.greenComponent - y.greenComponent) < 0.01 &&
            abs(x.blueComponent - y.blueComponent) < 0.01 && abs(x.alphaComponent - y.alphaComponent) < 0.01
    }

    /// In the halo phase only glyphs whose halo matches the current layer are drawn; returns false to skip.
    private static func shouldDraw(_ ink: Ink) -> Bool {
        if case .halo(let h) = phase {
            guard let mine = ink.halo else { return false }
            return sameColor(mine, h)
        }
        return true
    }

    /// Translucent menu bars report "vibrant" appearances, so match those too.
    static func isDark(_ appearance: NSAppearance) -> Bool {
        let match = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
        return match == .darkAqua || match == .vibrantDark
    }

    /// Perceptual lightness (CIE L*, 0…1) of a colour.
    static func lightness(_ c: NSColor) -> CGFloat {
        guard let s = c.usingColorSpace(.sRGB) else { return 0.5 }
        func lin(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let y = 0.2126 * lin(s.redComponent) + 0.7152 * lin(s.greenComponent) + 0.0722 * lin(s.blueComponent)
        let l = y > 0.008856 ? 116 * pow(y, 1.0 / 3) - 16 : 903.3 * y
        return l / 100
    }

    /// Draws all cells into a bitmap image. With contrast off and no warning colours the image is a
    /// template, so macOS tints it itself. Otherwise colours (and the halo) are chosen for `appearance`.
    static func image(cells: [BarCell], layout: BarLayout, colors: Bool, labelStrength: Double = 0.5,
                      contrast: ContrastStyle, height: CGFloat, appearance: NSAppearance, scale: CGFloat) -> NSImage {
        let hasWarning = colors && cells.contains { $0.lines.contains { $0.level != .normal } }
        let template = contrast == .off && !hasWarning
        let step = strengthStep(labelStrength)
        let smallLabel = NSFont.systemFont(ofSize: 9.5, weight: labelWeights[step])
        let oneLineLabel = NSFont.systemFont(ofSize: 10.5, weight: labelWeights[step])

        let spacing: CGFloat = layout == .twoLine ? 5 : 9
        let pad: CGFloat = contrast == .off ? 1 : 1.5   // room for the halo at the outer edges
        // Two-line layout: place both lines by baseline so the text block is vertically centred and
        // can use larger fonts than a naive half-height split would allow.
        let lineGap: CGFloat = 2.5
        func baselines(top: NSFont, bottom: NSFont, gap: CGFloat = lineGap) -> (top: CGFloat, bottom: CGFloat) {
            let block = bottom.capHeight + gap + top.capHeight
            let b = ((height - block) / 2).rounded(.down) + 0.5
            return (b + bottom.capHeight + gap, b)
        }
        var draws: [(CGFloat, (CGFloat, Palette) -> Void)] = []   // (width, draw at x)

        func valueInk(_ p: Palette, _ l: BarCell.Level) -> Ink {
            guard colors else { return p.ink(p.primary) }
            switch l {
            case .normal: return p.ink(p.primary)
            case .warn: return p.ink(p.warn)
            case .critical: return p.ink(p.critical)
            }
        }

        for cell in cells {
            if layout == .twoLine {
                if cell.lines.count == 1, let line = cell.lines.first {
                    let text = (line.prefix.map { $0 + " " } ?? "") + line.value
                    let tmpl = (line.prefix.map { $0 + " " } ?? "") + line.template
                    // Safety net: never narrower than the actual value, so nothing can be clipped.
                    let w = max(width(cell.label, smallLabel), width(tmpl, smallValueFont), width(text, smallValueFont))
                    let bl = baselines(top: smallLabel, bottom: smallValueFont)
                    draws.append((w, { x, p in
                        drawCentered(cell.label, smallLabel, p.ink(p.secondary), x: x, w: w, baseline: bl.top)
                        drawCentered(text, smallValueFont, valueInk(p, line.level), x: x, w: w, baseline: bl.bottom)
                    }))
                } else {
                    // Two value lines (network up/down, disk R/W, battery %/time): prefix left, value right.
                    let pw = cell.lines.compactMap { $0.prefix }.map { width($0, smallLabel) }.max() ?? 0
                    let vw = cell.lines.map { max(width($0.template, smallValueFont), width($0.value, smallValueFont)) }.max() ?? 0
                    let w = pw + (pw > 0 ? 2 : 0) + vw
                    let bl = baselines(top: smallValueFont, bottom: smallValueFont, gap: 4)
                    draws.append((w, { x, p in
                        for (i, line) in cell.lines.prefix(2).enumerated() {
                            let y = i == 0 ? bl.top : bl.bottom
                            if let pre = line.prefix { draw(pre, smallLabel, p.ink(p.secondary), x: x, baseline: y) }
                            let vwid = width(line.value, smallValueFont)
                            if pw > 0 { draw(line.value, smallValueFont, valueInk(p, line.level), x: x + w - vwid, baseline: y) }
                            else { drawCentered(line.value, smallValueFont, valueInk(p, line.level), x: x, w: w, baseline: y) }
                        }
                    }))
                }
            } else {
                // One line: label value [prefix value]
                var w: CGFloat = 0
                let labelW = width(cell.label, oneLineLabel)
                w += labelW + 4
                var parts: [(String?, BarCell.Line, CGFloat)] = []
                for line in cell.lines {
                    let pw = line.prefix.map { width($0, oneLineLabel) + 1 } ?? 0
                    let vw = max(width(line.template, valueFont), width(line.value, valueFont))
                    parts.append((line.prefix, line, pw + vw))
                    w += pw + vw
                }
                w += CGFloat(max(0, parts.count - 1)) * 5
                let total = w
                draws.append((total, { x, p in
                    var cx = x
                    let lh = oneLineLabel.ascender - oneLineLabel.descender
                    draw(cell.label, oneLineLabel, p.ink(p.secondary), x: cx, y: (height - lh) / 2 + 0.5)
                    cx += labelW + 4
                    let vh = valueFont.ascender - valueFont.descender
                    for (prefix, line, pwid) in parts {
                        let vy = (height - vh) / 2
                        if let pre = prefix {
                            draw(pre, oneLineLabel, p.ink(p.secondary), x: cx, y: vy + 1)
                        }
                        // Left-aligned; the cell keeps its fixed width so neighbours never shift.
                        let pw = prefix.map { width($0, oneLineLabel) + 1 } ?? 0
                        draw(line.value, valueFont, valueInk(p, line.level), x: cx + pw, y: vy)
                        cx += pwid + 5
                    }
                }))
            }
        }

        let totalW = max(1, draws.reduce(0) { $0 + $1.0 } + spacing * CGFloat(max(0, draws.count - 1)) + pad * 2)
        let size = NSSize(width: ceil(totalW), height: height)
        let dark = isDark(appearance)

        // Each cell is rendered into its own small bitmap and reused while its content is unchanged
        // (temperature, RAM, disk, battery rarely change), so a refresh only redraws what changed.
        let margin: CGFloat = template || contrast == .off ? 0 : 3   // room for the halo around a cell
        var nextCache: [CellKey: NSBitmapImageRep] = [:]
        var placed: [(NSBitmapImageRep, NSRect)] = []
        var x = pad
        for (i, (w, d)) in draws.enumerated() {
            let key = CellKey(cell: cells[i], layout: layout, colors: colors, contrast: contrast, labelStep: step,
                              height: height, dark: dark, scale: scale, template: template)
            let rep = cellCache[key] ?? renderBitmap(size: NSSize(width: ceil(w + margin * 2), height: height),
                                                     appearance: appearance, scale: scale) {
                paint(Palette(appearance: appearance, style: contrast, template: template, labelStep: step), contrast: contrast,
                      template: template) { p in d(margin, p) }
            }
            if let rep {
                nextCache[key] = rep
                placed.append((rep, NSRect(x: x - margin, y: 0, width: rep.size.width, height: height)))
            }
            x += w + spacing
        }
        cellCache = nextCache   // keeps only the cells of the current frame → bounded memory

        guard let rep = renderBitmap(size: size, appearance: appearance, scale: scale, body: {
            for (r, rect) in placed {
                r.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
            }
        }) else { return NSImage(size: size) }

        let img = NSImage(size: size)
        img.addRepresentation(rep)
        img.isTemplate = template
        return img
    }

    private struct CellKey: Hashable {
        var cell: BarCell
        var layout: BarLayout
        var colors: Bool
        var contrast: ContrastStyle
        var labelStep: Int
        var height: CGFloat
        var dark: Bool
        var scale: CGFloat
        var template: Bool
    }
    private static var cellCache: [CellKey: NSBitmapImageRep] = [:]

    /// Offscreen bitmap at `scale` pixels per point, drawn with `appearance` as the current appearance.
    private static func renderBitmap(size: NSSize, appearance: NSAppearance, scale: CGFloat, body: () -> Void) -> NSBitmapImageRep? {
        let s = max(1, scale)
        guard size.width > 0, size.height > 0,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(size.width * s)), pixelsHigh: Int(ceil(size.height * s)),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        // Point size must be set before the context is created, so drawing happens in points.
        rep.size = size
        guard let gctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = gctx
        appearance.performAsCurrentDrawingAppearance { body() }
        gctx.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    /// Runs `draw` with the halo passes needed for the contrast style.
    private static func paint(_ palette: Palette, contrast: ContrastStyle, template: Bool, _ draw: (Palette) -> Void) {
        guard contrast == .shadow, !template else {
            phase = .direct
            draw(palette)
            return
        }
        // One blurred layer per halo colour instead of a blur per string: same look, far less work.
        var halos: [NSColor] = []
        for c in [palette.primary, palette.secondary, palette.warn, palette.critical] {
            if let h = palette.ink(c).halo, !halos.contains(where: { sameColor($0, h) }) { halos.append(h) }
        }
        for h in halos {
            for _ in 0..<3 {   // three passes give a solid, still soft glow
                NSGraphicsContext.saveGraphicsState()
                let sh = NSShadow()
                sh.shadowColor = h
                sh.shadowBlurRadius = 1.6
                sh.shadowOffset = .zero
                sh.set()
                NSGraphicsContext.current?.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
                phase = .halo(h)
                draw(palette)
                NSGraphicsContext.current?.cgContext.endTransparencyLayer()
                NSGraphicsContext.restoreGraphicsState()
            }
        }
        phase = .fill
        draw(palette)
        phase = .direct
    }

    private static func draw(_ s: String, _ font: NSFont, _ ink: Ink, x: CGFloat, y: CGFloat) {
        guard shouldDraw(ink) else { return }
        let str = s as NSString
        let pt = NSPoint(x: x, y: y)
        if case .direct = phase, ink.style == .outline, let halo = ink.halo,
           let ctx = NSGraphicsContext.current?.cgContext {
            // Contour behind the glyphs, built with CoreText so corners can be rounded
            // (AppKit's stroke attribute uses miter joins, which spike on 4/7/2 at small sizes).
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font]))
            ctx.saveGState()
            ctx.textMatrix = .identity
            ctx.textPosition = CGPoint(x: x, y: y - font.descender)
            ctx.setTextDrawingMode(.stroke)
            ctx.setLineJoin(.round)
            ctx.setLineCap(.round)
            ctx.setLineWidth(max(1.6, font.pointSize * 0.2))
            ctx.setStrokeColor(halo.cgColor)
            CTLineDraw(line, ctx)
            ctx.restoreGState()
        }
        str.draw(at: pt, withAttributes: [.font: font, .foregroundColor: ink.color])
    }

    private static func drawCentered(_ s: String, _ font: NSFont, _ ink: Ink, x: CGFloat, w: CGFloat, y: CGFloat) {
        draw(s, font, ink, x: x + (w - width(s, font)) / 2, y: y)
    }

    /// Draws with the text baseline at `baseline` (NSString's draw(at:) origin sits at the descender line).
    private static func draw(_ s: String, _ font: NSFont, _ ink: Ink, x: CGFloat, baseline: CGFloat) {
        draw(s, font, ink, x: x, y: baseline + font.descender)
    }

    private static func drawCentered(_ s: String, _ font: NSFont, _ ink: Ink, x: CGFloat, w: CGFloat, baseline: CGFloat) {
        draw(s, font, ink, x: x + (w - width(s, font)) / 2, baseline: baseline)
    }
}

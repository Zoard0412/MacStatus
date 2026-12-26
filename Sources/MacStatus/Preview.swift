import AppKit
import CoreImage
import SwiftUI

/// Diagnostics: `MacStatus --render-preview <dir>` writes PNG previews of the menu bar readout
/// (light & dark, both layouts) and the settings window, then exits.
enum PreviewRenderer {
    static func run(dir: String) {
        let s = sampleSnapshot()
        let st = Settings.shared
        let bgPath = CommandLine.arguments.firstIndex(of: "--bg").flatMap { i in
            i + 1 < CommandLine.arguments.count ? CommandLine.arguments[i + 1] : nil
        }
        let wallpaper = bgPath.flatMap { NSImage(contentsOfFile: $0) }.map { blurred($0) }
        var warnSnap = s
        warnSnap.cpuTempAvg = 92; warnSnap.cpuUsage = 97
        for style in ContrastStyle.allCases {
            var rows: [NSImage] = []
            for layout in BarLayout.allCases {
                for snap in [s, warnSnap] {
                    let cells = BarRenderer.cells(for: snap, settings: st)
                    for bg in Background.allCases where bg != .wallpaper || wallpaper != nil {
                        let strength = CommandLine.arguments.firstIndex(of: "--strength").flatMap { i in
                            i + 1 < CommandLine.arguments.count ? Double(CommandLine.arguments[i + 1]) : nil } ?? st.labelStrength
                        let img = BarRenderer.image(cells: cells, layout: layout, colors: true, labelStrength: strength,
                                                    contrast: style, height: NSStatusBar.system.thickness,
                                                    appearance: NSAppearance(named: bg == .greyLight ? .aqua : .darkAqua)!, scale: 2)
                        if snap == s && style == .shadow && bg == .greyDark { print("\(layout.rawValue) width: \(img.size.width) pt") }
                        let c = composite(img, bg: bg, wallpaper: wallpaper)
                        rows.append(c)
                        if layout == .twoLine && snap == s { write(c, to: "\(dir)/\(style.rawValue)-\(bg).png") }
                    }
                }
            }
            write(stack(rows), to: "\(dir)/contrast-\(style.rawValue).png")
        }
        // Settings window
        let host = NSHostingView(rootView: SettingsView(settings: st))
        host.frame = NSRect(x: 0, y: 0, width: 560, height: 1300)
        host.appearance = NSAppearance(named: .aqua)
        host.layoutSubtreeIfNeeded()
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/settings.png"))
        }
        // Dropdown content
        var full = s
        full.fillWidestDetails()
        let secs = StatusBarController.sections(full, settings: st)
        let box = NSView(frame: NSRect(x: 0, y: 0, width: InfoRowView.width, height: CGFloat(secs.reduce(0) { $0 + $1.rows.count + 1 }) * 20))
        box.appearance = NSAppearance(named: .aqua)
        var y = box.frame.height
        for sec in secs {
            y -= 20
            let title = NSTextField(labelWithString: sec.title)
            title.font = .boldSystemFont(ofSize: 11)
            title.frame = NSRect(x: 12, y: y, width: InfoRowView.width - 24, height: 16)
            box.addSubview(title)
            for r in sec.rows {
                y -= 20
                let v = InfoRowView(label: r.0, value: r.1)
                v.frame.origin.y = y
                box.addSubview(v)
            }
        }
        box.layoutSubtreeIfNeeded()
        if let rep = box.bitmapImageRepForCachingDisplay(in: box.bounds) {
            box.cacheDisplay(in: box.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/menu.png"))
        }
    }

    enum Background: CaseIterable { case greyDark, greyLight, stripes, wallpaper }

    private static func composite(_ img: NSImage, bg: Background, wallpaper: NSImage?) -> NSImage {
        let scale: CGFloat = 3
        let size = NSSize(width: (img.size.width + 20) * scale, height: (img.size.height + 4) * scale)
        let dark = bg != .greyLight
        let out = NSImage(size: size)
        out.lockFocus()
        let full = NSRect(origin: .zero, size: size)
        switch bg {
        case .greyDark, .greyLight:
            NSColor(white: 0.5, alpha: 1).setFill(); full.fill()
        case .stripes:
            var x: CGFloat = 0, on = false
            while x < size.width {
                (on ? NSColor.white : NSColor(white: 0.1, alpha: 1)).setFill()
                NSRect(x: x, y: 0, width: 7 * scale, height: size.height).fill()
                x += 7 * scale; on.toggle()
            }
        case .wallpaper:
            wallpaper?.draw(in: full, from: .zero, operation: .copy, fraction: 1)
        }
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        appearance.performAsCurrentDrawingAppearance {
            let r = NSRect(x: 10 * scale, y: 2 * scale, width: img.size.width * scale, height: img.size.height * scale)
            if img.isTemplate {
                // Simulate the system tinting a template image.
                let tinted = NSImage(size: img.size, flipped: false) { rect in
                    img.draw(in: rect)
                    (dark ? NSColor.white : NSColor.black).set()
                    rect.fill(using: .sourceAtop)
                    return true
                }
                tinted.draw(in: r)
            } else {
                img.draw(in: r)
            }
        }
        out.unlockFocus()
        return out
    }

    private static func stack(_ images: [NSImage]) -> NSImage {
        let w = images.map(\.size.width).max() ?? 1
        let h = images.reduce(0) { $0 + $1.size.height + 6 }
        let out = NSImage(size: NSSize(width: w, height: h))
        out.lockFocus()
        NSColor.white.setFill(); NSRect(x: 0, y: 0, width: w, height: h).fill()
        var y = h
        for img in images {
            y -= img.size.height + 6
            img.draw(at: NSPoint(x: 0, y: y), from: .zero, operation: .copy, fraction: 1)
        }
        out.unlockFocus()
        return out
    }

    /// Heavily blurred copy of a screenshot: keeps the wallpaper's colours but hides any text on it.
    private static func blurred(_ img: NSImage) -> NSImage {
        guard let tiff = img.tiffRepresentation, let ci = CIImage(data: tiff),
              let f = CIFilter(name: "CIGaussianBlur") else { return img }
        f.setValue(ci.clampedToExtent(), forKey: kCIInputImageKey)
        f.setValue(10, forKey: kCIInputRadiusKey)
        guard let outCI = f.outputImage?.cropped(to: ci.extent) else { return img }
        let rep = NSCIImageRep(ciImage: outCI)
        let out = NSImage(size: rep.size)
        out.addRepresentation(rep)
        return out
    }

    private static func write(_ img: NSImage, to path: String) {
        guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }

    private static func sampleSnapshot() -> Snapshot {
        var s = Snapshot()
        s.cpuUsage = 14; s.cpuTempAvg = 53; s.cpuTempMax = 57; s.gpuUsage = 29; s.gpuTemp = 52
        s.memTotal = 8 << 30; s.memUsed = UInt64(5.8 * Double(1 << 30)); s.memPressure = 55; s.memPressureLevel = 1
        s.netIn = 1_250_000; s.netOut = 34_000
        s.diskTotal = 245_000_000_000; s.diskFree = 76_500_000_000; s.diskRead = 15_000_000; s.diskWrite = 0
        s.battery = BatteryInfo(percent: 60, state: .discharging, minutesRemaining: 172)
        return s
    }
}

import AppKit
import CoreGraphics
import Foundation

struct IconSpec {
    let filename: String
    let pixelSize: Int
}

let specs: [IconSpec] = [
    IconSpec(filename: "icon_16x16.png", pixelSize: 16),
    IconSpec(filename: "icon_16x16@2x.png", pixelSize: 32),
    IconSpec(filename: "icon_32x32.png", pixelSize: 32),
    IconSpec(filename: "icon_32x32@2x.png", pixelSize: 64),
    IconSpec(filename: "icon_128x128.png", pixelSize: 128),
    IconSpec(filename: "icon_128x128@2x.png", pixelSize: 256),
    IconSpec(filename: "icon_256x256.png", pixelSize: 256),
    IconSpec(filename: "icon_256x256@2x.png", pixelSize: 512),
    IconSpec(filename: "icon_512x512.png", pixelSize: 512),
    IconSpec(filename: "icon_512x512@2x.png", pixelSize: 1024),
]

let outputDir = CommandLine.arguments.dropFirst().first ?? "MacHide/Assets.xcassets/AppIcon.appiconset"
let fm = FileManager.default
try fm.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let ctx = NSGraphicsContext.current?.cgContext else { return nil }

    // Outer macOS squircle padding
    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let corner = rect.width * 0.225
    let path = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)

    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()

    // Deep dark slate-indigo gradient
    let colors = [
        CGColor(red: 0.07, green: 0.09, blue: 0.16, alpha: 1.0),
        CGColor(red: 0.11, green: 0.15, blue: 0.28, alpha: 1.0),
        CGColor(red: 0.06, green: 0.08, blue: 0.14, alpha: 1.0)
    ] as CFArray
    let space = CGColorSpaceCreateDeviceRGB()
    if let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0.0, 0.5, 1.0]) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
    }

    // Subtle radial glow
    let glowColors = [
        CGColor(red: 0.24, green: 0.62, blue: 0.98, alpha: 0.35),
        CGColor(red: 0.24, green: 0.62, blue: 0.98, alpha: 0.0)
    ] as CFArray
    if let glow = CGGradient(colorsSpace: space, colors: glowColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: s * 0.5, y: s * 0.55),
            startRadius: 0,
            endCenter: CGPoint(x: s * 0.5, y: s * 0.55),
            endRadius: s * 0.45,
            options: []
        )
    }
    ctx.restoreGState()

    // Crisp border
    ctx.addPath(path)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
    ctx.setLineWidth(max(1.0, s * 0.014))
    ctx.strokePath()

    // Draw folder + eye.slash SF Symbol in center
    if let symbol = NSImage(systemSymbolName: "eye.slash.fill", accessibilityDescription: nil) {
        let config = NSImage.SymbolConfiguration(pointSize: s * 0.38, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [
                NSColor(calibratedRed: 0.42, green: 0.78, blue: 1.0, alpha: 1.0),
                NSColor(calibratedRed: 0.95, green: 0.65, blue: 0.25, alpha: 1.0)
            ]))
        let configured = symbol.withSymbolConfiguration(config) ?? symbol
        let symSize = configured.size
        let drawRect = CGRect(
            x: (s - symSize.width) / 2.0,
            y: (s - symSize.height) / 2.0,
            width: symSize.width,
            height: symSize.height
        )
        configured.draw(in: drawRect)
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for spec in specs {
    if let data = renderIcon(size: spec.pixelSize) {
        let dest = URL(fileURLWithPath: outputDir).appendingPathComponent(spec.filename)
        try data.write(to: dest)
    }
}
print("Generated \(specs.count) icon PNGs in \(outputDir)")

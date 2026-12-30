import Foundation
import AppKit

let outDir = CommandLine.arguments[1]
let fm = FileManager.default
try? fm.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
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
    )!
    rep.size = NSSize(width: s, height: s)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // Background macOS squircle
    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let corner = rect.width * 0.225
    let bgPath = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
    ctx.addPath(bgPath)
    ctx.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        CGColor(red: 0.07, green: 0.11, blue: 0.20, alpha: 1.0),
        CGColor(red: 0.13, green: 0.19, blue: 0.34, alpha: 1.0)
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: s, y: s), options: [])
    }

    // Subtle radial thermal glow
    let glowColors = [
        CGColor(red: 1.0, green: 0.42, blue: 0.18, alpha: 0.35),
        CGColor(red: 0.0, green: 0.78, blue: 0.95, alpha: 0.0)
    ] as CFArray
    if let radial = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            radial,
            startCenter: CGPoint(x: s * 0.5, y: s * 0.34),
            startRadius: 0,
            endCenter: CGPoint(x: s * 0.5, y: s * 0.34),
            endRadius: s * 0.44,
            options: []
        )
    }

    // Outer thermometer shell
    let stemW = s * 0.14
    let stemH = s * 0.42
    let bulbR = s * 0.155
    let centerX = s * 0.5
    let bulbY = s * 0.33

    let stemRect = CGRect(x: centerX - stemW / 2, y: bulbY, width: stemW, height: stemH)
    let stemPath = CGPath(roundedRect: stemRect, cornerWidth: stemW / 2, cornerHeight: stemW / 2, transform: nil)

    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.16))
    ctx.addPath(stemPath)
    ctx.fillPath()
    ctx.addEllipse(in: CGRect(x: centerX - bulbR, y: bulbY - bulbR, width: bulbR * 2, height: bulbR * 2))
    ctx.fillPath()

    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.85))
    ctx.setLineWidth(max(1.5, s * 0.025))
    ctx.addPath(stemPath)
    ctx.strokePath()
    ctx.addEllipse(in: CGRect(x: centerX - bulbR, y: bulbY - bulbR, width: bulbR * 2, height: bulbR * 2))
    ctx.strokePath()

    // Mercury fill gradient (cyan -> orange -> red)
    let innerW = stemW * 0.52
    let innerH = stemH * 0.72
    let innerBulbR = bulbR * 0.68

    ctx.saveGState()
    let fillPath = CGMutablePath()
    fillPath.addRoundedRect(in: CGRect(x: centerX - innerW / 2, y: bulbY, width: innerW, height: innerH), cornerWidth: innerW / 2, cornerHeight: innerW / 2)
    fillPath.addEllipse(in: CGRect(x: centerX - innerBulbR, y: bulbY - innerBulbR, width: innerBulbR * 2, height: innerBulbR * 2))
    ctx.addPath(fillPath)
    ctx.clip()

    let mercuryColors = [
        CGColor(red: 1.0, green: 0.25, blue: 0.22, alpha: 1.0),
        CGColor(red: 1.0, green: 0.62, blue: 0.15, alpha: 1.0),
        CGColor(red: 0.15, green: 0.86, blue: 0.98, alpha: 1.0)
    ] as CFArray
    if let mGrad = CGGradient(colorsSpace: colorSpace, colors: mercuryColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            mGrad,
            start: CGPoint(x: centerX, y: bulbY - innerBulbR),
            end: CGPoint(x: centerX, y: bulbY + innerH),
            options: []
        )
    }
    ctx.restoreGState()

    // Tick marks on the right
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.65))
    ctx.setLineWidth(max(1.0, s * 0.018))
    ctx.setLineCap(.round)
    for i in 0..<3 {
        let y = bulbY + stemH * (0.35 + CGFloat(i) * 0.22)
        let x1 = centerX + stemW / 2 + s * 0.04
        let x2 = x1 + s * (i == 1 ? 0.08 : 0.055)
        ctx.move(to: CGPoint(x: x1, y: y))
        ctx.addLine(to: CGPoint(x: x2, y: y))
    }
    ctx.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    let data = renderIcon(size: px)
    try data.write(to: URL(fileURLWithPath: "\(outDir)/\(filename)"))
}
print("Generated iconset in \(outDir)")

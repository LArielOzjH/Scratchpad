#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// MARK: - Scratchpad Final Icon ("Capsule Tonal Step · Swiss Cobalt TODO")
// Option 5 crisp bone-paper white (#FDFDFC -> #F0F2F0) + 3 sleek receding midnight-slate capsules
// echoing the circular bullet geometry + luminous Swiss Cobalt (#2E63F1 -> #1E49CD) TODO line (`• —`).

let cs = CGColorSpaceCreateDeviceRGB()

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(colorSpace: cs, components: [r, g, b, a])!
}

func fillGradShape(in ctx: CGContext, path: CGPath, bounds: CGRect, top: CGColor, bot: CGColor, shadowAlpha: CGFloat) {
    if shadowAlpha > 0 {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 8, color: rgba(0, 0, 0, shadowAlpha))
        ctx.addPath(path)
        ctx.setFillColor(top)
        ctx.fillPath()
        ctx.restoreGState()
    }

    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    if let g = CGGradient(colorsSpace: cs, colors: [top, bot] as CFArray, locations: [0, 1]) {
        ctx.drawLinearGradient(g, start: CGPoint(x: bounds.midX, y: bounds.maxY), end: CGPoint(x: bounds.midX, y: bounds.minY), options: [])
    }
    ctx.restoreGState()
}

// MARK: - App Icon (1024×1024 Apple HIG macOS Squircle)

func drawAppIcon(in ctx: CGContext, size: CGFloat) {
    let s = size / 1024.0
    ctx.saveGState()
    ctx.scaleBy(x: s, y: s)
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let iconRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let outerPath = CGPath(roundedRect: iconRect, cornerWidth: 186, cornerHeight: 186, transform: nil)

    // Option 5 crisp bone-paper white background (#FDFDFC -> #F0F2F0)
    let bgTop = rgba(0.992, 0.994, 0.990)
    let bgBot = rgba(0.942, 0.948, 0.940)

    // Clean macOS HIG dock shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -15), blur: 26, color: rgba(0, 0, 0, 0.20))
    ctx.addPath(outerPath)
    ctx.setFillColor(bgTop)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(outerPath)
    ctx.clip()

    if let bgGrad = CGGradient(colorsSpace: cs, colors: [bgTop, bgBot] as CFArray, locations: [0, 1]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: 512, y: iconRect.maxY),
            end: CGPoint(x: 512, y: iconRect.minY),
            options: []
        )
    }

    // Subtle natural upper-left daylight paper lift
    if let lift = CGGradient(colorsSpace: cs, colors: [rgba(1, 1, 1, 0.45), rgba(1, 1, 1, 0.0)] as CFArray, locations: [0, 1]) {
        ctx.drawRadialGradient(
            lift,
            startCenter: CGPoint(x: 320, y: 800),
            startRadius: 0,
            endCenter: CGPoint(x: 320, y: 800),
            endRadius: 560,
            options: [.drawsAfterEndLocation]
        )
    }

    ctx.saveGState()
    ctx.translateBy(x: 514, y: 514)
    ctx.scaleBy(x: 1.20, y: 1.20)
    ctx.rotate(by: -45.0 * .pi / 180.0)

    // 3 sleek receding midnight-slate full capsules (L2 / depth cadence)
    let capH: CGFloat = 42
    let capR: CGFloat = capH / 2
    let neutralSpecs: [(y: CGFloat, x: CGFloat, w: CGFloat, top: CGColor, bot: CGColor, sh: CGFloat)] = [
        ( 154, -195, 315, rgba(0.560, 0.592, 0.655), rgba(0.478, 0.510, 0.572), 0.06),
        (  52, -135, 355, rgba(0.275, 0.305, 0.365), rgba(0.215, 0.242, 0.298), 0.09),
        ( -50, -220, 355, rgba(0.115, 0.138, 0.185), rgba(0.075, 0.094, 0.134), 0.12)
    ]
    for spec in neutralSpecs {
        let rect = CGRect(x: spec.x, y: spec.y - capH / 2, width: spec.w, height: capH)
        let path = CGPath(roundedRect: rect, cornerWidth: capR, cornerHeight: capR, transform: nil)
        fillGradShape(in: ctx, path: path, bounds: rect, top: spec.top, bot: spec.bot, shadowAlpha: spec.sh)
    }

    // Hero Swiss Cobalt TODO line (`• —`)
    let cobaltTop = rgba(0.180, 0.388, 0.945) // #2E63F1
    let cobaltBot = rgba(0.118, 0.285, 0.805) // #1E49CD

    let heroH: CGFloat = 46
    let heroR: CGFloat = heroH / 2
    let heroRect = CGRect(x: -102, y: -156 - heroH / 2, width: 222, height: heroH)
    let heroPath = CGPath(roundedRect: heroRect, cornerWidth: heroR, cornerHeight: heroR, transform: nil)
    fillGradShape(in: ctx, path: heroPath, bounds: heroRect, top: cobaltTop, bot: cobaltBot, shadowAlpha: 0.16)

    let dotD: CGFloat = 48
    let dotRect = CGRect(x: -176 - dotD / 2, y: -156 - dotD / 2, width: dotD, height: dotD)
    let dotPath = CGPath(ellipseIn: dotRect, transform: nil)
    fillGradShape(in: ctx, path: dotPath, bounds: dotRect, top: cobaltTop, bot: cobaltBot, shadowAlpha: 0.16)

    ctx.restoreGState()

    // Crisp hairline rim
    ctx.addPath(outerPath)
    ctx.setStrokeColor(rgba(0.08, 0.12, 0.10, 0.085))
    ctx.setLineWidth(3.5)
    ctx.strokePath()

    ctx.restoreGState()
    ctx.restoreGState()
}

// MARK: - Menu Bar Monochrome Vector Icon (18×18pt template)

func drawMenuBarIcon(in ctx: CGContext, scale s: CGFloat, color: CGColor) {
    ctx.saveGState()
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.translateBy(x: 9.0 * s, y: 9.0 * s)
    ctx.rotate(by: -45.0 * .pi / 180.0)

    let h: CGFloat = 1.56 * s
    let r: CGFloat = h / 2
    let specs: [(y: CGFloat, x: CGFloat, w: CGFloat, alpha: CGFloat)] = [
        ( 4.65, -5.6,  9.0, 0.48),
        ( 1.55, -3.7, 10.1, 0.74),
        (-1.55, -6.4, 10.1, 1.00)
    ]
    for b in specs {
        ctx.setFillColor(color.copy(alpha: b.alpha) ?? color)
        let rect = CGRect(x: b.x * s, y: b.y * s - h / 2, width: b.w * s, height: h)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
        ctx.fillPath()
    }

    ctx.setFillColor(color)
    let h4: CGFloat = 1.72 * s
    let rect4 = CGRect(x: -2.9 * s, y: -4.65 * s - h4 / 2, width: 6.5 * s, height: h4)
    ctx.addPath(CGPath(roundedRect: rect4, cornerWidth: h4 / 2, cornerHeight: h4 / 2, transform: nil))
    ctx.fillPath()

    let d: CGFloat = 1.85 * s
    let dotRect = CGRect(x: -5.25 * s - d / 2, y: -4.65 * s - d / 2, width: d, height: d)
    ctx.addEllipse(in: dotRect)
    ctx.fillPath()

    ctx.restoreGState()
}

// MARK: - PNG Export Helpers

func renderPNG(width: Int, height: Int, to url: URL, draw: (CGContext) -> Void) throws {
    guard let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    draw(ctx)
    guard let cgImage = ctx.makeImage() else {
        throw NSError(domain: "IconGen", code: 2)
    }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 3)
    }
    try data.write(to: url)
}

// MARK: - Main

let args = CommandLine.arguments
let outIconsetPath = args.count > 1 ? args[1] : "Assets/AppIcon.iconset"
let previewPath = args.count > 2 ? args[2] : nil

let fm = FileManager.default
let iconsetURL = URL(fileURLWithPath: outIconsetPath, isDirectory: true)
try? fm.removeItem(at: iconsetURL)
try fm.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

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
    try renderPNG(width: px, height: px, to: iconsetURL.appendingPathComponent(filename)) { ctx in
        drawAppIcon(in: ctx, size: CGFloat(px))
    }
}

if let previewPath {
    let previewURL = URL(fileURLWithPath: previewPath)
    try renderPNG(width: 960, height: 480, to: previewURL) { ctx in
        ctx.setFillColor(rgba(0.910, 0.914, 0.922))
        ctx.fill(CGRect(x: 0, y: 0, width: 960, height: 480))

        // Left: App Icon rendered at 420×420
        ctx.saveGState()
        ctx.translateBy(x: 30, y: 30)
        drawAppIcon(in: ctx, size: 420)
        ctx.restoreGState()

        // Top-right: Light menu bar mock (5.5x closeup + real 18pt@2x)
        ctx.setFillColor(rgba(1, 1, 1))
        ctx.addPath(CGPath(roundedRect: CGRect(x: 490, y: 260, width: 430, height: 170), cornerWidth: 22, cornerHeight: 22, transform: nil))
        ctx.fillPath()

        ctx.saveGState()
        ctx.translateBy(x: 548, y: 295)
        drawMenuBarIcon(in: ctx, scale: 5.5, color: rgba(0.09, 0.10, 0.12))
        ctx.restoreGState()

        ctx.saveGState()
        ctx.translateBy(x: 768, y: 327)
        drawMenuBarIcon(in: ctx, scale: 2.0, color: rgba(0.09, 0.10, 0.12))
        ctx.restoreGState()

        // Bottom-right: Dark menu bar mock
        ctx.setFillColor(rgba(0.10, 0.105, 0.12))
        ctx.addPath(CGPath(roundedRect: CGRect(x: 490, y: 50, width: 430, height: 170), cornerWidth: 22, cornerHeight: 22, transform: nil))
        ctx.fillPath()

        ctx.saveGState()
        ctx.translateBy(x: 548, y: 85)
        drawMenuBarIcon(in: ctx, scale: 5.5, color: rgba(0.95, 0.96, 0.98))
        ctx.restoreGState()

        ctx.saveGState()
        ctx.translateBy(x: 768, y: 117)
        drawMenuBarIcon(in: ctx, scale: 2.0, color: rgba(0.95, 0.96, 0.98))
        ctx.restoreGState()
    }
}

print("Generated final Variant D (Capsule Tonal Step + Swiss Cobalt) AppIcon.iconset")

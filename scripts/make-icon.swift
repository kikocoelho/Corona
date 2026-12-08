#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: make-icon.swift <output.iconset-dir> [preview.png]\n", stderr)
    exit(1)
}

let outDir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func renderCoronaIcon(px: Int) -> Data {
    let s = CGFloat(px)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: px,
        height: px,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // Clear transparent canvas
    ctx.clear(CGRect(x: 0, y: 0, width: s, height: s))

    // 1. Standard macOS rounded-square (squircle) icon shape
    let center = CGPoint(x: s * 0.5, y: s * 0.5)
    let inset = s * 0.095
    let bgRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let corner = bgRect.width * 0.225

    let squarePath = CGPath(
        roundedRect: bgRect,
        cornerWidth: corner,
        cornerHeight: corner,
        transform: nil
    )

    // Subtle outer drop shadow for macOS icon depth
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.04,
        color: CGColor(red: 0.05, green: 0.02, blue: 0.14, alpha: 0.42)
    )
    ctx.addPath(squarePath)
    ctx.setFillColor(CGColor(red: 0.45, green: 0.15, blue: 0.85, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to rounded square for gradient, subtle grid, gloss, and crown
    ctx.saveGState()
    ctx.addPath(squarePath)
    ctx.clip()

    // 2. Vibrant multi-stop gradient: warm peach/orange top -> hot magenta/pink -> violet -> electric blue bottom
    let gradColors = [
        CGColor(red: 1.00, green: 0.62, blue: 0.34, alpha: 1.0), // peach-orange top
        CGColor(red: 0.96, green: 0.24, blue: 0.52, alpha: 1.0), // vivid pink-coral
        CGColor(red: 0.66, green: 0.16, blue: 0.86, alpha: 1.0), // rich purple-magenta
        CGColor(red: 0.36, green: 0.14, blue: 0.96, alpha: 1.0), // electric indigo-violet
        CGColor(red: 0.25, green: 0.38, blue: 0.96, alpha: 1.0), // bright cobalt bottom
    ] as CFArray
    let gradLocations: [CGFloat] = [0.0, 0.28, 0.56, 0.82, 1.0]
    let mainGrad = CGGradient(colorsSpace: colorSpace, colors: gradColors, locations: gradLocations)!
    ctx.drawLinearGradient(
        mainGrad,
        start: CGPoint(x: s * 0.46, y: s * 0.96),
        end: CGPoint(x: s * 0.54, y: s * 0.04),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    // Warm magenta glow on upper-left cheek for extra depth
    let leftGlow = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 1.0, green: 0.28, blue: 0.58, alpha: 0.40),
            CGColor(red: 1.0, green: 0.28, blue: 0.58, alpha: 0.0),
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        leftGlow,
        startCenter: CGPoint(x: s * 0.28, y: s * 0.62),
        startRadius: 0,
        endCenter: CGPoint(x: s * 0.28, y: s * 0.62),
        endRadius: s * 0.42,
        options: []
    )

    // 3. Subtle translucent square grid overlay (matching the reference texture)
    if px >= 64 {
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.085))
        ctx.setLineWidth(max(1.0, s * 0.0022))
        let step = s / 15.0
        var x = step * 0.5
        while x < s {
            ctx.move(to: CGPoint(x: x, y: 0))
            ctx.addLine(to: CGPoint(x: x, y: s))
            x += step
        }
        var y = step * 0.5
        while y < s {
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: s, y: y))
            y += step
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    // 4. Glossy glass specular highlight sweeping across the top-right curve
    ctx.saveGState()
    let glossPath = CGMutablePath()
    glossPath.move(to: CGPoint(x: s * 0.28, y: s * 0.92))
    glossPath.addLine(to: CGPoint(x: s * 0.92, y: s * 0.92))
    glossPath.addLine(to: CGPoint(x: s * 0.92, y: s * 0.40))
    glossPath.addCurve(
        to: CGPoint(x: s * 0.28, y: s * 0.92),
        control1: CGPoint(x: s * 0.72, y: s * 0.34),
        control2: CGPoint(x: s * 0.30, y: s * 0.56)
    )
    glossPath.closeSubpath()

    ctx.addPath(glossPath)
    ctx.clip()
    let glossGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.46),
            CGColor(red: 1.0, green: 0.95, blue: 0.98, alpha: 0.18),
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.0),
        ] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawLinearGradient(
        glossGrad,
        start: CGPoint(x: s * 0.86, y: s * 0.90),
        end: CGPoint(x: s * 0.42, y: s * 0.38),
        options: []
    )
    ctx.restoreGState()

    // 5. Crisp 3-point Crown + Rounded Base Pill (slightly larger to fill the macOS square cleanly)
    let crown = CGMutablePath()
    // Coordinates in CG space (y increases upward)
    let baseY = s * 0.380
    let leftBaseX = s * 0.315
    let rightBaseX = s * 0.685
    let leftTipX = s * 0.265
    let rightTipX = s * 0.735
    let sideTipY = s * 0.665
    let valleyY = s * 0.515
    let leftValleyX = s * 0.415
    let rightValleyX = s * 0.585
    let centerTipX = s * 0.500
    let centerTipY = s * 0.700

    crown.move(to: CGPoint(x: leftBaseX, y: baseY))
    crown.addLine(to: CGPoint(x: leftTipX, y: sideTipY))
    crown.addLine(to: CGPoint(x: leftValleyX, y: valleyY))
    crown.addLine(to: CGPoint(x: centerTipX, y: centerTipY))
    crown.addLine(to: CGPoint(x: rightValleyX, y: valleyY))
    crown.addLine(to: CGPoint(x: rightTipX, y: sideTipY))
    crown.addLine(to: CGPoint(x: rightBaseX, y: baseY))
    crown.closeSubpath()

    // Fill crown with crisp white -> soft frosted-lavender vertical gradient
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.008),
        blur: s * 0.018,
        color: CGColor(red: 0.15, green: 0.04, blue: 0.32, alpha: 0.28)
    )
    ctx.addPath(crown)
    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(crown)
    ctx.clip()
    let crownGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.99),
            CGColor(red: 0.94, green: 0.90, blue: 0.98, alpha: 0.94),
            CGColor(red: 0.85, green: 0.78, blue: 0.95, alpha: 0.88),
        ] as CFArray,
        locations: [0.0, 0.65, 1.0]
    )!
    ctx.drawLinearGradient(
        crownGrad,
        start: CGPoint(x: center.x, y: centerTipY),
        end: CGPoint(x: center.x, y: baseY),
        options: []
    )
    ctx.restoreGState()

    // Rounded pill base bar beneath crown
    let barY = s * 0.282
    let barH = s * 0.052
    let barRect = CGRect(x: leftBaseX, y: barY, width: rightBaseX - leftBaseX, height: barH)
    let barPath = CGPath(roundedRect: barRect, cornerWidth: barH * 0.42, cornerHeight: barH * 0.42, transform: nil)
    ctx.saveGState()
    ctx.addPath(barPath)
    ctx.clip()
    let barGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 0.92, green: 0.86, blue: 0.98, alpha: 0.74),
            CGColor(red: 0.80, green: 0.72, blue: 0.95, alpha: 0.58),
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        barGrad,
        start: CGPoint(x: center.x, y: barY + barH),
        end: CGPoint(x: center.x, y: barY),
        options: []
    )
    ctx.restoreGState()

    ctx.restoreGState() // end square clip

    // 6. Crisp glossy rim highlight around the rounded-square edge
    ctx.saveGState()
    ctx.addPath(squarePath)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.30))
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.strokePath()
    ctx.restoreGState()

    let cgImage = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: cgImage)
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
    ("icon_512x512@2x.png", 1024),
]

for (name, px) in specs {
    let data = renderCoronaIcon(px: px)
    try data.write(to: outDir.appendingPathComponent(name))
}

if CommandLine.arguments.count >= 3 {
    let previewURL = URL(fileURLWithPath: CommandLine.arguments[2])
    let data = renderCoronaIcon(px: 512)
    try data.write(to: previewURL)
}

#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: make-icon.swift <output.iconset-dir>\n", stderr)
    exit(1)
}

let outDir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func renderIcon(px: Int) -> Data {
    let size = CGSize(width: px, height: px)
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

    let s = CGFloat(px)
    let rect = CGRect(origin: .zero, size: size)

    // macOS squircle background with subtle inset
    let inset = s * 0.08
    let bgRect = rect.insetBy(dx: inset, dy: inset)
    let radius = bgRect.width * 0.225
    let path = CGPath(roundedRect: bgRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()

    // Deep obsidian-to-indigo gradient
    let bgColors = [
        CGColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1.0),
        CGColor(red: 0.13, green: 0.12, blue: 0.17, alpha: 1.0),
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0])!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: 0, y: s),
        end: CGPoint(x: s, y: 0),
        options: []
    )

    // Warm solar corona radial glow behind the center ring
    let center = CGPoint(x: s * 0.5, y: s * 0.52)
    let glowColors = [
        CGColor(red: 1.0, green: 0.48, blue: 0.28, alpha: 0.65),
        CGColor(red: 1.0, green: 0.35, blue: 0.22, alpha: 0.18),
        CGColor(red: 1.0, green: 0.35, blue: 0.22, alpha: 0.0),
    ] as CFArray
    let glowGrad = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.22, 0.52, 1.0])!
    ctx.drawRadialGradient(
        glowGrad,
        startCenter: center,
        startRadius: s * 0.06,
        endCenter: center,
        endRadius: s * 0.42,
        options: []
    )

    // Glowing solar corona ring
    let ringRadius = s * 0.22
    ctx.setStrokeColor(CGColor(red: 1.0, green: 0.62, blue: 0.34, alpha: 0.95))
    ctx.setLineWidth(s * 0.032)
    ctx.addArc(center: center, radius: ringRadius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()

    // Dark eclipse core inside ring
    ctx.setFillColor(CGColor(red: 0.06, green: 0.06, blue: 0.08, alpha: 1.0))
    ctx.addArc(center: center, radius: ringRadius - s * 0.014, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.fillPath()

    // Subtle laptop base bar beneath eclipse (nod to lid-close handoff)
    let baseW = s * 0.48
    let baseH = s * 0.042
    let baseRect = CGRect(x: (s - baseW) / 2, y: s * 0.21, width: baseW, height: baseH)
    let basePath = CGPath(roundedRect: baseRect, cornerWidth: baseH / 2, cornerHeight: baseH / 2, transform: nil)
    ctx.setFillColor(CGColor(red: 0.95, green: 0.95, blue: 0.97, alpha: 0.92))
    ctx.addPath(basePath)
    ctx.fillPath()

    // Subtle glass border
    ctx.restoreGState()
    ctx.addPath(path)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.14))
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.strokePath()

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
    let data = renderIcon(px: px)
    try data.write(to: outDir.appendingPathComponent(name))
}

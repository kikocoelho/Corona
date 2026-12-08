import AppKit
import CoreGraphics

public enum CoronaIcons {
    /// Crisp 18x18pt template NSImage of the Corona 3-point crown + base bar for the macOS menu bar.
    /// Automatically adapts to light and dark macOS menu bars.
    @MainActor
    public static func menuBarCrown(dimmed: Bool = false) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let s = rect.width
            let alpha: CGFloat = dimmed ? 0.45 : 1.0

            ctx.setAllowsAntialiasing(true)
            ctx.setFillColor(NSColor.labelColor.withAlphaComponent(alpha).cgColor)

            let crown = CGMutablePath()
            let baseY = s * 0.34
            let leftBaseX = s * 0.16
            let rightBaseX = s * 0.84
            let leftTipX = s * 0.08
            let rightTipX = s * 0.92
            let sideTipY = s * 0.82
            let valleyY = s * 0.56
            let leftValleyX = s * 0.34
            let rightValleyX = s * 0.66
            let centerTipX = s * 0.50
            let centerTipY = s * 0.88

            crown.move(to: CGPoint(x: leftBaseX, y: baseY))
            crown.addLine(to: CGPoint(x: leftTipX, y: sideTipY))
            crown.addLine(to: CGPoint(x: leftValleyX, y: valleyY))
            crown.addLine(to: CGPoint(x: centerTipX, y: centerTipY))
            crown.addLine(to: CGPoint(x: rightValleyX, y: valleyY))
            crown.addLine(to: CGPoint(x: rightTipX, y: sideTipY))
            crown.addLine(to: CGPoint(x: rightBaseX, y: baseY))
            crown.closeSubpath()

            ctx.addPath(crown)
            ctx.fillPath()

            let barH = s * 0.125
            let barY = s * 0.14
            let barRect = CGRect(x: leftBaseX, y: barY, width: rightBaseX - leftBaseX, height: barH)
            let barPath = CGPath(roundedRect: barRect, cornerWidth: barH * 0.45, cornerHeight: barH * 0.45, transform: nil)
            ctx.addPath(barPath)
            ctx.fillPath()

            return true
        }
        image.isTemplate = true
        return image
    }

    /// Full-color Retina rounded-square Corona brand mark for the popover header (never falls back
    /// to macOS's blank placeholder executable icon).
    @MainActor
    public static func brandMark(points: CGFloat = 28) -> NSImage {
        let size = NSSize(width: points, height: points)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let s = rect.width
            let cs = CGColorSpaceCreateDeviceRGB()
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            let bgRect = CGRect(x: 0.5, y: 0.5, width: s - 1.0, height: s - 1.0)
            let radius = bgRect.width * 0.23
            let square = CGPath(roundedRect: bgRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

            ctx.saveGState()
            ctx.addPath(square)
            ctx.clip()

            let grad = CGGradient(
                colorsSpace: cs,
                colors: [
                    CGColor(red: 1.00, green: 0.62, blue: 0.34, alpha: 1.0),
                    CGColor(red: 0.96, green: 0.24, blue: 0.52, alpha: 1.0),
                    CGColor(red: 0.66, green: 0.16, blue: 0.86, alpha: 1.0),
                    CGColor(red: 0.36, green: 0.14, blue: 0.96, alpha: 1.0),
                    CGColor(red: 0.25, green: 0.38, blue: 0.96, alpha: 1.0),
                ] as CFArray,
                locations: [0.0, 0.28, 0.56, 0.82, 1.0]
            )!
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: s * 0.46, y: s),
                end: CGPoint(x: s * 0.54, y: 0),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )

            // Gloss sweep
            let gloss = CGMutablePath()
            gloss.move(to: CGPoint(x: s * 0.24, y: s))
            gloss.addLine(to: CGPoint(x: s, y: s))
            gloss.addLine(to: CGPoint(x: s, y: s * 0.38))
            gloss.addCurve(
                to: CGPoint(x: s * 0.24, y: s),
                control1: CGPoint(x: s * 0.72, y: s * 0.32),
                control2: CGPoint(x: s * 0.28, y: s * 0.58)
            )
            gloss.closeSubpath()
            ctx.saveGState()
            ctx.addPath(gloss)
            ctx.clip()
            let glossGrad = CGGradient(
                colorsSpace: cs,
                colors: [
                    CGColor(red: 1, green: 1, blue: 1, alpha: 0.42),
                    CGColor(red: 1, green: 1, blue: 1, alpha: 0.0),
                ] as CFArray,
                locations: [0.0, 1.0]
            )!
            ctx.drawLinearGradient(
                glossGrad,
                start: CGPoint(x: s * 0.9, y: s * 0.95),
                end: CGPoint(x: s * 0.4, y: s * 0.35),
                options: []
            )
            ctx.restoreGState()

            // Crisp 3-point crown
            let crown = CGMutablePath()
            let baseY = s * 0.36
            let leftBaseX = s * 0.26
            let rightBaseX = s * 0.74
            crown.move(to: CGPoint(x: leftBaseX, y: baseY))
            crown.addLine(to: CGPoint(x: s * 0.20, y: s * 0.71))
            crown.addLine(to: CGPoint(x: s * 0.39, y: s * 0.52))
            crown.addLine(to: CGPoint(x: s * 0.50, y: s * 0.75))
            crown.addLine(to: CGPoint(x: s * 0.61, y: s * 0.52))
            crown.addLine(to: CGPoint(x: s * 0.80, y: s * 0.71))
            crown.addLine(to: CGPoint(x: rightBaseX, y: baseY))
            crown.closeSubpath()
            ctx.addPath(crown)
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.97))
            ctx.fillPath()

            // Rounded base bar
            let barH = s * 0.075
            let barY = s * 0.235
            let barRect = CGRect(x: leftBaseX, y: barY, width: rightBaseX - leftBaseX, height: barH)
            let bar = CGPath(roundedRect: barRect, cornerWidth: barH * 0.45, cornerHeight: barH * 0.45, transform: nil)
            ctx.addPath(bar)
            ctx.setFillColor(CGColor(red: 0.94, green: 0.90, blue: 1.0, alpha: 0.72))
            ctx.fillPath()

            ctx.restoreGState()

            ctx.addPath(square)
            ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.24))
            ctx.setLineWidth(0.75)
            ctx.strokePath()

            return true
        }
        image.isTemplate = false
        return image
    }
}

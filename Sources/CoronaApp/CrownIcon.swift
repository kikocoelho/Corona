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

            // 3-point crown matching AppIcon geometry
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

            // Rounded pill base bar beneath crown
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
}

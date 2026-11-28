import AppKit
import CoreGraphics

/// Cached, Retina-crisp custom cursor generator for Pen (standard arrow + colored ink dot)
/// and Sharpie (glowing dot matching the stroke diameter). Zero runtime allocation after first use.
@MainActor
enum ToolCursorFactory {
    private static var penCache: [String: NSCursor] = [:]
    private static var sharpieCache: [String: NSCursor] = [:]

    static func cursor(for state: SessionState) -> NSCursor {
        switch state.activeTool {
        case .pen:
            return penCursor(color: state.penColor, width: state.penWidth)
        case .sharpie:
            return sharpieCursor(color: state.sharpieColor)
        case .eraser:
            return .disappearingItem
        case .focus:
            return .arrow
        }
    }

    static func penCursor(color: PenColor, width: PenWidth) -> NSCursor {
        let key = "\(color.rawValue)-\(width.rawValue)"
        if let cached = penCache[key] {
            return cached
        }

        let arrow = NSCursor.arrow
        let arrowImage = arrow.image
        let arrowSize = arrowImage.size
        let hotSpot = arrow.hotSpot

        let canvasWidth = max(arrowSize.width + 6, 32)
        let canvasHeight = max(arrowSize.height + 6, 32)
        let canvasSize = NSSize(width: canvasWidth, height: canvasHeight)

        let dotRadius: CGFloat
        switch width {
        case .thin: dotRadius = 3.5
        case .medium: dotRadius = 4.5
        case .thick: dotRadius = 5.5
        }

        let image = NSImage(size: canvasSize, flipped: true) { _ in
            // 1. Draw the native macOS arrow cursor at its exact origin so hotSpot stays pixel-identical.
            arrowImage.draw(
                in: NSRect(origin: .zero, size: arrowSize),
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0,
                respectFlipped: true,
                hints: nil
            )

            // 2. Draw the colored ink dot neatly beside the lower-right of the arrow.
            let dotCenter = NSPoint(
                x: min(canvasSize.width - dotRadius - 2.0, hotSpot.x + 15.0),
                y: min(canvasSize.height - dotRadius - 2.0, hotSpot.y + 18.0)
            )
            let dotRect = NSRect(
                x: dotCenter.x - dotRadius,
                y: dotCenter.y - dotRadius,
                width: dotRadius * 2,
                height: dotRadius * 2
            )

            // Subtle contrast ring so both White and Ink Black dots stay clearly visible on any background.
            let outerRing = NSBezierPath(ovalIn: dotRect.insetBy(dx: -1.25, dy: -1.25))
            NSColor.black.withAlphaComponent(0.35).setFill()
            outerRing.fill()

            let innerRing = NSBezierPath(ovalIn: dotRect.insetBy(dx: -0.75, dy: -0.75))
            NSColor.white.withAlphaComponent(0.95).setFill()
            innerRing.fill()

            let dotPath = NSBezierPath(ovalIn: dotRect)
            color.nsColor.setFill()
            dotPath.fill()

            return true
        }

        let cursor = NSCursor(image: image, hotSpot: hotSpot)
        penCache[key] = cursor
        return cursor
    }

    static func sharpieCursor(color: SharpieColor) -> NSCursor {
        let key = color.rawValue
        if let cached = sharpieCache[key] {
            return cached
        }

        let canvasSide: CGFloat = 28.0
        let center = CGPoint(x: canvasSide * 0.5, y: canvasSide * 0.5)
        let strokeDiameter = SharpieStrokeLayer.baseLineWidth
        let coreDiameter = max(2.0, strokeDiameter * 0.42)
        let glowRadius: CGFloat = 11.5

        let image = NSImage(size: NSSize(width: canvasSide, height: canvasSide), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let baseColor = color.cgColor

            // 1. Soft radial outer glow matching Sharpie's luminous shadow halo.
            let glowStart = baseColor.copy(alpha: 0.60) ?? baseColor
            let glowMid = baseColor.copy(alpha: 0.25) ?? baseColor
            let glowEnd = baseColor.copy(alpha: 0.0) ?? baseColor
            if let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: [glowStart, glowMid, glowEnd] as CFArray,
                locations: [0.0, 0.45, 1.0]
            ) {
                ctx.drawRadialGradient(
                    gradient,
                    startCenter: center,
                    startRadius: strokeDiameter * 0.35,
                    endCenter: center,
                    endRadius: glowRadius,
                    options: []
                )
            }

            // 2. Vibrant dot matching exact Sharpie stroke diameter.
            let beamRect = CGRect(
                x: center.x - strokeDiameter * 0.5,
                y: center.y - strokeDiameter * 0.5,
                width: strokeDiameter,
                height: strokeDiameter
            )
            ctx.setFillColor(baseColor.copy(alpha: 0.95) ?? baseColor)
            ctx.fillEllipse(in: beamRect)

            // 3. White-hot center core.
            let coreRect = CGRect(
                x: center.x - coreDiameter * 0.5,
                y: center.y - coreDiameter * 0.5,
                width: coreDiameter,
                height: coreDiameter
            )
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
            ctx.fillEllipse(in: coreRect)

            return true
        }

        let cursor = NSCursor(image: image, hotSpot: NSPoint(x: center.x, y: center.y))
        sharpieCache[key] = cursor
        return cursor
    }
}

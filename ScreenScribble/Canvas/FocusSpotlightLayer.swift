import AppKit
import CoreGraphics
import QuartzCore

/// Pure geometric layout for the 5-layer GPU-only Focus spotlight cutout.
/// Surrounding the cursor's `2R × 2R` center tile with 4 solid strips eliminates full-screen CPU rasterization.
struct FocusCutoutLayout: Equatable, Sendable {
    let centerTileFrame: CGRect
    let topStrip: CGRect
    let bottomStrip: CGRect
    let leftStrip: CGRect
    let rightStrip: CGRect

    static func compute(bounds: CGRect, center: CGPoint, radius: CGFloat) -> FocusCutoutLayout {
        // Snap center and radius to integer points so strips and center tile meet with zero subpixel seams.
        let cx = round(center.x)
        let cy = round(center.y)
        let r = max(1, round(radius))
        let diameter = r * 2

        let tile = CGRect(x: cx - r, y: cy - r, width: diameter, height: diameter)

        let topY = max(bounds.minY, tile.maxY)
        let topH = max(0, bounds.maxY - topY)
        let topStrip = CGRect(x: bounds.minX, y: topY, width: bounds.width, height: topH)

        let bottomH = max(0, min(bounds.maxY, tile.minY) - bounds.minY)
        let bottomStrip = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: bottomH)

        let midMinY = max(bounds.minY, tile.minY)
        let midMaxY = min(bounds.maxY, tile.maxY)
        let midH = max(0, midMaxY - midMinY)

        let leftW = max(0, min(bounds.maxX, tile.minX) - bounds.minX)
        let leftStrip = CGRect(x: bounds.minX, y: midMinY, width: leftW, height: midH)

        let rightX = max(bounds.minX, tile.maxX)
        let rightW = max(0, bounds.maxX - rightX)
        let rightStrip = CGRect(x: rightX, y: midMinY, width: rightW, height: midH)

        return FocusCutoutLayout(
            centerTileFrame: tile,
            topStrip: topStrip,
            bottomStrip: bottomStrip,
            leftStrip: leftStrip,
            rightStrip: rightStrip
        )
    }
}

/// Zero-rasterization-per-frame Focus spotlight controller with a borderless, softly feathered circular cutout.
/// Only renders a single tiny `2R × 2R` radial mask image when radius or dim opacity changes;
/// pointer motion solely updates 5 GPU layer frames with implicit Core Animation actions disabled.
@MainActor
final class FocusSpotlightLayer: CALayer {
    private let topLayer = CALayer()
    private let bottomLayer = CALayer()
    private let leftLayer = CALayer()
    private let rightLayer = CALayer()
    private let cutoutTileLayer = CALayer()

    private var cachedRadius: CGFloat = 0
    private var cachedOpacity: Double = -1
    private var cachedScale: CGFloat = 0
    private var currentCenter: CGPoint = .zero
    private var isActive: Bool = false

    override init() {
        super.init()
        MainActor.assumeIsolated {
            setupLayers()
        }
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupLayers() {
        masksToBounds = true
        isHidden = true
        actions = Self.noActions

        for strip in [topLayer, bottomLayer, leftLayer, rightLayer] {
            strip.actions = Self.noActions
            addSublayer(strip)
        }

        cutoutTileLayer.actions = Self.noActions
        cutoutTileLayer.contentsGravity = .resize
        addSublayer(cutoutTileLayer)
    }

    func setActive(_ active: Bool, center: CGPoint, radius: CGFloat, dimOpacity: Double, scale: CGFloat) {
        isActive = active
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        isHidden = !active
        if active {
            currentCenter = center
            rebuildCutoutImageIfNeeded(radius: radius, dimOpacity: dimOpacity, scale: scale)
            applyLayout(center: center, radius: radius)
        }
        CATransaction.commit()
    }

    func updateCursor(to center: CGPoint, radius: CGFloat, dimOpacity: Double, scale: CGFloat) {
        guard isActive else { return }
        currentCenter = center
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rebuildCutoutImageIfNeeded(radius: radius, dimOpacity: dimOpacity, scale: scale)
        applyLayout(center: center, radius: radius)
        CATransaction.commit()
    }

    func updateAppearance(radius: CGFloat, dimOpacity: Double, scale: CGFloat) {
        guard isActive else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rebuildCutoutImageIfNeeded(radius: radius, dimOpacity: dimOpacity, scale: scale)
        applyLayout(center: currentCenter, radius: radius)
        CATransaction.commit()
    }

    private func applyLayout(center: CGPoint, radius: CGFloat) {
        let layout = FocusCutoutLayout.compute(bounds: bounds, center: center, radius: radius)
        topLayer.frame = layout.topStrip
        bottomLayer.frame = layout.bottomStrip
        leftLayer.frame = layout.leftStrip
        rightLayer.frame = layout.rightStrip
        cutoutTileLayer.frame = layout.centerTileFrame
    }

    private func rebuildCutoutImageIfNeeded(radius: CGFloat, dimOpacity: Double, scale: CGFloat) {
        let snappedRadius = max(1, round(radius))
        let effectiveScale = max(1, scale)
        guard snappedRadius != cachedRadius || abs(dimOpacity - cachedOpacity) > 0.001 || effectiveScale != cachedScale else {
            return
        }

        cachedRadius = snappedRadius
        cachedOpacity = dimOpacity
        cachedScale = effectiveScale

        let dimCGColor = CGColor(red: 0.02, green: 0.03, blue: 0.05, alpha: dimOpacity)
        topLayer.backgroundColor = dimCGColor
        bottomLayer.backgroundColor = dimCGColor
        leftLayer.backgroundColor = dimCGColor
        rightLayer.backgroundColor = dimCGColor

        let diameterPt = snappedRadius * 2
        let pixelSide = max(2, Int(diameterPt * effectiveScale))
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let ctx = CGContext(
            data: nil,
            width: pixelSide,
            height: pixelSide,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return
        }

        ctx.scaleBy(x: effectiveScale, y: effectiveScale)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        // Draw a borderless, softly feathered radial cutout matching the surrounding dim strips seamlessly.
        let center = CGPoint(x: snappedRadius, y: snappedRadius)
        let featherWidth = min(14.0, max(4.0, snappedRadius * 0.12))
        let innerStop = max(0.0, (snappedRadius - featherWidth) / snappedRadius)
        let clearColor = CGColor(red: 0.02, green: 0.03, blue: 0.05, alpha: 0.0)
        let midColor = CGColor(red: 0.02, green: 0.03, blue: 0.05, alpha: dimOpacity * 0.5)
        let midStop = (innerStop + 1.0) * 0.5

        if let gradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [clearColor, clearColor, midColor, dimCGColor] as CFArray,
            locations: [0.0, innerStop, midStop, 1.0]
        ) {
            ctx.drawRadialGradient(
                gradient,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: snappedRadius,
                options: [.drawsAfterEndLocation]
            )
        } else {
            ctx.setFillColor(dimCGColor)
            ctx.fill(CGRect(x: 0, y: 0, width: diameterPt, height: diameterPt))
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            ctx.fillEllipse(in: CGRect(x: 2, y: 2, width: max(2, diameterPt - 4), height: max(2, diameterPt - 4)))
            ctx.restoreGState()
        }

        cutoutTileLayer.contentsScale = effectiveScale
        cutoutTileLayer.contents = ctx.makeImage()
    }

    private static let noActions: [String: CAAction] = [
        "frame": NSNull(),
        "bounds": NSNull(),
        "position": NSNull(),
        "contents": NSNull(),
        "hidden": NSNull(),
        "backgroundColor": NSNull()
    ]
}

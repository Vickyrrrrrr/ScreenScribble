import AppKit
import CoreGraphics
import QuartzCore

/// Pure geometric layout for the 5-layer GPU-only Focus spotlight cutout.
/// Surrounding the cursor's center cutout tile with 4 solid strips eliminates full-screen CPU rasterization.
struct FocusCutoutLayout: Equatable, Sendable {
    let centerTileFrame: CGRect
    let topStrip: CGRect
    let bottomStrip: CGRect
    let leftStrip: CGRect
    let rightStrip: CGRect

    /// Computes layout for the 5 layers.
    /// Pass `overlap > 0` (e.g. `2.0`) when using 100%-opaque sublayers with parent `allowsGroupOpacity = true`
    /// so adjacent strips and the center tile overlap seamlessly with zero subpixel grid lines on any display scale.
    static func compute(bounds: CGRect, center: CGPoint, radius: CGFloat, overlap: CGFloat = 0) -> FocusCutoutLayout {
        let cx = round(center.x)
        let cy = round(center.y)
        let r = max(1, round(radius))
        let pad = max(0, round(overlap))

        // Center tile is padded by `pad` on each side (filled 100% opaque outside radius `r`)
        let tileHalf = r + pad
        let tile = CGRect(x: cx - tileHalf, y: cy - tileHalf, width: tileHalf * 2, height: tileHalf * 2)

        let topY = max(bounds.minY, cy + r)
        let topH = max(0, bounds.maxY - topY)
        let topStrip = CGRect(x: bounds.minX, y: topY, width: bounds.width, height: topH)

        let bottomH = max(0, min(bounds.maxY, cy - r) - bounds.minY)
        let bottomStrip = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: bottomH)

        let midMinY = max(bounds.minY, (cy - r) - pad)
        let midMaxY = min(bounds.maxY, (cy + r) + pad)
        let midH = max(0, midMaxY - midMinY)

        let leftW = max(0, min(bounds.maxX, cx - r) - bounds.minX)
        let leftStrip = CGRect(x: bounds.minX, y: midMinY, width: leftW, height: midH)

        let rightX = max(bounds.minX, cx + r)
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
/// All 5 sublayers are 100%-opaque sRGB with a 2pt seam overlap and unified parent `allowsGroupOpacity`,
/// guaranteeing bit-for-bit uniform dimming with ZERO grid lines or activation flashes on any Retina scale.
@MainActor
final class FocusSpotlightLayer: CALayer {
    private static let seamOverlap: CGFloat = 2.0
    private static let sRGBColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private static let opaqueDimColor = CGColor(colorSpace: sRGBColorSpace, components: [0.02, 0.03, 0.05, 1.0])!

    private let topLayer = CALayer()
    private let bottomLayer = CALayer()
    private let leftLayer = CALayer()
    private let rightLayer = CALayer()
    private let cutoutTileLayer = CALayer()

    private var cachedRadius: CGFloat = 0
    private var cachedScale: CGFloat = 0
    private var currentRadius: CGFloat = 135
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
        allowsGroupOpacity = true
        isHidden = true
        actions = Self.noActions

        for strip in [topLayer, bottomLayer, leftLayer, rightLayer] {
            strip.actions = Self.noActions
            strip.backgroundColor = Self.opaqueDimColor
            strip.isOpaque = true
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
        if active {
            currentCenter = center
            currentRadius = radius
            opacity = Float(dimOpacity)
            rebuildCutoutImageIfNeeded(radius: radius, scale: scale)
            applyLayout(center: center, radius: radius)
            isHidden = false
        } else {
            isHidden = true
        }
        CATransaction.commit()
    }

    func updateCursor(to center: CGPoint, radius: CGFloat, dimOpacity: Double, scale: CGFloat) {
        guard isActive else { return }
        currentCenter = center
        currentRadius = radius
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        opacity = Float(dimOpacity)
        rebuildCutoutImageIfNeeded(radius: radius, scale: scale)
        applyLayout(center: center, radius: radius)
        CATransaction.commit()
    }

    func updateAppearance(radius: CGFloat, dimOpacity: Double, scale: CGFloat) {
        guard isActive else { return }
        currentRadius = radius
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        opacity = Float(dimOpacity)
        rebuildCutoutImageIfNeeded(radius: radius, scale: scale)
        applyLayout(center: currentCenter, radius: radius)
        CATransaction.commit()
    }

    func relayoutIfActive() {
        guard isActive else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        applyLayout(center: currentCenter, radius: currentRadius)
        CATransaction.commit()
    }

    private func applyLayout(center: CGPoint, radius: CGFloat) {
        let layout = FocusCutoutLayout.compute(
            bounds: bounds,
            center: center,
            radius: radius,
            overlap: Self.seamOverlap
        )
        topLayer.frame = layout.topStrip
        bottomLayer.frame = layout.bottomStrip
        leftLayer.frame = layout.leftStrip
        rightLayer.frame = layout.rightStrip
        cutoutTileLayer.frame = layout.centerTileFrame
    }

    /// Renders only when spotlight radius or backing scale changes; dimOpacity is handled purely on GPU via `self.opacity`.
    private func rebuildCutoutImageIfNeeded(radius: CGFloat, scale: CGFloat) {
        let snappedRadius = max(1, round(radius))
        let effectiveScale = max(1, scale)
        guard snappedRadius != cachedRadius || effectiveScale != cachedScale else {
            return
        }

        cachedRadius = snappedRadius
        cachedScale = effectiveScale

        let tileHalf = snappedRadius + Self.seamOverlap
        let tileSidePt = tileHalf * 2
        let pixelSide = max(2, Int(tileSidePt * effectiveScale))

        guard let ctx = CGContext(
            data: nil,
            width: pixelSide,
            height: pixelSide,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: Self.sRGBColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return
        }

        ctx.scaleBy(x: effectiveScale, y: effectiveScale)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        // Draw a borderless, softly feathered cutout from alpha 0.0 -> 1.0 in sRGB, leaving a 2pt 100%-opaque outer rim.
        let center = CGPoint(x: tileHalf, y: tileHalf)
        let featherWidth = min(14.0, max(4.0, snappedRadius * 0.12))
        let innerStop = max(0.0, (snappedRadius - featherWidth) / snappedRadius)
        let clearColor = CGColor(colorSpace: Self.sRGBColorSpace, components: [0.02, 0.03, 0.05, 0.0])!
        let midColor = CGColor(colorSpace: Self.sRGBColorSpace, components: [0.02, 0.03, 0.05, 0.5])!
        let midStop = (innerStop + 1.0) * 0.5

        if let gradient = CGGradient(
            colorsSpace: Self.sRGBColorSpace,
            colors: [clearColor, clearColor, midColor, Self.opaqueDimColor] as CFArray,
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
            ctx.setFillColor(Self.opaqueDimColor)
            ctx.fill(CGRect(x: 0, y: 0, width: tileSidePt, height: tileSidePt))
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            ctx.fillEllipse(in: CGRect(x: Self.seamOverlap, y: Self.seamOverlap, width: snappedRadius * 2, height: snappedRadius * 2))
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
        "opacity": NSNull(),
        "backgroundColor": NSNull(),
        "onOrderIn": NSNull(),
        "onOrderOut": NSNull()
    ]
}

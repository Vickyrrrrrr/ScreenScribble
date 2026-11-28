import AppKit
import CoreGraphics
import QuartzCore

/// High-FPS glowing Laser Pointer trail driven by an on-demand CADisplayLink.
/// Renders strictly within the trail's tight bounding rect and pauses immediately when faded (0.0% idle CPU).
@MainActor
final class LaserTrailLayer: CALayer {
    private struct Sample {
        let point: CGPoint
        let timestamp: CFTimeInterval
    }

    private var samples: [Sample] = []
    private var isPointerDown: Bool = false
    private var headPoint: CGPoint?
    private var displayLink: CADisplayLink?
    private weak var hostView: NSView?

    private var laserColor: CGColor = LaserColor.red.cgColor
    private var fadeDuration: CFTimeInterval = 0.95
    private var trailBoundsInParent: CGRect = .zero

    override init() {
        super.init()
        actions = [
            "frame": NSNull(),
            "bounds": NSNull(),
            "position": NSNull(),
            "contents": NSNull(),
            "hidden": NSNull()
        ]
        isOpaque = false
        isHidden = true
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func attach(to view: NSView) {
        hostView = view
    }

    func configure(color: CGColor, fadeDuration: CFTimeInterval) {
        self.laserColor = color
        self.fadeDuration = max(0.35, fadeDuration)
    }

    func beginTrail(at point: CGPoint) {
        let now = CACurrentMediaTime()
        isPointerDown = true
        headPoint = point
        samples.append(Sample(point: point, timestamp: now))
        startDisplayLinkIfNeeded()
        renderFrame(now: now)
    }

    func extendTrail(to point: CGPoint) {
        let now = CACurrentMediaTime()
        headPoint = point
        if let last = samples.last {
            // Distance-decimate tiny micro-movements to keep point array small.
            if StrokeGeometry.distanceSquared(last.point, point) >= 6.25 { // 2.5pt
                samples.append(Sample(point: point, timestamp: now))
            }
        } else {
            samples.append(Sample(point: point, timestamp: now))
        }
        startDisplayLinkIfNeeded()
    }

    func endTrail() {
        isPointerDown = false
    }

    func stopAndClear() {
        isPointerDown = false
        headPoint = nil
        samples.removeAll(keepingCapacity: true)
        stopDisplayLink()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        isHidden = true
        frame = .zero
        contents = nil
        CATransaction.commit()
    }

    // MARK: - On-Demand CADisplayLink

    private func startDisplayLinkIfNeeded() {
        if let displayLink {
            if displayLink.isPaused {
                displayLink.isPaused = false
            }
            return
        }
        guard let hostView else { return }
        let link = hostView.displayLink(target: self, selector: #selector(handleDisplayLink(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func handleDisplayLink(_ link: CADisplayLink) {
        renderFrame(now: CACurrentMediaTime())
    }

    // MARK: - Tight-Bounded Rendering

    private func renderFrame(now: CFTimeInterval) {
        let cutoff = now - fadeDuration
        if let firstValidIndex = samples.firstIndex(where: { $0.timestamp >= cutoff }) {
            if firstValidIndex > 0 {
                samples.removeFirst(firstValidIndex)
            }
        } else {
            samples.removeAll(keepingCapacity: true)
        }

        // Auto-pause as soon as trail has fully faded and button is released -> 0% idle CPU.
        if samples.isEmpty && !isPointerDown {
            displayLink?.isPaused = true
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            isHidden = true
            frame = .zero
            contents = nil
            CATransaction.commit()
            return
        }

        // Compute tight bounding box for active trail + head glow.
        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude

        for s in samples {
            if s.point.x < minX { minX = s.point.x }
            if s.point.x > maxX { maxX = s.point.x }
            if s.point.y < minY { minY = s.point.y }
            if s.point.y > maxY { maxY = s.point.y }
        }
        if isPointerDown, let head = headPoint {
            if head.x < minX { minX = head.x }
            if head.x > maxX { maxX = head.x }
            if head.y < minY { minY = head.y }
            if head.y > maxY { maxY = head.y }
        }

        guard minX <= maxX, minY <= maxY else { return }

        let pad: CGFloat = 24.0
        let tightFrame = CGRect(
            x: floor(minX - pad),
            y: floor(minY - pad),
            width: ceil((maxX - minX) + pad * 2),
            height: ceil((maxY - minY) + pad * 2)
        )

        trailBoundsInParent = tightFrame
        let scale = hostView?.window?.backingScaleFactor ?? 2.0
        let renderedImage = renderTrailImage(now: now, frame: tightFrame, scale: scale)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        isHidden = false
        contentsScale = scale
        frame = tightFrame
        contents = renderedImage
        CATransaction.commit()
    }

    private func renderTrailImage(now: CFTimeInterval, frame: CGRect, scale: CGFloat) -> CGImage? {
        let pixelW = max(2, Int(ceil(frame.width * scale)))
        let pixelH = max(2, Int(ceil(frame.height * scale)))

        guard let ctx = CGContext(
            data: nil,
            width: pixelW,
            height: pixelH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.scaleBy(x: scale, y: scale)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        let origin = frame.origin

        // Draw smooth tapered outer glow + hot white core along recent segments.
        if samples.count >= 2 {
            for i in 1..<samples.count {
                let p0 = CGPoint(x: samples[i - 1].point.x - origin.x, y: samples[i - 1].point.y - origin.y)
                let p1 = CGPoint(x: samples[i].point.x - origin.x, y: samples[i].point.y - origin.y)

                let age = now - samples[i].timestamp
                let life = max(0.0, min(1.0, 1.0 - (age / fadeDuration)))
                let eased = life * life

                // Outer colored halo
                ctx.setStrokeColor(laserColor.copy(alpha: eased * 0.42) ?? laserColor)
                ctx.setLineWidth(max(2.0, 13.0 * eased))
                ctx.beginPath()
                ctx.move(to: p0)
                ctx.addLine(to: p1)
                ctx.strokePath()

                // Mid vibrant beam
                ctx.setStrokeColor(laserColor.copy(alpha: eased * 0.90) ?? laserColor)
                ctx.setLineWidth(max(1.2, 6.0 * eased))
                ctx.beginPath()
                ctx.move(to: p0)
                ctx.addLine(to: p1)
                ctx.strokePath()

                // Inner white-hot core
                ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: eased * 0.95))
                ctx.setLineWidth(max(0.8, 2.4 * eased))
                ctx.beginPath()
                ctx.move(to: p0)
                ctx.addLine(to: p1)
                ctx.strokePath()
            }
        }

        // Bright pulsing laser head dot while pressed.
        if isPointerDown, let head = headPoint {
            let local = CGPoint(x: head.x - origin.x, y: head.y - origin.y)

            let haloRadius: CGFloat = 14.0
            ctx.setFillColor(laserColor.copy(alpha: 0.35) ?? laserColor)
            ctx.fillEllipse(in: CGRect(x: local.x - haloRadius, y: local.y - haloRadius, width: haloRadius * 2, height: haloRadius * 2))

            let midRadius: CGFloat = 6.5
            ctx.setFillColor(laserColor)
            ctx.fillEllipse(in: CGRect(x: local.x - midRadius, y: local.y - midRadius, width: midRadius * 2, height: midRadius * 2))

            let coreRadius: CGFloat = 3.0
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.98))
            ctx.fillEllipse(in: CGRect(x: local.x - coreRadius, y: local.y - coreRadius, width: coreRadius * 2, height: coreRadius * 2))
        }

        return ctx.makeImage()
    }
}

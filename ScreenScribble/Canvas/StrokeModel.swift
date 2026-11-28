import CoreGraphics
import QuartzCore

/// Pure geometry helpers for O(1) incremental stroke smoothing, tight bounds, and fast eraser hit-testing.
enum StrokeGeometry {
    static let minimumSampleDistance: CGFloat = 2.0

    static func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5)
    }

    static func distanceSquared(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = a.x - b.x
        let dy = a.y - b.y
        return dx * dx + dy * dy
    }

    /// Exact squared distance from point `p` to line segment `a`–`b` without `sqrt`.
    static func pointToSegmentDistanceSquared(point p: CGPoint, segmentStart a: CGPoint, segmentEnd b: CGPoint) -> CGFloat {
        let vx = b.x - a.x
        let vy = b.y - a.y
        let wx = p.x - a.x
        let wy = p.y - a.y

        let lenSq = vx * vx + vy * vy
        if lenSq <= 0.0001 {
            return wx * wx + wy * wy
        }

        let t = max(0, min(1, (wx * vx + wy * vy) / lenSq))
        let projX = a.x + t * vx
        let projY = a.y + t * vy
        let dx = p.x - projX
        let dy = p.y - projY
        return dx * dx + dy * dy
    }

    /// Computes a tight bounding box around points, padded for stroke width and rounded caps.
    static func boundingBox(for points: [CGPoint], lineWidth: CGFloat) -> CGRect {
        guard let first = points.first else { return .zero }
        var minX = first.x
        var maxX = first.x
        var minY = first.y
        var maxY = first.y

        for p in points.dropFirst() {
            if p.x < minX { minX = p.x }
            if p.x > maxX { maxX = p.x }
            if p.y < minY { minY = p.y }
            if p.y > maxY { maxY = p.y }
        }

        let pad = ceil(lineWidth * 0.5) + 2.0
        return CGRect(
            x: floor(minX - pad),
            y: floor(minY - pad),
            width: ceil((maxX - minX) + pad * 2.0),
            height: ceil((maxY - minY) + pad * 2.0)
        )
    }

    /// Builds a smooth quadratic midpoint path from decimated points, optionally translated by `-origin`.
    static func buildSmoothedPath(from points: [CGPoint], offset: CGPoint = .zero) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }

        let p0 = CGPoint(x: first.x - offset.x, y: first.y - offset.y)
        if points.count == 1 {
            path.move(to: p0)
            path.addLine(to: p0)
            return path
        }

        path.move(to: p0)
        if points.count == 2 {
            let p1 = CGPoint(x: points[1].x - offset.x, y: points[1].y - offset.y)
            path.addLine(to: p1)
            return path
        }

        var prev = p0
        for i in 1..<points.count {
            let curr = CGPoint(x: points[i].x - offset.x, y: points[i].y - offset.y)
            let mid = midpoint(prev, curr)
            if i == 1 {
                path.addLine(to: mid)
            } else {
                path.addQuadCurve(to: mid, control: prev)
            }
            prev = curr
        }
        path.addLine(to: prev)
        return path
    }

    /// Checks whether a point (with eraser radius) hits a stroke's decimated polyline.
    static func hitsPolyline(
        points: [CGPoint],
        boundingBox: CGRect,
        strokeWidth: CGFloat,
        at point: CGPoint,
        eraserRadius: CGFloat
    ) -> Bool {
        let hitRadius = eraserRadius + strokeWidth * 0.5
        let queryRect = CGRect(
            x: point.x - hitRadius,
            y: point.y - hitRadius,
            width: hitRadius * 2,
            height: hitRadius * 2
        )
        guard boundingBox.intersects(queryRect) else { return false }

        let thresholdSq = hitRadius * hitRadius
        guard let first = points.first else { return false }
        if points.count == 1 {
            return distanceSquared(first, point) <= thresholdSq
        }

        for i in 1..<points.count {
            if pointToSegmentDistanceSquared(point: point, segmentStart: points[i - 1], segmentEnd: points[i]) <= thresholdSq {
                return true
            }
        }
        return false
    }

    /// Checks whether an eraser drag segment intersects a stroke (prevents skipping thin strokes on fast sweeps).
    static func hitsPolylineAlongSegment(
        points: [CGPoint],
        boundingBox: CGRect,
        strokeWidth: CGFloat,
        from start: CGPoint,
        to end: CGPoint,
        eraserRadius: CGFloat
    ) -> Bool {
        let hitRadius = eraserRadius + strokeWidth * 0.5
        let segMinX = min(start.x, end.x) - hitRadius
        let segMinY = min(start.y, end.y) - hitRadius
        let segRect = CGRect(
            x: segMinX,
            y: segMinY,
            width: abs(end.x - start.x) + hitRadius * 2,
            height: abs(end.y - start.y) + hitRadius * 2
        )
        guard boundingBox.intersects(segRect) else { return false }

        let dist = hypot(end.x - start.x, end.y - start.y)
        let step = max(eraserRadius * 0.5, 4.0)
        let steps = max(1, Int(ceil(dist / step)))
        for s in 0...steps {
            let t = CGFloat(s) / CGFloat(steps)
            let sample = CGPoint(
                x: start.x + (end.x - start.x) * t,
                y: start.y + (end.y - start.y) * t
            )
            if hitsPolyline(points: points, boundingBox: boundingBox, strokeWidth: strokeWidth, at: sample, eraserRadius: eraserRadius) {
                return true
            }
        }
        return false
    }
}

/// Incremental O(1) path builder used while dragging with the Pen so earlier points are never recomputed.
struct IncrementalStrokeBuilder {
    private(set) var points: [CGPoint] = []
    private(set) var path = CGMutablePath()
    let minimumDistanceSquared: CGFloat

    init(minimumDistance: CGFloat = StrokeGeometry.minimumSampleDistance) {
        self.minimumDistanceSquared = minimumDistance * minimumDistance
    }

    mutating func begin(at point: CGPoint) {
        points.removeAll(keepingCapacity: true)
        path = CGMutablePath()
        points.append(point)
        path.move(to: point)
        // Draw a minimal dot immediately so a simple click produces visible ink.
        path.addLine(to: point)
    }

    /// Appends a sample if beyond decimation threshold. Returns true if the path changed.
    @discardableResult
    mutating func append(_ point: CGPoint) -> Bool {
        guard let last = points.last else {
            begin(at: point)
            return true
        }
        guard StrokeGeometry.distanceSquared(last, point) >= minimumDistanceSquared else {
            return false
        }

        if points.count == 1 {
            // Replace the initial single-point dot path cleanly with the first segment.
            let p0 = points[0]
            path = CGMutablePath()
            path.move(to: p0)
            path.addLine(to: StrokeGeometry.midpoint(p0, point))
        } else {
            let mid = StrokeGeometry.midpoint(last, point)
            path.addQuadCurve(to: mid, control: last)
        }

        points.append(point)
        return true
    }

    mutating func finish() {
        guard points.count >= 2, let last = points.last else { return }
        path.addLine(to: last)
    }
}

/// Immutable committed stroke backed by a tight-framed CAShapeLayer (never re-rasterized when new strokes are drawn).
@MainActor
final class CommittedStroke {
    let id = UUID()
    let points: [CGPoint]
    let boundingBox: CGRect
    let lineWidth: CGFloat
    let color: CGColor
    let layer: CAShapeLayer

    init(points: [CGPoint], lineWidth: CGFloat, color: CGColor, contentsScale: CGFloat) {
        self.points = points
        self.lineWidth = lineWidth
        self.color = color
        let bounds = StrokeGeometry.boundingBox(for: points, lineWidth: lineWidth)
        self.boundingBox = bounds

        let shape = CAShapeLayer()
        shape.actions = [
            "path": NSNull(),
            "position": NSNull(),
            "bounds": NSNull(),
            "opacity": NSNull()
        ]
        shape.frame = bounds
        shape.contentsScale = contentsScale
        shape.fillColor = nil
        shape.strokeColor = color
        shape.lineWidth = lineWidth
        shape.lineCap = .round
        shape.lineJoin = .round
        shape.path = StrokeGeometry.buildSmoothedPath(from: points, offset: bounds.origin)
        self.layer = shape
    }
}

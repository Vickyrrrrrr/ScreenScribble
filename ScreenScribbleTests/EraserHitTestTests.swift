import CoreGraphics
import XCTest
@testable import ScreenScribble

final class EraserHitTestTests: XCTestCase {
    func testBoundingBoxRejectsFarPoints() {
        let points = [CGPoint(x: 10, y: 10), CGPoint(x: 110, y: 10)]
        let box = StrokeGeometry.boundingBox(for: points, lineWidth: 5.0)

        let hit = StrokeGeometry.hitsPolyline(
            points: points,
            boundingBox: box,
            strokeWidth: 5.0,
            at: CGPoint(x: 60, y: 100),
            eraserRadius: 14.0
        )
        XCTAssertFalse(hit)
    }

    func testDirectHitOnMiddleOfSegment() {
        let points = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0)]
        let box = StrokeGeometry.boundingBox(for: points, lineWidth: 6.0)

        let hit = StrokeGeometry.hitsPolyline(
            points: points,
            boundingBox: box,
            strokeWidth: 6.0,
            at: CGPoint(x: 50, y: 15), // within 14 + 3 = 17pt
            eraserRadius: 14.0
        )
        XCTAssertTrue(hit)

        let miss = StrokeGeometry.hitsPolyline(
            points: points,
            boundingBox: box,
            strokeWidth: 6.0,
            at: CGPoint(x: 50, y: 20), // outside 17pt
            eraserRadius: 14.0
        )
        XCTAssertFalse(miss)
    }

    func testFastDragSweepAcrossThinStrokeDoesNotSkip() {
        let verticalStroke = [CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 200)]
        let box = StrokeGeometry.boundingBox(for: verticalStroke, lineWidth: 3.0)

        // Rapid horizontal sweep from x=20 to x=180 crossing x=100
        let hit = StrokeGeometry.hitsPolylineAlongSegment(
            points: verticalStroke,
            boundingBox: box,
            strokeWidth: 3.0,
            from: CGPoint(x: 20, y: 100),
            to: CGPoint(x: 180, y: 100),
            eraserRadius: 10.0
        )
        XCTAssertTrue(hit)
    }

    func testSweepIncludesTangentBetweenSamplePositions() {
        let dot = [CGPoint(x: 1.75, y: 10)]
        let bounds = StrokeGeometry.boundingBox(for: dot, lineWidth: 2)
        let start = CGPoint(x: 0, y: 0)
        let end = CGPoint(x: 14, y: 0)

        XCTAssertTrue(StrokeGeometry.hitsPolylineAlongSegment(
            points: dot, boundingBox: bounds, strokeWidth: 2,
            from: start, to: end, eraserRadius: 9
        ))
        XCTAssertFalse(StrokeGeometry.hitsPolylineAlongSegment(
            points: dot, boundingBox: bounds, strokeWidth: 2,
            from: start, to: end, eraserRadius: 8.9
        ))
    }
}

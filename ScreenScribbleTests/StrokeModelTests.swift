import CoreGraphics
import XCTest
@testable import ScreenScribble

final class StrokeModelTests: XCTestCase {
    func testIncrementalBuilderDecimatesTinyJitter() {
        var builder = IncrementalStrokeBuilder(minimumDistance: 2.0)
        builder.begin(at: CGPoint(x: 10, y: 10))
        XCTAssertEqual(builder.points.count, 1)

        // Sub-threshold micro jitter should be ignored
        XCTAssertFalse(builder.append(CGPoint(x: 10.5, y: 10.5)))
        XCTAssertFalse(builder.append(CGPoint(x: 11.2, y: 10.8)))
        XCTAssertEqual(builder.points.count, 1)

        // Beyond threshold should be accepted
        XCTAssertTrue(builder.append(CGPoint(x: 13.0, y: 10.0)))
        XCTAssertEqual(builder.points.count, 2)
    }

    func testSinglePointStrokeBuildsNonEmptyPathAndTightBounds() {
        let pt = CGPoint(x: 50, y: 80)
        let path = StrokeGeometry.buildSmoothedPath(from: [pt])
        XCTAssertFalse(path.isEmpty)

        let bounds = StrokeGeometry.boundingBox(for: [pt], lineWidth: 6.0)
        XCTAssertTrue(bounds.contains(pt))
        XCTAssertEqual(bounds.width, 10.0, accuracy: 0.01) // (ceil(3) + 2) * 2 = 10
        XCTAssertEqual(bounds.height, 10.0, accuracy: 0.01)
    }

    func testSmoothedPathRespectsOffsetTranslation() {
        let points = [
            CGPoint(x: 100, y: 200),
            CGPoint(x: 120, y: 210),
            CGPoint(x: 150, y: 250)
        ]
        let bounds = StrokeGeometry.boundingBox(for: points, lineWidth: 4.0)
        let localPath = StrokeGeometry.buildSmoothedPath(from: points, offset: bounds.origin)
        let pathBox = localPath.boundingBoxOfPath

        XCTAssertGreaterThanOrEqual(pathBox.minX, 0)
        XCTAssertGreaterThanOrEqual(pathBox.minY, 0)
        XCTAssertLessThanOrEqual(pathBox.maxX, bounds.width)
        XCTAssertLessThanOrEqual(pathBox.maxY, bounds.height)
    }
}

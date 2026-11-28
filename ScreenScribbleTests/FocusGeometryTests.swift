import CoreGraphics
import XCTest
@testable import ScreenScribble

final class FocusGeometryTests: XCTestCase {
    func testCenteredSpotlightPartitionsScreenWithZeroGapsOrOverlaps() {
        let bounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let layout = FocusCutoutLayout.compute(bounds: bounds, center: CGPoint(x: 960.4, y: 540.3), radius: 120.2)

        // Snapped to exact integer coordinates
        XCTAssertEqual(layout.centerTileFrame, CGRect(x: 840, y: 420, width: 240, height: 240))
        XCTAssertEqual(layout.bottomStrip, CGRect(x: 0, y: 0, width: 1920, height: 420))
        XCTAssertEqual(layout.topStrip, CGRect(x: 0, y: 660, width: 1920, height: 420))
        XCTAssertEqual(layout.leftStrip, CGRect(x: 0, y: 420, width: 840, height: 240))
        XCTAssertEqual(layout.rightStrip, CGRect(x: 1080, y: 420, width: 840, height: 240))

        // Sum of areas must equal exact full-screen area (zero overlap, zero gaps)
        let totalArea = area(layout.centerTileFrame)
            + area(layout.topStrip)
            + area(layout.bottomStrip)
            + area(layout.leftStrip)
            + area(layout.rightStrip)
        XCTAssertEqual(totalArea, area(bounds), accuracy: 0.001)
    }

    func testCornerSpotlightClampsStripsCleanlyWithoutNegativeDimensions() {
        let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let layout = FocusCutoutLayout.compute(bounds: bounds, center: CGPoint(x: 20, y: 15), radius: 100)

        XCTAssertEqual(layout.bottomStrip.height, 0)
        XCTAssertEqual(layout.leftStrip.width, 0)
        XCTAssertGreaterThan(layout.topStrip.height, 0)
        XCTAssertGreaterThan(layout.rightStrip.width, 0)

        // Intersected visible area of tile + 4 strips must still cover 100% of screen bounds
        let visibleTile = layout.centerTileFrame.intersection(bounds)
        let totalVisibleArea = area(visibleTile)
            + area(layout.topStrip)
            + area(layout.bottomStrip)
            + area(layout.leftStrip)
            + area(layout.rightStrip)
        XCTAssertEqual(totalVisibleArea, area(bounds), accuracy: 0.001)
    }

    private func area(_ rect: CGRect) -> CGFloat {
        max(0, rect.width) * max(0, rect.height)
    }
}

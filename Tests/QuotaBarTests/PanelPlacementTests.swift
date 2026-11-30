import XCTest
@testable import QuotaBar

final class PanelPlacementTests: XCTestCase {
    func testRightEdgeKeepsWholePanelInsideDisplay() {
        let screen = NSRect(x: 0, y: 40, width: 1440, height: 836)
        let anchor = NSRect(x: 1370, y: 876, width: 60, height: 24)
        let result = PanelPlacement.frame(anchor: anchor, desiredSize: NSSize(width: 390, height: 560), visibleFrame: screen)
        XCTAssertTrue(screen.contains(result))
        XCTAssertLessThanOrEqual(result.maxX, screen.maxX - 8)
        XCTAssertLessThan(result.maxY, anchor.minY)
        XCTAssertEqual(result.size, NSSize(width: 390, height: 560))
    }

    func testSecondaryDisplayWithNegativeCoordinates() {
        let screen = NSRect(x: -1920, y: -700, width: 1920, height: 1056)
        let anchor = NSRect(x: -1915, y: 356, width: 204, height: 24)
        let result = PanelPlacement.frame(anchor: anchor, desiredSize: NSSize(width: 390, height: 620), visibleFrame: screen)
        XCTAssertTrue(screen.contains(result))
        XCTAssertLessThan(result.maxX, 0)
        XCTAssertGreaterThanOrEqual(result.minX, screen.minX + 8)
    }

    func testSmallScreenBoundsTallAndWideContent() {
        let screen = NSRect(x: 100, y: 100, width: 320, height: 380)
        let anchor = NSRect(x: 280, y: 480, width: 100, height: 24)
        let result = PanelPlacement.frame(anchor: anchor, desiredSize: NSSize(width: 390, height: 900), visibleFrame: screen)
        XCTAssertTrue(screen.contains(result))
        XCTAssertLessThan(result.height, 380)
        XCTAssertEqual(result.width, 304)
        XCTAssertGreaterThanOrEqual(result.minY, screen.minY + 8)
    }
}

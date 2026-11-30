import XCTest
@testable import QuotaBar

final class QuotaStyleTests: XCTestCase {
    func testExhaustedBarIsFullInBothDisplayModes() {
        for showsRemaining in [true, false] {
            XCTAssertEqual(QuotaStyle.barFraction(100, showsRemaining: showsRemaining), 1)
            XCTAssertEqual(QuotaStyle.barFraction(99.6, showsRemaining: showsRemaining), 1)
        }
    }

    func testExhaustionMatchesDisplayedZeroIncludingRoundingBoundary() {
        for used in [100.0, 99.6, 99.5001] {
            XCTAssertTrue(QuotaStyle.isExhausted(used))
            XCTAssertEqual(UsageWindow(usedPercent: used, resetsAt: nil).percent(remaining: true), 0)
        }
        XCTAssertFalse(QuotaStyle.isExhausted(99.5))
        XCTAssertFalse(QuotaStyle.isExhausted(99.4))
        XCTAssertEqual(UsageWindow(usedPercent: 99.5, resetsAt: nil).percent(remaining: true), 1)
        XCTAssertEqual(QuotaStyle.barFraction(99.5, showsRemaining: true), 0.005, accuracy: 0.000001)
    }

    func testExhaustedQuotaIsRedEvenWhenRedThresholdIsZero() {
        let thresholds = WarningThresholds(yellow: 25, red: 0)
        XCTAssertEqual(QuotaStyle.levelFor(99.6, thresholds: thresholds), .red)
        XCTAssertEqual(QuotaStyle.levelFor(99.5, thresholds: thresholds), .yellow)
        XCTAssertEqual(QuotaStyle.levelFor(60, thresholds: thresholds), .green)
    }

    func testNonExhaustedBarsKeepTheirActualFraction() {
        XCTAssertEqual(QuotaStyle.barFraction(0, showsRemaining: false), 0)
        XCTAssertEqual(QuotaStyle.barFraction(0, showsRemaining: true), 1)
        XCTAssertEqual(QuotaStyle.barFraction(75, showsRemaining: false), 0.75)
        XCTAssertEqual(QuotaStyle.barFraction(75, showsRemaining: true), 0.25)
    }

    func testRedMatchesWindowsRGB() {
        let color = QuotaLevel.red.nsColor
        XCTAssertEqual(color.redComponent, 216.0 / 255, accuracy: 0.000001)
        XCTAssertEqual(color.greenComponent, 67.0 / 255, accuracy: 0.000001)
        XCTAssertEqual(color.blueComponent, 21.0 / 255, accuracy: 0.000001)
    }
}

import XCTest
@testable import QuotaBar

final class PanelDismissalTests: XCTestCase {
    let panel = NSRect(x: 100, y: 100, width: 390, height: 600)
    let anchor = NSRect(x: 300, y: 710, width: 246, height: 24)

    func testClickThatOpenedPanelCannotImmediatelyDismissIt() {
        XCTAssertFalse(PanelDismissal.shouldClose(point: .zero, eventTime: 99, openedAt: 100,
            panelFrame: panel, anchorFrame: anchor, menuTracking: false))
        XCTAssertFalse(PanelDismissal.shouldClose(point: .zero, eventTime: 100, openedAt: 100,
            panelFrame: panel, anchorFrame: anchor, menuTracking: false))
    }

    func testStatusBarAndPanelClicksStayOpenRegardlessOfWindowIdentity() {
        for point in [NSPoint(x: 320, y: 720), NSPoint(x: 120, y: 200)] {
            XCTAssertFalse(PanelDismissal.shouldClose(point: point, eventTime: 101, openedAt: 100,
                panelFrame: panel, anchorFrame: anchor, menuTracking: false))
        }
    }

    func testOptionAndIntervalMenusDoNotCloseParentPanel() {
        XCTAssertFalse(PanelDismissal.shouldClose(point: .zero, eventTime: 101, openedAt: 100,
            panelFrame: panel, anchorFrame: anchor, menuTracking: true))
    }

    func testLaterOutsideClickClosesPanel() {
        XCTAssertTrue(PanelDismissal.shouldClose(point: .zero, eventTime: 101, openedAt: 100,
            panelFrame: panel, anchorFrame: anchor, menuTracking: false))
    }
}

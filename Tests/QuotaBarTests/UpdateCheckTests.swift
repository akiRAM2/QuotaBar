import XCTest
@testable import QuotaBar

final class UpdateCheckTests: XCTestCase {
    func testParsesProjectTagStyle() {
        let cases: [(String, Int, Int, Int)] = [
            ("v1.0", 1, 0, 0),
            ("v1.0.1", 1, 0, 1),
            ("v1.0.7", 1, 0, 7),
            ("v1.0.10", 1, 0, 10),
            ("v1.1", 1, 1, 0),
            ("v1.1.0", 1, 1, 0),
            ("v2.0.3", 2, 0, 3),
            ("1.0.7", 1, 0, 7),
            ("V2", 2, 0, 0),
        ]
        for (tag, major, minor, patch) in cases {
            XCTAssertEqual(UpdateCheck.parseTag(tag), AppVersion(major: major, minor: minor, patch: patch), "Failed for \(tag)")
        }
    }

    func testRejectsTagsThatAreNotVersions() {
        for tag in [nil, "", "  ", "latest", "v1.x", "vv1.0", "1..0", "1.0.", "1.0.0.0", "v1.0.7-beta.1"] {
            XCTAssertNil(UpdateCheck.parseTag(tag), "Expected nil for \(String(describing: tag))")
        }
    }

    func testTagRoundTripsWithParse() {
        let v = AppVersion(major: 1, minor: 0, patch: 7)
        XCTAssertEqual(v.tag, "v1.0.7")
        XCTAssertEqual(UpdateCheck.parseTag(v.tag), v)
    }

    private func releaseJSON(tag: String, url: String? = nil, prerelease: Bool = false, draft: Bool = false) -> Data {
        let htmlURL = url ?? "https://github.com/akiRAM2/QuotaBar/releases/tag/\(tag)"
        let json = """
        {"tag_name":"\(tag)","html_url":"\(htmlURL)","prerelease":\(prerelease),"draft":\(draft)}
        """
        return Data(json.utf8)
    }

    func testReportsOnlyNewerPublishedReleases() {
        let current = AppVersion(major: 1, minor: 0, patch: 7)
        let update = UpdateCheck.fromRelease(releaseJSON(tag: "v1.0.8"), current: current)
        XCTAssertNotNil(update)
        XCTAssertEqual(update?.tag, "v1.0.8")
        XCTAssertEqual(update?.page.absoluteString, "https://github.com/akiRAM2/QuotaBar/releases/tag/v1.0.8")

        XCTAssertNil(UpdateCheck.fromRelease(releaseJSON(tag: "v1.0.7"), current: current))
        XCTAssertNil(UpdateCheck.fromRelease(releaseJSON(tag: "v1.0.6"), current: current))
        XCTAssertNil(UpdateCheck.fromRelease(releaseJSON(tag: "v1.0.8", prerelease: true), current: current))
        XCTAssertNil(UpdateCheck.fromRelease(releaseJSON(tag: "v1.0.8", draft: true), current: current))
        XCTAssertNotNil(UpdateCheck.fromRelease(releaseJSON(tag: "v1.0.10"), current: current))
        XCTAssertNotNil(UpdateCheck.fromRelease(releaseJSON(tag: "v1.1.0"), current: current))
    }

    func testFallsBackToReleasesPageForUnexpectedLinks() {
        let current = AppVersion(major: 1, minor: 0, patch: 7)
        let evil = UpdateCheck.fromRelease(releaseJSON(tag: "v1.0.8", url: "https://example.com/evil"), current: current)
        XCTAssertEqual(evil?.page.absoluteString, "https://github.com/akiRAM2/QuotaBar/releases/latest")

        let httpOnly = UpdateCheck.fromRelease(releaseJSON(tag: "v1.0.8", url: "http://github.com/akiRAM2/QuotaBar/releases/tag/v1.0.8"), current: current)
        XCTAssertEqual(httpOnly?.page.absoluteString, "https://github.com/akiRAM2/QuotaBar/releases/latest")
    }
}

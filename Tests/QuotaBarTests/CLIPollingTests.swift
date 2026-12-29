import XCTest
@testable import QuotaBar

final class CLIPollingTests: XCTestCase {
    private let iso = ISO8601DateFormatter()

    func testClaudeNonInteractiveUsageAndTimeZones() throws {
        let now = iso.date(from: "2026-11-29T12:00:00Z")!
        let output = """
        You are currently using your subscription to power your Claude Code usage

        Current session: 2% used · resets Nov 30 at 1:49am (Asia/Tokyo)
        Current week (all models): 10% used · resets Dec 2 at 12am (UTC)
        Current week (Sonnet only): 90% used · resets Dec 2 at 12am (UTC)
        """
        let snapshot = try ClaudeUsageParser.parse(output, now: now)
        XCTAssertEqual(snapshot.fiveHour?.usedPercent, 2)
        XCTAssertEqual(snapshot.weekly?.usedPercent, 10)
        XCTAssertEqual(snapshot.fiveHour?.resetsAt, iso.date(from: "2026-11-29T16:49:00Z"))
        XCTAssertEqual(snapshot.weekly?.resetsAt, iso.date(from: "2026-12-02T00:00:00Z"))
    }

    func testClaudeResetAcrossYearBoundary() throws {
        let now = iso.date(from: "2026-12-31T20:00:00Z")!
        let reset = ClaudeUsageParser.resetDate("Jan 3 at 12pm (UTC)", now: now)
        XCTAssertEqual(reset, iso.date(from: "2027-01-03T12:00:00Z"))
        XCTAssertNil(ClaudeUsageParser.resetDate("unavailable", now: now))
    }

    func testClaudeParsesWeeklyResetWithExplicitYear() throws {
        let now = iso.date(from: "2026-12-26T05:50:00Z")! // 2026-12-26 14:50 +09:00
        let output = "Current week (all models): 4% used · day 2 of 7 · resets Jan 1, 2027, 7am (Asia/Tokyo)"
        let snapshot = try ClaudeUsageParser.parse(output, now: now)
        XCTAssertEqual(snapshot.weekly?.resetsAt, iso.date(from: "2026-12-31T22:00:00Z")) // 2027-01-01 07:00 +09:00
        XCTAssertNil(ClaudeUsageParser.resetDate("Jan 1, 2026, 7am (Asia/Tokyo)", now: now))
        XCTAssertNil(ClaudeUsageParser.resetDate("Jan 1, 0000, 7am (Asia/Tokyo)", now: now))
    }

    func testClaudeParsesSessionWithoutYearAndWeekWithYear() throws {
        let now = iso.date(from: "2026-12-28T11:00:00Z")! // 2026-12-28 20:00 +09:00
        let output = "Current session: 4% used · 2h 10m of 5h · resets Dec 28, 10:50pm (Asia/Tokyo)\r\n"
            + "Current week (all models): 6% used · day 3 of 7 · resets Jan 2, 2027, 8pm (Asia/Tokyo)\r\n"
        let snapshot = try ClaudeUsageParser.parse(output, now: now)
        XCTAssertEqual(snapshot.fiveHour?.resetsAt, iso.date(from: "2026-12-28T13:50:00Z")) // 2026-12-28 22:50 +09:00
        XCTAssertEqual(snapshot.weekly?.usedPercent, 6)
        XCTAssertEqual(snapshot.weekly?.resetsAt, iso.date(from: "2027-01-02T11:00:00Z")) // 2027-01-02 20:00 +09:00
    }

    func testClaudeParsesOutputWithElapsedSegmentBeforeReset() throws {
        let now = iso.date(from: "2026-12-14T14:30:00Z")!
        let output = "You are currently using your subscription to power your Claude Code usage\r\n\r\n"
            + "Current session: 64% used · 1h 44m of 5h · resets Dec 15, 2:30am (Asia/Tokyo)\r\n"
            + "Current week (all models): 70% used · day 6 of 7 · resets Dec 16, 9am (Asia/Tokyo)\r\n"
        let snapshot = try ClaudeUsageParser.parse(output, now: now)
        XCTAssertEqual(snapshot.fiveHour?.usedPercent, 64)
        XCTAssertEqual(snapshot.fiveHour?.resetsAt, iso.date(from: "2026-12-14T17:30:00Z"))
        XCTAssertEqual(snapshot.weekly?.usedPercent, 70)
        XCTAssertEqual(snapshot.weekly?.resetsAt, iso.date(from: "2026-12-16T00:00:00Z"))
    }

    func testClaudeParsesOutputWithElapsedSegmentAndNoReset() throws {
        let now = iso.date(from: "2026-12-14T14:30:00Z")!
        let output = "Current session: 0% used · 0m of 5h\n"
        let snapshot = try ClaudeUsageParser.parse(output, now: now)
        XCTAssertEqual(snapshot.fiveHour?.usedPercent, 0)
        XCTAssertNil(snapshot.fiveHour?.resetsAt)
        XCTAssertNil(snapshot.weekly)
    }

    func testClaudeMissingQuotaDoesNotBecomeZero() {
        XCTAssertThrowsError(try ClaudeUsageParser.parse("Authentication required"))
        XCTAssertThrowsError(try ClaudeUsageParser.parse("Current session: 150% used"))
    }

    func testAntigravityGroupsStaySeparateAndMissingResetIsUnknown() throws {
        let output = """
        Gemini Models\tWeekly Limit Remaining\t66%\t2026-12-07T04:55:43Z
        Gemini Models\tFive Hour Limit Remaining\t84%\t2026-11-30T09:55:43Z
        Claude and GPT models\tWeekly Limit Remaining\t100%\t1970-01-01T00:00:00Z
        Claude and GPT models\tFive Hour Limit Remaining\t100%\t1970-01-01T00:00:00Z
        """
        let snapshot = try AntigravityCLI.parse(output)
        XCTAssertEqual(snapshot.groups?.count, 2)
        XCTAssertEqual(snapshot.fiveHour?.usedPercent, 16)
        XCTAssertEqual(snapshot.weekly?.usedPercent, 34)
        let other = snapshot.selectingGroup("Claude and GPT models")
        XCTAssertEqual(other.fiveHour?.usedPercent, 0)
        XCTAssertNil(other.fiveHour?.resetsAt)
        XCTAssertEqual(other.weekly?.usedPercent, 0)
        XCTAssertEqual(snapshot.selectingGroup("unknown").fiveHour?.usedPercent, 16)
    }

    func testAntigravityUnknownWindowAndInvalidPercentAreNotDisplayed() {
        XCTAssertThrowsError(try AntigravityCLI.parse("Gemini Models\tDaily Remaining\t80%\t2026-12-07T04:55:43Z"))
        XCTAssertThrowsError(try AntigravityCLI.parse("Gemini Models\tWeekly Limit Remaining\t150%\t2026-12-07T04:55:43Z"))
        XCTAssertThrowsError(try AntigravityCLI.parse("Authentication required"))
    }
}

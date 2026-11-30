import XCTest
@testable import QuotaBar

final class ResetTooltipTests: XCTestCase {
    private let now = ISO8601DateFormatter().date(from: "2026-11-30T18:00:00Z")!

    func testResetTimeUsesLocalDateAndDistinguishesMissingAndExpiredStates() {
        let reset = now.addingTimeInterval(2 * 3600 + 28 * 60)
        let window = UsageWindow(usedPercent: 40, resetsAt: reset)
        XCTAssertEqual(UsageFormatting.resetTime(window, now: now, timeZone: TimeZone(identifier: "Asia/Tokyo")!), "12月1日 5:28")
        XCTAssertEqual(UsageFormatting.resetTime(window, now: now, timeZone: TimeZone(secondsFromGMT: 0)!), "11月30日 20:28")
        XCTAssertEqual(UsageFormatting.resetTime(nil, now: now), "未取得")
        XCTAssertEqual(UsageFormatting.resetTime(UsageWindow(usedPercent: 40, resetsAt: nil), now: now), "リセット時刻は未提供")
        for reset in [now, now.addingTimeInterval(-1)] {
            XCTAssertEqual(UsageFormatting.resetTime(UsageWindow(usedPercent: 40, resetsAt: reset), now: now), "リセット済み・更新待ち")
        }
    }

    func testTooltipContainsOnlyVisibleServicesResetTimesInDisplayOrder() async {
        await MainActor.run {
            let model = UsageModel(preview: true)
            model.setConfiguration(PollingConfiguration(isEnabled: false), for: .antigravity)
            model.moveProvider(.claude, to: 0)
            let sections = model.resetTooltip.components(separatedBy: "\n\n")
            XCTAssertEqual(sections.count, 2)
            XCTAssertTrue(sections[0].hasPrefix("Claude Code\n"))
            XCTAssertTrue(sections[1].hasPrefix("Codex\n"))
            XCTAssertEqual(model.resetTooltip.components(separatedBy: "5時間リセット").count - 1, 2)
            XCTAssertEqual(model.resetTooltip.components(separatedBy: "週間リセット").count - 1, 2)
            for excluded in ["Antigravity", "%", "残量", "自動更新", "クリック", "分ごと"] {
                XCTAssertFalse(model.resetTooltip.contains(excluded))
            }
            let remaining = model.resetTooltip
            model.showsRemaining = false
            model.setYellowThreshold(50)
            XCTAssertEqual(model.resetTooltip, remaining)
        }
    }

    func testTooltipUsesSelectedAntigravityGroupAndFallsBackWithItsTimes() async {
        await MainActor.run {
            let model = UsageModel(preview: true)
            XCTAssertTrue(model.resetTooltip.contains("Antigravity（Gemini Models）"))
            let group = UsageQuotaGroup(name: "Claude/GPT Models",
                fiveHour: UsageWindow(usedPercent: 40, resetsAt: now.addingTimeInterval(7200)),
                weekly: nil)
            model.antigravity?.groups?.append(group)
            model.now = now
            model.antigravityGroup = group.name
            let selected = model.resetTooltip.components(separatedBy: "\n\n").last!
            XCTAssertEqual(selected, "Antigravity（Claude/GPT Models）\n"
                + "  5時間リセット  \(UsageFormatting.resetTime(group.fiveHour, now: now))\n"
                + "  週間リセット  未取得")
            model.antigravityGroup = "removed group"
            let fallback = model.resetTooltip.components(separatedBy: "\n\n").last!
            XCTAssertTrue(fallback.hasPrefix("Antigravity（Gemini Models）\n"))
            let first = model.antigravity!.groups!.first!
            XCTAssertTrue(fallback.contains(UsageFormatting.resetTime(first.fiveHour, now: now)))
        }
    }

    func testTooltipWithoutGroupsUsesProviderNameAndSnapshotWindows() async {
        await MainActor.run {
            let model = UsageModel(preview: true)
            model.antigravity?.groups = nil
            let section = model.resetTooltip.components(separatedBy: "\n\n").last!
            XCTAssertTrue(section.hasPrefix("Antigravity\n"))
            XCTAssertTrue(section.contains(UsageFormatting.resetTime(model.antigravity?.fiveHour, now: model.now)))
        }
    }

    func testTooltipDistinguishesUnavailableResetTimesAndAgesWithTheClock() async {
        await MainActor.run {
            let model = UsageModel(preview: true)
            model.now = now
            model.codex = UsageSnapshot(provider: .codex,
                fiveHour: UsageWindow(usedPercent: 20, resetsAt: now.addingTimeInterval(1)),
                weekly: UsageWindow(usedPercent: 30, resetsAt: nil), updatedAt: now)
            model.claude = nil
            XCTAssertTrue(model.resetTooltip.contains("週間リセット  リセット時刻は未提供"))
            XCTAssertTrue(model.resetTooltip.contains("Claude Code\n  5時間リセット  未取得\n  週間リセット  未取得"))
            XCTAssertFalse(model.resetTooltip.contains("リセット済み・更新待ち"))
            model.now = now.addingTimeInterval(1)
            XCTAssertTrue(model.resetTooltip.contains("Codex\n  5時間リセット  リセット済み・更新待ち"))
        }
    }

    func testTooltipExplainsHowToRestoreHiddenServices() async {
        await MainActor.run {
            let model = UsageModel(preview: true)
            for provider in Provider.allCases {
                model.setConfiguration(PollingConfiguration(isEnabled: false), for: provider)
            }
            XCTAssertEqual(model.resetTooltip, "QuotaBar：全サービスを非表示中。クリックして表示設定を変更できます。")
        }
    }
}

import XCTest
import AppKit
@testable import QuotaBar

final class ResetTooltipTests: XCTestCase {
    private let now = ISO8601DateFormatter().date(from: "2026-11-30T18:00:00Z")!

    func testResetTimeFormatsCountdownAndDistinguishesMissingAndExpiredStates() {
        let examples: [(TimeInterval, String)] = [
            (1, "あと1分でリセット"),
            (45 * 60, "あと45分でリセット"),
            (2 * 3600 + 28 * 60, "あと2時間28分でリセット"),
            (86400, "あと1日0時間0分でリセット"),
            (3 * 86400 + 7 * 3600 + 30 * 60, "あと3日7時間30分でリセット")
        ]
        for (seconds, expected) in examples {
            let window = UsageWindow(usedPercent: 40, resetsAt: now.addingTimeInterval(seconds))
            XCTAssertEqual(UsageFormatting.resetTime(window, now: now), expected)
        }
        XCTAssertEqual(UsageFormatting.resetTime(nil, now: now), "未取得")
        XCTAssertEqual(UsageFormatting.resetTime(UsageWindow(usedPercent: 40, resetsAt: nil), now: now), "リセット時刻は未提供")
        for reset in [now, now.addingTimeInterval(-1)] {
            XCTAssertEqual(UsageFormatting.resetTime(UsageWindow(usedPercent: 40, resetsAt: reset), now: now), "リセット済み・更新待ち")
        }
    }

    func testTooltipContainsOnlyVisibleServicesCountdownsInDisplayOrder() async {
        await MainActor.run {
            let model = UsageModel(preview: true)
            model.setConfiguration(PollingConfiguration(isEnabled: false), for: .antigravity)
            model.moveProvider(.claude, to: 0)
            let sections = model.resetTooltip.components(separatedBy: "\n\n")
            XCTAssertEqual(sections.count, 2)
            XCTAssertTrue(sections[0].hasPrefix("Claude Code\n"))
            XCTAssertTrue(sections[1].hasPrefix("Codex\n"))
            XCTAssertEqual(model.resetTooltip.components(separatedBy: "  5時間  あと").count - 1, 2)
            XCTAssertEqual(model.resetTooltip.components(separatedBy: "  週間  あと").count - 1, 2)
            XCTAssertEqual(model.resetTooltip.components(separatedBy: "分でリセット").count - 1, 4)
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
                + "  5時間  \(UsageFormatting.resetTime(group.fiveHour, now: now))\n"
                + "  週間  未取得")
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
            XCTAssertTrue(model.resetTooltip.contains("週間  リセット時刻は未提供"))
            XCTAssertTrue(model.resetTooltip.contains("Claude Code\n  5時間  未取得\n  週間  未取得"))
            XCTAssertFalse(model.resetTooltip.contains("リセット済み・更新待ち"))
            model.now = now.addingTimeInterval(1)
            XCTAssertTrue(model.resetTooltip.contains("Codex\n  5時間  リセット済み・更新待ち"))
        }
    }
    func testCountdownRoundsUpAtMinuteHourAndDayBoundaries() {
        let examples: [(TimeInterval, String)] = [
            (60, "あと1分でリセット"),
            (60.1, "あと2分でリセット"),
            (3599.1, "あと1時間0分でリセット"),
            (3600, "あと1時間0分でリセット"),
            (3600.1, "あと1時間1分でリセット"),
            (86399.1, "あと1日0時間0分でリセット"),
            (86400.1, "あと1日0時間1分でリセット")
        ]
        for (seconds, expected) in examples {
            XCTAssertEqual(UsageFormatting.resetTime(
                UsageWindow(usedPercent: 40, resetsAt: now.addingTimeInterval(seconds)), now: now), expected)
        }
        // The details panel retains its existing compact day format.
        XCTAssertEqual(UsageFormatting.countdown(now.addingTimeInterval(3 * 86400 + 7 * 3600 + 30 * 60), now: now), "あと3日7時間")
    }

    func testNativeTooltipRecalculatesAtPresentationWithoutWaitingForPolling() async {
        await MainActor.run {
            let model = UsageModel(preview: true)
            model.now = now
            model.setConfiguration(PollingConfiguration(isEnabled: false), for: .claude)
            model.setConfiguration(PollingConfiguration(isEnabled: false), for: .antigravity)
            model.codex = UsageSnapshot(provider: .codex,
                fiveHour: UsageWindow(usedPercent: 40, resetsAt: Date().addingTimeInterval(3600)),
                weekly: nil, updatedAt: now)
            let delegate = AppDelegate(model: model)
            let tip = delegate.view(NSView(), stringForToolTip: 0, point: .zero, userData: nil)
            XCTAssertEqual(tip, "Codex\n  5時間  あと1時間0分でリセット\n  週間  未取得")
            XCTAssertEqual(model.now, now)
            XCTAssertNotEqual(tip, model.resetTooltip)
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

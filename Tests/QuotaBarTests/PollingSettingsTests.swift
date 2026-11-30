import XCTest
@testable import QuotaBar

final class PollingSettingsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testHiddenOrDisabledServicesNeverBecomeAutomaticallyDue() {
        let schedule = PollingSchedule()
        XCTAssertFalse(schedule.isDue(.codex, configuration: PollingConfiguration(isVisible: false), inFlight: [], now: now))
        XCTAssertFalse(schedule.isDue(.claude, configuration: PollingConfiguration(isEnabled: false), inFlight: [], now: now))
        XCTAssertTrue(schedule.isDue(.antigravity, configuration: PollingConfiguration(), inFlight: [], now: now))
    }

    func testEachServiceUsesItsOwnIntervalAndDoesNotOverlap() {
        var schedule = PollingSchedule()
        for provider in Provider.allCases { schedule.didStart(provider, at: now) }
        let oneMinute = PollingConfiguration(intervalMinutes: 1)
        let thirtyMinutes = PollingConfiguration(intervalMinutes: 30)
        let later = now.addingTimeInterval(60)
        XCTAssertTrue(schedule.isDue(.codex, configuration: oneMinute, inFlight: [], now: later))
        XCTAssertFalse(schedule.isDue(.claude, configuration: PollingConfiguration(), inFlight: [], now: later))
        XCTAssertFalse(schedule.isDue(.antigravity, configuration: thirtyMinutes, inFlight: [], now: later))
        XCTAssertFalse(schedule.isDue(.codex, configuration: oneMinute, inFlight: [.codex], now: later))
        schedule.didStart(.codex, at: later)
        XCTAssertFalse(schedule.isDue(.codex, configuration: oneMinute, inFlight: [], now: now.addingTimeInterval(119)))
        XCTAssertTrue(schedule.isDue(.codex, configuration: oneMinute, inFlight: [], now: now.addingTimeInterval(120)))
    }

    func testChangingIntervalReschedulesWithoutResettingOtherServices() {
        var schedule = PollingSchedule()
        schedule.didStart(.codex, at: now)
        schedule.didStart(.claude, at: now)
        let later = now.addingTimeInterval(600)
        XCTAssertFalse(schedule.isDue(.codex, configuration: PollingConfiguration(intervalMinutes: 30), inFlight: [], now: later))
        XCTAssertTrue(schedule.isDue(.claude, configuration: PollingConfiguration(), inFlight: [], now: later))
        XCTAssertTrue(schedule.isDue(.codex, configuration: PollingConfiguration(intervalMinutes: 5), inFlight: [], now: later))
    }

    func testFailedAttemptsStillWaitForNextInterval() {
        var schedule = PollingSchedule()
        schedule.didStart(.claude, at: now)
        XCTAssertFalse(schedule.isDue(.claude, configuration: PollingConfiguration(), inFlight: [], now: now.addingTimeInterval(35)))
        XCTAssertTrue(schedule.isDue(.claude, configuration: PollingConfiguration(), inFlight: [], now: now.addingTimeInterval(600)))
    }

    func testCombinedSwitchAndIntervalPersistTogether() throws {
        var preferences = PollingPreferences()
        preferences.set(PollingConfiguration(isVisible: false, intervalMinutes: 30), for: .codex)
        preferences.set(PollingConfiguration(isEnabled: false, intervalMinutes: 5), for: .claude)
        let restored = try JSONDecoder().decode(PollingPreferences.self, from: JSONEncoder().encode(preferences))
        var codex = restored.configuration(for: .codex)
        XCTAssertFalse(codex.canAutomaticallyRefresh)
        XCTAssertFalse(codex.isEnabled)
        XCTAssertEqual(codex.intervalMinutes, 30)
        codex.isVisible = true
        XCTAssertTrue(codex.canAutomaticallyRefresh)
        XCTAssertFalse(restored.configuration(for: .claude).isEnabled)
        XCTAssertEqual(restored.configuration(for: .claude).intervalMinutes, 5)
        XCTAssertEqual(restored.configuration(for: .antigravity), PollingConfiguration())
    }

    func testLegacySettingsMigrateToOneSwitchUsingVisibility() throws {
        let data = Data(#"{"services":{"codex":{"isVisible":true,"isEnabled":false,"intervalMinutes":5},"claude":{"isVisible":false,"isEnabled":true,"intervalMinutes":30}}}"#.utf8)
        let preferences = try JSONDecoder().decode(PollingPreferences.self, from: data)
        XCTAssertTrue(preferences.configuration(for: .codex).canAutomaticallyRefresh)
        XCTAssertTrue(preferences.configuration(for: .codex).isVisible)
        XCTAssertEqual(preferences.configuration(for: .codex).intervalMinutes, 5)
        XCTAssertFalse(preferences.configuration(for: .claude).isVisible)
        XCTAssertFalse(preferences.configuration(for: .claude).canAutomaticallyRefresh)
    }

    func testInvalidStoredIntervalFallsBackWithoutEnablingHiddenService() throws {
        let data = Data(#"{"services":{"codex":{"isVisible":false,"isEnabled":true,"intervalMinutes":0}}}"#.utf8)
        let preferences = try JSONDecoder().decode(PollingPreferences.self, from: data)
        XCTAssertEqual(preferences.configuration(for: .codex).intervalMinutes, 10)
        XCTAssertFalse(preferences.configuration(for: .codex).canAutomaticallyRefresh)
    }

    func testMenuShrinksAndAlwaysKeepsAccessToSettings() async {
        await MainActor.run {
            let model = UsageModel(preview: true)
            model.setConfiguration(PollingConfiguration(isVisible: false), for: .antigravity)
            XCTAssertEqual(model.visibleProviders, [.codex, .claude])
            XCTAssertEqual(StatusBarArtwork.size(for: model).width, 164)
            for provider in Provider.allCases { model.setConfiguration(PollingConfiguration(isVisible: false), for: provider) }
            XCTAssertTrue(model.visibleProviders.isEmpty)
            XCTAssertEqual(StatusBarArtwork.size(for: model).width, 26)
            XCTAssertTrue(model.statusTitle.contains("クリック"))
        }
    }

    func testStaleMarkerRespectsPerServiceInterval() async {
        await MainActor.run {
            let model = UsageModel(preview: true)
            model.setConfiguration(PollingConfiguration(intervalMinutes: 30), for: .claude)
            model.now = model.codex!.updatedAt.addingTimeInterval(1200)
            XCTAssertTrue(model.isStale(.codex))
            XCTAssertFalse(model.isStale(.claude))
        }
    }
}

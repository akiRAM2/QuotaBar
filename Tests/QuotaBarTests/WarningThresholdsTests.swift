import XCTest
@testable import QuotaBar

final class WarningThresholdsTests: XCTestCase {
    func testCustomThresholdsUseInclusiveRemainingBoundaries() {
        let thresholds = WarningThresholds(yellow: 45, red: 20)
        XCTAssertEqual(QuotaLevel.forRemaining(45.01, thresholds: thresholds), .green)
        XCTAssertEqual(QuotaLevel.forRemaining(45, thresholds: thresholds), .yellow)
        XCTAssertEqual(QuotaLevel.forRemaining(20.01, thresholds: thresholds), .yellow)
        XCTAssertEqual(QuotaLevel.forRemaining(20, thresholds: thresholds), .red)
        XCTAssertEqual(QuotaLevel.forRemaining(0, thresholds: thresholds), .red)
    }

    func testEditsKeepThresholdsOrderedAndWithinPercentageRange() {
        let original = WarningThresholds()
        XCTAssertEqual(original.settingYellow(0), WarningThresholds(yellow: 11, red: 10))
        XCTAssertEqual(original.settingRed(100), WarningThresholds(yellow: 25, red: 24))
        XCTAssertEqual(original.settingRed(-1).red, 0)
        XCTAssertEqual(original.settingYellow(101).yellow, 100)
    }

    func testInvalidStoredThresholdsAreNormalized() throws {
        let data = Data(#"{"yellow":-2,"red":200}"#.utf8)
        let thresholds = try JSONDecoder().decode(WarningThresholds.self, from: data)
        XCTAssertEqual(thresholds, WarningThresholds(yellow: 1, red: 0))
        XCTAssertEqual(QuotaLevel.forRemaining(0, thresholds: thresholds), .red)
        XCTAssertEqual(QuotaLevel.forRemaining(1, thresholds: thresholds), .yellow)
        XCTAssertEqual(QuotaLevel.forRemaining(1.01, thresholds: thresholds), .green)
    }

    func testSettingsSurviveModelReloadAndPreviewDoesNotOverwriteThem() async {
        await MainActor.run {
            let suite = "QuotaBar-warning-tests-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let model = UsageModel(defaults: defaults)
            XCTAssertEqual(model.warningThresholds, WarningThresholds())
            model.setYellowThreshold(45)
            model.setRedThreshold(20)
            model.setConfiguration(PollingConfiguration(intervalMinutes: 15), for: .codex)
            model.setConfiguration(PollingConfiguration(intervalMinutes: 20), for: .claude)

            let preview = UsageModel(preview: true, defaults: defaults)
            preview.setYellowThreshold(70)
            preview.setRedThreshold(50)

            let restored = UsageModel(defaults: defaults)
            XCTAssertEqual(restored.warningThresholds, WarningThresholds(yellow: 45, red: 20))
            XCTAssertEqual(restored.configuration(for: .codex).intervalMinutes, 15)
            XCTAssertEqual(restored.configuration(for: .claude).intervalMinutes, 20)
            restored.showsRemaining.toggle()
            XCTAssertEqual(restored.warningThresholds, model.warningThresholds)
        }
    }
}

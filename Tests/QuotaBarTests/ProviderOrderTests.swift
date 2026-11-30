import XCTest
@testable import QuotaBar

final class ProviderOrderTests: XCTestCase {
    func testMissingAndEmptyOrderUseCanonicalProviders() {
        XCTAssertEqual(ProviderOrder.normalized(nil), [.codex, .claude, .antigravity])
        XCTAssertEqual(ProviderOrder.normalized([]), [.codex, .claude, .antigravity])
    }

    func testUnknownDuplicateAndMissingKeysAreNormalized() {
        XCTAssertEqual(ProviderOrder.normalized(["unknown", "CLAUDE", "claude"]), [.claude, .codex, .antigravity])
        XCTAssertEqual(ProviderOrder.normalized(["antigravity", "codex", "antigravity", "unknown"]), [.antigravity, .codex, .claude])
        XCTAssertEqual(ProviderOrder.normalized(["unknown"]), Provider.allCases)
    }

    func testOrderPersistsAndPreviewDoesNotOverwriteIt() async {
        await MainActor.run {
            let suite = "QuotaBarTests.Order.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let model = UsageModel(defaults: defaults)
            XCTAssertEqual(model.providerOrder, Provider.allCases)
            model.setProviderOrder([.claude, .antigravity, .codex])
            XCTAssertEqual(defaults.stringArray(forKey: "serviceOrder"), ["claude", "antigravity", "codex"])
            let restored = UsageModel(defaults: UserDefaults(suiteName: suite)!)
            XCTAssertEqual(restored.providerOrder, [.claude, .antigravity, .codex])
            let preview = UsageModel(preview: true, defaults: defaults)
            XCTAssertEqual(preview.providerOrder, Provider.allCases)
            preview.moveProvider(.antigravity, to: 0)
            XCTAssertEqual(UsageModel(defaults: defaults).providerOrder, restored.providerOrder)
        }
    }

    func testStoredAndAssignedOrdersNormalizeWithoutLosingServices() async {
        await MainActor.run {
            let suite = "QuotaBarTests.Order.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            defaults.set(["unknown", "ANTIGRAVITY", "antigravity"], forKey: "serviceOrder")
            let model = UsageModel(defaults: defaults)
            XCTAssertEqual(model.providerOrder, [.antigravity, .codex, .claude])
            model.setProviderOrder([.claude, .claude])
            XCTAssertEqual(model.providerOrder, [.claude, .codex, .antigravity])
            XCTAssertEqual(UsageModel(defaults: defaults).providerOrder, model.providerOrder)
            model.setProviderOrder([])
            XCTAssertEqual(model.providerOrder, Provider.allCases)
        }
    }

    func testMovesUpdateVisibleProvidersAndTooltipAndClampIndices() async {
        await MainActor.run {
            let model = UsageModel(preview: true)
            model.moveProvider(.claude, to: 0)
            XCTAssertEqual(model.providerOrder, [.claude, .codex, .antigravity])
            XCTAssertEqual(model.visibleProviders, model.providerOrder)
            model.setConfiguration(PollingConfiguration(isEnabled: false), for: .codex)
            XCTAssertEqual(model.visibleProviders, [.claude, .antigravity])
            XCTAssertTrue(model.statusTitle.hasPrefix("Claude Code"))
            model.moveProvider(.antigravity, to: Int.min)
            XCTAssertEqual(model.providerOrder, [.antigravity, .claude, .codex])
            XCTAssertEqual(model.visibleProviders, [.antigravity, .claude])
            XCTAssertTrue(model.statusTitle.hasPrefix("Antigravity"))
            model.moveProvider(.antigravity, to: Int.max)
            XCTAssertEqual(model.providerOrder, [.claude, .codex, .antigravity])
            model.setConfiguration(PollingConfiguration(), for: .codex)
            XCTAssertEqual(model.visibleProviders, [.claude, .codex, .antigravity])
        }
    }

    func testMixedCardHeightsSwapAtMidpointWithoutOscillating() async {
        await MainActor.run {
            let model = UsageModel(preview: true)
            let heights: [Provider: CGFloat] = [.codex: 240, .claude: 60, .antigravity: 280]
            // Claude's original midpoint is 240 + 17 + 30 = 287.
            model.updateProviderDrag(.codex, startY: 30, pointerY: 287, heights: heights)
            XCTAssertEqual(model.providerOrder, Provider.allCases)
            model.updateProviderDrag(.codex, startY: 30, pointerY: 288, heights: heights)
            XCTAssertEqual(model.providerOrder, [.claude, .codex, .antigravity])
            for y in [288.0, 287.0, 289.0, 286.0] {
                model.updateProviderDrag(.codex, startY: 30, pointerY: y, heights: heights)
                XCTAssertEqual(model.providerOrder, [.claude, .codex, .antigravity])
                let layout = ProviderCardLayout(order: model.providerOrder, heights: heights)
                XCTAssertEqual(layout.top(of: .codex) + model.providerDrag!.offset(in: layout), y - 30)
            }
            // A deliberate move back crosses the new midpoint of Claude (30).
            model.updateProviderDrag(.codex, startY: 30, pointerY: 29, heights: heights)
            XCTAssertEqual(model.providerOrder, Provider.allCases)
            model.finishProviderDrag()
            // A short card can move through both tall cards in a single event.
            model.updateProviderDrag(.claude, startY: 280, pointerY: -1, heights: heights)
            XCTAssertEqual(model.providerOrder, [.claude, .codex, .antigravity])
            model.updateProviderDrag(.claude, startY: 280, pointerY: 1000, heights: heights)
            XCTAssertEqual(model.providerOrder, [.codex, .antigravity, .claude])
        }
    }

    func testEscapeRestoresOriginalPersistedOrderAndCannotRestartUntilMouseUp() async {
        await MainActor.run {
            let suite = "QuotaBarTests.Order.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let model = UsageModel(defaults: defaults)
            model.setProviderOrder([.claude, .codex, .antigravity])
            let heights: [Provider: CGFloat] = [.codex: 240, .claude: 60, .antigravity: 280]
            model.updateProviderDrag(.claude, startY: 30, pointerY: 1000, heights: heights)
            XCTAssertEqual(model.providerOrder, [.codex, .antigravity, .claude])
            XCTAssertTrue(model.cancelProviderDrag())
            XCTAssertNil(model.providerDrag)
            XCTAssertEqual(model.providerOrder, [.claude, .codex, .antigravity])
            XCTAssertEqual(UsageModel(defaults: defaults).providerOrder, model.providerOrder)
            model.updateProviderDrag(.claude, startY: 30, pointerY: 1000, heights: heights)
            XCTAssertEqual(model.providerOrder, [.claude, .codex, .antigravity])
            model.finishProviderDrag()
            XCTAssertFalse(model.cancelProviderDrag())
            model.updateProviderDrag(.claude, startY: 30, pointerY: 1000, heights: heights)
            XCTAssertEqual(model.providerOrder, [.codex, .antigravity, .claude])
            model.finishProviderDrag()
            XCTAssertEqual(UsageModel(defaults: defaults).providerOrder, model.providerOrder)
        }
    }
}

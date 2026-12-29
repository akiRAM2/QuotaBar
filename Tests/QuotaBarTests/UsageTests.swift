import XCTest
@testable import QuotaBar

final class UsageTests: XCTestCase {
    func testRemainingQuotaColorBoundaries() {
        XCTAssertEqual(QuotaLevel.forRemaining(100), .green)
        XCTAssertEqual(QuotaLevel.forRemaining(25.01), .green)
        XCTAssertEqual(QuotaLevel.forRemaining(25), .yellow)
        XCTAssertEqual(QuotaLevel.forRemaining(10.01), .yellow)
        XCTAssertEqual(QuotaLevel.forRemaining(10), .red)
        XCTAssertEqual(QuotaLevel.forRemaining(0), .red)
    }
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("quotabar-test-\(UUID())")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
    func testCodexChoosesCodexBucketAndMatchesDurationInsteadOfPosition() throws {
        let snapshot = try UsageSnapshot.codex([
            "rateLimits": ["primary": ["usedPercent": 99, "windowDurationMins": 300]],
            "rateLimitsByLimitId": ["codex": [
                "primary": ["usedPercent": 61, "windowDurationMins": 10_080, "resetsAt": 1_900_000_000],
                "secondary": ["usedPercent": 12, "windowDurationMins": 300, "resetsAt": 1_900_000_000]
            ]]
        ], now: now)
        XCTAssertEqual(snapshot.fiveHour?.usedPercent, 12)
        XCTAssertEqual(snapshot.weekly?.usedPercent, 61)
    }
    func testUnexpectedWindowIsNotMislabeledFiveHour() {
        XCTAssertThrowsError(try UsageSnapshot.codex(["rateLimits": ["primary": ["usedPercent": 25, "windowDurationMins": 15]]]))
    }
    func testMissingWindowDoesNotBecomeZero() {
        let value = UsageSnapshot.claude(["rate_limits": ["five_hour": ["used_percentage": 0, "resets_at": 1_900_000_000]]], now: now)
        XCTAssertEqual(value?.fiveHour?.usedPercent, 0)
        XCTAssertNil(value?.weekly)
        XCTAssertEqual(UsageFormatting.percentage(value?.weekly), "—")
        XCTAssertNil(UsageSnapshot.claude(["rate_limits": NSNull()]))
        XCTAssertNil(UsageSnapshot.claude(["rate_limits": [:]]))
    }
    func testMalformedPercentagesAndBooleanAreRejected() {
        for value: Any in [true, -1.0, "25", NSNull()] {
            XCTAssertNil(UsageWindow.parse(["used_percentage": value], percentKey: "used_percentage", resetKey: "resets_at"))
        }
    }
    func testResetDoesNotShowOldPercentageOrAssumeZero() {
        let window = UsageWindow(usedPercent: 93, resetsAt: now)
        XCTAssertNil(window.percent(remaining: false, at: now))
        XCTAssertEqual(UsageFormatting.percentage(window, now: now), "—")
        XCTAssertEqual(UsageFormatting.countdown(now, now: now), "リセット済み・更新待ち")
    }
    func testRemainingAndCountdown() {
        let window = UsageWindow(usedPercent: 23.6, resetsAt: now.addingTimeInterval(7200))
        XCTAssertEqual(window.percent(remaining: true, at: now), 76)
        XCTAssertEqual(UsageFormatting.countdown(window.resetsAt, now: now), "あと2時間0分")
    }
    func testBridgeStoresOnlyQuotaAndDoesNotEraseOnAbsentRateLimits() throws {
        let store = UsageStore(directory: try directory())
        let input = Data("{\"rate_limits\":{\"five_hour\":{\"used_percentage\":35,\"resets_at\":1900000000}},\"secret\":\"not-to-be-stored\",\"transcript_path\":\"private\"}".utf8)
        XCTAssertNotNil(ClaudeBridge.receive(input: input, store: store))
        XCTAssertNil(ClaudeBridge.receive(input: Data("{}".utf8), store: store))
        XCTAssertEqual(store.read(.claude)?.fiveHour?.usedPercent, 35)
        let url = store.directory.appendingPathComponent("claude.json")
        let saved = try String(contentsOf: url)
        XCTAssertFalse(saved.contains("not-to-be-stored")); XCTAssertFalse(saved.contains("transcript"))
        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        XCTAssertEqual(permissions, 0o600)
    }
    func testInstallIsIdempotentAndRestoresExistingStatusline() throws {
        let dir = try directory(), settings = dir.appendingPathComponent("settings.json")
        let initial: [String: Any] = ["sandbox": ["enabled": true], "statusLine": ["type": "command", "command": "printf 'my old line'", "padding": 2]]
        try JSONSerialization.data(withJSONObject: initial).write(to: settings)
        let installer = BridgeInstaller(settingsURL: settings, storeDirectory: dir.appendingPathComponent("store"), executablePath: "/tmp/a path/QuotaBar")
        try installer.install(); XCTAssertTrue(installer.isInstalled)
        let once = try Data(contentsOf: settings)
        try installer.install(); XCTAssertEqual(try Data(contentsOf: settings), once)
        var current = try XCTUnwrap(JSONSerialization.jsonObject(with: once) as? [String: Any])
        let status = try XCTUnwrap(current["statusLine"] as? [String: Any])
        XCTAssertEqual(status["padding"] as? Int, 2)
        XCTAssertTrue((status["command"] as? String)?.contains("--forward") == true)
        current["newOption"] = "preserved"
        try JSONSerialization.data(withJSONObject: current).write(to: settings)
        try installer.uninstall()
        let restored = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: settings)) as? [String: Any])
        XCTAssertEqual(restored["newOption"] as? String, "preserved")
        XCTAssertEqual((restored["statusLine"] as? [String: Any])?["command"] as? String, "printf 'my old line'")
        XCTAssertEqual((restored["sandbox"] as? [String: Any])?["enabled"] as? Bool, true)
    }
    func testUninstallProtectsSettingsChangedAfterInstall() throws {
        let dir = try directory(), settings = dir.appendingPathComponent("settings.json")
        let installer = BridgeInstaller(settingsURL: settings, storeDirectory: dir.appendingPathComponent("store"), executablePath: "/tmp/QuotaBar")
        try installer.install()
        let changed = Data("{\"statusLine\":{\"command\":\"my-new-command\"}}".utf8)
        try changed.write(to: settings)
        XCTAssertThrowsError(try installer.uninstall())
        XCTAssertEqual(try Data(contentsOf: settings), changed)
    }
    func testMalformedSettingsAreNeverOverwritten() throws {
        let dir = try directory(), settings = dir.appendingPathComponent("settings.json")
        let invalid = Data("{broken".utf8); try invalid.write(to: settings)
        XCTAssertThrowsError(try BridgeInstaller(settingsURL: settings, storeDirectory: dir, executablePath: "/tmp/app").install())
        XCTAssertEqual(try Data(contentsOf: settings), invalid)
    }
    func testCodexTransportHandshakeAndResponse() throws {
        let executable = try directory().appendingPathComponent("fake-codex")
        let script = """
        #!/bin/sh
        IFS= read -r first
        case "$first" in *initialize*) ;; *) exit 2;; esac
        echo '{"id":1,"result":{}}'
        IFS= read -r second
        IFS= read -r third
        case "$third" in *account/rateLimits/read*) ;; *) exit 3;; esac
        echo '{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":17,"windowDurationMins":300,"resetsAt":1900000000},"secondary":{"usedPercent":49,"windowDurationMins":10080,"resetsAt":1900000000}}}}'
        IFS= read -r last
        """
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let snapshot = try CodexClient().fetch(timeout: 3, executableURL: executable)
        XCTAssertEqual(snapshot.fiveHour?.usedPercent, 17)
        XCTAssertEqual(snapshot.weekly?.usedPercent, 49)
    }

    func testCodexLaunchFindsInterpreterBesideExecutable() throws {
        let bin = try directory()
        try FileManager.default.createSymbolicLink(atPath: bin.appendingPathComponent("quotabar-test-shell").path,
                                                  withDestinationPath: "/bin/sh")
        let executable = bin.appendingPathComponent("codex")
        let script = """
        #!/usr/bin/env quotabar-test-shell
        IFS= read -r initialize
        echo '{"id":1,"result":{}}'
        IFS= read -r initialized
        IFS= read -r request
        echo '{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":23,"windowDurationMins":300}}}}'
        IFS= read -r last
        """
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)

        let snapshot = try CodexClient().fetch(timeout: 3, executableURL: executable)
        XCTAssertEqual(snapshot.fiveHour?.usedPercent, 23)
    }

    func testCLIEnvironmentAddsNodeSearchPathsForFinderLaunch() {
        let environment = CLIProcess.environment(for: URL(fileURLWithPath: "/opt/homebrew/bin/codex"),
                                               base: ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "KEEP_ME": "preserved"])
        let paths = environment["PATH"]!.split(separator: ":").map(String.init)
        XCTAssertEqual(paths.first, "/opt/homebrew/bin")
        XCTAssertTrue(paths.contains("/usr/local/bin"))
        XCTAssertTrue(paths.contains(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin").path))
        XCTAssertTrue(paths.contains("/usr/bin"))
        XCTAssertEqual(Set(paths).count, paths.count)
        XCTAssertEqual(environment["KEEP_ME"], "preserved")
    }

    func testCodexRPCParserIgnoresServerRequestsWithMatchingId() {
        XCTAssertNil(CodexClient.parseRPCResponse(Data(#"{"id":1,"method":"account/chatgptAuthTokens/refresh","params":{}}"#.utf8)))
        XCTAssertNil(CodexClient.parseRPCResponse(Data(#"{"method":"skills/changed","params":{}}"#.utf8)))
        XCTAssertNil(CodexClient.parseRPCResponse(Data(#"{"id":true,"result":{}}"#.utf8)))
        let ok = CodexClient.parseRPCResponse(Data(#"{"id":1,"result":{"userAgent":"quota_bar"}}"#.utf8))
        XCTAssertEqual(ok?.id, 1)
        XCTAssertNotNil(ok?.result)
        XCTAssertNil(ok?.error)
        let err = CodexClient.parseRPCResponse(Data(#"{"id":2,"error":{"code":-32000,"message":"temporary error"}}"#.utf8))
        XCTAssertEqual(err?.id, 2)
        XCTAssertNil(err?.result)
        XCTAssertNotNil(err?.error)
    }

    func testCodexFallsBackOnlyOnLaunchError() throws {
        let first = URL(fileURLWithPath: "/tmp/first-codex")
        let second = URL(fileURLWithPath: "/tmp/second-codex")
        let expected = UsageSnapshot(provider: .codex, fiveHour: UsageWindow(usedPercent: 10, resetsAt: now.addingTimeInterval(7200)), updatedAt: now)

        var tried: [String] = []
        let fallback = try CodexClient.executeWithLaunchFallback([first, second]) { url in
            tried.append(url.path)
            if url == first { throw CodexClient.LaunchError(message: "launch failed") }
            return expected
        }
        XCTAssertEqual(tried, [first.path, second.path])
        XCTAssertEqual(fallback, expected)

        var runtimeTried: [String] = []
        XCTAssertThrowsError(try CodexClient.executeWithLaunchFallback([first, second]) { url in
            runtimeTried.append(url.path)
            throw UsageError.message("connection closed")
        })
        XCTAssertEqual(runtimeTried, [first.path])
    }
}

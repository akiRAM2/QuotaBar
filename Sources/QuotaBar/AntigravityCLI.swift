import Foundation

enum AntigravityCLI {
    static func executable() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let paths = ["\(home)/.local/bin/agy", "/opt/homebrew/bin/agy", "/usr/local/bin/agy"]
            + (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map { "\($0)/agy" }
        return paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }).map { URL(fileURLWithPath: $0) }
    }

    static func fetchUsage() throws -> UsageSnapshot {
        guard let executable = executable() else {
            throw UsageError.message("Antigravity CLIが見つかりません。公式CLI（agy）をインストールしてください。")
        }
        // Quota reads must not launch the CLI's background updater.
        let output = try CLIProcess.run(executable: executable,
            arguments: ["usage"],
            environment: [
                // This CLI checks the literal string "true"; "1" does not disable its updater.
                "AGY_CLI_DISABLE_AUTO_UPDATE": "true"
            ])
        return try parse(output)
    }

    /// The dedicated usage command returns four tab-separated columns.
    static func parse(_ output: String, now: Date = Date()) throws -> UsageSnapshot {
        var groups: [UsageQuotaGroup] = []
        let iso = ISO8601DateFormatter()
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 4, fields[2].hasSuffix("%"),
                  let remaining = Double(fields[2].dropLast()), remaining.isFinite,
                  (0...100).contains(remaining) else { continue }
            let kind = fields[1]
            guard kind == "Weekly Limit Remaining" || kind == "Five Hour Limit Remaining" else { continue }
            let reset = iso.date(from: fields[3]).flatMap { $0.timeIntervalSince1970 > 0 ? $0 : nil }
            let window = UsageWindow(usedPercent: 100 - remaining, resetsAt: reset)
            let index: Int
            if let found = groups.firstIndex(where: { $0.name == fields[0] }) { index = found }
            else { groups.append(UsageQuotaGroup(name: fields[0])); index = groups.count - 1 }
            if kind == "Weekly Limit Remaining" { groups[index].weekly = window }
            else { groups[index].fiveHour = window }
        }
        guard let first = groups.first else {
            throw UsageError.message("Antigravityの使用枠が返されませんでした。agyでログイン・初回設定を確認してください。")
        }
        return UsageSnapshot(provider: .antigravity, fiveHour: first.fiveHour, weekly: first.weekly,
                             updatedAt: now, groups: groups)
    }
}

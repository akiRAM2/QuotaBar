import Foundation

struct BridgeManifest: Codable {
    let installedCommand: String
    let originalStatusLine: Data?
}

struct BridgeInstaller {
    let settingsURL: URL
    let storeDirectory: URL
    let executablePath: String
    private var manifestURL: URL { storeDirectory.appendingPathComponent("claude-bridge.json") }

    init(settingsURL: URL? = nil, storeDirectory: URL? = nil, executablePath: String = CommandLine.arguments[0]) {
        self.settingsURL = settingsURL ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
        self.storeDirectory = storeDirectory ?? UsageStore().directory
        self.executablePath = executablePath
    }
    static func quote(_ string: String) -> String { "'" + string.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    var isInstalled: Bool {
        guard let manifest = readManifest(), let settings = try? readSettings(),
              let status = settings["statusLine"] as? [String: Any] else { return false }
        return status["command"] as? String == manifest.installedCommand
    }

    func install() throws {
        if isInstalled { return }
        var settings = try readSettings()
        let original = settings["statusLine"]
        let originalData = try original.map { try JSONSerialization.data(withJSONObject: $0, options: [.fragmentsAllowed]) }
        var status = original as? [String: Any] ?? [:]
        var command = Self.quote(executablePath) + " --claude-statusline"
        if let oldCommand = status["command"] as? String, !oldCommand.isEmpty {
            guard !oldCommand.contains("--claude-statusline") else {
                throw UsageError.message("別のQuotaBar連携が設定されています。以前の連携を解除してから再設定してください。")
            }
            command += " --forward " + Self.quote(oldCommand)
        }
        status["type"] = "command"; status["command"] = command
        settings["statusLine"] = status
        let fm = FileManager.default
        try fm.createDirectory(at: storeDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if fm.fileExists(atPath: settingsURL.path) {
            let backup = storeDirectory.appendingPathComponent("claude-settings-backup-\(UUID().uuidString).json")
            try Data(contentsOf: settingsURL).write(to: backup, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
        }
        let manifest = BridgeManifest(installedCommand: command, originalStatusLine: originalData)
        // Save restoration metadata before changing the user's settings.
        try JSONEncoder().encode(manifest).write(to: manifestURL, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: manifestURL.path)
        try writeSettings(settings)
    }

    func uninstall() throws {
        guard let manifest = readManifest() else { return }
        var settings = try readSettings()
        guard (settings["statusLine"] as? [String: Any])?["command"] as? String == manifest.installedCommand else {
            throw UsageError.message("Claudeの設定が変更されています。現在の設定を保護するため自動解除を中止しました。")
        }
        if let data = manifest.originalStatusLine {
            settings["statusLine"] = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } else { settings.removeValue(forKey: "statusLine") }
        try writeSettings(settings)
        try FileManager.default.removeItem(at: manifestURL)
    }

    private func readManifest() -> BridgeManifest? {
        (try? Data(contentsOf: manifestURL)).flatMap { try? JSONDecoder().decode(BridgeManifest.self, from: $0) }
    }
    private func readSettings() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return [:] }
        guard let settings = try JSONSerialization.jsonObject(with: Data(contentsOf: settingsURL)) as? [String: Any] else {
            throw UsageError.message("Claudeのsettings.jsonを読み取れません。設定ファイルは変更していません。")
        }
        return settings
    }
    private func writeSettings(_ settings: [String: Any]) throws {
        let permissions = (try? FileManager.default.attributesOfItem(atPath: settingsURL.path)[.posixPermissions]) ?? 0o600
        var data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        data.append(10)
        try data.write(to: settingsURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: settingsURL.path)
    }
}

enum ClaudeBridge {
    static func receive(input: Data, store: UsageStore = UsageStore()) -> UsageSnapshot? {
        guard input.count <= 4_194_304,
              let payload = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any],
              let snapshot = UsageSnapshot.claude(payload) else { return nil }
        try? store.write(snapshot)
        return snapshot
    }

    static func run(forward: String?) {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        let snapshot = receive(input: input)
        guard let forward else {
            if let snapshot {
                print("Claude · 5h \(UsageFormatting.percentage(snapshot.fiveHour)) · W \(UsageFormatting.percentage(snapshot.weekly))")
            } else { print("Claude · 使用枠の受信待ち") }
            return
        }
        let process = Process(), pipe = Pipe(), done = DispatchSemaphore(value: 0)
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", forward]
        process.standardInput = pipe
        process.standardOutput = FileHandle.standardOutput
        process.standardError = FileHandle.standardError
        process.terminationHandler = { _ in done.signal() }
        do {
            try process.run()
            DispatchQueue.global(qos: .utility).async {
                try? pipe.fileHandleForWriting.write(contentsOf: input)
                try? pipe.fileHandleForWriting.close()
            }
            if done.wait(timeout: .now() + 2) == .timedOut, process.isRunning { process.terminate() }
        } catch { /* A statusline must not interrupt a Claude session. */ }
    }
}

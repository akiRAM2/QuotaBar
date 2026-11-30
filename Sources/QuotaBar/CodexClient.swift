import Foundation
import Darwin

final class CodexClient {
    static func executable() -> URL? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let candidates = [
            "/opt/homebrew/bin/codex", "/usr/local/bin/codex", "\(home)/.local/bin/codex",
            "/Applications/Codex.app/Contents/Resources/codex",
            "\(home)/Applications/Codex.app/Contents/Resources/codex"
        ] + (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map { "\($0)/codex" }
        return candidates.first(where: { fm.isExecutableFile(atPath: $0) }).map { URL(fileURLWithPath: $0) }
    }

    /// Only initialize and read quota; never create a thread or start inference.
    func fetch(timeout: TimeInterval = 25, executableURL: URL? = nil) throws -> UsageSnapshot {
        guard let executable = executableURL ?? Self.executable() else {
            throw UsageError.message("Codex CLIが見つかりません。Codex CLIをインストールしてログインしてください。")
        }
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = executable
        process.arguments = ["app-server", "--stdio"]
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var buffer = Data()
        var outcome: Result<UsageSnapshot, Error>?

        func finish(_ result: Result<UsageSnapshot, Error>) {
            // Called only with lock held.
            guard outcome == nil else { return }
            outcome = result
            done.signal()
        }
        func send(_ message: [String: Any]) throws {
            var data = try JSONSerialization.data(withJSONObject: message, options: .withoutEscapingSlashes)
            data.append(10)
            try input.fileHandleForWriting.write(contentsOf: data)
        }
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            lock.lock(); defer { lock.unlock() }
            guard outcome == nil else { return }
            guard !data.isEmpty else {
                finish(.failure(UsageError.message("Codexとの接続が終了しました。CLIのログイン・設定を確認してください。")))
                return
            }
            buffer.append(data)
            guard buffer.count < 4_194_304 else {
                finish(.failure(UsageError.message("Codexの応答サイズが上限を超えました。"))); return
            }
            while let newline = buffer.firstIndex(of: 10) {
                let line = Data(buffer[..<newline]); buffer.removeSubrange(...newline)
                guard let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                      let id = message["id"] as? Int, id == 1 || id == 2 else { continue }
                if message["error"] != nil {
                    finish(.failure(UsageError.message("使用枠を取得できませんでした。ターミナルで codex login の状態を確認してください。")))
                    return
                }
                do {
                    if id == 1 {
                        try send(["method": "initialized"])
                        try send(["id": 2, "method": "account/rateLimits/read", "params": [:]])
                    } else if let result = message["result"] as? [String: Any] {
                        finish(.success(try UsageSnapshot.codex(result)))
                    }
                } catch { finish(.failure(error)) }
            }
        }
        defer {
            output.fileHandleForReading.readabilityHandler = nil
            try? input.fileHandleForWriting.close()
            if process.isRunning { process.terminate() }
            // Bound shutdown even if a CLI version stops handling SIGTERM.
            let deadline = Date().addingTimeInterval(1)
            while process.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            try? output.fileHandleForReading.close()
        }
        try process.run()
        try send(["id": 1, "method": "initialize", "params": ["clientInfo": [
            "name": "quota_bar", "title": "QuotaBar", "version": "1.0.0"
        ]]])
        let completed = done.wait(timeout: .now() + timeout) == .success
        lock.lock(); defer { lock.unlock() }
        guard completed, let outcome else {
            throw UsageError.message("Codexの取得がタイムアウトしました。接続を確認して再更新してください。")
        }
        return try outcome.get()
    }
}

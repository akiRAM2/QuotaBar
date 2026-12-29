import Foundation
import CoreFoundation
import Darwin

final class CodexClient {
    struct LaunchError: Error {
        let message: String
    }

    struct RPCResponse {
        let id: Int
        let result: [String: Any]?
        let error: Any?
    }

    static func executable() -> URL? { executables().first }

    static func executables() -> [URL] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let rawCandidates = [
            "/opt/homebrew/bin/codex", "/usr/local/bin/codex", "\(home)/.local/bin/codex",
            "/Applications/Codex.app/Contents/Resources/codex",
            "\(home)/Applications/Codex.app/Contents/Resources/codex"
        ] + (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map { "\($0)/codex" }
        var seen: Set<String> = []
        var found: [URL] = []
        for path in rawCandidates where !path.isEmpty {
            let url = URL(fileURLWithPath: path).standardizedFileURL
            if seen.insert(url.path).inserted, fm.isExecutableFile(atPath: url.path) {
                found.append(url)
            }
        }
        return found
    }

    /// Only initialize and read quota; never create a thread or start inference.
    func fetch(timeout: TimeInterval = 25, executableURL: URL? = nil) throws -> UsageSnapshot {
        let candidates = executableURL.map { [$0] } ?? Self.executables()
        guard !candidates.isEmpty else {
            throw UsageError.message("Codex CLIが見つかりません。CodexアプリまたはCLIをインストールしてログインしてください。")
        }
        return try Self.executeWithLaunchFallback(candidates) { candidate in
            try fetchOnce(timeout: timeout, executable: candidate)
        }
    }

    static func executeWithLaunchFallback(
        _ candidates: [URL],
        attempt: (URL) throws -> UsageSnapshot
    ) throws -> UsageSnapshot {
        var lastLaunchError: LaunchError?
        for candidate in candidates {
            do {
                return try attempt(candidate)
            } catch let error as LaunchError {
                // Fall back to the next binary only when this binary could not be started at all.
                lastLaunchError = error
            }
        }
        throw UsageError.message(lastLaunchError?.message
            ?? "Codexの起動に失敗しました。CodexアプリまたはCLIの状態を確認してください。")
    }

    static func parseRPCResponse(_ line: Data) -> RPCResponse? {
        guard let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return nil }
        // Ignore server-initiated notifications and requests even if they carry an integer id.
        if message["method"] != nil { return nil }
        guard let idNumber = message["id"] as? NSNumber,
              CFGetTypeID(idNumber) != CFBooleanGetTypeID() else { return nil }
        let rawDouble = idNumber.doubleValue
        guard rawDouble.isFinite, floor(rawDouble) == rawDouble else { return nil }
        let id = idNumber.intValue
        guard id == 1 || id == 2 else { return nil }
        let result = message["result"] as? [String: Any]
        let error: Any? = message["error"].flatMap { $0 is NSNull ? nil : $0 }
        guard result != nil || error != nil else { return nil }
        return RPCResponse(id: id, result: result, error: error)
    }

    private func fetchOnce(timeout: TimeInterval, executable: URL) throws -> UsageSnapshot {
        let workspace = try CLIProcess.ensureWorkspaceDirectory()
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = executable
        process.arguments = ["app-server", "--stdio"]
        process.environment = CLIProcess.environment(for: executable)
        process.currentDirectoryURL = workspace
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var buffer = Data()
        var totalBytes = 0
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
            totalBytes += data.count
            guard totalBytes <= 4_194_304 else {
                finish(.failure(UsageError.message("Codexの応答サイズが上限を超えました。"))); return
            }
            buffer.append(data)
            while let newline = buffer.firstIndex(of: 10) {
                let line = Data(buffer[..<newline]); buffer.removeSubrange(...newline)
                guard let response = Self.parseRPCResponse(line) else { continue }
                if response.error != nil {
                    finish(.failure(UsageError.message("使用枠を取得できませんでした。ターミナルで codex login の状態を確認してください。")))
                    return
                }
                do {
                    if response.id == 1 {
                        try send(["method": "initialized"])
                        try send(["id": 2, "method": "account/rateLimits/read", "params": [:]])
                    } else if let result = response.result {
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
        do {
            try process.run()
        } catch {
            throw LaunchError(message: "Codexの起動に失敗しました。CodexアプリまたはCLIの状態を確認してください。")
        }
        let clientVersion = UpdateCheck.currentVersionString
        try send(["id": 1, "method": "initialize", "params": ["clientInfo": [
            "name": "quota_bar", "title": "QuotaBar", "version": clientVersion
        ]]])
        let completed = done.wait(timeout: .now() + timeout) == .success
        lock.lock(); defer { lock.unlock() }
        guard completed, let outcome else {
            throw UsageError.message("Codexの取得がタイムアウトしました。接続を確認して再更新してください。")
        }
        return try outcome.get()
    }
}

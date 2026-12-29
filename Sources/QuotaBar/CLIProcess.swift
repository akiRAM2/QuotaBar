import Foundation
import Darwin

enum CLIProcess {
    /// Finder-launched apps do not inherit the shell's Node.js/Homebrew paths.
    static func environment(for executable: URL, base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var environment = base
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let paths = [executable.deletingLastPathComponent().path]
            + (base["PATH"] ?? "").split(separator: ":").map(String.init)
            + ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        var seen: Set<String> = []
        environment["PATH"] = paths.filter { seen.insert($0).inserted }.joined(separator: ":")
        return environment
    }

    static var workspaceDirectory: URL {
        UsageStore().directory.appendingPathComponent("PollingWorkspace", isDirectory: true)
    }

    static func ensureWorkspaceDirectory() throws -> URL {
        let directory = workspaceDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        return directory
    }

    /// Only fixed built-in quota commands are passed here. Output stays in memory.
    static func run(executable: URL, arguments: [String], timeout: TimeInterval = 35,
                    environment: [String: String] = [:]) throws -> String {
        let directory = try ensureWorkspaceDirectory()
        let process = Process(), output = Pipe(), done = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var captured = Data()
        process.executableURL = executable; process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, value in value }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output; process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in done.signal() }
        output.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            lock.lock(); defer { lock.unlock() }
            if captured.count < 4_194_304 { captured.append(chunk.prefix(4_194_304 - captured.count)) }
        }
        defer {
            output.fileHandleForReading.readabilityHandler = nil
            if process.isRunning { process.terminate() }
            let deadline = Date().addingTimeInterval(1)
            while process.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        try process.run()
        guard done.wait(timeout: .now() + timeout) == .success else {
            throw UsageError.message("使用量の取得がタイムアウトしました。CLIのログイン状態と接続を確認してください。")
        }
        output.fileHandleForReading.readabilityHandler = nil
        let tail = output.fileHandleForReading.readDataToEndOfFile()
        lock.lock(); captured.append(tail.prefix(max(0, 4_194_304 - captured.count)))
        let text = String(decoding: captured, as: UTF8.self); lock.unlock()
        guard process.terminationStatus == 0 else {
            throw UsageError.message("公式CLIから使用量を取得できませんでした。ログイン状態を確認してください。")
        }
        return text
    }
}

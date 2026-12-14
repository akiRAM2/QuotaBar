import Foundation

enum ClaudeAuthentication: String {
    case loggedIn, loggedOut, unavailable
}

enum ClaudeCLI {
    private static let pollingEnvironment = [
        "DISABLE_AUTOUPDATER": "1",
        "FORCE_AUTOUPDATE_PLUGINS": "0"
    ]

    static func fetchUsage() throws -> UsageSnapshot {
        guard let executable = executable() else { throw UsageError.message("Claude CLIが見つかりません。") }
        let output = try CLIProcess.run(executable: executable,
            arguments: ["--safe-mode", "--tools", "", "--print", "/usage"],
            environment: pollingEnvironment.merging(["TZ": "UTC"]) { _, value in value })
        return try ClaudeUsageParser.parse(output)
    }
    static func executable() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let paths = ["/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.local/bin/claude"]
            + (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map { "\($0)/claude" }
        return paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }).map { URL(fileURLWithPath: $0) }
    }

    static func parseAuthentication(_ data: Data) -> ClaudeAuthentication {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let loggedIn = json["loggedIn"] as? Bool else { return .unavailable }
        return loggedIn ? .loggedIn : .loggedOut
    }

    /// Use the official CLI's local auth status. Never read or export credentials.
    static func authentication() -> ClaudeAuthentication {
        guard let executable = executable() else { return .unavailable }
        let process = Process(), output = Pipe(), done = DispatchSemaphore(value: 0)
        process.executableURL = executable
        process.arguments = ["auth", "status"]
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.environment = ProcessInfo.processInfo.environment.merging(pollingEnvironment) { _, value in value }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in done.signal() }
        do { try process.run() } catch { return .unavailable }
        guard done.wait(timeout: .now() + 8) == .success else {
            if process.isRunning { process.terminate() }
            return .unavailable
        }
        return parseAuthentication(output.fileHandleForReading.readDataToEndOfFile())
    }
}

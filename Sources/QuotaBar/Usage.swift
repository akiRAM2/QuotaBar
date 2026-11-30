import Foundation
import CoreFoundation

enum Provider: String, Codable, CaseIterable {
    case codex, claude, antigravity
    var title: String {
        switch self { case .codex: return "Codex"; case .claude: return "Claude Code"; case .antigravity: return "Antigravity" }
    }
    var abbreviation: String {
        switch self { case .codex: return "CX"; case .claude: return "CL"; case .antigravity: return "AG" }
    }
}

struct UsageWindow: Codable, Equatable {
    let usedPercent: Double
    let resetsAt: Date?

    func isExpired(at now: Date = Date()) -> Bool {
        resetsAt.map { $0 <= now } ?? false
    }

    func percent(remaining: Bool, at now: Date = Date()) -> Int? {
        guard !isExpired(at: now) else { return nil }
        return Int((remaining ? 100 - usedPercent : usedPercent).rounded())
    }

    static func parse(_ value: Any?, percentKey: String, resetKey: String) -> UsageWindow? {
        guard let object = value as? [String: Any],
              let number = object[percentKey] as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.doubleValue.isFinite, number.doubleValue >= 0 else { return nil }
        let reset = (object[resetKey] as? NSNumber).flatMap { value -> Date? in
            guard CFGetTypeID(value) != CFBooleanGetTypeID(), value.doubleValue.isFinite,
                  value.doubleValue > 0 else { return nil }
            return Date(timeIntervalSince1970: value.doubleValue)
        }
        return UsageWindow(usedPercent: min(100, number.doubleValue), resetsAt: reset)
    }
}

struct UsageQuotaGroup: Codable, Equatable, Identifiable {
    var id: String { name }
    let name: String
    var fiveHour: UsageWindow?
    var weekly: UsageWindow?
}

struct UsageSnapshot: Codable, Equatable {
    let provider: Provider
    var fiveHour: UsageWindow?
    var weekly: UsageWindow?
    let updatedAt: Date
    var groups: [UsageQuotaGroup]? = nil

    func selectingGroup(_ name: String) -> UsageSnapshot {
        guard let group = groups?.first(where: { $0.name == name }) ?? groups?.first else { return self }
        var copy = self; copy.fiveHour = group.fiveHour; copy.weekly = group.weekly
        return copy
    }

    static func codex(_ result: [String: Any], now: Date = Date()) throws -> UsageSnapshot {
        let buckets = result["rateLimitsByLimitId"] as? [String: Any]
        // Prefer the Codex bucket. Never mistake another model's quota for Codex.
        guard let limits = (buckets?["codex"] as? [String: Any])
                ?? (result["rateLimits"] as? [String: Any]) else {
            throw UsageError.message("Codexの使用枠データがありません。ログイン状態を確認してください。")
        }
        var snapshot = UsageSnapshot(provider: .codex, updatedAt: now)
        for key in ["primary", "secondary"] {
            guard let window = limits[key] as? [String: Any],
                  let minutes = window["windowDurationMins"] as? Int,
                  let parsed = UsageWindow.parse(window, percentKey: "usedPercent", resetKey: "resetsAt") else { continue }
            if minutes == 300 { snapshot.fiveHour = parsed }
            if minutes == 10_080 { snapshot.weekly = parsed }
        }
        guard snapshot.fiveHour != nil || snapshot.weekly != nil else {
            throw UsageError.message("5時間・週間の使用枠が返されませんでした。このアカウントのプランを確認してください。")
        }
        return snapshot
    }

    static func claude(_ payload: [String: Any], now: Date = Date()) -> UsageSnapshot? {
        guard let limits = payload["rate_limits"] as? [String: Any] else { return nil }
        let five = UsageWindow.parse(limits["five_hour"], percentKey: "used_percentage", resetKey: "resets_at")
        let week = UsageWindow.parse(limits["seven_day"], percentKey: "used_percentage", resetKey: "resets_at")
        guard five != nil || week != nil else { return nil }
        return UsageSnapshot(provider: .claude, fiveHour: five, weekly: week, updatedAt: now)
    }
}

enum UsageError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}

struct UsageStore {
    let directory: URL
    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/QuotaBar", isDirectory: true)
    }
    func read(_ provider: Provider) -> UsageSnapshot? {
        guard let data = try? Data(contentsOf: file(provider)),
              let snapshot = try? JSONDecoder().decode(UsageSnapshot.self, from: data),
              snapshot.provider == provider,
              snapshot.updatedAt <= Date().addingTimeInterval(60) else { return nil }
        return snapshot
    }
    func write(_ snapshot: UsageSnapshot) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(snapshot)
        try data.write(to: file(snapshot.provider), options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file(snapshot.provider).path)
    }
    private func file(_ provider: Provider) -> URL { directory.appendingPathComponent("\(provider.rawValue).json") }
}

enum UsageFormatting {
    static func resetTime(_ window: UsageWindow?, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        guard let window else { return "未取得" }
        guard let reset = window.resetsAt else { return "リセット時刻は未提供" }
        guard reset > now else { return "リセット済み・更新待ち" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "M月d日 H:mm"
        return formatter.string(from: reset)
    }

    static func percentage(_ window: UsageWindow?, remaining: Bool = false, now: Date = Date()) -> String {
        window?.percent(remaining: remaining, at: now).map { "\($0)%" } ?? "—"
    }
    static func countdown(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "リセット時刻は未提供" }
        let seconds = date.timeIntervalSince(now)
        guard seconds > 0 else { return "リセット済み・更新待ち" }
        let minutes = max(1, Int(ceil(seconds / 60)))
        let days = minutes / 1440, hours = (minutes % 1440) / 60, mins = minutes % 60
        if days > 0 { return "あと\(days)日\(hours)時間" }
        if hours > 0 { return "あと\(hours)時間\(mins)分" }
        return "あと\(mins)分"
    }
}

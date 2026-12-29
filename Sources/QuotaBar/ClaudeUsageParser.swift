import Foundation

enum ClaudeUsageParser {
    static func parse(_ output: String, now: Date = Date()) throws -> UsageSnapshot {
        var five: UsageWindow?, week: UsageWindow?
        let normalized = output.replacingOccurrences(of: "\r", with: "")
        let linePattern = #"^Current (session|week \(all models\)):\s*([0-9]+(?:\.[0-9]+)?)% used(.*)$"#
        let resetSegmentPattern = #"(?:^|[·•|])\s*resets\s+([^·•|]+)"#
        let lineRegex = try NSRegularExpression(pattern: linePattern, options: [.anchorsMatchLines])
        let resetSegmentRegex = try NSRegularExpression(pattern: resetSegmentPattern, options: [.caseInsensitive])
        let ns = normalized as NSString
        for match in lineRegex.matches(in: normalized, range: NSRange(location: 0, length: ns.length)) {
            guard let percent = Double(ns.substring(with: match.range(at: 2))), (0...100).contains(percent) else { continue }
            let trailing = ns.substring(with: match.range(at: 3))
            let trailingNS = trailing as NSString
            let resetText = resetSegmentRegex.firstMatch(
                in: trailing, range: NSRange(location: 0, length: trailingNS.length)
            ).map { trailingNS.substring(with: $0.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines) }
            let value = UsageWindow(usedPercent: percent, resetsAt: resetText.flatMap { resetDate($0, now: now) })
            if ns.substring(with: match.range(at: 1)) == "session" { five = value } else { week = value }
        }
        guard five != nil || week != nil else {
            throw UsageError.message("Claudeの使用枠が返されませんでした。CLIを更新し、claude auth login を確認してください。")
        }
        return UsageSnapshot(provider: .claude, fiveHour: five, weekly: week, updatedAt: now)
    }

    /// Claude's built-in /usage may include the year for resets across New Year, e.g. "Jan 1, 2027, 7am (Asia/Tokyo)".
    /// The process uses TZ=UTC.
    static func resetDate(_ text: String, now: Date) -> Date? {
        let pattern = #"^(?:(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) (\d{1,2})(?:, ([0-9]{4}))?(?:,| at) )?(\d{1,2})(?::(\d{2}))?\s?(am|pm)(?: \(([^)]+)\))?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        let ns = text as NSString
        func part(_ index: Int) -> String? {
            let range = match.range(at: index)
            return range.location == NSNotFound ? nil : ns.substring(with: range)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = part(7).flatMap { TimeZone(identifier: $0) } ?? TimeZone(secondsFromGMT: 0)!
        var components = calendar.dateComponents([.year, .month, .day], from: now)
        let explicitDay = part(1) != nil
        let explicitYear: Int?
        if let yearText = part(3) {
            guard let year = Int(yearText), year > 0 else { return nil }
            explicitYear = year
            components.year = year
        } else {
            explicitYear = nil
        }
        if let month = part(1), let dayText = part(2), let day = Int(dayText) {
            let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
            guard let index = months.firstIndex(of: month.lowercased()) else { return nil }
            components.month = index + 1; components.day = day
        }
        guard let hourText = part(4), let hour = Int(hourText), (1...12).contains(hour) else { return nil }
        let minute = part(5).flatMap(Int.init) ?? 0
        guard (0...59).contains(minute) else { return nil }
        components.hour = hour % 12 + (part(6)?.lowercased() == "pm" ? 12 : 0)
        components.minute = minute; components.second = 0
        guard var result = calendar.date(from: components) else { return nil }
        if explicitDay, explicitYear == nil, result < now.addingTimeInterval(-31 * 86400) {
            result = calendar.date(byAdding: .year, value: 1, to: result) ?? result
        } else if !explicitDay, result < now.addingTimeInterval(-120) {
            result = calendar.date(byAdding: .day, value: 1, to: result) ?? result
        }
        guard result >= now.addingTimeInterval(-86400), result <= now.addingTimeInterval(8 * 86400) else { return nil }
        return result
    }
}

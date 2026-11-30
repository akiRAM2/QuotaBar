import Foundation

struct PollingConfiguration: Codable, Equatable {
    static let allowedMinutes = [5, 10, 15, 20, 30, 60]
    var isEnabled: Bool = true
    var intervalMinutes: Int = 10

    var isVisible: Bool {
        get { isEnabled }
        set { isEnabled = newValue }
    }

    init(isVisible: Bool? = nil, isEnabled: Bool = true, intervalMinutes: Int = 10) {
        self.isEnabled = isVisible ?? isEnabled
        self.intervalMinutes = Self.allowedMinutes.contains(intervalMinutes) ? intervalMinutes : 10
    }

    private enum CodingKeys: String, CodingKey { case isVisible, isEnabled, intervalMinutes }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Older releases stored two switches. Preserve their visibility choice when unifying them.
        let visible = try container.decodeIfPresent(Bool.self, forKey: .isVisible)
        let enabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        let minutes = try container.decodeIfPresent(Int.self, forKey: .intervalMinutes) ?? 10
        self.init(isVisible: visible, isEnabled: enabled, intervalMinutes: minutes)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(isEnabled, forKey: .isEnabled)
        try container.encode(intervalMinutes, forKey: .intervalMinutes)
    }

    var interval: TimeInterval { TimeInterval(intervalMinutes * 60) }
    var canAutomaticallyRefresh: Bool { isEnabled }
    var validated: PollingConfiguration {
        var copy = self
        if !Self.allowedMinutes.contains(copy.intervalMinutes) { copy.intervalMinutes = 10 }
        return copy
    }
}

struct PollingPreferences: Codable, Equatable {
    private var services: [String: PollingConfiguration] = [:]

    func configuration(for provider: Provider) -> PollingConfiguration {
        (services[provider.rawValue] ?? PollingConfiguration()).validated
    }

    mutating func set(_ configuration: PollingConfiguration, for provider: Provider) {
        services[provider.rawValue] = configuration.validated
    }
}

struct PollingSchedule {
    private var lastAttempts: [Provider: Date] = [:]

    func isDue(_ provider: Provider, configuration: PollingConfiguration,
               inFlight: Set<Provider>, now: Date) -> Bool {
        guard configuration.canAutomaticallyRefresh, !inFlight.contains(provider) else { return false }
        guard let last = lastAttempts[provider] else { return true }
        return now.timeIntervalSince(last) >= configuration.interval
    }

    mutating func didStart(_ provider: Provider, at date: Date) {
        lastAttempts[provider] = date
    }
}

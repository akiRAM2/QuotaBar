import Foundation

struct PollingConfiguration: Codable, Equatable {
    static let allowedMinutes = [1, 5, 10, 30, 60]
    var isVisible: Bool = true
    var isEnabled: Bool = true
    var intervalMinutes: Int = 10

    var interval: TimeInterval { TimeInterval(intervalMinutes * 60) }
    var canAutomaticallyRefresh: Bool { isVisible && isEnabled }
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

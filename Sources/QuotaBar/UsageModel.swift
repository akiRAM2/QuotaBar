import AppKit
import Combine
import Network
import ServiceManagement

@MainActor final class UsageModel: ObservableObject {
    @Published var codex: UsageSnapshot?
    @Published var claude: UsageSnapshot?
    @Published var antigravity: UsageSnapshot?
    @Published var codexError: String?
    @Published var claudeError: String?
    @Published var antigravityError: String?
    @Published var claudeAuthentication: ClaudeAuthentication = .unavailable
    @Published var bridgeError: String?
    @Published private(set) var refreshingProviders: Set<Provider> = []
    @Published private var pollingPreferences: PollingPreferences
    @Published private(set) var providerOrder: [Provider]
    @Published private(set) var providerDrag: ProviderCardDrag?
    // Retain the gesture until mouse-up after Esc, so later drag events cannot restart it.
    private var dragGestureProvider: Provider?
    @Published private(set) var warningThresholds: WarningThresholds
    @Published var warningSettingsExpanded = false
    var refreshing: Bool { !refreshingProviders.isEmpty }
    @Published var bridgeInstalled = false
    @Published private(set) var availableUpdate: AvailableUpdate?
    @Published var now = Date()
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var showsRemaining: Bool {
        didSet {
            if !isPreview { defaults.set(showsRemaining, forKey: "detailsShowsRemaining") }
        }
    }
    @Published var antigravityGroup: String {
        didSet {
            if !isPreview { defaults.set(antigravityGroup, forKey: "antigravityGroup") }
        }
    }
    let store = UsageStore()
    private let isPreview: Bool
    private let defaults: UserDefaults
    private var timer: Timer?
    private var schedule = PollingSchedule()
    private var started = false
    private var wakeObserver: NSObjectProtocol?
    private var pathMonitor: NWPathMonitor?
    private var lastNetworkSatisfied: Bool?
    private var delayedRefreshTasks: [UUID: Task<Void, Never>] = [:]
    private var updateCheckTask: Task<Void, Never>?

    init(preview: Bool = false, defaults: UserDefaults = .standard) {
        isPreview = preview
        self.defaults = defaults
        providerOrder = ProviderOrder.normalized(preview ? nil : defaults.stringArray(forKey: "serviceOrder"))
        if !preview, let data = defaults.data(forKey: "providerPollingSettings"),
           let preferences = try? JSONDecoder().decode(PollingPreferences.self, from: data) {
            pollingPreferences = preferences
        } else { pollingPreferences = PollingPreferences() }
        if !preview, let data = defaults.data(forKey: "warningThresholds"),
           let thresholds = try? JSONDecoder().decode(WarningThresholds.self, from: data) {
            warningThresholds = thresholds
        } else { warningThresholds = WarningThresholds() }
        showsRemaining = preview ? true : (defaults.object(forKey: "detailsShowsRemaining") as? Bool ?? true)
        antigravityGroup = preview ? "Gemini Models" : (defaults.string(forKey: "antigravityGroup") ?? "Gemini Models")
        if preview {
            let now = Date()
            codex = UsageSnapshot(provider: .codex,
                fiveHour: UsageWindow(usedPercent: 24, resetsAt: now.addingTimeInterval(8640)),
                weekly: UsageWindow(usedPercent: 62, resetsAt: now.addingTimeInterval(286_200)), updatedAt: now)
            claude = UsageSnapshot(provider: .claude,
                fiveHour: UsageWindow(usedPercent: 75, resetsAt: now.addingTimeInterval(3780)),
                weekly: UsageWindow(usedPercent: 90, resetsAt: now.addingTimeInterval(142_200)), updatedAt: now)
            bridgeInstalled = true
            claudeAuthentication = .loggedIn
            antigravity = UsageSnapshot(provider: .antigravity,
                fiveHour: UsageWindow(usedPercent: 16, resetsAt: now.addingTimeInterval(7200)),
                weekly: UsageWindow(usedPercent: 34, resetsAt: now.addingTimeInterval(400_000)), updatedAt: now,
                groups: [UsageQuotaGroup(name: "Gemini Models",
                    fiveHour: UsageWindow(usedPercent: 16, resetsAt: now.addingTimeInterval(7200)),
                    weekly: UsageWindow(usedPercent: 34, resetsAt: now.addingTimeInterval(400_000)))])
        } else {
            codex = store.read(.codex); claude = store.read(.claude)
            antigravity = store.read(.antigravity)
            bridgeInstalled = BridgeInstaller().isInstalled
        }
    }

    func start() {
        guard !started else { return }
        started = true
        refreshDueProviders()
        checkForUpdate()
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.now = Date()
                self.refreshDueProviders()
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                // Wait briefly after wake so Wi-Fi / network interfaces finish reconnecting.
                self?.scheduleDelayedRefresh(after: 5) { _ in true }
            }
        }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let isSatisfied = path.status == .satisfied
            Task { @MainActor in
                guard let self, self.started else { return }
                let wasSatisfied = self.lastNetworkSatisfied
                self.lastNetworkSatisfied = isSatisfied
                if isSatisfied && wasSatisfied == false {
                    self.scheduleDelayedRefresh(after: 3) { provider in
                        self.error(for: provider) != nil || self.isStale(provider)
                    }
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "local.akiram.quotabar.network", qos: .utility))
        pathMonitor = monitor
    }

    func stop() {
        started = false
        timer?.invalidate()
        timer = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        pathMonitor?.cancel()
        pathMonitor = nil
        lastNetworkSatisfied = nil
        for task in delayedRefreshTasks.values { task.cancel() }
        delayedRefreshTasks.removeAll()
        updateCheckTask?.cancel()
        updateCheckTask = nil
    }

    /// Runs once, when the app starts.
    private func checkForUpdate() {
        guard !isPreview else { return }
        updateCheckTask?.cancel()
        updateCheckTask = Task { [weak self] in
            do {
                let update = try await UpdateCheck.fetch()
                guard !Task.isCancelled, let self, self.started else { return }
                if update != self.availableUpdate { self.availableUpdate = update }
            } catch {
                // Offline or rate-limited: the next start checks again.
            }
        }
    }

    func setPreviewUpdate(_ update: AvailableUpdate?) {
        availableUpdate = update
    }

    private func scheduleDelayedRefresh(after delay: TimeInterval, where predicate: @escaping (Provider) -> Bool) {
        let id = UUID()
        delayedRefreshTasks[id] = Task { [weak self] in
            defer { self?.delayedRefreshTasks.removeValue(forKey: id) }
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self, self.started else { return }
            self.now = Date()
            for provider in self.providerOrder
                where self.configuration(for: provider).canAutomaticallyRefresh && predicate(provider) {
                self.refresh(provider)
            }
        }
    }

    func refresh() {
        for provider in visibleProviders { refresh(provider) }
    }

    func refresh(_ provider: Provider) {
        guard !refreshingProviders.contains(provider), !isPreview else { return }
        refreshingProviders.insert(provider)
        now = Date(); schedule.didStart(provider, at: now)
        Task {
            let (result, authentication) = await Task.detached(priority: .utility) {
                () -> (Result<UsageSnapshot, Error>, ClaudeAuthentication?) in
                switch provider {
                case .codex: return (Result { try CodexClient().fetch() }, nil)
                case .claude:
                    let auth = ClaudeCLI.authentication()
                    return (Result { try ClaudeCLI.fetchUsage() }, auth)
                case .antigravity: return (Result { try AntigravityCLI.fetchUsage() }, nil)
                }
            }.value
            if let authentication {
                claudeAuthentication = authentication
                if authentication == .loggedOut { claude = nil }
            }
            switch result {
            case .success(let snapshot):
                switch provider {
                case .codex: codex = snapshot; codexError = nil
                case .claude: claude = snapshot; claudeError = nil
                case .antigravity:
                    antigravity = snapshot; antigravityError = nil
                    if !(snapshot.groups ?? []).contains(where: { $0.name == antigravityGroup }) {
                        antigravityGroup = snapshot.groups?.first?.name ?? antigravityGroup
                    }
                }
                schedule.didSucceed(provider)
                try? store.write(snapshot)
            case .failure(let error):
                switch provider {
                case .codex: codexError = error.localizedDescription
                case .claude: claudeError = error.localizedDescription
                case .antigravity: antigravityError = error.localizedDescription
                }
                if provider == .claude && authentication == .loggedOut {
                    schedule.didSucceed(provider)
                } else {
                    schedule.didFail(provider)
                }
            }
            refreshingProviders.remove(provider); now = Date()
        }
    }

    private func refreshDueProviders() {
        let date = Date()
        for provider in providerOrder where schedule.isDue(provider, configuration: configuration(for: provider),
                                                               inFlight: refreshingProviders, now: date,
                                                               snapshot: snapshot(for: provider)) {
            refresh(provider)
        }
    }

    func configuration(for provider: Provider) -> PollingConfiguration {
        pollingPreferences.configuration(for: provider)
    }

    func setConfiguration(_ configuration: PollingConfiguration, for provider: Provider) {
        let wasAutomatic = self.configuration(for: provider).canAutomaticallyRefresh
        pollingPreferences.set(configuration, for: provider)
        if !isPreview, let data = try? JSONEncoder().encode(pollingPreferences) {
            defaults.set(data, forKey: "providerPollingSettings")
        }
        guard started else { return }
        if !wasAutomatic && self.configuration(for: provider).canAutomaticallyRefresh { refresh(provider) }
        else { refreshDueProviders() }
    }

    var visibleProviders: [Provider] {
        providerOrder.filter { configuration(for: $0).isVisible }
    }

    func setProviderOrder(_ order: [Provider]) {
        let next = ProviderOrder.normalized(order.map(\.rawValue))
        guard next != providerOrder else { return }
        providerOrder = next
        if !isPreview { defaults.set(next.map(\.rawValue), forKey: "serviceOrder") }
    }

    func moveProvider(_ provider: Provider, to targetIndex: Int) {
        var order = providerOrder
        guard let current = order.firstIndex(of: provider) else { return }
        let destination = min(max(targetIndex, 0), order.count - 1)
        guard current != destination else { return }
        order.remove(at: current)
        order.insert(provider, at: destination)
        setProviderOrder(order)
    }

    func updateProviderDrag(_ provider: Provider, startY: CGFloat, pointerY: CGFloat,
                            heights: [Provider: CGFloat]) {
        let layout = ProviderCardLayout(order: providerOrder, heights: heights)
        if dragGestureProvider == nil {
            dragGestureProvider = provider
            providerDrag = ProviderCardDrag(provider: provider, originalOrder: providerOrder,
                grabOffset: startY - layout.top(of: provider), pointerY: pointerY)
        }
        guard dragGestureProvider == provider, var drag = providerDrag else { return }
        drag.pointerY = pointerY
        providerDrag = drag
        if let destination = layout.destination(for: provider, pointerY: pointerY) {
            moveProvider(provider, to: destination)
        }
    }

    @discardableResult func cancelProviderDrag() -> Bool {
        guard dragGestureProvider != nil else { return false }
        if let drag = providerDrag { setProviderOrder(drag.originalOrder) }
        providerDrag = nil
        return true
    }

    func finishProviderDrag() {
        providerDrag = nil
        dragGestureProvider = nil
    }

    func setYellowThreshold(_ percent: Int) {
        setWarningThresholds(warningThresholds.settingYellow(percent))
    }

    func setRedThreshold(_ percent: Int) {
        setWarningThresholds(warningThresholds.settingRed(percent))
    }

    private func setWarningThresholds(_ thresholds: WarningThresholds) {
        guard thresholds != warningThresholds else { return }
        warningThresholds = thresholds
        if !isPreview, let data = try? JSONEncoder().encode(thresholds) {
            defaults.set(data, forKey: "warningThresholds")
        }
    }

    func isStale(_ provider: Provider) -> Bool {
        guard let snapshot = snapshot(for: provider) else { return false }
        return now.timeIntervalSince(snapshot.updatedAt) > configuration(for: provider).interval + 90
    }

    func setBridge(_ installed: Bool) {
        do {
            if installed { try BridgeInstaller().install() } else { try BridgeInstaller().uninstall() }
            bridgeInstalled = BridgeInstaller().isInstalled; bridgeError = nil
        } catch { bridgeError = error.localizedDescription }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchAtLogin = SMAppService.mainApp.status == .enabled
        } catch { bridgeError = "ログイン時の起動を設定できませんでした。システム設定で確認してください。" }
    }

    func openClaudeLoginInstructions() {
        guard let url = Bundle.main.url(forResource: "Claude Login", withExtension: "command") else {
            bridgeError = "ターミナルで claude auth login を実行してください。"; return
        }
        NSWorkspace.shared.open(url)
    }

    func snapshot(for provider: Provider) -> UsageSnapshot? {
        switch provider {
        case .codex: return codex
        case .claude: return claude
        case .antigravity: return antigravity?.selectingGroup(antigravityGroup)
        }
    }

    func error(for provider: Provider) -> String? {
        switch provider {
        case .codex: return codexError
        case .claude: return claudeError
        case .antigravity: return antigravityError
        }
    }

    /// Hover text follows the same order, visibility and selected quota group as the artwork.
    var resetTooltip: String {
        resetTooltip(at: now)
    }

    func resetTooltip(at date: Date) -> String {
        guard !visibleProviders.isEmpty else {
            return "QuotaBar：全サービスを非表示中。クリックして表示設定を変更できます。"
        }
        return visibleProviders.map { provider in
            let snapshot = snapshot(for: provider)
            var title = provider.title
            if provider == .antigravity,
               let group = antigravity?.groups?.first(where: { $0.name == antigravityGroup })
                    ?? antigravity?.groups?.first {
                title += "（\(group.name)）"
            }
            return "\(title)\n"
                + "  5時間  \(UsageFormatting.resetTime(snapshot?.fiveHour, now: date))\n"
                + "  週間  \(UsageFormatting.resetTime(snapshot?.weekly, now: date))"
        }.joined(separator: "\n\n")
    }

    var statusTitle: String {
        guard !visibleProviders.isEmpty else { return "QuotaBar：全サービスを非表示中。クリックして表示設定を変更できます。" }
        return visibleProviders.map { provider in
            let snapshot = snapshot(for: provider)
            let stale = isStale(provider)
            let failed = error(for: provider) != nil
            let marker = stale || failed ? "*" : ""
            let mode = showsRemaining ? "残り" : "使用"
            let configuration = configuration(for: provider)
            let polling = configuration.canAutomaticallyRefresh ? "\(configuration.intervalMinutes)分ごと" : "自動更新OFF"
            return "\(provider.title)\(marker) \(mode) 5h \(UsageFormatting.percentage(snapshot?.fiveHour, remaining: showsRemaining, now: now)) / 週間 \(UsageFormatting.percentage(snapshot?.weekly, remaining: showsRemaining, now: now))（\(polling)）"
        }.joined(separator: "\n")
    }
}

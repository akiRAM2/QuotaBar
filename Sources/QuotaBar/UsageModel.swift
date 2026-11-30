import AppKit
import Combine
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
    @Published var refreshing = false
    @Published var bridgeInstalled = false
    @Published var now = Date()
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var showsRemaining: Bool {
        didSet {
            if !isPreview { UserDefaults.standard.set(showsRemaining, forKey: "detailsShowsRemaining") }
        }
    }
    @Published var antigravityGroup: String {
        didSet {
            if !isPreview { UserDefaults.standard.set(antigravityGroup, forKey: "antigravityGroup") }
        }
    }
    let store = UsageStore()
    private let isPreview: Bool
    private var timer: Timer?

    init(preview: Bool = false) {
        isPreview = preview
        showsRemaining = preview ? true : (UserDefaults.standard.object(forKey: "detailsShowsRemaining") as? Bool ?? true)
        antigravityGroup = preview ? "Gemini Models" : (UserDefaults.standard.string(forKey: "antigravityGroup") ?? "Gemini Models")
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
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: RefreshPolicy.interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.now = Date()
                self.refresh()
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard !refreshing else { return }
        refreshing = true; now = Date()
        claude = store.read(.claude)
        bridgeInstalled = BridgeInstaller().isInstalled
        Task {
            async let codexResult = Task.detached(priority: .utility) {
                Result { try CodexClient().fetch() }
            }.value
            async let claudeResult = Task.detached(priority: .utility) {
                (ClaudeCLI.authentication(), Result { try ClaudeCLI.fetchUsage() })
            }.value
            async let antigravityResult = Task.detached(priority: .utility) {
                Result { try AntigravityCLI.fetchUsage() }
            }.value
            let (result, (authentication, claudeUsage), antigravityUsage) = await (codexResult, claudeResult, antigravityResult)
            claudeAuthentication = authentication
            if authentication == .loggedOut { claude = nil }
            switch result {
            case .success(let snapshot):
                codex = snapshot; codexError = nil; try? store.write(snapshot)
            case .failure(let error): codexError = error.localizedDescription
            }
            switch claudeUsage {
            case .success(let snapshot): claude = snapshot; claudeError = nil; try? store.write(snapshot)
            case .failure(let error): claudeError = error.localizedDescription
            }
            switch antigravityUsage {
            case .success(let snapshot):
                antigravity = snapshot; antigravityError = nil; try? store.write(snapshot)
                if !(snapshot.groups ?? []).contains(where: { $0.name == antigravityGroup }) {
                    antigravityGroup = snapshot.groups?.first?.name ?? antigravityGroup
                }
            case .failure(let error): antigravityError = error.localizedDescription
            }
            refreshing = false; now = Date()
        }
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

    var statusTitle: String {
        Provider.allCases.map { provider in
            let snapshot = snapshot(for: provider)
            let stale = snapshot.map { now.timeIntervalSince($0.updatedAt) > RefreshPolicy.staleAfter } ?? false
            let failed = error(for: provider) != nil
            let marker = stale || failed ? "*" : ""
            let mode = showsRemaining ? "残り" : "使用"
            return "\(provider.title)\(marker) \(mode) 5h \(UsageFormatting.percentage(snapshot?.fiveHour, remaining: showsRemaining, now: now)) / 週間 \(UsageFormatting.percentage(snapshot?.weekly, remaining: showsRemaining, now: now))"
        }.joined(separator: "\n")
    }
}

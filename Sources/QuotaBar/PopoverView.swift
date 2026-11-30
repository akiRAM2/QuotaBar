import SwiftUI

struct PopoverView: View {
    @ObservedObject var model: UsageModel
    var width: CGFloat = 390
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("QuotaBar").font(.system(size: 21, weight: .semibold, design: .rounded))
                    Text("AIサービスの使用量と残量を確認")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { model.refresh() } label: {
                    if model.refreshing { ProgressView().controlSize(.small).frame(width: 16, height: 16) }
                    else { Image(systemName: "arrow.clockwise").frame(width: 16, height: 16) }
                }
                .buttonStyle(.borderless).disabled(model.refreshing || model.visibleProviders.isEmpty)
                .help("表示中のサービスを今すぐ更新")
                Menu {
                    Toggle("ログイン時に起動", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                    Divider()
                    Button("使用量データの保存先を開く") { NSWorkspace.shared.open(model.store.directory) }
                    Divider()
                    Button("アプリを終了") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
                } label: { Label("オプション", systemImage: "ellipsis.circle").font(.system(size: 11)) }
                .menuStyle(.borderlessButton).fixedSize().help("オプション")
            }

            serviceControls

            Picker("表示", selection: $model.showsRemaining) {
                Text("使用量").tag(false)
                Text("残量").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .help("メニューバーと詳細画面の数値・バーを、使用量と残量で切り替えます")

            providerCard(.codex, snapshot: model.codex, error: model.codexError)
            providerCard(.claude, snapshot: model.claude, error: model.claudeError)
            providerCard(.antigravity, snapshot: model.snapshot(for: .antigravity), error: model.antigravityError)

            if let error = model.bridgeError {
                Text(error).font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 5) {
                Circle().fill(model.refreshing ? Color.orange : Color.secondary.opacity(0.5)).frame(width: 5, height: 5)
                Text("自動更新はサービスごとに設定")
                Spacer(minLength: 0)
                Text(model.showsRemaining ? "残量を表示" : "使用量を表示").foregroundStyle(.secondary)
            }.font(.system(size: 9.5)).foregroundStyle(.secondary)
            Divider()
            HStack {
                Link(destination: URL(string: "https://github.com/akiRAM2/QuotaBar")!) {
                    HStack(spacing: 4) {
                        Text("akiRAM2 / QuotaBar")
                        Image(systemName: "arrow.up.right").font(.system(size: 8))
                    }
                }.help("GitHubリポジトリを開く")
                Spacer()
                Button("アプリを終了") { NSApplication.shared.terminate(nil) }
                    .buttonStyle(.borderless)
            }.font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .padding(20).frame(width: width)
        .background(.regularMaterial)
    }

    private func providerCard(_ provider: Provider, snapshot: UsageSnapshot?, error: String?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(nsImage: BrandAssets.logo(provider, dark: colorScheme == .dark))
                    .resizable().interpolation(.high).scaledToFit().frame(width: 30, height: 30)
                    .accessibilityHidden(true)
                Text(provider.title).font(.system(size: 14, weight: .semibold))
                Spacer()
                if let updated = snapshot?.updatedAt {
                    let stale = model.isStale(provider)
                    Text(stale ? "最終受信 \(updated.formatted(date: .omitted, time: .shortened))" : "\(updated.formatted(date: .omitted, time: .shortened)) 更新")
                        .font(.system(size: 10)).foregroundStyle(stale ? Color.orange : Color.secondary)
                        .help(updated.formatted(date: .complete, time: .standard))
                } else {
                    Text("未取得").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            if provider == .antigravity, let groups = model.antigravity?.groups, !groups.isEmpty {
                Picker("モデル枠", selection: $model.antigravityGroup) {
                    ForEach(groups) { group in Text(group.name).tag(group.name) }
                }.font(.system(size: 11))
            }
            windowRow("5時間", window: snapshot?.fiveHour)
            windowRow("週間", window: snapshot?.weekly)
            if let error {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.system(size: 10)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if provider == .claude {
                if model.claudeAuthentication == .loggedOut {
                    Text("Claude CLIは未ログインです。ログイン後、更新ボタンで最新の使用量を取得できます。")
                        .font(.system(size: 10)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    Button("Claude CLIにログイン…") { model.openClaudeLoginInstructions() }
                        .buttonStyle(.bordered).controlSize(.small)
                } else if snapshot == nil {
                    Text("公式CLIから使用量を取得しています。対応する定額プランとCLIが必要です。")
                        .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else if model.isStale(provider) {
                    Text("前回取得時の値です。更新ボタンから再取得できます。")
                        .font(.system(size: 10)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            }
        }.padding(15)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor).opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.055)))
    }

    private func setting<Value>(_ provider: Provider, _ keyPath: WritableKeyPath<PollingConfiguration, Value>) -> Binding<Value> {
        Binding(get: { model.configuration(for: provider)[keyPath: keyPath] }, set: { value in
            var configuration = model.configuration(for: provider)
            configuration[keyPath: keyPath] = value
            model.setConfiguration(configuration, for: provider)
        })
    }

    private var serviceControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text("サービス").frame(maxWidth: .infinity, alignment: .leading)
                Text("表示").frame(width: 30)
                Text("自動更新").frame(width: 44)
                Text("間隔").frame(width: 66)
                Color.clear.frame(width: 14, height: 1)
            }.font(.system(size: 9.5)).foregroundStyle(.secondary)
            ForEach(Provider.allCases, id: \.self) { provider in
                let configuration = model.configuration(for: provider)
                let busy = model.refreshingProviders.contains(provider)
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(nsImage: BrandAssets.logo(provider, dark: colorScheme == .dark))
                            .resizable().scaledToFit().frame(width: 17, height: 17).accessibilityHidden(true)
                        Text(provider.title).lineLimit(1)
                    }.font(.system(size: 10.5, weight: .medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Toggle("\(provider.title)を表示", isOn: setting(provider, \.isVisible))
                        .labelsHidden().toggleStyle(.switch).controlSize(.mini).frame(width: 30)
                        .accessibilityLabel("\(provider.title)をメニューバーに表示")
                    Toggle("\(provider.title)を自動更新", isOn: Binding(get: {
                        model.configuration(for: provider).canAutomaticallyRefresh
                    }, set: { enabled in
                        var configuration = model.configuration(for: provider)
                        configuration.isEnabled = enabled
                        model.setConfiguration(configuration, for: provider)
                    }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.mini).frame(width: 44)
                        .disabled(!configuration.isVisible)
                        .accessibilityLabel("\(provider.title)の自動更新")
                    Picker("更新間隔", selection: setting(provider, \.intervalMinutes)) {
                        ForEach(PollingConfiguration.allowedMinutes, id: \.self) { minutes in
                            Text("\(minutes)分").tag(minutes)
                        }
                    }.labelsHidden().frame(width: 66).controlSize(.small)
                        .disabled(!configuration.isVisible)
                        .accessibilityLabel("\(provider.title)の更新間隔")
                    Button { model.refresh(provider) } label: {
                        if busy { ProgressView().controlSize(.mini).frame(width: 14, height: 14) }
                        else { Image(systemName: "arrow.clockwise").frame(width: 14, height: 14) }
                    }
                    .buttonStyle(.borderless).disabled(busy).help("\(provider.title)だけ今すぐ更新")
                    .accessibilityLabel("\(provider.title)を今すぐ更新")
                }
            }
            Text("非表示のサービスは自動更新も停止")
                .font(.system(size: 9.5)).foregroundStyle(.secondary)
        }.padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
    }

    private func windowRow(_ title: String, window: UsageWindow?) -> some View {
        let valid = window.flatMap { $0.isExpired(at: model.now) ? nil : $0 }
        let usage = valid?.usedPercent ?? 0
        let remaining = 100 - usage
        let displayed = model.showsRemaining ? remaining : usage
        let barColor = QuotaLevel.forRemaining(remaining).color
        return VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 11, weight: .medium))
                Spacer()
                Text(UsageFormatting.percentage(window, remaining: model.showsRemaining, now: model.now))
                    .font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(model.showsRemaining ? "残り" : "使用").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.07))
                    if valid != nil {
                        Capsule().fill(barColor).frame(width: geometry.size.width * displayed / 100)
                    }
                }
            }.frame(height: 5)
            HStack {
                Text(window == nil ? "使用枠の受信待ち" : UsageFormatting.countdown(window?.resetsAt, now: model.now))
                Spacer()
                if let reset = valid?.resetsAt {
                    Text(reset.formatted(.dateTime.month().day().hour().minute()))
                }
            }.font(.system(size: 9.5)).foregroundStyle(.secondary)
        }
    }
}

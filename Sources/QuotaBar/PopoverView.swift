import SwiftUI

struct PopoverView: View {
    @ObservedObject var model: UsageModel
    var width: CGFloat = 390
    @State private var cardHeights: [Provider: CGFloat] = [:]
    @State private var hoveredCards: Set<Provider> = []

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
                    Button("アプリを終了") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
                } label: { Label("オプション", systemImage: "ellipsis.circle").font(.system(size: 11)) }
                .menuStyle(.borderlessButton).fixedSize().help("オプション")
            }

            if let update = model.availableUpdate {
                updateNotice(update)
            }

            Picker("表示", selection: $model.showsRemaining) {
                Text("使用量").tag(false)
                Text("残量").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .help("メニューバーと詳細画面の数値・バーを、使用量と残量で切り替えます")

            VStack(spacing: ProviderCardLayout.spacing) {
                ForEach(model.providerOrder, id: \.self) { provider in
                    providerCard(provider, snapshot: model.snapshot(for: provider), error: model.error(for: provider))
                        .background(GeometryReader { geometry in
                            Color.clear.preference(key: CardHeightsKey.self, value: [provider: geometry.size.height])
                        })
                        .offset(y: model.providerDrag?.provider == provider
                            ? model.providerDrag!.offset(in: ProviderCardLayout(order: model.providerOrder, heights: cardHeights)) : 0)
                        .zIndex(model.providerDrag?.provider == provider ? 1 : 0)
                        .transaction { transaction in
                            if model.providerDrag?.provider == provider { transaction.animation = nil }
                        }
                }
            }
            .coordinateSpace(name: "providerCards")
            .animation(.easeOut(duration: 0.16), value: model.providerOrder)
            .onPreferenceChange(CardHeightsKey.self) { cardHeights = $0 }

            if let error = model.bridgeError {
                Text(error).font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            DisclosureGroup("警告色の設定", isExpanded: $model.warningSettingsExpanded) {
                warningSettings.padding(.top, 8)
            }.font(.system(size: 11, weight: .semibold))
            Divider()
            HStack {
                HStack(spacing: 8) {
                    Link(destination: URL(string: "https://github.com/akiRAM2/QuotaBar")!) {
                        HStack(spacing: 4) {
                            Text("akiRAM2 / QuotaBar")
                            Image(systemName: "arrow.up.right").font(.system(size: 8))
                        }
                    }.help("GitHubリポジトリを開く")
                    Text(UpdateCheck.current.tag)
                        .monospacedDigit()
                }
                Spacer()
                Button("アプリを終了") { NSApplication.shared.terminate(nil) }
                    .buttonStyle(.borderless)
            }.font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .padding(20).frame(width: width)
        .background(.regularMaterial)
    }

    /// Shown only when GitHub has a newer release than this build.
    private func updateNotice(_ update: AvailableUpdate) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("新しい版 \(update.tag) があります（いまは \(UpdateCheck.current.tag)）")
                .font(.system(size: 12, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            Link(destination: update.page) {
                HStack(spacing: 3) {
                    Text("リリースページを開く")
                    Image(systemName: "arrow.up.right").font(.system(size: 9))
                }
                .font(.system(size: 11.5))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 1))
    }

    private func providerCard(_ provider: Provider, snapshot: UsageSnapshot?, error: String?) -> some View {
        let enabled = model.configuration(for: provider).isEnabled
        let dragging = model.providerDrag?.provider == provider
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                HStack(spacing: 7) {
                    VStack(spacing: 2) {
                        ForEach(0..<3) { _ in
                            HStack(spacing: 2) {
                                Circle().frame(width: 2.2, height: 2.2)
                                Circle().frame(width: 2.2, height: 2.2)
                            }
                        }
                    }
                    .frame(width: 9, height: 28)
                    .foregroundStyle(.secondary)
                    .opacity(hoveredCards.contains(provider) || dragging ? 0.85 : 0.4)
                    .accessibilityHidden(true)
                    Image(nsImage: ServiceIcons.icon(provider))
                        .resizable().interpolation(.high).scaledToFit().frame(width: 30, height: 30)
                        .accessibilityHidden(true)
                    Text(provider.title).font(.system(size: 14, weight: .semibold)).fixedSize()
                }
                .contentShape(Rectangle())
                .help("上下にドラッグして表示順を変更（メニューバーにも連動）")
                .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("providerCards"))
                    .onChanged { value in
                        model.updateProviderDrag(provider, startY: value.startLocation.y,
                            pointerY: value.location.y, heights: cardHeights)
                    }
                    .onEnded { _ in model.finishProviderDrag() })
                Spacer()
                Toggle("表示", isOn: setting(provider, \.isEnabled))
                    .labelsHidden().toggleStyle(.switch).controlSize(.mini).fixedSize()
                    .help("ONでメニューバー表示と自動更新を開始 OFFで停止して詳細を折りたたみ")
                    .accessibilityLabel("\(provider.title)の表示と自動更新")
                if enabled {
                    Picker("更新間隔", selection: setting(provider, \.intervalMinutes)) {
                        ForEach(PollingConfiguration.allowedMinutes, id: \.self) { minutes in
                            Text("\(minutes)分").tag(minutes)
                        }
                    }.labelsHidden().frame(width: 62).controlSize(.small)
                        .accessibilityLabel("\(provider.title)の更新間隔")
                    if let updated = snapshot?.updatedAt {
                        Text(updated.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 9.5)).monospacedDigit()
                            .foregroundStyle(model.isStale(provider) ? Color.orange : Color.secondary)
                            .fixedSize()
                            .help("最終更新 \(updated.formatted(date: .complete, time: .standard))")
                    } else {
                        Text("未取得").font(.system(size: 9.5)).foregroundStyle(.secondary)
                    }
                }
            }
            .contentShape(Rectangle())
            .contextMenu {
                let index = model.providerOrder.firstIndex(of: provider) ?? 0
                Button("上へ移動（メニューバーでは左へ）") { model.moveProvider(provider, to: index - 1) }
                    .disabled(index == 0)
                Button("下へ移動（メニューバーでは右へ）") { model.moveProvider(provider, to: index + 1) }
                    .disabled(index == model.providerOrder.count - 1)
            }
            if enabled {
                providerDetails(provider, snapshot: snapshot, error: error)
            }
        }.padding(15)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor).opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(
            dragging ? Color.accentColor.opacity(0.75) : Color.primary.opacity(0.055), lineWidth: dragging ? 1.5 : 1))
        .shadow(color: .black.opacity(dragging ? 0.22 : 0), radius: dragging ? 10 : 0, y: dragging ? 4 : 0)
        .onHover { hovering in
            if hovering { hoveredCards.insert(provider) } else { hoveredCards.remove(provider) }
        }
    }

    private func providerDetails(_ provider: Provider, snapshot: UsageSnapshot?, error: String?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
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
        }
    }

    private func setting<Value>(_ provider: Provider, _ keyPath: WritableKeyPath<PollingConfiguration, Value>) -> Binding<Value> {
        Binding(get: { model.configuration(for: provider)[keyPath: keyPath] }, set: { value in
            var configuration = model.configuration(for: provider)
            configuration[keyPath: keyPath] = value
            model.setConfiguration(configuration, for: provider)
        })
    }

    private func windowRow(_ title: String, window: UsageWindow?) -> some View {
        let valid = window.flatMap { $0.isExpired(at: model.now) ? nil : $0 }
        let usage = valid?.usedPercent ?? 0
        let fraction = QuotaStyle.barFraction(usage, showsRemaining: model.showsRemaining)
        let exhausted = valid.map { QuotaStyle.isExhausted($0.usedPercent) } ?? false
        let barColor = QuotaStyle.levelFor(usage, thresholds: model.warningThresholds).color
        return VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 11, weight: .medium))
                Spacer()
                Text(UsageFormatting.percentage(window, remaining: model.showsRemaining, now: model.now))
                    .font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(exhausted ? QuotaLevel.red.color : Color.primary)
                Text(model.showsRemaining ? "残り" : "使用").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.07))
                    if valid != nil {
                        Capsule().fill(barColor).frame(width: geometry.size.width * fraction)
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

    private var warningSettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("メニューバーと詳細画面に共通で適用")
                .font(.system(size: 9.5)).foregroundStyle(.secondary)
            thresholdRow("黄色", color: QuotaLevel.yellow.color,
                         value: Binding(get: { model.warningThresholds.yellow }, set: { model.setYellowThreshold($0) }),
                         range: (model.warningThresholds.red + 1)...100)
            thresholdRow("赤色", color: QuotaLevel.red.color,
                         value: Binding(get: { model.warningThresholds.red }, set: { model.setRedThreshold($0) }),
                         range: 0...(model.warningThresholds.yellow - 1))
        }
    }

    private func thresholdRow(_ title: String, color: Color, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title)
            Spacer()
            Text("残り")
            TextField(title, value: value, format: .number.grouping(.never))
                .labelsHidden().textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing).monospacedDigit().frame(width: 40)
                .accessibilityLabel("\(title)になる残量の割合")
            Text("%以下")
            Stepper(title, value: value, in: range).labelsHidden().fixedSize()
                .accessibilityLabel("\(title)になる残量の割合を調整")
        }.font(.system(size: 10)).controlSize(.small)
    }
}

private struct CardHeightsKey: PreferenceKey {
    static let defaultValue: [Provider: CGFloat] = [:]
    static func reduce(value: inout [Provider: CGFloat], nextValue: () -> [Provider: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

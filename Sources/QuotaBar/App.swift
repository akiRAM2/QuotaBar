import AppKit
import SwiftUI
import Combine
import Darwin

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSViewToolTipOwner {
    private let model: UsageModel
    private var statusItem: NSStatusItem!
    private var statusView: StatusBarContentView!
    private lazy var details = DetailsPanelController(model: model)
    private var subscription: AnyCancellable?
    private weak var tooltipButton: NSStatusBarButton?
    private var tooltipBounds = NSRect.zero
    private var tooltipTag: NSView.ToolTipTag?

    init(model: UsageModel) {
        self.model = model
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let bundleID = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            NSApplication.shared.terminate(nil); return
        }
        NSApp.setActivationPolicy(.accessory)
        statusItem = NSStatusBar.system.statusItem(withLength: StatusBarArtwork.size(for: model).width)
        if let button = statusItem.button {
            configure(button)
            statusView = StatusBarContentView(model: model, frame: button.bounds)
            statusView.autoresizingMask = [.width, .height]
            button.addSubview(statusView)
        }
        subscription = model.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async {
                self?.updateTitle()
                self?.details.updateIfShown()
            }
        }
        updateTitle(); model.start()
        if CommandLine.arguments.contains("--show") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.togglePopover() }
        }
    }

    private func updateTitle() {
        let width = StatusBarArtwork.size(for: model).width
        if statusItem.length != width { statusItem.length = width }
        if let button = statusItem.button {
            configure(button)
            if statusView.superview !== button {
                statusView.removeFromSuperview()
                statusView.frame = button.bounds
                button.addSubview(statusView)
            }
            if tooltipButton !== button || tooltipBounds != button.bounds {
                if let tooltipTag { tooltipButton?.removeToolTip(tooltipTag) }
                tooltipButton = button
                tooltipBounds = button.bounds
                tooltipTag = button.addToolTip(button.bounds, owner: self, userData: nil)
            }
        }
        statusView?.needsDisplay = true
        statusItem.button?.setAccessibilityLabel("QuotaBar 使用枠")
        statusItem.button?.setAccessibilityValue(model.statusTitle)
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag,
              point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        // AppKit requests the text immediately before showing its native tooltip.
        // Use the current clock without publishing a model change inside that callback.
        model.resetTooltip(at: Date())
    }

    @objc private func togglePopover() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            guard let button = statusItem.button else { return }
            let menu = NSMenu()
            let open = NSMenuItem(title: "詳細画面を開く", action: #selector(openDetails), keyEquivalent: "")
            open.target = self; menu.addItem(open)
            menu.addItem(.separator())
            let quit = NSMenuItem(title: "アプリを終了", action: #selector(quitApp), keyEquivalent: "q")
            quit.target = self; menu.addItem(quit)
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY), in: button)
            return
        }
        if details.isShown { details.close(); return }
        openDetails()
    }

    private func configure(_ button: NSStatusBarButton) {
        guard button.target !== self || button.action != #selector(togglePopover) else { return }
        button.target = self; button.action = #selector(togglePopover)
        button.isEnabled = true
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc private func openDetails() {
        guard let button = statusItem.button else { return }
        model.now = Date()
        if !CommandLine.arguments.contains("--preview") { model.claude = model.store.read(.claude) }
        details.show(relativeTo: button)
    }

    @objc private func quitApp() { NSApplication.shared.terminate(nil) }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openDetails()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }
}

@main struct QuotaBarMain {
    @MainActor static func main() {
        signal(SIGPIPE, SIG_IGN)
        let args = CommandLine.arguments
        if args.contains("--cleanup-legacy-bridge") {
            do { if BridgeInstaller().isInstalled { try BridgeInstaller().uninstall() } }
            catch { fail(error) }
            return
        }
        if args.contains("--claude-statusline") {
            let forward = args.firstIndex(of: "--forward").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
            ClaudeBridge.run(forward: forward); return
        }
        if args.contains("--install-claude-bridge") || args.contains("--uninstall-claude-bridge") {
            do {
                if args.contains("--uninstall-claude-bridge") {
                    try BridgeInstaller().uninstall(); print("Claude Code連携を解除しました。")
                } else {
                    try BridgeInstaller().install(); print("Claude Code連携を設定しました。次の応答時に使用枠を受信します。")
                }
            } catch { fail(error) }
            return
        }
        if args.contains("--diagnose") {
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
            let clients: [(Provider, () throws -> UsageSnapshot)] = [
                (.codex, { try CodexClient().fetch() }), (.claude, { try ClaudeCLI.fetchUsage() }),
                (.antigravity, { try AntigravityCLI.fetchUsage() })
            ]
            var failed = false
            for (provider, fetch) in clients {
                do { print(String(decoding: try encoder.encode(fetch()), as: UTF8.self)) }
                catch {
                    failed = true
                    FileHandle.standardError.write(Data("\(provider.title): \(error.localizedDescription)\n".utf8))
                }
            }
            if failed { exit(1) }
            return
        }
        if let index = args.firstIndex(of: "--render-preview"), index + 1 < args.count {
            do { try renderPreview(to: URL(fileURLWithPath: args[index + 1])) }
            catch { fail(error) }
            return
        }
        if let index = args.firstIndex(of: "--render-status-preview"), index + 1 < args.count {
            do { try renderStatusPreview(to: URL(fileURLWithPath: args[index + 1]), dark: args.contains("--dark")) }
            catch { fail(error) }
            return
        }
        let app = NSApplication.shared
        let model = UsageModel(preview: args.contains("--preview"))
        if args.contains("--preview"), args.contains("--update-preview") {
            model.setPreviewUpdate(AvailableUpdate(tag: "v9.9.9", page: UpdateCheck.releasesFallbackURL))
        }
        let delegate = AppDelegate(model: model)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    private static func fail(_ error: Error) -> Never {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8)); exit(1)
    }

    @MainActor private static func renderPreview(to url: URL) throws {
        let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
        let model = UsageModel(preview: true)
        if CommandLine.arguments.contains("--reordered-preview") { model.moveProvider(.antigravity, to: 0) }
        model.showsRemaining = !CommandLine.arguments.contains("--usage-view")
        if CommandLine.arguments.contains("--exhausted-preview") { model.codex?.fiveHour = UsageWindow(usedPercent: 100, resetsAt: model.codex?.fiveHour?.resetsAt) }
        if CommandLine.arguments.contains("--update-preview") {
            model.setPreviewUpdate(AvailableUpdate(tag: "v9.9.9", page: UpdateCheck.releasesFallbackURL))
        }
        model.warningSettingsExpanded = CommandLine.arguments.contains("--expanded-settings")
        if CommandLine.arguments.contains("--polling-preview") {
            model.setConfiguration(PollingConfiguration(intervalMinutes: 15), for: .codex)
            model.setConfiguration(PollingConfiguration(isVisible: false, intervalMinutes: 30), for: .antigravity)
        }
        let dark = CommandLine.arguments.contains("--dark")
        app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let view = PopoverView(model: model)
            .environment(\.colorScheme, dark ? .dark : .light)
        let host = NSHostingView(rootView: view)
        host.appearance = app.appearance
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            throw UsageError.message("プレビューを描画できませんでした。")
        }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw UsageError.message("プレビューを保存できませんでした。")
        }
        try png.write(to: url)
        print(url.path)
    }

    @MainActor private static func renderStatusPreview(to url: URL, dark: Bool) throws {
        let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
        app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let model = UsageModel(preview: true)
        if CommandLine.arguments.contains("--reordered-preview") { model.moveProvider(.antigravity, to: 0) }
        model.showsRemaining = !CommandLine.arguments.contains("--usage-view")
        if CommandLine.arguments.contains("--exhausted-preview") { model.codex?.fiveHour = UsageWindow(usedPercent: 100, resetsAt: model.codex?.fiveHour?.resetsAt) }
        if CommandLine.arguments.contains("--hide-all") {
            for provider in Provider.allCases { model.setConfiguration(PollingConfiguration(isVisible: false), for: provider) }
        } else if CommandLine.arguments.contains("--polling-preview") {
            model.setConfiguration(PollingConfiguration(isVisible: false), for: .antigravity)
        }
        let size = StatusBarArtwork.size(for: model)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 3), pixelsHigh: Int(size.height * 3), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            throw UsageError.message("メニューバーのプレビューを描画できませんでした。")
        }
        bitmap.size = size
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: 3, y: 3)
        let rect = NSRect(origin: .zero, size: size)
        (dark ? NSColor(srgbRed: 0.13, green: 0.13, blue: 0.14, alpha: 1) : .windowBackgroundColor).setFill()
        rect.fill()
        StatusBarArtwork.draw(model: model, in: rect, dark: dark)
        NSGraphicsContext.restoreGraphicsState()
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw UsageError.message("メニューバーのプレビューを保存できませんでした。")
        }
        try png.write(to: url)
        print(url.path)
    }
}

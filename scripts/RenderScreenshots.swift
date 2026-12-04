import AppKit
import SwiftUI

// Standalone documentation renderer: use the same icons, views, formatting and sample
// data as the application, without adding screenshot-only UI to the shipped app.
extension Bundle {
    static let module = Bundle(url: URL(fileURLWithPath:
        ProcessInfo.processInfo.environment["QUOTABAR_PREVIEW_RESOURCES"]!))!
}

@main struct RenderScreenshots {
    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let model = UsageModel(preview: true)
        if CommandLine.arguments.contains("--tooltip-only") {
            try tooltip(model, to: output.appendingPathComponent("menubar-tooltip.png"))
            return
        }
        try status(model, dark: true, to: output.appendingPathComponent("menubar-dark.png"))
        try status(model, dark: false, to: output.appendingPathComponent("menubar.png"))
        try tooltip(model, to: output.appendingPathComponent("menubar-tooltip.png"))
        model.codex?.fiveHour = UsageWindow(usedPercent: 100, resetsAt: model.codex?.fiveHour?.resetsAt)
        try status(model, dark: true, to: output.appendingPathComponent("menubar-exhausted.png"))
        let details = UsageModel(preview: true)
        try detail(details, to: output.appendingPathComponent("details.png"))
        details.setConfiguration(PollingConfiguration(isEnabled: false), for: .antigravity)
        details.warningSettingsExpanded = true
        try detail(details, to: output.appendingPathComponent("details-expanded.png"))
        details.warningSettingsExpanded = false
        details.moveProvider(.antigravity, to: 0)
        try detail(details, to: output.appendingPathComponent("details-reordered.png"))
    }

    @MainActor static func appearance(_ dark: Bool) {
        NSApplication.shared.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    }

    @MainActor static func status(_ model: UsageModel, dark: Bool, to url: URL) throws {
        appearance(dark)
        let size = StatusBarArtwork.size(for: model)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 3),
            pixelsHigh: Int(size.height * 3), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = size
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSApplication.shared.appearance!.performAsCurrentDrawingAppearance {
            (dark ? NSColor(srgbRed: 0.13, green: 0.13, blue: 0.14, alpha: 1) : .windowBackgroundColor).setFill()
            NSRect(origin: .zero, size: size).fill()
            StatusBarArtwork.draw(model: model, in: NSRect(origin: .zero, size: size), dark: dark)
        }
        NSGraphicsContext.restoreGraphicsState()
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
    }

    @MainActor static func detail(_ model: UsageModel, to url: URL) throws {
        appearance(false)
        let host = NSHostingView(rootView: PopoverView(model: model).environment(\.colorScheme, .light))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        try capture(host, to: url)
    }

    @MainActor static func tooltip(_ model: UsageModel, to url: URL) throws {
        appearance(true)
        let label = NSTextField(labelWithString: model.resetTooltip)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .labelColor
        label.sizeToFit()
        let tipSize = NSSize(width: label.frame.width + 20, height: label.frame.height + 16)
        let barSize = StatusBarArtwork.size(for: model)
        let width = max(tipSize.width, barSize.width) + 24
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: tipSize.height + barSize.height + 32))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(srgbRed: 0.13, green: 0.13, blue: 0.14, alpha: 1).cgColor
        let tip = NSVisualEffectView(frame: NSRect(x: (width - tipSize.width) / 2, y: 12,
            width: tipSize.width, height: tipSize.height))
        tip.material = .toolTip
        tip.blendingMode = .withinWindow
        tip.state = .active
        tip.wantsLayer = true
        tip.layer?.cornerRadius = 6
        tip.layer?.masksToBounds = true
        tip.layer?.borderWidth = 0.5
        tip.layer?.borderColor = NSColor.separatorColor.cgColor
        label.frame.origin = NSPoint(x: 10, y: 8)
        tip.addSubview(label)
        root.addSubview(tip)
        root.addSubview(StatusBarContentView(model: model, frame: NSRect(
            x: (width - barSize.width) / 2, y: root.bounds.height - barSize.height - 8,
            width: barSize.width, height: barSize.height)))
        try capture(root, scale: 2, to: url)
    }

    @MainActor static func capture(_ view: NSView, scale: Int = 1, to url: URL) throws {
        view.appearance = NSApplication.shared.appearance
        let window = NSWindow(contentRect: view.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil,
            pixelsWide: Int(view.bounds.width) * scale, pixelsHigh: Int(view.bounds.height) * scale,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
        print(url.path)
    }
}

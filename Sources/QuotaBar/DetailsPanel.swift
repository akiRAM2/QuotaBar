import AppKit
import SwiftUI

enum PanelPlacement {
    /// All rectangles use screen coordinates, including negative origins on secondary displays.
    static func frame(anchor: NSRect, desiredSize: NSSize, visibleFrame: NSRect,
                      margin: CGFloat = 8, gap: CGFloat = 6) -> NSRect {
        let inset = max(0, min(margin, min(visibleFrame.width, visibleFrame.height) / 4))
        let safe = visibleFrame.insetBy(dx: inset, dy: inset)
        let top = max(safe.minY + 1, min(safe.maxY, anchor.minY - gap))
        let width = max(1, min(desiredSize.width, safe.width))
        let height = max(1, min(desiredSize.height, top - safe.minY))
        let x = min(max(anchor.midX - width / 2, safe.minX), safe.maxX - width)
        return NSRect(x: x, y: top - height, width: width, height: height)
    }
}

private final class DetailsPanel: NSPanel {
    var dismiss: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { dismiss?() }
}

private struct BoundedDetailsView: View {
    @ObservedObject var model: UsageModel
    let size: NSSize

    var body: some View {
        ScrollView(.vertical) {
            PopoverView(model: model, width: size.width)
                .fixedSize(horizontal: false, vertical: true)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: size.width, height: size.height)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

@MainActor final class DetailsPanelController {
    private let model: UsageModel
    private let panel: DetailsPanel
    private weak var anchorButton: NSStatusBarButton?
    private var outsideClick: Any?
    private var localClick: Any?
    var isShown: Bool { panel.isVisible }

    init(model: UsageModel) {
        self.model = model
        panel = DetailsPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.title = "QuotaBar"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = true
        panel.collectionBehavior = [.transient, .moveToActiveSpace, .fullScreenAuxiliary]
        panel.dismiss = { [weak self] in self?.close() }
    }

    func show(relativeTo button: NSStatusBarButton) {
        close()
        anchorButton = button
        positionAndSize()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.close() }
        }
        localClick = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self else { return event }
            if event.window != self.panel && event.window != self.anchorButton?.window {
                self.close()
            }
            return event
        }
    }

    func updateIfShown() {
        if isShown { positionAndSize() }
    }

    func close() {
        panel.orderOut(nil)
        if let outsideClick { NSEvent.removeMonitor(outsideClick); self.outsideClick = nil }
        if let localClick { NSEvent.removeMonitor(localClick); self.localClick = nil }
    }

    private func positionAndSize() {
        guard let button = anchorButton, let window = button.window else { return }
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: anchor.midX, y: anchor.midY)) })
                ?? window.screen ?? NSScreen.main else { return }
        let width = min(390, max(1, screen.visibleFrame.width - 16))
        let measurement = NSHostingView(rootView: PopoverView(model: model, width: width)
            .fixedSize(horizontal: false, vertical: true))
        let height = measurement.fittingSize.height
        let desired = NSSize(width: width, height: height.isFinite && height > 0 ? height : 560)
        let frame = PanelPlacement.frame(anchor: anchor, desiredSize: desired, visibleFrame: screen.visibleFrame)
        if panel.contentView == nil || panel.frame.size != frame.size {
            panel.contentView = NSHostingView(rootView: BoundedDetailsView(model: model, size: frame.size))
        }
        panel.setFrame(frame, display: true)
    }
}

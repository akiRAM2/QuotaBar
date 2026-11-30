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

enum PanelDismissal {
    static func shouldClose(point: NSPoint, eventTime: TimeInterval, openedAt: TimeInterval,
                            panelFrame: NSRect, anchorFrame: NSRect, menuTracking: Bool) -> Bool {
        guard eventTime > openedAt, !menuTracking else { return false }
        return !panelFrame.contains(point) && !anchorFrame.insetBy(dx: -2, dy: -2).contains(point)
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
    private var localKey: Any?
    private var hostingView: NSHostingView<BoundedDetailsView>?
    private var observers: [NSObjectProtocol] = []
    private var presentationID = UUID()
    private var openedAt: TimeInterval = 0
    private var anchorFrame = NSRect.zero
    private var menuTracking = false
    var isShown: Bool { panel.isVisible }

    init(model: UsageModel) {
        self.model = model
        panel = DetailsPanel(contentRect: .zero, styleMask: [.borderless],
                             backing: .buffered, defer: false)
        panel.title = "QuotaBar"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.transient, .moveToActiveSpace, .fullScreenAuxiliary]
        panel.dismiss = { [weak self] in
            guard let self else { return }
            if !self.model.cancelProviderDrag() { self.close() }
        }
        observers.append(NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.menuTracking = true }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.menuTracking = false }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, ProcessInfo.processInfo.systemUptime > self.openedAt + 0.2, !self.menuTracking else { return }
                self.close()
            }
        })
    }

    func show(relativeTo button: NSStatusBarButton) {
        close()
        presentationID = UUID()
        let id = presentationID
        openedAt = ProcessInfo.processInfo.systemUptime
        anchorButton = button
        positionAndSize()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            let point = NSEvent.mouseLocation
            let time = event.timestamp
            Task { @MainActor in
                guard let self, self.presentationID == id else { return }
                self.handleOutsideClick(point: point, time: time)
            }
        }
        localClick = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self else { return event }
            if self.presentationID == id {
                let point = event.window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
                self.handleOutsideClick(point: point, time: event.timestamp)
            }
            return event
        }
        localKey = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.presentationID == id, event.window === self.panel,
                  event.keyCode == 53, self.model.cancelProviderDrag() else { return event }
            return nil
        }
    }

    func updateIfShown() {
        // Reordering preserves total height. Avoid rebuilding a measurement host on every
        // mouse event; defer any incoming snapshot's size change until the drag ends.
        if isShown && model.providerDrag == nil { positionAndSize() }
    }

    func close() {
        presentationID = UUID()
        model.finishProviderDrag()
        panel.orderOut(nil)
        if let outsideClick { NSEvent.removeMonitor(outsideClick); self.outsideClick = nil }
        if let localClick { NSEvent.removeMonitor(localClick); self.localClick = nil }
        if let localKey { NSEvent.removeMonitor(localKey); self.localKey = nil }
    }

    private func handleOutsideClick(point: NSPoint, time: TimeInterval) {
        if PanelDismissal.shouldClose(point: point, eventTime: time, openedAt: openedAt,
                                      panelFrame: panel.frame, anchorFrame: anchorFrame, menuTracking: menuTracking) {
            close()
        }
    }

    private func positionAndSize() {
        guard let button = anchorButton else { return }
        let mouse = NSEvent.mouseLocation
        let anchor = button.window.map { $0.convertToScreen(button.convert(button.bounds, to: nil)) }
            ?? NSRect(x: mouse.x, y: mouse.y, width: 1, height: 1)
        anchorFrame = anchor
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: anchor.midX, y: anchor.midY)) })
                ?? button.window?.screen ?? NSScreen.main else { return }
        let width = min(390, max(1, screen.visibleFrame.width - 16))
        let measurement = NSHostingView(rootView: PopoverView(model: model, width: width)
            .fixedSize(horizontal: false, vertical: true))
        let height = measurement.fittingSize.height
        let desired = NSSize(width: width, height: height.isFinite && height > 0 ? height : 560)
        let frame = PanelPlacement.frame(anchor: anchor, desiredSize: desired, visibleFrame: screen.visibleFrame)
        if let hostingView {
            if panel.frame.size != frame.size {
                hostingView.rootView = BoundedDetailsView(model: model, size: frame.size)
            }
        } else {
            let host = NSHostingView(rootView: BoundedDetailsView(model: model, size: frame.size))
            hostingView = host
            panel.contentView = host
        }
        panel.setFrame(frame, display: true)
    }
}

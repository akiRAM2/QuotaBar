import AppKit
import SwiftUI

enum QuotaLevel: Equatable {
    case green, yellow, red

    static func forRemaining(_ percent: Double, thresholds: WarningThresholds = WarningThresholds()) -> QuotaLevel {
        if percent <= Double(thresholds.red) { return .red }
        if percent <= Double(thresholds.yellow) { return .yellow }
        return .green
    }

    var nsColor: NSColor {
        switch self {
        case .green: return NSColor(srgbRed: 0.15, green: 0.76, blue: 0.34, alpha: 1)
        case .yellow: return NSColor(srgbRed: 0.98, green: 0.77, blue: 0.06, alpha: 1)
        // Match Windows: a darker, orange-leaning red (#D84315).
        case .red: return NSColor(srgbRed: 216.0 / 255, green: 67.0 / 255, blue: 21.0 / 255, alpha: 1)
        }
    }
    var color: Color { Color(nsColor: nsColor) }
}

enum QuotaStyle {
    /// Use the same rounding as the displayed remaining percentage, including fractional quotas.
    static func isExhausted(_ usedPercent: Double) -> Bool {
        (100 - usedPercent).rounded() <= 0
    }

    /// An exhausted quota fills the whole bar in either display mode so it remains visible.
    static func barFraction(_ usedPercent: Double, showsRemaining: Bool) -> Double {
        if isExhausted(usedPercent) { return 1 }
        return min(1, max(0, (showsRemaining ? 100 - usedPercent : usedPercent) / 100))
    }

    static func levelFor(_ usedPercent: Double, thresholds: WarningThresholds = WarningThresholds()) -> QuotaLevel {
        isExhausted(usedPercent) ? .red : QuotaLevel.forRemaining(100 - usedPercent, thresholds: thresholds)
    }
}

@MainActor enum ServiceIcons {
    private static var images: [String: NSImage] = [:]

    static func icon(_ provider: Provider) -> NSImage {
        let name = "service-\(provider.rawValue)"
        if let image = images[name] { return image }
        let appResources = Bundle.main.resourceURL?.appendingPathComponent("QuotaBar_QuotaBar.bundle")
        let bundle = appResources.flatMap { Bundle(url: $0) } ?? Bundle.module
        guard let url = bundle.url(forResource: name, withExtension: "svg", subdirectory: "Resources"),
              let image = NSImage(contentsOf: url) else {
            assertionFailure("Missing bundled service icon: \(name)")
            return NSImage(size: NSSize(width: 24, height: 24))
        }
        image.isTemplate = false
        images[name] = image
        return image
    }
}

/// Native status-bar artwork. The shared display preference controls both bars and numbers.
@MainActor enum StatusBarArtwork {
    static func size(for model: UsageModel) -> NSSize {
        NSSize(width: model.visibleProviders.isEmpty ? 26 : model.visibleProviders.count * 82, height: 24)
    }

    static func draw(model: UsageModel, in rect: NSRect, dark: Bool) {
        if model.visibleProviders.isEmpty {
            ("QB" as NSString).draw(in: NSRect(x: 3, y: 5, width: 23, height: 15), withAttributes: [
                .font: NSFont.systemFont(ofSize: 10, weight: .semibold), .foregroundColor: NSColor.labelColor
            ])
            return
        }
        for (index, provider) in model.visibleProviders.enumerated() {
            let offset = CGFloat(index) * 82
            let snapshot = model.snapshot(for: provider)
            ServiceIcons.icon(provider).draw(in: NSRect(x: offset, y: 3, width: 18, height: 18))
            for (row, entry) in [("5h", snapshot?.fiveHour), ("W", snapshot?.weekly)].enumerated() {
                let y = row == 0 ? CGFloat(13) : CGFloat(2)
                let window = entry.1.flatMap { $0.isExpired(at: model.now) ? nil : $0 }
                let displayed = window.map { model.showsRemaining ? 100 - $0.usedPercent : $0.usedPercent }
                let fraction = window.map { QuotaStyle.barFraction($0.usedPercent, showsRemaining: model.showsRemaining) } ?? 0
                let stale = model.isStale(provider)
                let failed = model.error(for: provider) != nil
                let textColor = NSColor.labelColor.withAlphaComponent(stale || failed ? 0.55 : 1)
                let style = NSMutableParagraphStyle(); style.alignment = .left
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedSystemFont(ofSize: 8, weight: .medium),
                    .foregroundColor: textColor, .paragraphStyle: style
                ]
                let label = entry.0 as NSString
                let textWidth = label.size(withAttributes: attrs).width
                label.draw(in: NSRect(x: offset + 25 - textWidth / 2, y: y - 1, width: textWidth, height: 11), withAttributes: attrs)
                let track = NSRect(x: offset + 32, y: y + 2.5, width: 18, height: 4)
                NSColor.labelColor.withAlphaComponent(0.16).setFill()
                NSBezierPath(roundedRect: track, xRadius: 2, yRadius: 2).fill()
                if let window, fraction > 0 {
                    QuotaStyle.levelFor(window.usedPercent, thresholds: model.warningThresholds).nsColor.withAlphaComponent(stale || failed ? 0.5 : 1).setFill()
                    NSBezierPath(roundedRect: NSRect(x: track.minX, y: track.minY, width: track.width * fraction, height: track.height), xRadius: 2, yRadius: 2).fill()
                }
                let value = displayed.map { "\(Int($0.rounded()))%" } ?? "—"
                let suffix = stale || failed ? "*" : ""
                var valueAttributes = attrs
                if let window, QuotaStyle.isExhausted(window.usedPercent) {
                    valueAttributes[.foregroundColor] = QuotaLevel.red.nsColor.withAlphaComponent(stale || failed ? 0.55 : 1)
                }
                ((value + suffix) as NSString).draw(in: NSRect(x: offset + 53, y: y - 1, width: 28, height: 11), withAttributes: valueAttributes)
            }
        }
    }

}

@MainActor final class StatusBarContentView: NSView {
    let model: UsageModel
    init(model: UsageModel, frame: NSRect) {
        self.model = model
        super.init(frame: frame)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    // Keep the entire native status-bar button clickable.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.cgContext.translateBy(x: 0, y: (bounds.height - StatusBarArtwork.size(for: model).height) / 2)
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        StatusBarArtwork.draw(model: model, in: bounds, dark: dark)
        NSGraphicsContext.restoreGraphicsState()
    }
}

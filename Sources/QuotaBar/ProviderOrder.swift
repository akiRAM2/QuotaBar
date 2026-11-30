import Foundation

enum ProviderOrder {
    static func normalized(_ keys: [String]?) -> [Provider] {
        var seen = Set<Provider>()
        return ((keys ?? []).compactMap { Provider(rawValue: $0.lowercased()) } + Provider.allCases)
            .filter { seen.insert($0).inserted }
    }
}

/// Logical card geometry never includes presentation offsets or animation frames.
struct ProviderCardLayout {
    let order: [Provider]
    let heights: [Provider: CGFloat]
    static let spacing: CGFloat = 17

    func top(of provider: Provider) -> CGFloat {
        order.prefix(while: { $0 != provider }).reduce(0) { $0 + (heights[$1] ?? 0) + Self.spacing }
    }

    var height: CGFloat {
        order.reduce(0) { $0 + (heights[$1] ?? 0) } + CGFloat(max(0, order.count - 1)) * Self.spacing
    }

    func destination(for provider: Provider, pointerY: CGFloat) -> Int? {
        guard var index = order.firstIndex(of: provider),
              order.allSatisfy({ (heights[$0] ?? 0) > 0 }) else { return nil }
        var next = order
        // Recompute logical tops after each swap, even if a single event crosses several cards.
        while true {
            let layout = Self(order: next, heights: heights)
            if index > 0 {
                let previous = next[index - 1]
                if pointerY < layout.top(of: previous) + heights[previous]! / 2 {
                    next.swapAt(index, index - 1)
                    index -= 1
                    continue
                }
            }
            if index < next.count - 1 {
                let following = next[index + 1]
                if pointerY > layout.top(of: following) + heights[following]! / 2 {
                    next.swapAt(index, index + 1)
                    index += 1
                    continue
                }
            }
            return index
        }
    }
}

struct ProviderCardDrag {
    let provider: Provider
    let originalOrder: [Provider]
    let grabOffset: CGFloat
    var pointerY: CGFloat

    func offset(in layout: ProviderCardLayout) -> CGFloat {
        let maximum = max(0, layout.height - (layout.heights[provider] ?? 0)) + 8
        let visualTop = min(max(pointerY - grabOffset, -8), maximum)
        return visualTop - layout.top(of: provider)
    }
}

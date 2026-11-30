import Foundation

struct WarningThresholds: Codable, Equatable {
    private(set) var yellow: Int
    private(set) var red: Int

    init(yellow: Int = 25, red: Int = 10) {
        self.yellow = min(100, max(1, yellow))
        self.red = min(self.yellow - 1, max(0, red))
    }

    private enum CodingKeys: String, CodingKey { case yellow, red }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(yellow: try container.decodeIfPresent(Int.self, forKey: .yellow) ?? 25,
                  red: try container.decodeIfPresent(Int.self, forKey: .red) ?? 10)
    }

    func settingYellow(_ percent: Int) -> WarningThresholds {
        WarningThresholds(yellow: max(red + 1, percent), red: red)
    }

    func settingRed(_ percent: Int) -> WarningThresholds {
        WarningThresholds(yellow: yellow, red: percent)
    }
}

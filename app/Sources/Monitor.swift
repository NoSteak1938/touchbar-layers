// The weather, written by the Node collector to ~/Library/Caches/touch-bar-ai-sidekick/monitor.json.

import Foundation

struct MonitorField { let value: Double? }

enum MonitorData {
    static func load() -> [String: MonitorField] {
        guard let d = try? Data(contentsOf: Paths.weather),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        return o.compactMapValues { ($0 as? [String: Any]).map { MonitorField(value: $0["value"] as? Double) } }
    }
}

import Foundation

/// Sistemin uygulama hakkında tuttuğu rapor (MetricKit) → ham günlüğe yazılacak
/// kısa satırlar: uygulama neden kapandı, nerede takıldı ya da çok işlemci harcadı.
/// Raporda konum yoktur.
public enum Diagnosis {
    /// Günlük ölçümler: yalnızca sıfırdan farklı kapanış nedenleri ve toplam yük.
    public static func metrics(_ json: Data) -> String? {
        guard let d = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else { return nil }
        var out: [String] = []
        for (part, name) in [("backgroundExitData", "arkada kapanış"), ("foregroundExitData", "öndeyken kapanış")] {
            guard let e = (d["applicationExitMetrics"] as? [String: Any])?[part] as? [String: Any] else { continue }
            let seen = e.compactMap { k, v -> String? in
                guard let n = (v as? NSNumber)?.intValue, n > 0 else { return nil }
                return "\(k.replacingOccurrences(of: "cumulative", with: "").replacingOccurrences(of: "ExitCount", with: "")) \(n)"
            }.sorted()
            if !seen.isEmpty { out.append("\(name): \(seen.joined(separator: ", "))") }
        }
        for (part, key, name) in [("memoryMetrics", "peakMemoryUsage", "en çok bellek"), ("cpuMetrics", "cumulativeCPUTime", "işlemci"), ("gpuMetrics", "cumulativeGPUTime", "çizim"),
                                  ("applicationTimeMetrics", "cumulativeForegroundTime", "önde"), ("applicationTimeMetrics", "cumulativeBackgroundTime", "arkada")] {
            if let v = (d[part] as? [String: Any])?[key] { out.append("\(name) \(v)") }
        }
        return out.isEmpty ? nil : "sistem: " + out.joined(separator: " · ")
    }

    /// Takılma, aşırı işlemci ya da çökme: en ağır yolun uygulamaya ait son adımları.
    /// Adımlar "dosya+konum" biçimindedir, derlemenin simge dosyasıyla okunur.
    public static func stack(_ json: Data, app: String, limit: Int = 12) -> String? {
        guard let d = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else { return nil }
        let root = d["callStackTree"] as? [String: Any] ?? d
        guard let all = root["callStacks"] as? [[String: Any]] else { return nil }
        let chosen = all.first { ($0["threadAttributed"] as? NSNumber)?.boolValue == true } ?? all.first
        func weight(_ f: [String: Any]) -> Int { (f["sampleCount"] as? NSNumber)?.intValue ?? 0 }
        var level = chosen?["callStackRootFrames"] as? [[String: Any]] ?? [], path: [(name: String, text: String)] = []
        while let f = level.max(by: { weight($0) < weight($1) }), path.count < 600 {
            let n = f["binaryName"] as? String ?? "?"
            path.append((n, "\(n)+\((f["offsetIntoBinaryTextSegment"] as? NSNumber)?.intValue ?? 0)"))
            level = f["subFrames"] as? [[String: Any]] ?? []
        }
        guard !path.isEmpty else { return nil }
        // MetricKit kökü en içteki adımdan başlatır; iki uç da anlamlıdır.
        let mine = path.filter { $0.name == app }.prefix(limit).map(\.text)
        let ends = path.prefix(3).map(\.text) + (path.count > 6 ? ["…"] : []) + path.suffix(3).map(\.text)
        return "\(ends.joined(separator: " ")) | \(mine.isEmpty ? "uygulama adımı yok" : mine.joined(separator: " "))"
    }
}

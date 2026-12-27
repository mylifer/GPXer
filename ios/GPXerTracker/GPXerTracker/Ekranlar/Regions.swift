import Observation
import SwiftUI
import TrackerCore

/// İl ve ülke sınırları; ilk gerektiğinde okunur.
@MainActor @Observable
final class Regions {
    static let shared = Regions()
    private(set) var countries: Districts?
    private(set) var provinces: Districts?
    @ObservationIgnored private var busy = false

    func load() {
        guard !busy else { return }
        busy = true
        Task {
            provinces = await Task.detached { Self.read("tr-iller") }.value
            countries = await Task.detached { Self.read("ulkeler") }.value
        }
    }

    private nonisolated static func read(_ name: String) -> Districts? {
        guard let u = Bundle.main.url(forResource: name, withExtension: "geojson"), let d = try? Data(contentsOf: u) else { return nil }
        // Bir kez, benzeticide, sağlam dosya okunurken nedensiz kalmıştı: yeniden denenir.
        return (try? Districts(geojson: d)) ?? (try? Districts(geojson: d))
    }

    nonisolated static func country(_ code: String) -> String { Locale(identifier: "tr").localizedString(forRegionCode: code) ?? code }

    /// İzlerin ve duruşların geçtiği ülkeler.
    nonisolated static func visited(_ c: Districts, lines: [[Double]], stays: [DaySummary.Stay], turkey: Bool) -> Set<String> {
        var out = Set<String>()
        if turkey { out.insert("TR") }
        func look(_ la: Double, _ lo: Double) { if let n = c.name(lat: la, lon: lo) { out.insert(n) } }
        for l in lines {
            var last: (Double, Double)?
            // Beş kilometrede bir bakmak yeter.
            for i in stride(from: 0, to: l.count - 1, by: 2) where last.map({ meters($0.0, $0.1, l[i], l[i + 1]) > 5000 }) ?? true {
                last = (l[i], l[i + 1])
                look(l[i], l[i + 1])
            }
        }
        for s in stays where s.district == nil { look(s.lat, s.lon) }
        return out
    }
}


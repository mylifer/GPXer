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
}

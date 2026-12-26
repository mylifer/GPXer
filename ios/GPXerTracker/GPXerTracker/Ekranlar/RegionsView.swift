import Observation
import SwiftUI
import TrackerCore

/// Gezilen ülke, il ve ilçeler: haritada boyalı, yüzdesiyle.
struct RegionsView: View {
    private enum Level: String, CaseIterable { case country = "Ülke", province = "İl", district = "İlçe" }

    @State private var level = Level.district
    @State private var seenCountries: Set<String> = []
    private var data: AppData { .shared }
    private var countries: Districts? { Regions.shared.countries }
    private var provinces: Districts? { Regions.shared.provinces }

    private var areas: Districts? {
        switch level {
        case .country: countries
        case .province: provinces
        case .district: data.districts
        }
    }

    private var seen: Set<String> {
        switch level {
        case .country: return seenCountries
        case .province: return Set(data.seen.compactMap { $0.components(separatedBy: ", ").last })
        case .district: return data.seen
        }
    }

    var body: some View {
        List {
            Section { Segments(title: "Bölge", selection: $level, options: Level.allCases.map { ($0, $0.rawValue) }).bareRow() }
            if let a = areas {
                // Bir ülke birkaç parça olabilir (ör. Avustralya'nın adaları).
                let keys = Set(a.all.map(\.key)), n = keys.intersection(seen).count, all = keys.count
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(n) / \(all)").font(.title3.weight(.semibold))
                            Spacer()
                            Text(Double(n) / Double(max(1, all)), format: .percent.precision(.fractionLength(1))).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .monospacedDigit()
                        ProgressView(value: Double(n), total: Double(max(1, all))).tint(.green)
                    }
                    .padding(.vertical, 4)
                    NavigationLink("Liste") { list }
                }
            } else { ProgressView().frame(maxWidth: .infinity).bareRow() }
        }
        .screenList()
        .navigationTitle("Gezilen Bölgeler")
        .navigationBarTitleDisplayMode(.inline)
        .stage(scene)
        // Arşiv ve günler ekran açıldıktan sonra da yüklenebilir.
        .task(id: "\(Archive.shared.edition)|\(History.shared.past)|\(countries != nil)") { await load() }
    }

    private var scene: MapScene {
        let key = "\(level.rawValue)\(seen.count)\(areas != nil)"
        var s = MapScene(key: "bolgeler-" + key, fitKey: "bolgeler-" + key)
        // Ülkelerde gezilenler, ötekilerde bütün Türkiye görünür.
        if let a = areas { s.regions = .init(id: key, areas: a, seen: seen, onlySeen: level == .country) } else { s.fit = .none }
        return s
    }

    @ViewBuilder private var list: some View {
        switch level {
        case .district: DistrictsView()
        case .province: NameList(title: "İller", seen: seen.sorted(by: Self.byName), opens: true, missing: (provinces?.all.map(\.key) ?? []).filter { !seen.contains($0) }.sorted(by: Self.byName))
        case .country: NameList(title: "Ülkeler", seen: seenCountries.map(Regions.country).sorted(by: Self.byName), missing: [])
        }
    }

    private static func byName(_ a: String, _ b: String) -> Bool { a.localizedStandardCompare(b) == .orderedAscending }

    private func load() async {
        Regions.shared.load()
        guard let c = countries else { return }
        let lines = Archive.shared.records.flatMap(\.lines), stays = History.shared.days.flatMap(\.stays), turkey = !data.seen.isEmpty
        seenCountries = await Task.detached { Regions.visited(c, lines: lines, stays: stays, turkey: turkey) }.value
    }
}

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

private struct NameList: View {
    let title: String
    let seen: [String]
    /// Satırlar ilin sayfasını açar.
    var opens = false
    let missing: [String]
    var body: some View {
        List {
            Section("Gezilen (\(seen.count))") {
                if opens { ForEach(seen, id: \.self) { NavigationLink($0, value: Route.city($0)) } } else { ForEach(seen, id: \.self) { Label($0, systemImage: "checkmark") } }
            }
            if !missing.isEmpty { Section("Gidilmeyen (\(missing.count))") { ForEach(missing, id: \.self) { Text($0).foregroundStyle(.secondary) } } }
        }
        .screenList()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

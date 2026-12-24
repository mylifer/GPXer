import MapKit
import SwiftUI
import TrackerCore

/// Gezilen ülke, il ve ilçeler: haritada boyalı, yüzdesiyle.
struct RegionsView: View {
    private enum Level: String, CaseIterable { case country = "Ülke", province = "İl", district = "İlçe" }

    @State private var level = Level.district
    @State private var countries: Districts?
    @State private var provinces: Districts?
    @State private var seenCountries: Set<String> = []
    private var data: AppData { .shared }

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
        case .province: return Set(data.visited.compactMap { $0.components(separatedBy: ", ").last })
        case .district: return data.visited
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Bölge", selection: $level) { ForEach(Level.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).padding(10)
            if let a = areas {
                RegionMap(areas: a, seen: seen, key: "\(level.rawValue)\(seen.count)")
                // Bir ülke birkaç parça olabilir (ör. Avustralya'nın adaları).
                let keys = Set(a.all.map(\.key)), n = keys.intersection(seen).count, all = keys.count
                VStack(spacing: 6) {
                    ProgressView(value: Double(n), total: Double(max(1, all))).tint(.green)
                    HStack {
                        Text("\(n) / \(all) \(level.rawValue.lowercased(with: Locale(identifier: "tr")))").bold()
                        Spacer()
                        Text(Double(n) / Double(max(1, all)), format: .percent.precision(.fractionLength(1))).monospacedDigit()
                    }
                    NavigationLink("Listeyi göster") { list }
                }
                .padding()
            } else { Spacer(); ProgressView(); Spacer() }
        }
        .navigationTitle("Gezilen yerler")
        .navigationBarTitleDisplayMode(.inline)
        // Arşiv ve günler ekran açıldıktan sonra da yüklenebilir.
        .task(id: Archive.shared.records.count + History.shared.days.count) { await load() }
    }

    @ViewBuilder private var list: some View {
        switch level {
        case .district: DistrictsView()
        case .province: NameList(title: "İller", seen: seen.sorted(by: Self.byName), missing: (provinces?.all.map(\.key) ?? []).filter { !seen.contains($0) }.sorted(by: Self.byName))
        case .country: NameList(title: "Ülkeler", seen: seenCountries.map(Self.country).sorted(by: Self.byName), missing: [])
        }
    }

    private static func byName(_ a: String, _ b: String) -> Bool { a.localizedStandardCompare(b) == .orderedAscending }
    private static func country(_ code: String) -> String { Locale(identifier: "tr").localizedString(forRegionCode: code) ?? code }

    private func load() async {
        if provinces == nil { provinces = await Task.detached { Self.read("tr-iller") }.value }
        if countries == nil { countries = await Task.detached { Self.read("ulkeler") }.value }
        let c = countries
        guard let c else { return }
        let lines = Archive.shared.records.flatMap(\.lines), stays = History.shared.days.flatMap(\.stays)
        let anyTR = !data.visited.isEmpty
        seenCountries = await Task.detached {
            var out = Set<String>()
            if anyTR { out.insert("TR") }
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
        }.value
    }

    private nonisolated static func read(_ name: String) -> Districts? {
        guard let u = Bundle.main.url(forResource: name, withExtension: "geojson"), let d = try? Data(contentsOf: u) else { return nil }
        return try? Districts(geojson: d)
    }
}

private struct NameList: View {
    let title: String
    let seen: [String]
    let missing: [String]
    var body: some View {
        List {
            Section("Gezilen (\(seen.count))") { ForEach(seen, id: \.self) { Label($0, systemImage: "checkmark").foregroundStyle(.green) } }
            if !missing.isEmpty { Section("Gidilmeyen (\(missing.count))") { ForEach(missing, id: \.self) { Text($0).foregroundStyle(.secondary) } } }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct RegionMap: UIViewRepresentable {
    let areas: Districts
    let seen: Set<String>
    /// Değişince yeniden boyanır.
    let key: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let m = MKMapView()
        m.delegate = context.coordinator
        m.preferredConfiguration = MKStandardMapConfiguration(emphasisStyle: .muted)
        return m
    }

    func updateUIView(_ m: MKMapView, context: Context) {
        guard context.coordinator.key != key else { return }
        context.coordinator.key = key
        m.removeOverlays(m.overlays)
        var on: [MKPolygon] = [], off: [MKPolygon] = []
        for a in areas.all {
            let p = a.polys.map(Self.polygon)
            if seen.contains(a.key) { on += p } else { off += p }
        }
        let rest = MKMultiPolygon(off), painted = MKMultiPolygon(on)
        painted.title = "gezilen"
        m.addOverlay(rest)
        m.addOverlay(painted)
        // Ülkelerde gezilenler, ötekilerde bütün Türkiye görünür.
        let show = areas.all.count > 200 && areas.all.count < 300 && !on.isEmpty ? on : on + off
        let box = show.reduce(MKMapRect.null) { $0.union($1.boundingMapRect) }
        if !box.isNull { m.setVisibleMapRect(box, edgePadding: .init(top: 10, left: 10, bottom: 10, right: 10), animated: false) }
    }

    private static func polygon(_ rings: [[(Double, Double)]]) -> MKPolygon {
        func points(_ r: [(Double, Double)]) -> [CLLocationCoordinate2D] { r.map { CLLocationCoordinate2D(latitude: $0.1, longitude: $0.0) } }
        let outer = points(rings.first ?? [])
        let holes = rings.dropFirst().map { r -> MKPolygon in let c = points(r); return MKPolygon(coordinates: c, count: c.count) }
        return MKPolygon(coordinates: outer, count: outer.count, interiorPolygons: Array(holes))
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var key = ""
        func mapView(_ m: MKMapView, rendererFor o: MKOverlay) -> MKOverlayRenderer {
            guard let p = o as? MKMultiPolygon else { return MKOverlayRenderer(overlay: o) }
            let r = MKMultiPolygonRenderer(multiPolygon: p), painted = p.title == "gezilen"
            r.fillColor = painted ? UIColor.systemGreen.withAlphaComponent(0.5) : UIColor.systemGray.withAlphaComponent(0.06)
            r.strokeColor = painted ? UIColor.systemGreen : UIColor.systemGray.withAlphaComponent(0.5)
            r.lineWidth = painted ? 0.8 : 0.4
            return r
        }
    }
}

import MapKit
import SwiftUI
import TrackerCore

/// Keşif haritası: gezilen yerler açık, gidilmeyenler sisli.
struct ExploreView: View {
    private enum Level: String, CaseIterable { case province = "İl", district = "İlçe" }

    private struct Sums: Sendable {
        var key = ""
        var map: Explored
        var provinces: [Explored.Share] = []
        var districts: [Explored.Share] = []
        /// En çok gezilen il: harita oradan açılır.
        var home: (s: Double, w: Double, n: Double, e: Double)?
    }

    @State private var level = Level.province
    @State private var sums: Sums?
    private var history: History { .shared }
    private var archive: Archive { .shared }
    private var key: String { "\(archive.edition)|\(PhotoLife.shared.edition)|\(history.lines.count)|\(AppData.shared.districts != nil)" }

    var body: some View {
        List {
            Section { Segments(title: "Bölge", selection: $level, options: Level.allCases.map { ($0, $0.rawValue) }).bareRow() }
            if let s = sums {
                let list = level == .province ? s.provinces : s.districts
                if let top = list.first {
                    Section {
                        FactGrid(facts: [Fact(label: "Gezilen Alan", value: Self.area(s.provinces.reduce(0) { $0 + $1.area })), Fact(label: "En Çok Gezilen", value: Self.percent(top.part), note: top.name.components(separatedBy: ", ")[0])])
                    } footer: { Text("Harita yaklaşık 460 metrelik karelere bölünür; içinden geçtiğiniz kare gezilmiş sayılır. Uçuşlar sayılmaz.") }
                    Section { ForEach(list) { x in NavigationLink(value: Route.city(x.name.components(separatedBy: ", ").last ?? x.name)) { row(x) } } }
                } else { ContentUnavailableView(history.loading || archive.progress != nil ? "Okunuyor…" : "Henüz gezilen yer yok", systemImage: "cloud.fog").bareRow() }
            } else { HStack(spacing: 8) { ProgressView(); Text("Harita hazırlanıyor…").foregroundStyle(.secondary) }.frame(maxWidth: .infinity).bareRow() }
        }
        .screenList()
        .navigationTitle("Keşif Haritası")
        .navigationBarTitleDisplayMode(.inline)
        .stage(scene)
        .task { archive.refreshIfOld(); PhotoLife.shared.refreshIfOld() }
        .task(id: key) { await load() }
    }

    private func row(_ x: Explored.Share) -> some View {
        let p = x.name.components(separatedBy: ", ")
        return ItemRow(icon: level == .province ? "map.fill" : "mappin", color: level == .province ? .green : .blue, title: p[0], subtitle: (p.count > 1 ? p[1] + " · " : "") + Self.area(x.area), value: Self.percent(x.part))
    }

    private static func area(_ km2: Double) -> String { km2.formatted(.number.precision(.fractionLength(km2 < 10 ? 1 : 0))) + " km²" }
    private static func percent(_ p: Double) -> String { p.formatted(.percent.precision(.fractionLength(p < 0.1 ? 1 : 0)).locale(Locale(identifier: "tr"))) }

    private var scene: MapScene {
        var m = MapScene(key: "kesif-\(sums?.key ?? "")", fitKey: "kesif-\(sums?.home != nil)")
        m.fit = .none
        guard let s = sums else { return m }
        m.fog = .init(id: s.key, map: s.map)
        if let h = s.home { m.fit = .box(MapScene.box(south: h.s, west: h.w, north: h.n, east: h.e)) }
        return m
    }

    private func load() async {
        let phone = history.lines, records = archive.records, districts = AppData.shared.districts, key = key, photos = await PhotoLife.shared.gaps()
        let r = await Task.detached(priority: .userInitiated) { () -> Sums in
            let map = Explored(lines: phone.values.flatMap { $0 } + records.flatMap(\.ground), points: photos.flatMap(\.stops).map { ($0.lat, $0.lon) })
            var s = Sums(key: key, map: map)
            guard let districts else { return s }
            s.districts = map.shares(districts)
            s.provinces = Explored.provinces(s.districts, districts)
            if let top = s.provinces.max(by: { $0.seen < $1.seen }) {
                s.home = districts.only { $0.components(separatedBy: ", ").last == top.name }.bounds
            }
            return s
        }.value
        if !Task.isCancelled { sums = r }
    }
}

import MapKit
import SwiftUI
import TrackerCore

/// Keşif haritası: gezilen yerler açık, gidilmeyenler sisli.
struct ExploreView: View {
    private enum Level: String, CaseIterable { case province = "İl", district = "İlçe" }

    @State private var level = Level.province
    /// En çok gezilen il: harita oradan açılır.
    @State private var home: (s: Double, w: Double, n: Double, e: Double)?
    private var data: Exploring { .shared }
    private var archive: Archive { .shared }

    var body: some View {
        List {
            Section { Segments(title: "Bölge", selection: $level, options: Level.allCases.map { ($0, $0.rawValue) }).bareRow() }
            if let s = data.shares {
                let list = level == .province ? s.provinces : s.districts
                if let top = list.first {
                    Section {
                        FactGrid(facts: [Fact(label: "Gezilen Alan", value: Explored.Share.km2(s.provinces.reduce(0) { $0 + $1.area })), Fact(label: "En Çok Gezilen", value: top.percent, note: top.name.components(separatedBy: ", ")[0])])
                    } footer: { Text("Harita yaklaşık 460 metrelik karelere bölünür; içinden geçtiğiniz kare gezilmiş sayılır. Uçuşlar sayılmaz.") }
                    Section { ForEach(list) { x in NavigationLink(value: Route.city(x.name.components(separatedBy: ", ").last ?? x.name)) { row(x) } } }
                } else { ContentUnavailableView(History.shared.loading || archive.progress != nil ? "Okunuyor…" : "Henüz gezilen yer yok", systemImage: "cloud.fog").bareRow() }
            } else { HStack(spacing: 8) { ProgressView(); Text("Harita hazırlanıyor…").foregroundStyle(.secondary) }.frame(maxWidth: .infinity).bareRow() }
        }
        .screenList()
        .navigationTitle("Keşif Haritası")
        .navigationBarTitleDisplayMode(.inline)
        .stage(scene)
        .task { archive.refreshIfOld(); PhotoLife.shared.refreshIfOld() }
        .task(id: Exploring.key) { await data.load() }
        .task(id: "\(most ?? "")|\(AppData.shared.districts != nil)") { await find() }
    }

    private func row(_ x: Explored.Share) -> some View {
        let p = x.name.components(separatedBy: ", ")
        return ItemRow(icon: level == .province ? "map.fill" : "mappin", color: level == .province ? .green : .blue, title: p[0], subtitle: (p.count > 1 ? p[1] + " · " : "") + Explored.Share.km2(x.area), value: x.percent)
    }

    private var most: String? { data.shares?.provinces.max { $0.seen < $1.seen }?.name }

    private var scene: MapScene {
        var m = MapScene(key: "kesif-\(data.map?.key ?? "")", fitKey: "kesif-\(home != nil)")
        m.fit = .none
        if let s = data.map { m.fog = .init(id: s.key, map: s.cells) }
        if let h = home { m.fit = .box(MapScene.box(south: h.s, west: h.w, north: h.n, east: h.e)) }
        return m
    }

    private func find() async {
        guard home == nil, let most, let districts = AppData.shared.districts else { return }
        let b = await Task.detached(priority: .userInitiated) { districts.only { $0.components(separatedBy: ", ").last == most }.bounds }.value
        if !Task.isCancelled { home = b }
    }
}

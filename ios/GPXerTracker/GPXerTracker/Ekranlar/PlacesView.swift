import SwiftUI
import TrackerCore

private func monthStart() -> Double { (Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()).timeIntervalSince1970 }

/// "son gidiş: 3 hafta önce"
private func ago(_ t: Double) -> String {
    let s = Date().timeIntervalSince1970 - t
    return s < 900 ? "şimdi" : Date(timeIntervalSince1970: t).formatted(.relative(presentation: .named))
}

struct PlaceRow: View {
    let place: PlaceVisits
    /// Süre bu andan sonrası için yazılır; nil: bütün zamanlar.
    let from: Double?

    var body: some View {
        ItemRow(icon: place.place == nil ? "mappin" : "star.fill", color: place.place == nil ? .gray : .blue, title: place.name,
                subtitle: "\(place.count(from: from ?? -.infinity)) ziyaret · \(ago(place.last))", value: Fmt.duration(place.seconds(from: from ?? -.infinity)))
    }
}

/// Yerler sekmesi.
struct PlacesTab: View {
    @Bindable private var nav = Nav.shared

    var body: some View {
        NavigationStack(path: $nav.places) {
            PlacesView().toolbarTitleDisplayMode(.inlineLarge).navigationDestination(for: Route.self) { $0.screen }
        }
    }
}

/// Gidilen bütün yerler: ne kadar kalındı, en son ne zaman gidildi.
struct PlacesView: View {
    @Bindable private var nav = Nav.shared
    @State private var turkey: MapArt?
    private var month: Bool { nav.placesThisMonth }
    private var visited: Set<String> { AppData.shared.seen }
    private var provinces: Set<String> { Set(visited.compactMap { $0.components(separatedBy: ", ").last }) }

    var body: some View {
        let from = month ? monthStart() : nil
        let all = History.shared.places.filter { $0.seconds(from: from ?? -.infinity) > 0 }
        let list = Array(all.sorted { $0.seconds(from: from ?? -.infinity) > $1.seconds(from: from ?? -.infinity) }.prefix(200))
        List {
            Section { Segments(title: "Dönem", selection: $nav.placesThisMonth, options: [(true, "Bu Ay"), (false, "Tüm Zamanlar")]).bareRow() }
            Section { RegionsCard(subtitle: "\(provinces.count) il, \(visited.count) ilçe", art: turkey).opens(.regions).bareRow() }
            Section {
                if let h = Recorder.shared.here { NavigationLink(value: Route.spot(Spot(lat: h.lat, lon: h.lon))) { ItemRow(icon: "clock.arrow.circlepath", color: .orange, title: "Buraya Ne Zaman Geldim?", subtitle: "Şu an bulunduğunuz yer") } }
                NavigationLink(value: Route.explore) { ItemRow(icon: "cloud.fog.fill", color: .indigo, title: "Keşif Haritası", subtitle: "Gezdiğiniz yerler açılır, gerisi sisli") }
                NavigationLink(value: Route.cities) { ItemRow(icon: "building.2.fill", color: .teal, title: "Şehirlerim", subtitle: "Her ilin ne kadarını gezdiniz") }
                NavigationLink(value: Route.flights) { ItemRow(icon: "airplane", color: .pink, title: "Uçuşlarım", subtitle: "Bütün uçuşlar haritada") }
                NavigationLink(value: Route.roads) { ItemRow(icon: "road.lanes", color: .blue, title: "Yollarım", subtitle: "Şehirler arasında kaç kez gittiniz") }
                NavigationLink(value: Route.bests) { ItemRow(icon: "trophy.fill", color: .purple, title: "Rekorlar", subtitle: "En kuzey, en uzak, en yüksek") }
                NavigationLink(value: Route.firsts) { ItemRow(icon: "flag.fill", color: .green, title: "İlkler", subtitle: "İlk kez gittiğiniz yerler") }
            } footer: { Text("Haritada herhangi bir yere basılı tutunca oradan geçtiğiniz günler çıkar.") }
            if list.isEmpty {
                Group {
                    if History.shared.loading { ProgressView().frame(maxWidth: .infinity) } else { ContentUnavailableView("Henüz yer yok", systemImage: "mappin.slash", description: Text("Durduğunuz yerler burada toplanır.")) }
                }
                .bareRow()
            } else {
                Section { ForEach(list) { p in NavigationLink(value: Route.place(p.id)) { PlaceRow(place: p, from: from) } } }
            }
        }
        .screenList()
        .stage(scene(list))
        .task { Regions.shared.load() }
        .task(id: "\(visited.count)|\(Regions.shared.provinces != nil)") {
            guard let p = Regions.shared.provinces else { return }
            let seen = provinces
            turkey = await Task.detached { MapArt.provinces(p, seen: seen, size: CGSize(width: 321, height: 142)) }.value
        }
        .navigationTitle("Yerler")
    }
}

extension PlacesView {
    /// En çok kalınan yerler haritada.
    private func scene(_ list: [PlaceVisits]) -> MapScene {
        let top = list.prefix(40)
        var s = MapScene(key: "yerler-\(month)-\(top.map(\.id).hashValue)", fitKey: "yerler-\(month)-\(top.isEmpty)")
        s.pins = top.map { .init(id: $0.id, lat: $0.lat, lon: $0.lon, title: $0.name.components(separatedBy: ", ")[0]) }
        if top.isEmpty { s.fit = .none }
        return s
    }
}

struct PlaceDetail: View {
    let id: String
    @State private var naming: NamedPlace?

    var body: some View {
        // Ad verilince kimlik değişir: ekran açıkken eski kimlik yeni yere bağlanır.
        let all = History.shared.places
        if let p = all.first(where: { $0.id == id }) ?? all.first(where: { id.hasSuffix("|\($0.lat)|\($0.lon)") }) { content(p) } else {
            ContentUnavailableView("Yer bulunamadı", systemImage: "mappin.slash", description: Text("Adı ya da yeri değişmiş olabilir."))
        }
    }

    private func content(_ p: PlaceVisits) -> some View {
        let now = Date(), cal = Calendar.current
        let week = (cal.dateInterval(of: .weekOfYear, for: now)?.start ?? now).timeIntervalSince1970
        let year = (cal.dateInterval(of: .year, for: now)?.start ?? now).timeIntervalSince1970
        return List {
            Section {
                total("Bu Hafta", p, week)
                total("Bu Ay", p, monthStart())
                total("Bu Yıl", p, year)
                total("Toplam", p, -.infinity)
            }
            Section { NavigationLink("Buraya Ne Zaman Geldim?", value: Route.spot(Spot(lat: p.lat, lon: p.lon))) } footer: { Text("Bilgisayardaki kayıtlarla birlikte bütün gelişler.") }
            Section("Ziyaretler") {
                ForEach(Array(p.visits.suffix(100).reversed().enumerated()), id: \.offset) { _, v in
                    NavigationLink(value: Route.day(LogStore.dayName(Date(timeIntervalSince1970: v.from)))) {
                        ItemRow(title: Fmt.day(Date(timeIntervalSince1970: v.from)), subtitle: "\(Fmt.clock(v.from)) – \(Fmt.clock(v.to))", value: Fmt.duration(v.to - v.from))
                    }
                }
            }
        }
        .screenList()
        .navigationTitle(p.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(p.place == nil ? "Ad Ver" : "Düzenle", systemImage: "pencil") {
                    naming = AppData.shared.places.first { $0.id == p.place } ?? NamedPlace(name: "", lat: p.lat, lon: p.lon)
                }
            }
        }
        .stage(MapScene(key: "yer-\(p.id)-\(p.name)", pins: [.init(id: p.id, lat: p.lat, lon: p.lon, title: p.name.components(separatedBy: ", ")[0])], fitKey: "yer-\(p.id)"))
        .sheet(item: $naming) { PlaceSheet(place: $0) }
    }

    private func total(_ name: String, _ p: PlaceVisits, _ from: Double) -> some View {
        let n = p.count(from: from)
        return LabeledContent(name, value: n == 0 ? "–" : "\(Fmt.duration(p.seconds(from: from))) · \(n) ziyaret")
    }
}

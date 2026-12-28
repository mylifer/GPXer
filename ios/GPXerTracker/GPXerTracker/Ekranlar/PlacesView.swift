import SwiftUI
import TrackerCore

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
    @State private var facts: [(label: String, value: String)] = [("İl", "–"), ("İlçe", "–")]
    /// Fotoğraflardan bilinen ilçeler. Kart, bilgisayarın kayıtları okunurken de
    /// açtığı ekranla aynı sayıyı gösterir.
    @State private var photos: Set<String> = []
    private var visited: Set<String> { AppData.shared.seen.union(Archive.shared.districts).union(photos) }

    var body: some View {
        let from = nav.span.start
        let all = History.shared.places.filter { $0.seconds(from: from ?? -.infinity) > 0 }
        let list = Array(all.sorted { $0.seconds(from: from ?? -.infinity) > $1.seconds(from: from ?? -.infinity) }.prefix(200))
        List {
            Section { RegionsCard(facts: facts, art: turkey).opens(.regions).bareRow() }
            Section {
                NavigationLink(value: Route.travels) { ItemRow(icon: "road.lanes", color: .blue, title: "Yolculuklar", subtitle: "Şehirler arası yollar ve uçuşlar") }
                NavigationLink(value: Route.bests) { ItemRow(icon: "trophy.fill", color: .purple, title: "Rekorlar", subtitle: "En kuzey, en uzak, en yüksek") }
            }
            Section {
                if let h = Recorder.shared.here { NavigationLink(value: Route.spot(Spot(lat: h.lat, lon: h.lon))) { ItemRow(icon: "clock.arrow.circlepath", color: .orange, title: "Şu An Bulunduğunuz Yer", subtitle: "Buraya ne zaman geldiniz?") } }
                if list.isEmpty {
                    if History.shared.loading { ProgressView().frame(maxWidth: .infinity) } else { Text(nav.span == .all ? "Durduğunuz yerler burada toplanır." : "Bu dönemde durulan yer yok.").foregroundStyle(.secondary) }
                }
                ForEach(list) { p in NavigationLink(value: Route.place(p.id)) { PlaceRow(place: p, from: from) } }
            } header: {
                HStack(alignment: .firstTextBaseline) {
                    Text("Durduğum Yerler")
                    Spacer()
                    Menu {
                        Picker("Dönem", selection: $nav.span) { ForEach(Nav.Span.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    } label: { Text("\(nav.span.rawValue) \(Image(systemName: "chevron.up.chevron.down"))").font(.subheadline).fontWeight(.regular) }
                    .tint(.blue)
                }
            } footer: { Text("Haritada herhangi bir yere basılı tutunca oradan geçtiğiniz günler çıkar.") }
        }
        .screenList()
        .stage(scene(list))
        .task { Regions.shared.load() }
        .task(id: PhotoLife.shared.edition) {
            let g = await PhotoLife.shared.proven()
            if !Task.isCancelled { photos = Set(g.flatMap(\.districts)) }
        }
        .task(id: "\(visited.count)|\(Regions.shared.provinces != nil)|\(AppData.shared.districts != nil)") {
            let visited = visited, seen = Set(visited.compactMap { $0.components(separatedBy: ", ").last })
            let all = Set(AppData.shared.districts?.all.map(\.key) ?? [])
            facts = [("İl", "\(seen.count) / 81"), ("İlçe", all.isEmpty ? visited.count.formatted() : "\(visited.intersection(all).count) / \(all.count)")]
            guard let p = Regions.shared.provinces else { return }
            turkey = await Task.detached { MapArt.provinces(p, seen: seen, size: CGSize(width: 321, height: 142)) }.value
        }
        .navigationTitle("Yerler")
    }
}

extension PlacesView {
    /// En çok kalınan yerler haritada.
    private func scene(_ list: [PlaceVisits]) -> MapScene {
        let top = list.prefix(40)
        var s = MapScene(key: "yerler-\(nav.span.rawValue)-\(top.map(\.id).hashValue)", fitKey: "yerler-\(nav.span.rawValue)-\(top.isEmpty)")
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
        List {
            Section {
                total("Bu Hafta", p, Nav.Span.week.start)
                total("Bu Ay", p, Nav.Span.month.start)
                total("Bu Yıl", p, Nav.Span.year.start)
                total("Toplam", p, nil)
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

    private func total(_ name: String, _ p: PlaceVisits, _ start: Double?) -> some View {
        let from = start ?? -.infinity, n = p.count(from: from)
        return LabeledContent(name, value: n == 0 ? "–" : "\(Fmt.duration(p.seconds(from: from))) · \(n) ziyaret")
    }
}

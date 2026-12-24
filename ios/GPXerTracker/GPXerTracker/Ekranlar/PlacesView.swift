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
        HStack(spacing: 13) {
            RoundIcon(name: place.place == nil ? "mappin" : "star.fill", color: place.place == nil ? .gray : Design.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(place.name).font(.body.weight(.semibold)).lineLimit(1)
                Text("son gidiş: \(ago(place.last))").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.duration(place.seconds(from: from ?? -.infinity))).font(.body.weight(.semibold)).monospacedDigit()
                Text("\(place.count(from: from ?? -.infinity)) kez").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

/// Gidilen bütün yerler: ne kadar kalındı, en son ne zaman gidildi.
struct PlacesView: View {
    @State private var month = true

    var body: some View {
        let from = month ? monthStart() : nil
        let all = History.shared.places.filter { $0.seconds(from: from ?? -.infinity) > 0 }
        let list = Array(all.sorted { $0.seconds(from: from ?? -.infinity) > $1.seconds(from: from ?? -.infinity) }.prefix(200))
        List {
            HStack(spacing: 8) { Pill(title: "Bu ay", on: month) { month = true }; Pill(title: "Tüm zamanlar", on: !month) { month = false } }.panelRow()
            ForEach(list) { p in NavigationLink(value: Route.place(p.id)) { PlaceRow(place: p, from: from) }.panelRow(9) }
            if list.isEmpty {
                Group { if History.shared.loading { ProgressView() } else { Text("Henüz duruş yok.").foregroundStyle(.secondary) } }.panelRow()
            }
        }
        .panelList()
        .stage(scene(list))
        .navigationTitle("Yerler")
        .navigationBarTitleDisplayMode(.inline)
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
            VStack(alignment: .leading, spacing: 3) {
                Overline("Son gidiş: \(ago(p.last))")
                Text(p.name).font(.title.bold()).lineLimit(2).minimumScaleFactor(0.7)
            }
            .panelRow(4)
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow { total("Bu hafta", p, week); total("Bu ay", p, monthStart()) }
                GridRow { total("Bu yıl", p, year); total("Toplam", p, -.infinity) }
            }
            .panelRow()
            Text("Ziyaretler").font(.title3.bold()).panelRow(8)
            ForEach(Array(p.visits.suffix(100).reversed().enumerated()), id: \.offset) { _, v in
                NavigationLink(value: Route.day(LogStore.dayName(Date(timeIntervalSince1970: v.from)))) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Overline(Date(timeIntervalSince1970: v.from).formatted(.dateTime.day().month(.abbreviated).year().weekday(.abbreviated)))
                            Text("\(Fmt.clock(v.from)) – \(Fmt.clock(v.to))").font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(Design.good)
                        }
                        Spacer()
                        Text(Fmt.duration(v.to - v.from)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .panelRow(8)
            }
        }
        .panelList()
        .navigationTitle(p.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Text("") }
            ToolbarItem(placement: .topBarTrailing) {
                Button(p.place == nil ? "Ad ver" : "Düzenle", systemImage: "pencil") {
                    naming = AppData.shared.places.first { $0.id == p.place } ?? NamedPlace(name: "", lat: p.lat, lon: p.lon)
                }
            }
        }
        .stage(MapScene(key: "yer-\(p.id)-\(p.name)", pins: [.init(id: p.id, lat: p.lat, lon: p.lon, title: p.name.components(separatedBy: ", ")[0])], fitKey: "yer-\(p.id)"))
        .sheet(item: $naming) { PlaceSheet(place: $0) }
    }

    private func total(_ name: String, _ p: PlaceVisits, _ from: Double) -> some View {
        FactCard(title: "\(name) · \(p.count(from: from)) kez", value: Fmt.duration(p.seconds(from: from)))
    }
}

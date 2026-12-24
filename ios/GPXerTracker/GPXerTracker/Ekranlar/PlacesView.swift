import MapKit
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
        HStack {
            Image(systemName: place.place == nil ? "mappin" : "star.fill").foregroundStyle(.tint).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(place.name).lineLimit(1)
                Text("son gidiş: \(ago(place.last))").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.duration(place.seconds(from: from ?? -.infinity))).monospacedDigit()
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
            Picker("Süre", selection: $month) { Text("Bu ay").tag(true); Text("Bütün zamanlar").tag(false) }.pickerStyle(.segmented).listRowSeparator(.hidden)
            ForEach(list) { p in NavigationLink(value: DaysRoute.place(p.id)) { PlaceRow(place: p, from: from) } }
            if list.isEmpty {
                if History.shared.loading { ProgressView() } else { Text("Henüz duruş yok.").foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Yerler")
        .navigationBarTitleDisplayMode(.inline)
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
        let at = CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon)
        return List {
            Map(initialPosition: .camera(.init(centerCoordinate: at, distance: 1500)), interactionModes: []) { Marker(p.name, coordinate: at) }
                .frame(height: 180).listRowInsets(.init())
            Section {
                LabeledContent("Son gidiş", value: ago(p.last))
                total("Bu hafta", p, week)
                total("Bu ay", p, monthStart())
                total("Bu yıl", p, year)
                total("Toplam", p, -.infinity)
                Button(p.place == nil ? "Ad ver" : "Düzenle", systemImage: "pencil") {
                    naming = AppData.shared.places.first { $0.id == p.place } ?? NamedPlace(name: "", lat: p.lat, lon: p.lon)
                }
            }
            Section("Ziyaretler") {
                ForEach(Array(p.visits.suffix(100).reversed().enumerated()), id: \.offset) { _, v in
                    NavigationLink(value: DaysRoute.day(LogStore.dayName(Date(timeIntervalSince1970: v.from)))) {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(Date(timeIntervalSince1970: v.from).formatted(.dateTime.day().month(.wide).year().weekday()))
                                Text("\(Fmt.clock(v.from)) – \(Fmt.clock(v.to))").font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(Fmt.duration(v.to - v.from)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle(p.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $naming) { PlaceSheet(place: $0) }
    }

    private func total(_ name: String, _ p: PlaceVisits, _ from: Double) -> some View {
        LabeledContent(name, value: "\(Fmt.duration(p.seconds(from: from))) · \(p.count(from: from)) kez")
    }
}

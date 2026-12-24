import SwiftUI
import TrackerCore

/// Yer, ilçe, not ve arşiv kayıtlarında arama.
struct SearchResults: View {
    let query: String
    private var data: AppData { .shared }

    private var places: [PlaceVisits] {
        let all = History.shared.places.filter { p in
            let district = data.districts?.nearestName(lat: p.lat, lon: p.lon) ?? ""
            return Finder.matches(query, p.name + " " + district)
        }
        return Array(all.sorted { $0.last > $1.last }.prefix(12))
    }

    private var notes: [UserNote] {
        Array(data.notes.filter { Finder.matches(query, $0.text + " " + data.name(at: $0.lat, $0.lon)) }.sorted { $0.t > $1.t }.prefix(20))
    }

    private var days: [DaySummary] { Array(History.shared.days.filter { d in d.districts.contains { Finder.matches(query, $0) } }.prefix(20)) }

    private var records: [ArchiveRecord] {
        Array(Archive.shared.records.filter { r in Finder.matches(query, r.name) || r.districts.contains { Finder.matches(query, $0) } }.prefix(30))
    }

    var body: some View {
        let places = places, notes = notes, days = days, records = records
        if !places.isEmpty {
            Section("Yerler") { ForEach(places) { p in NavigationLink(value: Route.place(p.id)) { PlaceRow(place: p, from: nil) } } }
        }
        if !notes.isEmpty {
            Section("Notlar") {
                ForEach(notes) { n in
                    NavigationLink(value: Route.day(LogStore.dayName(Date(timeIntervalSince1970: n.t)))) {
                        ItemRow(icon: n.audio == nil ? "note.text" : "waveform", color: .orange, title: n.title, subtitle: data.name(at: n.lat, n.lon) + " · " + Fmt.day(Date(timeIntervalSince1970: n.t)))
                    }
                }
            }
        }
        if !days.isEmpty {
            Section("Günler") { ForEach(days) { d in NavigationLink(value: Route.day(d.day)) { DayRow(day: d.day, summary: d) } } }
        }
        if !records.isEmpty {
            Section("Bilgisayardaki Kayıtlar") { ForEach(records) { r in NavigationLink(value: Route.record(r.id)) { RecordRow(record: r) } } }
        }
        if places.isEmpty, notes.isEmpty, days.isEmpty, records.isEmpty {
            Group { if History.shared.loading { ProgressView().frame(maxWidth: .infinity) } else { ContentUnavailableView.search(text: query) } }.bareRow()
        }
    }
}

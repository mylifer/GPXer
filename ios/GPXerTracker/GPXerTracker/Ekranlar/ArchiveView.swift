import MapKit
import SwiftUI
import TrackerCore

struct ArchiveView: View {
    @State private var picking = false
    @State private var query = ""
    private var archive: Archive { .shared }

    private var shown: [ArchiveRecord] {
        query.isEmpty ? archive.records : archive.records.filter { r in r.name.localizedStandardContains(query) || r.districts.contains { $0.localizedStandardContains(query) } }
    }

    private var years: [(title: String, records: [ArchiveRecord])] {
        Dictionary(grouping: shown) { r in r.start.map { String(Calendar.current.component(.year, from: Date(timeIntervalSince1970: $0))) } ?? "Tarihsiz" }
            .map { (title: $0.key, records: $0.value) }.sorted { $0.title > $1.title }
    }

    var body: some View {
        NavigationStack {
            List {
                if archive.folderName != nil {
                    Section {
                        NavigationLink { ArchiveMap(records: shown).ignoresSafeArea(edges: .bottom).navigationTitle("Bütün izler").navigationBarTitleDisplayMode(.inline) } label: {
                            Label("Hepsini haritada göster", systemImage: "map")
                        }
                        .disabled(shown.isEmpty)
                        NavigationLink { DistrictsView() } label: { Label("Gezilen ilçeler", systemImage: "flag") }
                    } footer: { status }
                    ForEach(years, id: \.title) { y in
                        Section("\(y.title) · \(y.records.count) kayıt · \(Fmt.distance(y.records.reduce(0) { $0 + $1.distance }))") {
                            ForEach(y.records) { r in
                                NavigationLink { RecordView(record: r) } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(r.name).lineLimit(1)
                                            if let s = r.start { Text(Date(timeIntervalSince1970: s).formatted(date: .abbreviated, time: .shortened)).font(.subheadline).foregroundStyle(.secondary) }
                                        }
                                        Spacer()
                                        Text(Fmt.distance(r.distance)).monospacedDigit().foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Ad ya da ilçe")
            .overlay {
                if archive.folderName == nil {
                    ContentUnavailableView {
                        Label("Arşiv bağlı değil", systemImage: "folder.badge.plus")
                    } description: {
                        Text("Bilgisayardaki eski izlerinizin bulunduğu iCloud Drive klasörünü seçin. İzler bir kez okunur, sonra internetsiz açılır.")
                    } actions: { Button("Klasör seç") { picking = true }.buttonStyle(.borderedProminent) }
                }
            }
            .navigationTitle("Arşiv")
            .toolbar {
                if archive.folderName != nil {
                    Menu("Klasör", systemImage: "folder") {
                        Button("Yenile", systemImage: "arrow.clockwise") { archive.refresh() }
                        Button("Başka klasör seç", systemImage: "folder") { picking = true }
                    }
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { if case .success(let u) = $0 { archive.choose(u) } }
        }
    }

    @ViewBuilder private var status: some View {
        if let p = archive.progress {
            HStack { ProgressView(); Text(p.total > 0 ? "Okunuyor: \(p.done) / \(p.total)" : "Klasöre bakılıyor…") }
        } else if let e = archive.error {
            Text(e).foregroundStyle(.orange)
        } else {
            Text("\(archive.records.count) kayıt · \(archive.folderName ?? "")" + (archive.skipped > 0 ? " · \(archive.skipped) dosya okunamadı" : ""))
        }
    }
}

private struct RecordView: View {
    let record: ArchiveRecord
    var body: some View {
        VStack(spacing: 0) {
            ArchiveMap(records: [record])
            List {
                LabeledContent("Mesafe", value: Fmt.distance(record.distance))
                if let a = record.start, let b = record.end {
                    LabeledContent("Başlangıç", value: Date(timeIntervalSince1970: a).formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Süre", value: Fmt.duration(b - a))
                }
                if !record.districts.isEmpty { LabeledContent("İlçeler", value: record.districts.joined(separator: "; ")) }
            }
            .listStyle(.plain)
            .frame(height: 230)
        }
        .navigationTitle(record.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Binlerce iz: SwiftUI haritası yerine tek katmanlı MapKit çizimi.
struct ArchiveMap: UIViewRepresentable {
    let records: [ArchiveRecord]

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let m = MKMapView()
        m.delegate = context.coordinator
        let lines = records.flatMap(\.lines).map { l in
            var c = stride(from: 0, to: l.count - 1, by: 2).map { CLLocationCoordinate2D(latitude: l[$0], longitude: l[$0 + 1]) }
            return MKPolyline(coordinates: &c, count: c.count)
        }
        let all = MKMultiPolyline(lines)
        m.addOverlay(all)
        let box = lines.reduce(MKMapRect.null) { $0.union($1.boundingMapRect) }
        if !box.isNull { m.setVisibleMapRect(box, edgePadding: .init(top: 40, left: 30, bottom: 40, right: 30), animated: false) }
        return m
    }

    func updateUIView(_ m: MKMapView, context: Context) {}

    final class Coordinator: NSObject, MKMapViewDelegate {
        func mapView(_ m: MKMapView, rendererFor o: MKOverlay) -> MKOverlayRenderer {
            guard let l = o as? MKMultiPolyline else { return MKOverlayRenderer(overlay: o) }
            let r = MKMultiPolylineRenderer(multiPolyline: l)
            r.strokeColor = .systemBlue.withAlphaComponent(l.polylines.count > 50 ? 0.55 : 0.9)
            r.lineWidth = 3
            return r
        }
    }
}

private struct DistrictsView: View {
    private var data: AppData { .shared }

    private var provinces: [(name: String, seen: [String], missing: [String])] {
        Dictionary(grouping: data.districts?.all.map(\.key) ?? []) { String($0.split(separator: ",").last ?? "").trimmingCharacters(in: .whitespaces) }
            .map { p, keys in
                let s = keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                return (name: p, seen: s.filter(data.visited.contains), missing: s.filter { !data.visited.contains($0) })
            }
            .sorted { $0.seen.count != $1.seen.count ? $0.seen.count > $1.seen.count : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        List {
            Section {} header: { Text("\(data.visited.count) / \(data.districts?.all.count ?? 0) ilçe") }
            ForEach(provinces, id: \.name) { p in
                DisclosureGroup {
                    ForEach(p.seen, id: \.self) { Label(short($0), systemImage: "checkmark").foregroundStyle(.green) }
                    ForEach(p.missing, id: \.self) { Text(short($0)).foregroundStyle(.secondary) }
                } label: { LabeledContent(p.name, value: "\(p.seen.count) / \(p.seen.count + p.missing.count)") }
            }
        }
        .navigationTitle("Gezilen ilçeler")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func short(_ k: String) -> String { String(k.split(separator: ",")[0]) }
}

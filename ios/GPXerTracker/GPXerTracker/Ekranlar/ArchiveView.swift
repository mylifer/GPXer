import MapKit
import SwiftUI
import TrackerCore

struct ArchiveView: View {
    @State private var picking = false
    @State private var pickingMain = false
    @State private var query = ""
    /// Benzetici denemesi: `-ac bolge` haritayı açar.
    @State private var regions = UserDefaults.standard.string(forKey: "ac") == "bolge"
    private var archive: Archive { .shared }
    private var transfer: Transfer { .shared }

    private static let hint = "Bilgisayardaki GPXer'da Ayarlar → GPXer klasörü'nde aynı klasörü seçip “Diğer bilgisayarlarla eşitle”yi açınca oradaki kayıtlar buraya gelir."

    private func pick(main: Bool) { pickingMain = main; picking = true }

    private var shown: [ArchiveRecord] {
        query.isEmpty ? archive.records : archive.records.filter { r in r.name.localizedStandardContains(query) || r.districts.contains { $0.localizedStandardContains(query) } }
    }

    private struct Year { let title: String; var records: [ArchiveRecord] = []; var meters = 0.0 }

    private var years: [Year] {
        var out: [String: Year] = [:]
        for r in shown {
            let title = r.start.map { String(Calendar.current.component(.year, from: Date(timeIntervalSince1970: $0))) } ?? "Tarihsiz"
            out[title, default: Year(title: title)].records.append(r)
            out[title]!.meters += r.distance
        }
        return out.values.sorted { $0.title > $1.title }
    }

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty { Section { NavigationLink { RegionsView() } label: { Label("Gezilen ülke, il ve ilçeler", systemImage: "map.fill") } } }
                if archive.folderName == nil {
                    Section {
                        if transfer.folderName == nil {
                            Button("GPXer klasörü seç", systemImage: "folder.badge.plus") { pick(main: true) }
                        } else {
                            Button("GPXer klasöründeki izleri göster", systemImage: "folder") { archive.useMain() }
                        }
                        Button("Arşiv için başka klasör seç", systemImage: "folder.badge.gearshape") { pick(main: false) }
                    } footer: { Text("Bilgisayardaki izleriniz burada açılır. " + Self.hint + " İzler bir kez okunur, sonra internet gerekmez.") }
                }
                if archive.folderName != nil {
                    Section {
                        NavigationLink { LinesMap(lines: shown.flatMap(\.lines)).ignoresSafeArea(edges: .bottom).navigationTitle("Bütün izler").navigationBarTitleDisplayMode(.inline) } label: {
                            Label("Hepsini haritada göster", systemImage: "map")
                        }
                        .disabled(shown.isEmpty)
                    } footer: { status }
                    ForEach(years, id: \.title) { y in
                        Section("\(y.title) · \(y.records.count) kayıt · \(Fmt.distance(y.meters))") {
                            ForEach(y.records) { r in
                                NavigationLink { RecordView(record: r) } label: { RecordRow(record: r) }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Ad ya da ilçe")
            .navigationTitle("Arşiv")
            .navigationDestination(isPresented: $regions) { RegionsView() }
            .toolbar {
                if archive.folderName != nil {
                    Menu("Klasör", systemImage: "folder") {
                        Button("Yenile", systemImage: "arrow.clockwise") { archive.refresh() }
                        if !archive.usesMain, transfer.folderName != nil { Button("GPXer klasörünü kullan", systemImage: "folder") { archive.useMain() } }
                        Button("Arşiv için başka klasör seç", systemImage: "folder.badge.gearshape") { pick(main: false) }
                    }
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) {
                if case .success(let u) = $0 { if pickingMain { transfer.choose(u) } else { archive.choose(u) } }
            }
            .task { archive.refreshIfOld() }
        }
    }

    @ViewBuilder private var status: some View {
        if let p = archive.progress {
            HStack { ProgressView(); Text(p.total > 0 ? "Okunuyor: \(p.done) / \(p.total)" : "Klasöre bakılıyor…") }
        } else if let e = archive.error {
            Text(e).foregroundStyle(.orange)
        } else {
            if archive.records.isEmpty, archive.usesMain { Text("GPXer klasöründe bilgisayardan gelen kayıt yok. " + Self.hint) }
            Text("\(archive.records.count) kayıt · \(archive.folderName ?? "")" + (archive.skipped > 0 ? " · \(archive.skipped) dosya okunamadı" : ""))
        }
    }
}

struct RecordRow: View {
    let record: ArchiveRecord
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(record.name).lineLimit(1)
                if let s = record.start { Text(Date(timeIntervalSince1970: s).formatted(date: .abbreviated, time: .shortened)).font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(Fmt.distance(record.distance)).monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

struct RecordView: View {
    @Environment(Recorder.self) private var recorder
    let record: ArchiveRecord

    /// Parçalar arasındaki boşluk düz geçilir.
    private var line: [(lat: Double, lon: Double)] {
        var out: [(lat: Double, lon: Double)] = []
        for l in record.lines { for i in stride(from: 0, to: l.count - 1, by: 2) { out.append((l[i], l[i + 1])) } }
        return out
    }

    var body: some View {
        VStack(spacing: 0) {
            LinesMap(lines: record.lines)
            List {
                LabeledContent("Mesafe", value: Fmt.distance(record.distance))
                if let a = record.start, let b = record.end {
                    LabeledContent("Başlangıç", value: Date(timeIntervalSince1970: a).formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Süre", value: Fmt.duration(b - a))
                }
                Button("Bu rotayı izle", systemImage: "arrow.triangle.turn.up.right.diamond") { recorder.startGuide(name: record.name, line: line) }
                if !record.districts.isEmpty { LabeledContent("İlçeler", value: record.districts.joined(separator: "; ")) }
            }
            .listStyle(.plain)
            .frame(height: 270)
        }
        .navigationTitle(record.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Binlerce iz: SwiftUI haritası yerine tek katmanlı MapKit çizimi.
struct LinesMap: UIViewRepresentable {
    /// Parça → [enlem, boylam, enlem, boylam…].
    let lines: [[Double]]

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let m = MKMapView()
        m.delegate = context.coordinator
        let lines = self.lines.map { (l: [Double]) -> MKPolyline in
            var c: [CLLocationCoordinate2D] = []
            for i in stride(from: 0, to: l.count - 1, by: 2) { c.append(CLLocationCoordinate2D(latitude: l[i], longitude: l[i + 1])) }
            return MKPolyline(coordinates: c, count: c.count)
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

struct DistrictsView: View {
    private var data: AppData { .shared }

    private struct Province { let name: String; let seen: [String]; let missing: [String] }

    /// Çok gezilen il önce, sonra ada göre.
    private var provinces: [Province] {
        var groups: [String: [String]] = [:]
        for d in data.districts?.all ?? [] {
            let il = d.key.components(separatedBy: ", ").last ?? ""
            groups[il, default: []].append(d.key)
        }
        var out: [Province] = []
        for (il, keys) in groups {
            let sorted = keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            out.append(Province(name: il, seen: sorted.filter { data.visited.contains($0) }, missing: sorted.filter { !data.visited.contains($0) }))
        }
        return out.sorted { a, b in
            if a.seen.count != b.seen.count { return a.seen.count > b.seen.count }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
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

import CoreLocation
import MapKit
import TrackerCore
import UIKit

/// Gezinin gösterilecek ve paylaşılacak içeriği; gizli yerler çıkarılmıştır.
struct JourneyContent {
    struct Day: Identifiable {
        let id: String
        let title: String
        /// Telefonun kendi kaydı varsa günün adı.
        let day: String?
        let lines: [[Double]]
        /// "Ev → Kadıköy · 12 km"
        let line: String
        let notes: [UserNote]
        let photos: [DayPhoto]
    }

    let journey: Journey
    let days: [Day]
    let totals: String
    var photoCount: Int { days.reduce(0) { $0 + $1.photos.count } }

    @MainActor static func load(_ j: Journey) async -> JourneyContent {
        // Yer adları ilçe sınırlarından gelir; onlar açılışta arka planda okunur.
        for _ in 0..<100 where AppData.shared.districts == nil { try? await Task.sleep(for: .milliseconds(100)) }
        let data = AppData.shared, edits = data.edits, places = data.places, fixes = data.fixes, learned = data.learned, airports = data.airports
        var out: [Day] = [], sums: [DaySummary] = [], extra = 0.0
        var date = LogStore.date(j.from) ?? Date()
        // Eski geziler için telefonda kayıt olmayan günler arşivden tamamlanır.
        let records = Dictionary(grouping: Archive.shared.records.filter { $0.start != nil }) { LogStore.dayName(Date(timeIntervalSince1970: $0.start!)) }
        // Paylaşılan gezide gizli yerin adı geçmez.
        var names = RouteName.source
        names.places.removeAll(where: \.private)
        while LogStore.dayName(date) <= j.to, out.count < 120 {
            let name = LogStore.dayName(date), (from, to) = LogStore.dayRange(date), day = date
            let full = await Task.detached { LogStore.track(localDay: day, edits: edits) }.value
            let track = Privacy.strip(full, places: places)
            var lines = track.map { s in s.points.flatMap { [$0.lat, $0.lon] } }.filter { $0.count > 3 }
            var parts: [String] = [], meters = 0.0
            if !full.isEmpty {
                let items = DayFlow.items(full, fixes: fixes, learned: learned, airports: airports)
                sums.append(DaySummary(day: name, items: items, track: full, districts: nil))
                for i in items where i.kind == .stay {
                    let p = data.place(at: i.start.lat, i.start.lon)
                    let n = p?.private == true ? "Gizli yer" : data.name(at: i.start.lat, i.start.lon)
                    if parts.last != n { parts.append(n) }
                }
                meters = full.distance
            } else {
                for r in records[name] ?? [] {
                    let seen = r.packed.flatMap { visible($0, places) }
                    lines += seen
                    parts.append(TripName.given(r.name) ? r.name : names.route(PackedLines(seen)) ?? r.name)
                    meters += r.daily(name)[name] ?? 0
                }
                extra += meters
            }
            let notes = Privacy.strip(data.notes(from: from, to: to), places: places)
            var photos: [DayPhoto] = []
            // İzin daha önce verilmediyse gezi ekranı izin penceresi açmaz.
            if DayPhotos.allowed {
                let all = await DayPhotos.load(from: from, to: to, track: full) ?? []
                photos = all.filter { p in !places.contains { $0.private && TrackerCore.meters($0.lat, $0.lon, p.lat, p.lon) <= max(300, $0.radiusM) } }
            }
            if !lines.isEmpty || !notes.isEmpty || !parts.isEmpty || !photos.isEmpty {
                var text = parts.prefix(8).joined(separator: " → ")
                if meters > 0 { text += (text.isEmpty ? "" : " · ") + Fmt.distance(meters) }
                if text.isEmpty { text = "Kayıt yok" }
                out.append(Day(id: name, title: date.formatted(.dateTime.day().month(.wide).weekday(.wide)), day: full.isEmpty ? nil : name, lines: lines, line: text, notes: notes, photos: photos))
            }
            guard let next = Calendar.current.date(byAdding: .day, value: 1, to: date) else { break }
            date = next
        }
        let s = PeriodStats(sums)
        var totals = TravelMode.allCases.compactMap { m in s.modes[m].flatMap { $0.meters >= 100 ? "\(m.title.lowercased(with: Locale(identifier: "tr"))) \(Fmt.distance($0.meters))" : nil } }
        if extra > 0 { totals.append("arşivden \(Fmt.distance(extra))") }
        return JourneyContent(journey: j, days: out, totals: totals.isEmpty ? "–" : totals.joined(separator: ", "))
    }

    /// Arşiv çizgisinin gizli yerlerin dışında kalan parçaları.
    private static func visible(_ l: [Double], _ places: [NamedPlace]) -> [[Double]] {
        let hide = places.filter(\.private)
        guard !hide.isEmpty else { return [l] }
        var out: [[Double]] = [], cur: [Double] = []
        for i in stride(from: 0, to: l.count - 1, by: 2) {
            if hide.contains(where: { TrackerCore.meters($0.lat, $0.lon, l[i], l[i + 1]) <= max(300, $0.radiusM) }) {
                if cur.count > 3 { out.append(cur) }
                cur = []
            } else { cur += [l[i], l[i + 1]] }
        }
        if cur.count > 3 { out.append(cur) }
        return out
    }
}

/// Geziyi PDF ya da tek resim olarak çizer.
@MainActor
enum JourneyExport {
    private nonisolated static let page = CGRect(x: 0, y: 0, width: 595, height: 842)
    private nonisolated static let margin: CGFloat = 40

    static func pdf(_ c: JourneyContent) async throws -> URL {
        let width = page.width - 2 * margin
        let cover = await map(c.days.flatMap(\.lines), CGSize(width: width, height: 420))
        var maps: [String: UIImage] = [:], pictures: [String: [UIImage]] = [:]
        for d in c.days {
            if !d.lines.isEmpty { maps[d.id] = await map(d.lines, CGSize(width: width, height: 200)) }
            pictures[d.id] = await photos(d.photos, limit: 6)
        }
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { ctx in
            var y = margin
            func space(_ h: CGFloat) { if y + h > page.height - margin { ctx.beginPage(); y = margin } }
            func text(_ s: String, _ font: UIFont, _ color: UIColor = .black) {
                let a = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
                let h = ceil(a.boundingRect(with: CGSize(width: width, height: 5000), options: [.usesLineFragmentOrigin], context: nil).height)
                // Sayfadan uzun not sayfanın boyuyla sınırlanır.
                let fit = min(h, page.height - 2 * margin)
                space(fit)
                a.draw(with: CGRect(x: margin, y: y, width: width, height: fit), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
                y += fit + 4
            }
            ctx.beginPage()
            text(c.journey.name, .systemFont(ofSize: 30, weight: .bold))
            text(c.journey.dates, .systemFont(ofSize: 15), .darkGray)
            text(c.totals, .systemFont(ofSize: 13), .darkGray)
            y += 8
            cover?.draw(in: CGRect(x: margin, y: y, width: width, height: 420))
            y += 440
            for d in c.days {
                space(260)
                text(d.title, .systemFont(ofSize: 18, weight: .semibold))
                text(d.line, .systemFont(ofSize: 12), .darkGray)
                if let m = maps[d.id] {
                    space(205)
                    m.draw(in: CGRect(x: margin, y: y, width: width, height: 200))
                    y += 208
                }
                for n in d.notes { text("• \(Fmt.clock(n.t))  \(n.title)", .systemFont(ofSize: 12)) }
                let side = (width - 16) / 3
                for row in stride(from: 0, to: pictures[d.id]?.count ?? 0, by: 3) {
                    space(side + 8)
                    for (k, p) in pictures[d.id]!.dropFirst(row).prefix(3).enumerated() {
                        fill(p, CGRect(x: margin + CGFloat(k) * (side + 8), y: y, width: side, height: side), ctx.cgContext)
                    }
                    y += side + 8
                }
                y += 14
            }
        }
        return try save(data, c.journey, "pdf")
    }

    /// Paylaşmalık tek kare: harita, toplamlar ve en çok üç fotoğraf.
    static func image(_ c: JourneyContent) async throws -> URL {
        let size = CGSize(width: 1080, height: 1350)
        let pictures = await photos(c.days.flatMap(\.photos), limit: 3)
        let mapHeight: CGFloat = pictures.isEmpty ? 1090 : 750
        let m = await map(c.days.flatMap(\.lines), CGSize(width: size.width, height: mapHeight), line: 8)
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        let img = UIGraphicsImageRenderer(size: size, format: f).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            m?.draw(in: CGRect(x: 0, y: 0, width: size.width, height: mapHeight))
            let side = (size.width - 80) / 3
            for (k, p) in pictures.enumerated() { fill(p, CGRect(x: 20 + CGFloat(k) * (side + 20), y: mapHeight + 20, width: side, height: side), ctx.cgContext) }
            func text(_ s: String, _ font: UIFont, _ color: UIColor, _ r: CGRect) {
                NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color]).draw(with: r, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            }
            let y = size.height - 230
            text(c.journey.name, .systemFont(ofSize: 60, weight: .bold), .black, CGRect(x: 40, y: y, width: 1000, height: 75))
            text(c.journey.dates, .systemFont(ofSize: 34), .darkGray, CGRect(x: 40, y: y + 80, width: 1000, height: 45))
            text(c.totals, .systemFont(ofSize: 30), .darkGray, CGRect(x: 40, y: y + 128, width: 1000, height: 80))
        }
        guard let d = img.jpegData(compressionQuality: 0.9) else { throw CocoaError(.fileWriteUnknown) }
        return try save(d, c.journey, "jpg")
    }

    private static func save(_ d: Data, _ j: Journey, _ ext: String) throws -> URL {
        let safe = j.name.components(separatedBy: CharacterSet(charactersIn: "/\\:")).joined(separator: "-")
        let u = URL.temporaryDirectory.appending(path: "\(safe).\(ext)")
        try d.write(to: u, options: .atomic)
        return u
    }

    private static func photos(_ list: [DayPhoto], limit: Int) async -> [UIImage] {
        // Sırayla değil, güne yayılarak seçilir.
        let step = max(1, list.count / limit)
        var out: [UIImage] = []
        for p in stride(from: 0, to: list.count, by: step).prefix(limit).map({ list[$0] }) { if let i = await DayPhotos.image(p.asset, side: 700) { out.append(i) } }
        return out
    }

    private static func fill(_ i: UIImage, _ r: CGRect, _ g: CGContext) {
        let k = max(r.width / i.size.width, r.height / i.size.height), w = i.size.width * k, h = i.size.height * k
        g.saveGState()
        g.clip(to: r)
        i.draw(in: CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h))
        g.restoreGState()
    }

    /// Harita görüntüsü; internet yoksa düz zemine çizilir.
    private static func map(_ lines: [[Double]], _ size: CGSize, line: CGFloat = 3) async -> UIImage? {
        var coords: [[CLLocationCoordinate2D]] = [], box = MKMapRect.null
        for l in lines {
            var c: [CLLocationCoordinate2D] = []
            for i in stride(from: 0, to: l.count - 1, by: 2) {
                let p = CLLocationCoordinate2D(latitude: l[i], longitude: l[i + 1])
                c.append(p)
                box = box.union(MKMapRect(origin: MKMapPoint(p), size: MKMapSize(width: 1, height: 1)))
            }
            coords.append(c)
        }
        guard !box.isNull else { return nil }
        // Kenar payı ve resmin oranı.
        var w = max(box.width * 1.2, 5000), h = max(box.height * 1.2, 5000)
        if w / h < size.width / size.height { w = h * size.width / size.height } else { h = w * size.height / size.width }
        let rect = MKMapRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h)
        let o = MKMapSnapshotter.Options()
        o.mapRect = rect
        o.size = size
        let snap = try? await MKMapSnapshotter(options: o).start()
        let f = UIGraphicsImageRendererFormat()
        f.scale = 2
        return UIGraphicsImageRenderer(size: size, format: f).image { ctx in
            if let snap { snap.image.draw(in: CGRect(origin: .zero, size: size)) } else {
                UIColor(white: 0.94, alpha: 1).setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
            }
            LineLook.saved.main.ui.setStroke()
            for c in coords {
                let path = UIBezierPath()
                for (i, p) in c.enumerated() {
                    let m = MKMapPoint(p)
                    let at = snap?.point(for: p) ?? CGPoint(x: (m.x - rect.minX) / rect.width * size.width, y: (m.y - rect.minY) / rect.height * size.height)
                    if i == 0 { path.move(to: at) } else { path.addLine(to: at) }
                }
                path.lineWidth = line
                path.lineJoinStyle = .round
                path.lineCapStyle = .round
                path.stroke()
            }
        }
    }
}

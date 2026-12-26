import SwiftUI
import TrackerCore

/// İlk sekme: açılınca bugünün bütün akışı; başlığın altından başka güne ve aya geçilir.
struct TodayView: View {
    @Bindable private var nav = Nav.shared

    var body: some View {
        NavigationStack(path: $nav.today) {
            Group {
                if let m = nav.month { MonthView(month: m).id(m) } else if let d = nav.day { PastDay(day: d).id(d) } else { DayView() }
            }
            .environment(\.embedded, true)
            .safeAreaInset(edge: .top, spacing: 0) { DayBar() }
            .navigationTitle(title)
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                if nav.day != nil || nav.month != nil { ToolbarItem(placement: .topBarTrailing) { Button("Bugün") { nav.backToToday() } } }
            }
            .navigationDestination(for: Route.self) { $0.screen.environment(\.embedded, false) }
        }
    }

    private var title: String {
        if let m = nav.month { return LogStore.date(m + "-01")?.formatted(.dateTime.month(.wide)) ?? m }
        guard let d = nav.day.flatMap(LogStore.date) else { return "Bugün" }
        return Calendar.current.isDateInYesterday(d) ? "Dün" : d.formatted(.dateTime.day().month(.wide))
    }
}

/// Başlığın altındaki geçiş: önceki ve sonraki gün ya da ay. Tarihe dokununca
/// takvim açılır.
private struct DayBar: View {
    @Bindable private var nav = Nav.shared
    @State private var picking = false

    var body: some View {
        // Gece yarısı yeni gün başlayınca tarih de yenilensin.
        let _ = History.shared.past, now = LogStore.dayName(Date())
        HStack(spacing: 12) {
            HStack(spacing: 0) {
                arrow("chevron.left", nav.month == nil ? "Önceki Gün" : "Önceki Ay") { step(-1) }
                Group {
                    if nav.month == nil { Button { picking = true } label: { name }.accessibilityHint("Takvimi açar") } else { Menu { MonthMenu() } label: { name } }
                }
                .buttonStyle(.plain)
                arrow("chevron.right", nav.month == nil ? "Sonraki Gün" : "Sonraki Ay") { step(1) }
                    .disabled(nav.month.map { $0 >= String(now.prefix(7)) } ?? (nav.day == nil))
            }
            .background(Color(.tertiarySystemFill), in: .capsule)
            Segments(title: "Görünüm", selection: .init(get: { nav.month != nil }, set: { $0 ? showMonth() : showDay() }), options: [(false, "Gün"), (true, "Ay")]).fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .background(Color(.systemGroupedBackground))
        .sheet(isPresented: $picking) { DayPicker() }
    }

    private var name: some View {
        Text(text).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
    }

    private var text: String {
        if let m = nav.month { return LogStore.date(m + "-01")?.formatted(.dateTime.month(.wide).year()) ?? m }
        let d = nav.day.flatMap(LogStore.date) ?? Date()
        return Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year) ? d.formatted(.dateTime.day().month(.wide).weekday(.abbreviated)) : d.formatted(.dateTime.day().month(.abbreviated).year())
    }

    private func arrow(_ icon: String, _ title: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: icon).font(.subheadline.weight(.semibold)).frame(width: 44, height: 44).contentShape(.rect) }
            .buttonStyle(.borderless)
            .accessibilityLabel(title)
    }

    private func step(_ n: Int) {
        let cal = Calendar.current
        if let m = nav.month {
            guard let d = LogStore.date(m + "-01").flatMap({ cal.date(byAdding: .month, value: n, to: $0) }) else { return }
            nav.month = String(LogStore.dayName(d).prefix(7))
        } else if let d = cal.date(byAdding: .day, value: n, to: nav.day.flatMap(LogStore.date) ?? Date()) { nav.look(at: LogStore.dayName(d)) }
    }

    private func showMonth() { nav.month = String((nav.day ?? LogStore.dayName(Date())).prefix(7)) }

    /// Aydan güne: bakılan gün o aydaysa kalır, değilse ayın son kayıtlı günü.
    private func showDay() {
        guard let m = nav.month else { return }
        let now = LogStore.dayName(Date())
        if (nav.day ?? now).hasPrefix(m) { nav.month = nil } else { nav.look(at: Recorded.days.filter { $0.hasPrefix(m) }.max() ?? m + "-01") }
    }
}

/// Telefonda ya da bilgisayarda kaydı olan günler.
@MainActor private enum Recorded {
    static var days: Set<String> { Set(History.shared.days.map(\.day)).union(Archive.shared.byDay.keys) }
}

/// Kaydı olan aylar, yıl yıl.
private struct MonthMenu: View {
    var body: some View {
        let years = Dictionary(grouping: Set(Recorded.days.map { String($0.prefix(7)) })) { String($0.prefix(4)) }
        ForEach(years.keys.sorted(by: >), id: \.self) { y in
            Menu(y) {
                ForEach((years[y] ?? []).sorted(by: >), id: \.self) { m in
                    Button(LogStore.date(m + "-01")?.formatted(.dateTime.month(.wide)) ?? m) { Nav.shared.month = m }
                }
            }
        }
    }
}

/// Takvimden gün seçme; kaydı olan günler noktalıdır.
private struct DayPicker: View {
    @Environment(\.dismiss) private var dismiss
    private var nav: Nav { .shared }

    var body: some View {
        NavigationStack {
            DayCalendar(marked: Recorded.days.union(PhotoLife.shared.names), day: .init(get: { nav.day ?? LogStore.dayName(Date()) }, set: { nav.look(at: $0); dismiss() }))
                .frame(height: 400)
                .padding(.horizontal, 16)
                .frame(maxHeight: .infinity, alignment: .top)
                .navigationTitle("Gün Seç")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Bugün") { nav.backToToday(); dismiss() } }
                }
        }
        .presentationDetents([.height(500)])
    }
}

/// Bugün sekmesinde geçmiş bir gün: telefonun, bilgisayarın ya da fotoğrafların günü.
private struct PastDay: View {
    let day: String

    var body: some View {
        Group {
            if let r = Route.opening(day) { r.screen } else if PhotoLife.shared.day(day) != nil { PhotoDayView(day: day) } else { empty }
        }
        .task { Archive.shared.refreshIfOld(); PhotoLife.shared.refreshIfOld() }
    }

    private var empty: some View {
        List {
            if History.shared.loading { ProgressView().frame(maxWidth: .infinity).bareRow() } else {
                ContentUnavailableView("Bu günün kaydı yok", systemImage: "mappin.slash").bareRow()
                let all = Recorded.days
                Section {
                    if let d = all.filter({ $0 < day }).max() { jump("Önceki Kayıtlı Gün", d) }
                    if let d = all.filter({ $0 > day }).min() { jump("Sonraki Kayıtlı Gün", d) }
                }
            }
        }
        .screenList()
        .stage(MapScene(key: "bos-" + day, fit: .none, fitKey: "bos-" + day))
    }

    private func jump(_ title: String, _ d: String) -> some View {
        Button { Nav.shared.look(at: d) } label: { LabeledContent(title, value: LogStore.date(d)?.formatted(date: .abbreviated, time: .omitted) ?? d) }
    }
}

/// Süren günün başı: uyarılar, şu anki durum, izlenen rota. Kendi başına
/// yenilenir; günün akışı onunla birlikte yeniden çizilmez.
struct LiveHead: View {
    @Environment(Recorder.self) private var recorder
    private var data: AppData { .shared }

    var body: some View {
        if !recorder.warnings.isEmpty {
            Section {
                ForEach(recorder.warnings, id: \.self) { w in
                    Label { Text(w).font(.subheadline) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                }
            }
        }
        Section { ItemRow(icon: icon, color: recorder.recording ? (recorder.resting ? .blue : .green) : .gray, title: recorder.statusText, subtitle: detail, value: pulse) }
        // Kayıt kapalıyken anahtar en üstte, açıkken sayfanın sonundadır.
        if !recorder.recording { RecordingSwitch() }
        if let g = recorder.guide { guide(g) }
    }

    private var pulse: String? { recorder.heart.flatMap { Date().timeIntervalSince1970 - $0.t < 120 ? "\(Int($0.bpm)) nabız" : nil } }

    private var icon: String {
        guard recorder.recording else { return "location.slash.fill" }
        if recorder.resting { return "mappin" }
        if recorder.mode == .flight { return TravelMode.flight.icon }
        return switch recorder.motion {
        case .running: TravelMode.run.icon
        case .cycling: TravelMode.bike.icon
        case .automotive: TravelMode.vehicle.icon
        case .walking: TravelMode.foot.icon
        case .stationary, .unknown: "location.fill"
        }
    }

    /// Durulan yerin adı; yoldayken GPS'in durumu.
    private var detail: String? {
        guard recorder.recording else { return nil }
        if recorder.resting, recorder.drawn > 0, let h = recorder.here { return data.name(at: h.lat, h.lon) }
        guard let f = recorder.lastFix else { return "GPS aranıyor…" }
        return "Konum doğruluğu ±\(Int(f.acc.rounded())) m"
    }

    private func guide(_ g: Guide) -> some View {
        let off = g.state?.isOff == true
        return Section("Rota") {
            ItemRow(icon: off ? "exclamationmark" : "arrow.triangle.turn.up.right.diamond.fill", color: off ? .red : .orange, title: g.name, subtitle: guideText(g))
            Button("Rotayı Bitir", role: .destructive) { recorder.stopGuide() }
        }
    }

    private func guideText(_ g: Guide) -> String {
        guard let s = g.state else { return "Konum bekleniyor · \(Fmt.distance(g.follower.total))" }
        return s.isOff ? "Rotadan \(Fmt.distance(s.off)) uzaktasınız" : "Kalan \(Fmt.distance(s.remaining))"
    }
}

struct RecordingSwitch: View {
    @Environment(Recorder.self) private var recorder
    @State private var confirm = false

    var body: some View {
        Section {
            Toggle("Konum Kaydı", isOn: .init(get: { recorder.recording }, set: { $0 ? recorder.start() : (confirm = true) }))
                .confirmationDialog("Konum kaydı kapatılsın mı?", isPresented: $confirm, titleVisibility: .visible) {
                    Button("Kaydı Kapat", role: .destructive) { recorder.stop() }
                } message: { Text("Yeniden açana kadar gittiğiniz yerler kaydedilmez.") }
        } footer: {
            if !recorder.recording { Text("Açtığınızda ekran kapalıyken de kaydeder.") }
        }
    }
}

/// Bir günün toplamları.
struct DayTotals {
    private(set) var meters = 0.0
    private(set) var seconds = 0.0
    private(set) var walked = 0.0

    init(_ items: [DayItem]) {
        for i in items {
            guard case .trip(let m) = i.kind else { continue }
            // Uçuş yola sayılmaz: tek uçuş bütün günü ezmesin.
            if m != .flight { meters += i.distance }
            if m == .foot || m == .run { walked += i.distance }
            seconds += i.duration
        }
    }

    var metrics: [(label: String, value: String)] { [("Yol", Fmt.distance(meters)), ("Yolda", Fmt.duration(seconds)), ("Yürüyüş", Fmt.distance(walked))] }
}

/// Bir günün satırı: tarih, "Ev → İş → Ev", yol.
struct DayRow: View {
    let day: String
    /// Özeti henüz çıkarılmamış gün `nil`.
    let summary: DaySummary?
    var thumb: Path?
    var slot = false

    var body: some View {
        let main = summary?.trips.max { $0.to - $0.from < $1.to - $1.from }?.mode
        ItemRow(icon: main?.icon ?? "mappin", color: main?.color ?? .gray, title: LogStore.date(day).map(Fmt.day) ?? day, subtitle: route, value: summary.map { Fmt.distance(PeriodStats([$0]).ground) },
                thumb: main == nil ? nil : thumb, slot: slot, mark: slot ? "iphone" : nil)
    }

    /// "Ev → İş → Ev"
    private var route: String {
        guard let s = summary else { return History.shared.loading ? "Okunuyor…" : "Kayıt sürüyor" }
        var names: [String] = []
        for x in s.stays {
            let n = AppData.shared.place(at: x.lat, x.lon)?.name ?? x.district?.components(separatedBy: ", ").first ?? "Duruş"
            if names.last != n { names.append(n) }
        }
        return names.isEmpty ? (s.trips.isEmpty ? "Kayıt yok" : "Yolda") : names.joined(separator: " → ")
    }
}

/// Geçen yıllarda bugün: telefonun kendi günleri ve arşiv.
struct OnThisDay: View {
    private struct Found: Identifiable {
        let id: String
        let year: Int
        let title: String
        let meters: Double
        let route: Route
        let thumb: Path?
    }

    private var found: [Found] {
        let cal = Calendar.current, now = cal.dateComponents([.year, .month, .day], from: Date())
        let tail = String(DayIndex.name(now).dropFirst(4))
        var out: [Found] = [], own = Set<String>()
        for d in History.shared.days where d.day.hasSuffix(tail) {
            guard let y = Int(d.day.prefix(4)), y != now.year else { continue }
            own.insert(d.day)
            let names = d.districts.prefix(2).map { $0.components(separatedBy: ", ")[0] }
            out.append(Found(id: d.day, year: y, title: names.isEmpty ? "Kayıtlı gün" : names.joined(separator: ", "), meters: PeriodStats([d]).ground, route: .day(d.day), thumb: MapArt.thumb(History.shared.lines[d.day] ?? [])))
        }
        for (day, list) in Archive.shared.byDay where day.hasSuffix(tail) && !own.contains(day) {
            guard let y = Int(day.prefix(4)), y != now.year else { continue }
            out += list.prefix(5).map { Found(id: $0.id, year: y, title: $0.name, meters: $0.daily(day)[day] ?? 0, route: Route.piece($0, on: day), thumb: MapArt.thumb($0.lines)) }
        }
        return out.sorted { ($0.year, $1.id) > ($1.year, $0.id) }
    }

    var body: some View {
        let list = Array(found.prefix(5))
        if !list.isEmpty {
            Section("Geçen Yıllarda Bugün") {
                ForEach(list) { f in
                    NavigationLink(value: f.route) { ItemRow(icon: "mappin", color: .indigo, title: String(f.year), subtitle: f.title, value: Fmt.distance(f.meters), thumb: f.thumb, slot: true) }
                }
            }
        }
    }
}

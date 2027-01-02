import SwiftUI
import TrackerCore

/// İlk sekme: açılınca bugünün bütün akışı; başlıktan başka güne, haftaya, aya ya da birkaç güne geçilir.
struct TodayView: View {
    @Bindable private var nav = Nav.shared
    @State private var menu: HeadMenu?

    var body: some View {
        NavigationStack(path: $nav.today) {
            Group {
                if let g = nav.group { PeriodView(g) } else if let d = nav.day { PastDay(day: d).id(d) } else { DayView() }
            }
            .environment(\.embedded, true)
            .onPreferenceChange(HeadMenu.Key.self) { menu = $0 }
            .safeAreaInset(edge: .top, spacing: 0) { DayHead(menu: menu) }
            // Açılan ekranların geri düğmesinde yazar; bu ekranın başlığı `DayHead`'dir.
            .navigationTitle(DayHead.words.title)
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { $0.screen.environment(\.embedded, false) }
        }
    }
}

/// İçteki ekranın, başlıktaki menüye eklediği düğmeler. `id` değişince yenilenir.
private struct HeadMenu: Equatable {
    let id: String
    let items: AnyView
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }

    struct Key: PreferenceKey {
        static var defaultValue: HeadMenu? { nil }
        static func reduce(value: inout HeadMenu?, nextValue: () -> HeadMenu?) { value = nextValue() ?? value }
    }
}

extension View {
    /// Bugün sekmesinin içindeyken düğmeler başlıktaki menüye girer.
    func headMenu(_ id: String, @ViewBuilder _ items: () -> some View) -> some View { preference(key: HeadMenu.Key.self, value: HeadMenu(id: id, items: AnyView(items()))) }
}

/// Sekmenin tek satırlık başlığı: gün, hafta, ay ya da seçilen günler (dokununca takvim), önceki ve
/// sonraki, gerisi menüde.
private struct DayHead: View {
    let menu: HeadMenu?
    @Bindable private var nav = Nav.shared
    /// Açık seçicinin türü; nil: kapalı.
    @State private var picking = UserDefaults.standard.bool(forKey: "gunSec") ? PickMode(Nav.shared.group) : nil

    var body: some View {
        // Gece yarısı yeni gün başlayınca tarih de yenilensin.
        let _ = History.shared.past, words = Self.words
        HStack(spacing: 8) {
            Button { picking = mode } label: {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        Text(words.title).font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.6)
                        Image(systemName: "chevron.down").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    Text(words.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Takvimi açar")
            // Tek tek seçilen günlerin öncekisi, sonrakisi yoktur.
            if nav.group == nil || nav.group?.moved(1, DayCalendar.calendar) != nil {
                HStack(spacing: 0) {
                    arrow("chevron.left", "Önceki " + unit) { step(-1) }
                    arrow("chevron.right", "Sonraki " + unit) { step(1) }.disabled(nav.group == nil ? nav.day == nil : nav.group?.moved(1, DayCalendar.calendar)?.isAhead ?? true)
                }
                .background(Color(.tertiarySystemFill), in: .capsule)
            }
            Menu {
                Section {
                    if nav.day != nil || nav.group != nil { Button("Bugüne Dön", systemImage: "arrow.uturn.backward") { nav.backToToday() } }
                    if nav.group != nil { Button("Gün Gün Göster", systemImage: "calendar.day.timeline.left") { nav.look(at: anchor) } }
                    if mode != .week { Button("Haftayı Göster", systemImage: "calendar") { nav.group = PickMode.week.group(anchor, []) } }
                    if mode != .month { Button("Ayı Göster", systemImage: "calendar") { nav.group = .month(of: anchor) } }
                    Button("Birkaç Gün Seç", systemImage: "checkmark.circle") { picking = .many }
                }
                if let menu { menu.items }
            } label: { icon("ellipsis") }
                .background(Color(.tertiarySystemFill), in: .circle)
                .accessibilityLabel("Diğer")
        }
        .tint(.primary)
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 8)
        .background(Color(.systemGroupedBackground))
        .sheet(item: $picking) { DayPicker(mode: $0) }
    }

    /// Başlık ve altındaki satır: "Dün", "25 Aralık Cuma".
    @MainActor static var words: (title: String, detail: String) {
        let nav = Nav.shared, cal = Calendar.current
        if let g = nav.group { return (g.words.title, g.words.detail) }
        let d = nav.day.flatMap(LogStore.date) ?? Date(), full = d.formatted(.dateTime.day().month(.wide).weekday(.wide))
        if nav.day == nil { return ("Bugün", full) }
        if cal.isDateInYesterday(d) { return ("Dün", full) }
        let week = d.formatted(.dateTime.weekday(.wide))
        return (d.formatted(.dateTime.day().month(.wide)), cal.isDate(d, equalTo: Date(), toGranularity: .year) ? week : d.formatted(.dateTime.year()) + " " + week)
    }

    private func arrow(_ name: String, _ title: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { icon(name) }.buttonStyle(.borderless).accessibilityLabel(title)
    }

    private func icon(_ name: String) -> some View { Image(systemName: name).font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(.rect) }

    private var mode: PickMode { PickMode(nav.group) }

    private var unit: String { mode == .week ? "Hafta" : mode == .month ? "Ay" : "Gün" }

    private func step(_ n: Int) {
        if let g = nav.group { nav.group = g.moved(n, DayCalendar.calendar) ?? g } else if let d = Calendar.current.date(byAdding: .day, value: n, to: nav.day.flatMap(LogStore.date) ?? Date()) { nav.look(at: LogStore.dayName(d)) }
    }

    /// Günden haftaya ve aya, aydan güne geçerken tutulan gün: bakılan gün seçimin
    /// içindeyse o, değilse seçimin son kayıtlı günü.
    private var anchor: String {
        let day = nav.day ?? LogStore.dayName(Date())
        guard let g = nav.group else { return day }
        let all = Set(g.names(DayCalendar.calendar))
        return all.contains(day) ? day : Recorded.days.filter(all.contains).max() ?? all.min() ?? day
    }
}

/// Başlığa dokununca açılır: takvimden gün, hafta, ay ya da birkaç gün.
private struct DayPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var mode: PickMode
    @State private var many: Set<String>
    private var nav: Nav { .shared }

    init(mode: PickMode) {
        _mode = State(initialValue: mode)
        var now = Set<String>()
        if case .days(let l)? = Nav.shared.group { now = Set(l) }
        _many = State(initialValue: now)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                Segments(title: "Seçim", selection: $mode, options: PickMode.allCases.map { ($0, $0.rawValue) })
                PickCalendar(mode: mode, day: start, chosen: nav.group, many: $many, pick: pick).frame(height: 470)
                if mode == .many { ManyBar(many: $many) } else if mode == .week { Text("Haftanın bir gününe dokunun.").font(.subheadline).foregroundStyle(.secondary).frame(minHeight: 28) }
            }
            .padding(.horizontal, 16)
            .frame(maxHeight: .infinity, alignment: .top)
            .navigationTitle("Tarih Seç")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if mode == .many { Button("Göster") { nav.group = DaySet(picked: many); dismiss() }.disabled(many.isEmpty) } else { Button("Bugün") { nav.backToToday(); dismiss() } }
                }
            }
        }
        .presentationDetents([.height(630)])
        .presentationBackground(Color(.systemGroupedBackground))
    }

    /// Takvimin açılacağı ay.
    private var start: String { nav.group?.names(DayCalendar.calendar).first ?? nav.day ?? LogStore.dayName(Date()) }

    private func pick(_ d: String) {
        if mode == .day { nav.look(at: d) } else if let g = mode.group(d, []) { nav.group = g }
        dismiss()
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
        Section { ItemRow(icon: icon, color: recorder.recording ? (recorder.airborne ? .pink : recorder.resting ? .blue : .green) : .gray, title: recorder.statusText, subtitle: detail, value: pulse) }
        // Kayıt kapalıyken anahtar en üstte, açıkken sayfanın sonundadır.
        if !recorder.recording { RecordingSwitch() }
        if let g = recorder.guide { guide(g) }
    }

    private var pulse: String? { recorder.heart.flatMap { Date().timeIntervalSince1970 - $0.t < 120 ? "\(Int($0.bpm)) nabız" : nil } }

    private var icon: String {
        guard recorder.recording else { return "location.slash.fill" }
        if recorder.airborne { return TravelMode.flight.icon }
        if recorder.resting { return "mappin" }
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
        if recorder.airborne { return "Uçakta uydu görülmeyebilir; inince tamamlanır" }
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
        ItemRow(icon: main?.icon ?? "mappin", color: main?.color ?? .gray, title: LogStore.date(day).map(Fmt.day) ?? day, subtitle: Self.route(summary), value: summary.map { Fmt.distance(PeriodStats([$0]).ground) },
                thumb: main == nil ? nil : thumb, slot: slot, mark: slot ? "iphone" : nil)
    }

    /// "Ev → İş → Ev"
    static func route(_ summary: DaySummary?) -> String {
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
    fileprivate struct Found: Identifiable {
        let id: String
        let day: String
        let start: Double
        let meters: Double
        let route: Route
        let lines: PackedLines
        var summary: DaySummary?
        var record: ArchiveRecord?
    }

    private var found: [Found] {
        let today = LogStore.dayName(Date()), tail = String(today.dropFirst(4)), byDay = Archive.shared.byDay
        var out: [Found] = [], own = Set<String>()
        for d in History.shared.days where d.day.hasSuffix(tail) && d.day != today {
            own.insert(d.day)
            out.append(Found(id: d.day, day: d.day, start: 0, meters: PeriodStats([d]).ground, route: .day(d.day), lines: History.shared.lines[d.day] ?? PackedLines([]), summary: d))
        }
        // Binlerce günün hepsine değil, yalnızca bu güne bakılır.
        for y in 1990..<(Int(today.prefix(4)) ?? 1990) {
            let day = "\(y)\(tail)"
            guard !own.contains(day), let list = byDay[day] else { continue }
            out += list.prefix(5).map { Found(id: $0.id, day: day, start: $0.start ?? 0, meters: $0.daily(day)[day] ?? 0, route: Route.piece($0, on: day), lines: $0.packed, record: $0) }
        }
        // Yeni yıl üstte, günün içinde sabahtan akşama.
        return out.sorted { $0.day != $1.day ? $0.day > $1.day : ($0.start, $0.id) < ($1.start, $1.id) }
    }

    var body: some View {
        let list = Array(found.prefix(5))
        if !list.isEmpty {
            Section("Geçen Yıllarda Bugün") {
                ForEach(list) { f in NavigationLink(value: f.route) { PastRow(found: f) } }
            }
        }
    }
}

/// "Bornova → Çeşme", altında tam tarih ve saatler.
private struct PastRow: View {
    let found: OnThisDay.Found
    /// Çok günlük kaydın yalnızca o günü: dosyasından bir kez okunur, saklanır.
    @State private var part: DayPart?

    /// Birden çok gün süren kayıt.
    private var long: ArchiveRecord? { found.record.flatMap { ($0.days?.count ?? 1) > 1 ? $0 : nil } }

    private var title: String {
        guard let r = found.record else { return DayRow.route(found.summary) }
        if let part { return RouteName.of(r.id + "#" + found.day, PackedLines(part.lines)) ?? r.name }
        return RouteName.of(r.id, r.packed) ?? r.name
    }

    private var hours: String? {
        var a = found.summary?.trips.first?.from, b = found.summary?.trips.last?.to
        if let part { a = part.detail.total.start; b = part.detail.total.end } else if long == nil, let r = found.record { a = r.start; b = r.end }
        guard let a, let b, b > a else { return nil }
        return "\(Fmt.clock(a)) – \(Fmt.clock(b))"
    }

    private var subtitle: String {
        // Günün izi okunana dek ad kaydın tamamınındır: tarihi de öyle yazılır.
        if part == nil, let k = long?.days?.keys.filter({ !$0.isEmpty }).sorted(), let a = k.first, let b = k.last { return "\(SpotView.span(a, b))\n\(k.count) günlük kayıt" }
        let date = LogStore.date(found.day)?.formatted(.dateTime.day().month(.wide).year().weekday(.wide)) ?? found.day
        let given = found.record.flatMap { TripName.given($0.name) ? $0.name : nil }
        let more = [hours, given].compactMap { $0 }.joined(separator: " · ")
        return more.isEmpty ? date : date + "\n" + more
    }

    var body: some View {
        ItemRow(icon: "mappin", color: found.record == nil ? .blue : .indigo, title: title, subtitle: subtitle, value: Fmt.distance(found.meters),
                thumb: Thumbs.of(found.id + (part == nil ? "" : "#" + found.day), part.map { PackedLines($0.lines) } ?? found.lines), slot: true, tall: true)
            .task(id: found.id) {
                // Aylar süren dosya bir ad için okunmaz.
                if let l = long, (l.days?.count ?? 0) <= 31 { part = await Archive.shared.part(l.id, days: [found.day]) }
            }
    }
}

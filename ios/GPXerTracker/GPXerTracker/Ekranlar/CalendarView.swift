import SwiftUI
import TrackerCore
import UIKit

/// Takvimden ne seçildiği.
enum PickMode: String, CaseIterable, Identifiable {
    case day = "Gün", week = "Hafta", month = "Ay", many = "Çoklu"
    var id: Self { self }

    init(_ g: DaySet?) {
        switch g {
        case .week?: self = .week
        case .month?: self = .month
        case .days?: self = .many
        case nil: self = .day
        }
    }

    /// Dokunulan günün haftası ya da ayı; çoklu seçimde seçilen günler.
    @MainActor func group(_ day: String, _ many: Set<String>) -> DaySet? {
        switch self {
        case .day: nil
        case .week: DaySet.week(of: day, DayCalendar.calendar)
        case .month: .month(of: day)
        case .many: DaySet(picked: many)
        }
    }
}

/// "O gün neredeydim?": seçilen günün, haftanın, ayın ya da birkaç günün izleri
/// haritada, kayıtları takvimin altında.
struct CalendarView: View {
    @Bindable private var nav = Nav.shared
    @State private var found: PeriodSums?
    private var day: String { nav.calendarDay }
    private var history: History { .shared }
    private var archive: Archive { .shared }

    private var own: Set<String> { Set(history.days.map(\.day)) }
    private var group: DaySet? { nav.pickMode.group(day, nav.manyDays) }

    var body: some View {
        List {
            Section {
                Segments(title: "Seçim", selection: $nav.pickMode, options: PickMode.allCases.map { ($0, $0.rawValue) }).bareRow()
            }
            Section {
                PickCalendar(mode: nav.pickMode, day: day, chosen: group, many: $nav.manyDays) { nav.calendarDay = $0 }.frame(height: 400)
                if nav.pickMode == .many { ManyBar(many: $nav.manyDays) }
            }
            if nav.pickMode == .day { single } else { several }
        }
        .screenList()
        .navigationTitle("Takvim")
        .navigationBarTitleDisplayMode(.inline)
        .stage(scene)
        .task { archive.refreshIfOld(); PhotoLife.shared.refreshIfOld() }
        .task(id: PeriodSums.key(group)) { await load() }
    }

    @ViewBuilder private var single: some View {
        let own = own, byDay = archive.byDay, photo = PhotoLife.shared.day(day), records = byDay[day] ?? [], mine = own.contains(day)
        Section(LogStore.date(day)?.formatted(.dateTime.day().month(.wide).year()) ?? day) {
            if mine { NavigationLink(value: Route.day(day)) { DayRow(day: day, summary: history.days.first { $0.day == day }) } }
            ForEach(records) { r in NavigationLink(value: Route.piece(r, on: day)) { RecordRow(record: r, day: day) } }
            if !mine, records.isEmpty, let photo { NavigationLink(value: Route.photoDay(day)) { PhotoDayRow(day: photo) } }
            if !mine, records.isEmpty, photo == nil {
                Text(history.loading ? "Okunuyor…" : "Bu günün kaydı yok.").foregroundStyle(.secondary)
                let all = own.union(byDay.keys)
                if let d = all.filter({ $0 < day }).max() { jump("Önceki Kayıtlı Gün", d) }
                if let d = all.filter({ $0 > day }).min() { jump("Sonraki Kayıtlı Gün", d) }
            }
        }
    }

    @ViewBuilder private var several: some View {
        if let f = found {
            Section(f.group.words.full) {
                if f.pass.days == 0 { Text(history.loading ? "Okunuyor…" : "Bu günlerde kayıt yok.").foregroundStyle(.secondary) } else {
                    NavigationLink(value: Route.period(f.group)) { ItemRow(icon: "chart.bar.fill", title: "Ayrıntılar", subtitle: "\(f.pass.days) gün · hız, rakım, ulaşım", value: Fmt.distance(f.pass.ground)) }
                    PeriodDays(daily: f.pass.daily)
                }
            }
        }
    }

    private func load() async {
        guard let g = group else { found = nil; return }
        var s = await PeriodSums.quick(g)
        guard !Task.isCancelled else { return }
        found = s
        // Burada yalnızca izi dosyasında olan kayıtlar okunur; hız ve rakım ayrıntı ekranındadır.
        for p in s.picks where !p.days.isEmpty {
            s = await s.adding(p)
            guard !Task.isCancelled else { return }
            found = s
        }
    }

    private var scene: MapScene {
        guard nav.pickMode == .day else { return found?.scene ?? MapScene(key: "takvim-bos", fit: .none, fitKey: "takvim-bos") }
        let records = archive.byDay[day] ?? [], lines = history.lines[day] ?? PackedLines([]), photo = PhotoLife.shared.day(day)
        var all = Tracks(records)
        all += lines
        let fit = "takvim-\(day)-\(records.count)-\(lines.count)-\(photo?.count ?? 0)", key = "\(fit)-\(lines.mark)"
        var s = MapScene(key: key, fitKey: fit)
        s.lines = [.init(id: key, parts: all)]
        if records.isEmpty, lines.isEmpty {
            if let photo { s.lines = []; s.pins = PhotoDayView.pins(photo) } else { s.fit = .none }
        }
        return s
    }

    private func jump(_ title: String, _ d: String) -> some View {
        Button { nav.calendarDay = d } label: { LabeledContent(title, value: LogStore.date(d)?.formatted(date: .abbreviated, time: .omitted) ?? d) }
    }
}

/// Gün, hafta ve çoklu seçimde takvim; ay seçiminde yıl yıl aylar.
struct PickCalendar: View {
    let mode: PickMode
    /// Tek gün seçiminde işaretli gün; ötekilerde takvimin açılacağı ay.
    let day: String
    /// İşaretli hafta ya da ay.
    let chosen: DaySet?
    @Binding var many: Set<String>
    /// Dokunulan gün; ayda ayın ilk günü.
    let pick: (String) -> Void

    var body: some View {
        switch mode {
        case .day: DayCalendar(marked: Recorded.days.union(PhotoLife.shared.names), chosen: [day], start: day, kind: .one, tap: pick)
        case .week: DayCalendar(marked: Recorded.days, chosen: week, start: day, kind: .week, tap: pick)
        case .month: MonthGrid(chosen: month) { pick($0 + "-01") }
        case .many: DayCalendar(marked: Recorded.days, chosen: many, start: many.max() ?? day, kind: .many) { many.formSymmetricDifference([$0]) }
        }
    }

    private var week: Set<String> { if case .week? = chosen { Set(chosen?.names(DayCalendar.calendar) ?? []) } else { [] } }
    private var month: String { if case .month(let m)? = chosen { m } else { String(day.prefix(7)) } }
}

/// Çoklu seçimde takvimin altındaki satır.
struct ManyBar: View {
    @Binding var many: Set<String>

    var body: some View {
        HStack(spacing: 16) {
            Text(many.isEmpty ? "Görmek istediğiniz günlere dokunun." : "\(many.count) gün seçili").foregroundStyle(.secondary).monospacedDigit()
            Spacer(minLength: 0)
            if let all = DaySet.filled(many, DayCalendar.calendar) { Button("Aradakileri Ekle") { many = all } }
            if !many.isEmpty { Button("Temizle") { many = [] } }
        }
        .font(.subheadline)
        .buttonStyle(.borderless)
        .lineLimit(1)
        .frame(minHeight: 28)
    }
}

/// Telefonda ya da bilgisayarda kaydı olan günler.
@MainActor enum Recorded {
    static var days: Set<String> { Set(History.shared.days.map(\.day)).union(Archive.shared.byDay.keys) }
}

/// Yıl yıl aylar; kaydı olmayan ay soluktur.
struct MonthGrid: View {
    /// "2026-12"
    let chosen: String
    let pick: (String) -> Void

    var body: some View {
        let known = Set(Recorded.days.map { String($0.prefix(7)) }), years = Set(known.map { String($0.prefix(4)) }).sorted(by: >)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                ForEach(years, id: \.self) { y in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(y).font(.headline)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                            ForEach(1...12, id: \.self) { n in cell(y + (n < 10 ? "-0" : "-") + "\(n)", known) }
                        }
                    }
                }
            }
            .padding(.vertical, 8)
        }
        .overlay { if years.isEmpty { ContentUnavailableView("Henüz kayıt yok", systemImage: "calendar") } }
    }

    private func cell(_ m: String, _ known: Set<String>) -> some View {
        let has = known.contains(m), on = has && m == chosen, date = LogStore.date(m + "-01")
        return Button { pick(m) } label: {
            Text(date?.formatted(.dateTime.month(.abbreviated)) ?? m)
                .font(.subheadline.weight(on ? .semibold : .regular))
                .foregroundStyle(on ? AnyShapeStyle(.white) : has ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(on ? Color.accentColor : has ? Color(.tertiarySystemFill) : .clear, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(!has)
        .accessibilityLabel(date?.formatted(.dateTime.month(.wide).year()) ?? m)
    }
}

/// Kaydı olan günleri noktayla gösteren takvim; ay ve yıl başlığa dokunup seçilir.
struct DayCalendar: UIViewRepresentable {
    enum Kind { case one, week, many }

    let marked: Set<String>
    let chosen: Set<String>
    /// İlk açılan ay bu gününkidir.
    let start: String
    /// Ekranda durdukça değişmez.
    let kind: Kind
    /// Dokunulan gün; çoklu seçimde bırakılan gün de.
    let tap: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UICalendarView {
        let v = UICalendarView()
        v.calendar = Self.calendar
        v.locale = .current
        v.delegate = context.coordinator
        // Liste satırının genişliğine sığsın.
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if kind == .one { v.selectionBehavior = UICalendarSelectionSingleDate(delegate: context.coordinator) } else { v.selectionBehavior = UICalendarSelectionMultiDate(delegate: context.coordinator) }
        show(in: v, animated: false)
        if let c = Self.parts(start) { v.setVisibleDateComponents(c, animated: false) }
        return v
    }

    func updateUIView(_ v: UICalendarView, context: Context) {
        let c = context.coordinator, changed = c.parent.marked != marked
        c.parent = self
        show(in: v, animated: true)
        guard changed, let n = Self.calendar.date(from: v.visibleDateComponents).flatMap({ Self.calendar.range(of: .day, in: .month, for: $0) }) else { return }
        let m = v.visibleDateComponents
        v.reloadDecorations(forDateComponents: n.map { DateComponents(calendar: Self.calendar, year: m.year, month: m.month, day: $0) }, animated: false)
    }

    /// Seçim dışarıdan değiştiyse takvime yazar; tek günde o aya da gider.
    private func show(in v: UICalendarView, animated: Bool) {
        if let s = v.selectionBehavior as? UICalendarSelectionSingleDate {
            guard let d = chosen.first, s.selectedDate.map({ DayIndex.name($0) }) != d, let c = Self.parts(d) else { return }
            s.setSelected(c, animated: animated)
            v.setVisibleDateComponents(c, animated: animated)
        } else if let s = v.selectionBehavior as? UICalendarSelectionMultiDate, Set(s.selectedDates.map { DayIndex.name($0) }) != chosen {
            s.setSelectedDates(chosen.compactMap(Self.parts), animated: animated)
        }
    }

    private static func parts(_ day: String) -> DateComponents? {
        LogStore.date(day).map { calendar.dateComponents([.calendar, .year, .month, .day], from: $0) }
    }

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.locale = .current
        c.firstWeekday = Calendar.current.firstWeekday
        return c
    }

    final class Coordinator: NSObject, UICalendarViewDelegate, UICalendarSelectionSingleDateDelegate, UICalendarSelectionMultiDateDelegate {
        var parent: DayCalendar
        init(_ p: DayCalendar) { parent = p }

        func calendarView(_ v: UICalendarView, decorationFor c: DateComponents) -> UICalendarView.Decoration? {
            parent.marked.contains(DayIndex.name(c)) ? .default(color: .systemBlue, size: .small) : nil
        }

        func dateSelection(_ s: UICalendarSelectionSingleDate, didSelectDate c: DateComponents?) {
            if let c { parent.tap(DayIndex.name(c)) }
        }

        func dateSelection(_ s: UICalendarSelectionSingleDate, canSelectDate c: DateComponents?) -> Bool { c != nil }

        func multiDateSelection(_ s: UICalendarSelectionMultiDate, didSelectDate c: DateComponents) { parent.tap(DayIndex.name(c)) }

        func multiDateSelection(_ s: UICalendarSelectionMultiDate, didDeselectDate c: DateComponents) { parent.tap(DayIndex.name(c)) }

        /// İşaretli haftanın tek günü bırakılamaz.
        func multiDateSelection(_ s: UICalendarSelectionMultiDate, canDeselectDate c: DateComponents) -> Bool { parent.kind == .many }
    }
}

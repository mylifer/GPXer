import SwiftUI
import TrackerCore
import UIKit

/// "O gün neredeydim?": takvimden seçilen günün telefon ve arşiv kayıtları.
struct CalendarView: View {
    @Bindable private var nav = Nav.shared
    private var day: String { nav.calendarDay }
    private var history: History { .shared }
    private var archive: Archive { .shared }

    private var own: Set<String> { Set(history.days.map(\.day)) }

    var body: some View {
        let own = own, byDay = archive.byDay, photo = PhotoLife.shared.day(day), records = byDay[day] ?? [], mine = own.contains(day)
        let lines = history.lines[day] ?? []
        List {
            Section { DayCalendar(marked: own.union(byDay.keys).union(PhotoLife.shared.names), day: $nav.calendarDay).frame(height: 400) }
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
        .screenList()
        .navigationTitle("Takvim")
        .navigationBarTitleDisplayMode(.inline)
        .stage(scene(records, lines, photo))
        .task { archive.refreshIfOld(); PhotoLife.shared.refreshIfOld() }
    }

    private func scene(_ records: [ArchiveRecord], _ lines: [[Double]], _ photo: PhotoDay?) -> MapScene {
        let fit = "takvim-\(day)-\(records.count)-\(lines.count)-\(photo?.count ?? 0)", key = "\(fit)-\(lines.hashValue)"
        var s = MapScene(key: key, fitKey: fit)
        s.lines = [.init(id: key, parts: records.flatMap(\.lines) + lines, color: .systemBlue)]
        if records.isEmpty, lines.isEmpty {
            if let photo { s.lines = []; s.pins = PhotoDayView.pins(photo) } else { s.fit = .none }
        }
        return s
    }

    private func jump(_ title: String, _ d: String) -> some View {
        Button { nav.calendarDay = d } label: { LabeledContent(title, value: LogStore.date(d)?.formatted(date: .abbreviated, time: .omitted) ?? d) }
    }
}

/// Kaydı olan günleri noktayla gösteren takvim; ay ve yıl başlığa dokunup seçilir.
private struct DayCalendar: UIViewRepresentable {
    let marked: Set<String>
    @Binding var day: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UICalendarView {
        let v = UICalendarView()
        v.calendar = Self.calendar
        v.locale = .current
        v.delegate = context.coordinator
        // Liste satırının genişliğine sığsın.
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let s = UICalendarSelectionSingleDate(delegate: context.coordinator)
        v.selectionBehavior = s
        show(day, in: v, animated: false)
        return v
    }

    func updateUIView(_ v: UICalendarView, context: Context) {
        let c = context.coordinator, changed = c.parent.marked != marked
        c.parent = self
        if let s = v.selectionBehavior as? UICalendarSelectionSingleDate, s.selectedDate.map({ DayIndex.name($0) }) != day { show(day, in: v, animated: true) }
        guard changed, let n = Self.calendar.date(from: v.visibleDateComponents).flatMap({ Self.calendar.range(of: .day, in: .month, for: $0) }) else { return }
        let m = v.visibleDateComponents
        v.reloadDecorations(forDateComponents: n.map { DateComponents(calendar: Self.calendar, year: m.year, month: m.month, day: $0) }, animated: false)
    }

    private func show(_ day: String, in v: UICalendarView, animated: Bool) {
        guard let d = LogStore.date(day) else { return }
        let c = Self.calendar.dateComponents([.calendar, .year, .month, .day], from: d)
        (v.selectionBehavior as? UICalendarSelectionSingleDate)?.setSelected(c, animated: animated)
        v.setVisibleDateComponents(c, animated: animated)
    }

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.locale = .current
        c.firstWeekday = Calendar.current.firstWeekday
        return c
    }

    final class Coordinator: NSObject, UICalendarViewDelegate, UICalendarSelectionSingleDateDelegate {
        var parent: DayCalendar
        init(_ p: DayCalendar) { parent = p }

        func calendarView(_ v: UICalendarView, decorationFor c: DateComponents) -> UICalendarView.Decoration? {
            parent.marked.contains(DayIndex.name(c)) ? .default(color: .systemBlue, size: .small) : nil
        }

        func dateSelection(_ s: UICalendarSelectionSingleDate, didSelectDate c: DateComponents?) {
            if let c { parent.day = DayIndex.name(c) }
        }

        func dateSelection(_ s: UICalendarSelectionSingleDate, canSelectDate c: DateComponents?) -> Bool { c != nil }
    }
}

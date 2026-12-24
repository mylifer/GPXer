import SwiftUI
import TrackerCore
import UIKit

/// "O gün neredeydim?": takvimden seçilen günün telefon ve arşiv kayıtları.
struct CalendarView: View {
    @State private var day = UserDefaults.standard.string(forKey: "takvimGun") ?? LogStore.dayName(Date())
    private var history: History { .shared }
    private var archive: Archive { .shared }

    private var own: Set<String> { Set(history.days.map(\.day)) }

    var body: some View {
        let own = own, byDay = archive.byDay, records = byDay[day] ?? [], mine = own.contains(day)
        let lines = history.lines[day] ?? []
        List {
            DayCalendar(own: own, archive: Set(byDay.keys), day: $day).frame(height: 420).panelRow(0)
            HStack(spacing: 14) { mark(.orange, "iPhone"); mark(.blue, "Arşiv") }.font(.footnote).foregroundStyle(.secondary).panelRow()
            Text(LogStore.date(day)?.formatted(.dateTime.day().month(.wide).year().weekday(.wide)) ?? day).font(.title3.bold()).panelRow(8)
            if mine { NavigationLink(value: Route.day(day)) { DayRow(day: day, summary: history.days.first { $0.day == day }) }.panelRow(8) }
            ForEach(records) { r in NavigationLink(value: Route.record(r.id)) { RecordRow(record: r) }.panelRow(8) }
            if !mine, records.isEmpty {
                Text(history.loading ? "Okunuyor…" : "Bu günün kaydı yok.").foregroundStyle(.secondary).panelRow()
                let all = own.union(byDay.keys)
                if let d = all.filter({ $0 < day }).max() { jump("Önceki kayıtlı gün", d).panelRow(10) }
                if let d = all.filter({ $0 > day }).min() { jump("Sonraki kayıtlı gün", d).panelRow(10) }
            }
        }
        .panelList()
        .navigationTitle("O gün neredeydim?")
        .navigationBarTitleDisplayMode(.inline)
        .stage(scene(records, lines))
        .task { archive.refreshIfOld() }
    }

    private func scene(_ records: [ArchiveRecord], _ lines: [[Double]]) -> MapScene {
        let key = "takvim-\(day)-\(records.count)-\(lines.count)"
        var s = MapScene(key: key, fitKey: key)
        s.lines = [.init(id: key + "a", parts: records.flatMap(\.lines), color: UIColor(Design.accent)), .init(id: key + "t", parts: lines, color: .systemOrange)]
        if records.isEmpty, lines.isEmpty { s.fit = .none }
        return s
    }

    private func jump(_ title: String, _ d: String) -> some View {
        Button { day = d } label: { LabeledContent(title, value: LogStore.date(d)?.formatted(date: .abbreviated, time: .omitted) ?? d) }
    }

    private func mark(_ c: Color, _ name: String) -> some View {
        HStack(spacing: 5) { Circle().fill(c).frame(width: 7, height: 7); Text(name) }
    }
}

/// Kaydı olan günleri noktayla gösteren takvim; ay ve yıl başlığa dokunup seçilir.
private struct DayCalendar: UIViewRepresentable {
    let own: Set<String>
    let archive: Set<String>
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
        let c = context.coordinator, changed = c.parent.own != own || c.parent.archive != archive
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
            let d = DayIndex.name(c)
            switch (parent.own.contains(d), parent.archive.contains(d)) {
            case (true, true): return .customView { Self.dots() }
            case (true, false): return .default(color: .systemOrange, size: .small)
            case (false, true): return .default(color: .systemBlue, size: .small)
            default: return nil
            }
        }

        private static func dots() -> UIView {
            let s = UIStackView(arrangedSubviews: [UIColor.systemOrange, .systemBlue].map { c in
                let d = UIView()
                d.backgroundColor = c
                d.layer.cornerRadius = 3
                NSLayoutConstraint.activate([d.widthAnchor.constraint(equalToConstant: 6), d.heightAnchor.constraint(equalToConstant: 6)])
                return d
            })
            s.spacing = 3
            return s
        }

        func dateSelection(_ s: UICalendarSelectionSingleDate, didSelectDate c: DateComponents?) {
            if let c { parent.day = DayIndex.name(c) }
        }

        func dateSelection(_ s: UICalendarSelectionSingleDate, canSelectDate c: DateComponents?) -> Bool { c != nil }
    }
}

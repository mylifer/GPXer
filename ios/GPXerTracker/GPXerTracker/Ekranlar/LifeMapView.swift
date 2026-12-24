import MapKit
import SwiftUI
import TrackerCore

/// Telefonun günleri ve bilgisayardan gelen arşiv tek haritada.
struct LifeMapView: View {
    private enum Source: String, CaseIterable { case all = "Hepsi", phone = "iPhone", archive = "Arşiv" }

    /// Haritadaki bir gün ya da kayıt.
    private struct Item: Sendable {
        let year: Int?
        let phone: Bool
        let meters: Double
        let lines: [[Double]]
    }

    @State private var source = Source.all
    /// 0: bütün yıllar.
    @State private var year = 0
    private var history: History { .shared }
    private var archive: Archive { .shared }

    private var items: [Item] {
        // Uçuş sayılmaz: Günler'deki mesafeyle aynı olsun.
        history.days.map { Item(year: Int($0.day.prefix(4)), phone: true, meters: PeriodStats([$0]).ground, lines: history.lines[$0.day] ?? []) }
            + archive.records.map { r in
                Item(year: r.start.map { Calendar.current.component(.year, from: Date(timeIntervalSince1970: $0)) },
                     // Eski telefonun ya da silinip kurulan uygulamanın günleri de telefonundur.
                     phone: ArchiveRecord.phoneDay(r.id) != nil, meters: r.distance, lines: r.lines)
            }
    }

    var body: some View {
        let all = items, years = Set(all.compactMap(\.year)).sorted(by: >)
        let shown = all.filter { (year == 0 || $0.year == year) && (source == .all || $0.phone == (source == .phone)) }
        let phone = shown.filter(\.phone), rest = shown.filter { !$0.phone }
        VStack(spacing: 0) {
            LinesMap(lines: rest.flatMap(\.lines), phone: phone.flatMap(\.lines), key: "\(source.rawValue)|\(year)|\(shown.count)|\(history.lines.count)")
                .ignoresSafeArea(edges: .horizontal)
            VStack(spacing: 10) {
                HStack {
                    Picker("Kaynak", selection: $source) { ForEach(Source.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                    Picker("Yıl", selection: $year) {
                        Text("Bütün yıllar").tag(0)
                        ForEach(years, id: \.self) { Text(String($0)).tag($0) }
                    }
                    .fixedSize()
                }
                HStack(spacing: 14) {
                    if !phone.isEmpty { legend(.orange, "iPhone", phone) }
                    if !rest.isEmpty { legend(.blue, "Arşiv", rest) }
                    if shown.isEmpty { Text(history.loading || archive.progress != nil ? "Okunuyor…" : "Bu seçimde iz yok.").foregroundStyle(.secondary) }
                    Spacer(minLength: 0)
                }
                .font(.footnote)
            }
            .padding()
        }
        .navigationTitle("Bütün izlerim")
        .navigationBarTitleDisplayMode(.inline)
        .task { archive.refreshIfOld() }
    }

    private func legend(_ c: Color, _ name: String, _ list: [Item]) -> some View {
        HStack(spacing: 5) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text("\(name): \(list.count) kayıt · \(Fmt.distance(list.reduce(0) { $0 + $1.meters }))").monospacedDigit()
        }
    }
}

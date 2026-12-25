import ActivityKit
import SwiftUI
import TrackerCore
import WidgetKit

@main
struct TrackerWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        TripWidget()
    }
}

private func number(_ m: Double) -> String { (m / 1000).formatted(.number.precision(.fractionLength(m < 100_000 ? 1 : 0))) }
private func km(_ m: Double) -> String { "\(number(m)) km" }

struct TodayEntry: TimelineEntry {
    let date: Date
    let state: WidgetState?

    /// Durum dünden kaldıysa bugünün mesafesi henüz bilinmiyordur.
    var meters: Double {
        guard let state, state.day == date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()) else { return 0 }
        return state.meters
    }
    var stale: Bool { state?.isStale(at: date.timeIntervalSince1970) ?? false }
    var title: String { state == nil ? "Uygulamayı açın" : stale ? "Haber yok" : state!.status }
    var distance: String { km(meters) }
    var icon: String { state?.recording != true ? "location.slash" : stale ? "exclamationmark.triangle.fill" : "location.fill" }
    var color: Color { state?.recording != true ? .secondary : stale ? .orange : .green }
}

struct TodayProvider: TimelineProvider {
    private func state() -> WidgetState? {
        guard let g = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String,
              let d = UserDefaults(suiteName: g)?.data(forKey: "durum") else { return nil }
        return try? JSONDecoder().decode(WidgetState.self, from: d)
    }

    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: .now, state: WidgetState(recording: true, status: "Duruyor", meters: 12_400, day: "", updated: Date().timeIntervalSince1970))
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) { completion(TodayEntry(date: .now, state: state())) }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let s = state(), now = Date()
        // Uygulama susarsa bir saat sonra, gün dönünce gece yarısı kendiliğinden değişir.
        var dates = [now, Calendar.current.startOfDay(for: now.addingTimeInterval(86_400))]
        if let s, s.recording { dates.append(Date(timeIntervalSince1970: s.updated + 3601)) }
        completion(Timeline(entries: dates.filter { $0 >= now }.sorted().map { TodayEntry(date: $0, state: s) }, policy: .atEnd))
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "bugun", provider: TodayProvider()) { TodayView(entry: $0) }
            .configurationDisplayName("Bugün")
            .description("Bugünkü mesafe ve kaydın açık olup olmadığı.")
            .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct TodayView: View {
    let entry: TodayEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label("\(entry.distance) · \(entry.title)", systemImage: entry.icon)
            case .accessoryCircular:
                VStack(spacing: 1) {
                    Image(systemName: entry.icon)
                    Text((entry.meters / 1000).formatted(.number.precision(.fractionLength(entry.meters < 10_000 ? 1 : 0)))).font(.headline).monospacedDigit()
                    Text("km").font(.caption2)
                }
            case .accessoryRectangular:
                VStack(alignment: .leading) {
                    Label(entry.title, systemImage: entry.icon).font(.caption)
                    Text(entry.distance).font(.title2.bold()).monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 2) {
                    Image(systemName: entry.icon).font(.title2).foregroundStyle(entry.color)
                    Spacer()
                    Text("Bugün").font(.subheadline).foregroundStyle(.secondary)
                    Text(entry.distance).font(.title.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                    Text(entry.title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .containerBackground(.background, for: .widget)
    }
}

/// Kilit ekranında ve Dynamic Island'da günün yolu. Island'ın küçük hâlinde her
/// zaman bugünün kilometresi yazar; süren yolculuğun yolu büyük hâllerdedir.
struct TripWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripActivity.self) { c in
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Bugün").font(.subheadline).foregroundStyle(.white.opacity(0.8))
                        distance(today(c))
                    }
                    .layoutPriority(1)
                    VStack(alignment: .trailing, spacing: 2) {
                        headline(c).font(.headline)
                        detail(c).font(.subheadline).foregroundStyle(.white.opacity(0.8))
                    }
                    .multilineTextAlignment(.trailing).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                if let chart = dayChart(c) { DayCharts(chart: chart, height: 46).opacity(lost(c) ? 0.5 : 1) }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.vertical, 12)
            // Kilit ekranı kartı 160 pt'yi geçince kesilir: yazı burada büyümez.
            .dynamicTypeSize(...DynamicTypeSize.large)
            .background(liveNavy)
            .activityBackgroundTint(.clear)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(title(c), systemImage: icon(c)).font(.headline).foregroundStyle(tint(c)).lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.leading, 8)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Group { if c.state.moving { Text(c.state.since, style: .timer) } else { Text(c.state.since, style: .time) } }
                        .font(.headline).monospacedDigit().foregroundStyle(.secondary).multilineTextAlignment(.trailing).lineLimit(1)
                        .padding(.trailing, 8)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            distance(today(c)).layoutPriority(1)
                            Spacer(minLength: 0)
                            detail(c).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        if let chart = dayChart(c) { DayCharts(chart: chart, height: 36).opacity(lost(c) ? 0.5 : 1) }
                    }
                    .dynamicTypeSize(...DynamicTypeSize.large)
                    // Island'ın yuvarlak köşesi kenardaki yazıları kesmesin.
                    .padding(.horizontal, 8).padding(.bottom, 4)
                }
            } compactLeading: {
                if !lost(c), let chart = dayChart(c) { MiniBars(chart) } else { Image(systemName: icon(c)).foregroundStyle(tint(c)) }
            } compactTrailing: {
                Text(km(today(c))).font(.subheadline.weight(.semibold)).monospacedDigit()
            } minimal: {
                if lost(c) { Image(systemName: icon(c)).foregroundStyle(tint(c)) } else {
                    Text(number(today(c))).font(.caption2.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                }
            }
        }
    }

    private typealias Context = ActivityViewContext<TripActivity>
    /// Yolda yirmi dakikadır haber yok: uygulama susmuş olabilir.
    private func lost(_ c: Context) -> Bool { c.isStale && c.state.moving }
    /// Dururken gün döndü: dünün yolu bugünün diye yazılmaz.
    private func over(_ c: Context) -> Bool { c.isStale && !c.state.moving }
    private func today(_ c: Context) -> Double { over(c) ? 0 : c.state.today }
    private func dayChart(_ c: Context) -> DayChart? { over(c) ? nil : c.state.chart }
    private func title(_ c: Context) -> String { lost(c) ? "Haber yok" : c.state.status }
    private func icon(_ c: Context) -> String { lost(c) ? "exclamationmark.triangle.fill" : c.state.icon }
    private func tint(_ c: Context) -> Color { lost(c) ? .orange : c.state.moving ? TravelMode.vehicle.live : .white }

    private func distance(_ m: Double) -> some View {
        (Text(number(m)).font(.title.weight(.bold)) + Text(" km").font(.headline)).monospacedDigit().lineLimit(1)
    }

    /// "Araçta · 18:24". Süreyi sistem kendisi işletir: uygulamanın uyanması gerekmez.
    private func headline(_ c: Context) -> Text {
        lost(c) || !c.state.moving ? Text(title(c)) : Text("\(c.state.status) · \(c.state.since, style: .timer)")
    }

    private func detail(_ c: Context) -> Text {
        if lost(c) { return Text("Uygulamayı açın") }
        if !c.state.moving { return Text("\(c.state.since, style: .time) saatinden beri") }
        guard let d = c.state.chart?.difference else { return Text("Bu yolculuk \(km(c.state.meters))") }
        return Text(abs(d) < 500 ? "Ortalaman kadar" : "Ortalamandan \(km(abs(d))) \(d > 0 ? "fazla" : "az")")
    }
}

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

private func km(_ m: Double) -> String { "\((m / 1000).formatted(.number.precision(.fractionLength(m < 100_000 ? 1 : 0)))) km" }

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
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Image(systemName: entry.icon).font(.footnote.bold()).frame(width: 28, height: 28).background(.white.opacity(0.2), in: .circle)
                        Spacer()
                        Text("GPXer").font(.caption2.bold()).opacity(0.7)
                    }
                    Spacer()
                    Text(entry.title).font(.footnote.weight(.semibold)).opacity(0.85).lineLimit(1)
                    Text(entry.distance).font(.system(size: 30, weight: .semibold)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                    Text("bugün").font(.caption).opacity(0.7)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .containerBackground(for: .widget) {
            LinearGradient(colors: entry.stale ? [.orange, Color(red: 0.65, green: 0.27, blue: 0.1)] : entry.state?.recording != true ? [.gray, Color(white: 0.3)]
                : [Color(red: 0.12, green: 0.30, blue: 0.93), Color(red: 0.45, green: 0.21, blue: 0.82)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

/// Kilit ekranında ve Dynamic Island'da süren yolculuk.
struct TripWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripActivity.self) { c in
            HStack(spacing: 14) {
                Image(systemName: icon(c)).font(.title3.bold()).foregroundStyle(.white).frame(width: 46, height: 46).background(tint(c).gradient, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(c)).font(.headline)
                    if c.isStale { Text("Uygulamayı açın").font(.subheadline).foregroundStyle(.secondary) } else { clock(c.state).font(.title3.weight(.semibold)).foregroundStyle(tint(c)) }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(km(c.state.moving ? c.state.meters : c.state.today)).font(.title2.weight(.semibold)).monospacedDigit()
                    Text(c.state.moving ? "bugün \(km(c.state.today))" : "bugün").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding()
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(title(c), systemImage: icon(c)).font(.headline).foregroundStyle(tint(c)).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(km(c.state.moving ? c.state.meters : c.state.today)).font(.title3.bold()).monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        clock(c.state)
                        Spacer()
                        Text("bugün \(km(c.state.today))")
                    }
                    .font(.subheadline).foregroundStyle(.secondary)
                }
            } compactLeading: {
                Image(systemName: icon(c)).foregroundStyle(tint(c))
            } compactTrailing: {
                Text(km(c.state.moving ? c.state.meters : c.state.today)).monospacedDigit()
            } minimal: {
                Image(systemName: icon(c)).foregroundStyle(tint(c))
            }
        }
    }

    private typealias Context = ActivityViewContext<TripActivity>
    private func title(_ c: Context) -> String { c.isStale ? "Haber yok" : c.state.status }
    private func icon(_ c: Context) -> String { c.isStale ? "exclamationmark.triangle.fill" : c.state.icon }
    private func tint(_ c: Context) -> Color { c.isStale ? .orange : c.state.moving ? .green : .blue }

    /// Süreyi sistem kendisi işletir: uygulamanın uyanması gerekmez.
    @ViewBuilder private func clock(_ s: TripActivity.ContentState) -> some View {
        if s.moving { Text(s.since, style: .timer).monospacedDigit() } else { Text("\(s.since, style: .time) saatinden beri") }
    }
}

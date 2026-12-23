import SwiftUI
import TrackerCore

struct DaysView: View {
    @State private var days: [String] = []
    /// Benzetici denemesi: `-gun 2026-12-22` o günü açar.
    @State private var path: [String] = UserDefaults.standard.string(forKey: "gun").map { [$0] } ?? []

    var body: some View {
        NavigationStack(path: $path) {
            List(days, id: \.self) { d in
                NavigationLink(value: d) { DayRow(day: d) }
            }
            .overlay { if days.isEmpty { ContentUnavailableView("Henüz kayıt yok", systemImage: "calendar", description: Text("Kayıt sekmesinden başlatın.")) } }
            .navigationTitle("Günler")
            .navigationDestination(for: String.self) { DayView(day: $0) }
            .onAppear { days = LogStore.localDays() }
        }
    }
}

private struct DayRow: View {
    let day: String
    @State private var track: [Segment]?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(LogStore.date(day)?.formatted(.dateTime.day().month(.wide).weekday(.wide)) ?? day).font(.headline)
                if let track { Text(summary(track)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer()
            if let track { Text(Fmt.distance(track.distance)).monospacedDigit().foregroundStyle(.secondary) } else { ProgressView() }
        }
        .task {
            guard let d = LogStore.date(day) else { return }
            track = await Task.detached { LogStore.track(localDay: d) }.value
        }
    }

    /// "Ev → İş → Ev"
    private func summary(_ t: [Segment]) -> String {
        var names: [String] = []
        for i in DayFlow.items(t) where i.kind == .stay {
            let n = AppData.shared.name(at: i.start.lat, i.start.lon)
            if names.last != n { names.append(n) }
        }
        return names.isEmpty ? "Duruş yok" : names.joined(separator: " → ")
    }
}

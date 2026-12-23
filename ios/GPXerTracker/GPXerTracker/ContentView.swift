import MapKit
import SwiftUI
import TrackerCore

struct ContentView: View {
    let recorder: Recorder
    @State private var showRaw = false
    @State private var camera = MapCameraPosition.userLocation(fallback: .automatic)

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                map
                panel
            }
            .navigationTitle("GPXer Tracker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink("Günler") { DaysView() }
                }
            }
        }
    }

    private var map: some View {
        Map(position: $camera) {
            UserAnnotation()
            if showRaw {
                ForEach(Array(recorder.rawToday.suffix(1500).enumerated()), id: \.offset) { _, f in
                    MapCircle(center: .init(latitude: f.lat, longitude: f.lon), radius: 2).foregroundStyle(.red.opacity(0.5))
                }
            }
            ForEach(Array(recorder.today.enumerated()), id: \.offset) { _, s in
                MapPolyline(coordinates: s.points.map { .init(latitude: $0.lat, longitude: $0.lon) }).stroke(.blue, lineWidth: 4)
            }
        }
        .mapControls { MapUserLocationButton(); MapCompass() }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(recorder.warnings, id: \.self) { w in
                Label(w, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state).font(.headline)
                    Text(gps).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Measurement(value: recorder.today.distance, unit: UnitLength.meters), format: .measurement(width: .abbreviated, usage: .road))
                        .font(.title2.monospacedDigit().bold())
                    Text("bugün").font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle("Ham GPS ölçümlerini göster", isOn: $showRaw).font(.subheadline)
            Button {
                recorder.recording ? recorder.stop() : recorder.start()
            } label: {
                Text(recorder.recording ? "Kaydı durdur" : "Kaydı başlat").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(recorder.recording ? .red : .blue)
        }
        .padding()
    }

    private var state: String {
        guard recorder.recording else { return "Kayıt kapalı" }
        if recorder.resting { return "Duruyor" }
        if recorder.mode == .flight { return "Uçuyor" }
        return switch recorder.motion {
        case .walking: "Yürüyor"
        case .running: "Koşuyor"
        case .cycling: "Bisiklette"
        case .automotive: "Araçta"
        case .stationary, .unknown: "Hareket ediyor"
        }
    }

    private var gps: String {
        guard recorder.recording else { return "Başlatınca telefon kapalıyken de sürer" }
        if recorder.mode == .sleep { return "GPS uyuyor" }
        guard let f = recorder.lastFix else { return "GPS aranıyor…" }
        return "GPS açık · ±\(Int(f.acc.rounded())) m"
    }
}

/// Kayıtlı günler: temizlenmiş iz (GPX) ve ham günlük paylaşılır.
struct DaysView: View {
    @State private var days: [String] = []

    var body: some View {
        List {
            if days.isEmpty { Text("Henüz kayıt yok.").foregroundStyle(.secondary) }
            ForEach(days, id: \.self) { DayRow(day: $0) }
        }
        .navigationTitle("Günler")
        .onAppear { days = LogStore.localDays() }
    }
}

private struct DayRow: View {
    let day: String
    @State private var url: URL?
    @State private var km: Double?
    @State private var error: String?

    private var date: Date? {
        try? Date(day, strategy: Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(date?.formatted(date: .long, time: .omitted) ?? day).font(.headline)
                Spacer()
                if let km { Text("\(km, format: .number.precision(.fractionLength(1))) km").foregroundStyle(.secondary) }
            }
            HStack(spacing: 20) {
                if let url { ShareLink("GPX", item: url) } else if let error { Text(error).foregroundStyle(.red) } else { ProgressView() }
                if let date {
                    let raw = LogStore.rawFiles(localDay: date)
                    if !raw.isEmpty { ShareLink("Ham günlük", items: raw) }
                }
            }
            .buttonStyle(.borderless)
            .font(.subheadline)
        }
        .task {
            guard let date else { return }
            let r = await Task.detached { () -> Result<(URL, Double), Error> in
                Result { try LogStore.exportGPX(localDay: date) }
            }.value
            switch r {
            case .success(let v): url = v.0; km = v.1
            case .failure(let e): error = e.localizedDescription
            }
        }
    }
}

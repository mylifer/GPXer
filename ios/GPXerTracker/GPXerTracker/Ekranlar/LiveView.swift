import MapKit
import SwiftUI
import TrackerCore

struct LiveView: View {
    @Environment(Recorder.self) private var recorder
    @State private var showRaw = false
    @State private var camera = MapCameraPosition.userLocation(fallback: .automatic)
    @State private var note: UserNote?
    @State private var confirmStop = false

    var body: some View {
        VStack(spacing: 0) {
            map
            panel
        }
        .sheet(item: $note) { NoteSheet(note: $0) }
        .confirmationDialog("Kayıt durdurulsun mu?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Durdur", role: .destructive) { recorder.stop() }
        } message: { Text("Yeniden başlatana kadar gittiğiniz yerler kaydedilmez.") }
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
        .overlay(alignment: .bottomTrailing) {
            Button {
                guard let h = recorder.here else { return }
                note = UserNote(t: Date().timeIntervalSince1970, lat: h.lat, lon: h.lon, text: "")
            } label: {
                Label("Buraya not", systemImage: "square.and.pencil").padding(.horizontal, 4)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .disabled(recorder.here == nil)
            .padding()
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(recorder.warnings, id: \.self) { w in
                Label(w, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(recorder.statusText).font(.headline)
                    Text(gps).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if let h = recorder.heart, Date().timeIntervalSince1970 - h.t < 120 {
                    Label("\(Int(h.bpm))", systemImage: "heart.fill").foregroundStyle(.red).monospacedDigit()
                }
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Fmt.distance(recorder.today.distance)).font(.title2.monospacedDigit().bold())
                    Text("bugün").font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle("Ham GPS ölçümlerini göster", isOn: $showRaw).font(.subheadline)
            Button {
                if recorder.recording { confirmStop = true } else { recorder.start() }
            } label: {
                Text(recorder.recording ? "Kaydı durdur" : "Kaydı başlat").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(recorder.recording ? .red : .blue)
        }
        .padding()
    }

    private var gps: String {
        guard recorder.recording else { return "Başlatınca ekran kapalıyken de sürer" }
        if recorder.mode == .sleep { return "GPS uyuyor" }
        guard let f = recorder.lastFix else { return "GPS aranıyor…" }
        return "GPS açık · ±\(Int(f.acc.rounded())) m"
    }
}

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
            if let g = recorder.guide {
                MapPolyline(coordinates: g.follower.line.map { .init(latitude: $0.lat, longitude: $0.lon) }).stroke(.orange.opacity(0.7), lineWidth: 8)
            }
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
            if let g = recorder.guide { guideRow(g) }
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

    private func guideRow(_ g: Guide) -> some View {
        let off = g.state?.isOff == true
        return HStack {
            Image(systemName: off ? "exclamationmark.triangle.fill" : "arrow.triangle.turn.up.right.diamond.fill").foregroundStyle(off ? .red : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(g.name).font(.subheadline.bold()).lineLimit(1)
                Text(guideText(g)).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Bitir") { recorder.stopGuide() }.buttonStyle(.bordered)
        }
        .padding(10)
        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 12))
    }

    private func guideText(_ g: Guide) -> String {
        guard let s = g.state else { return "Konum bekleniyor · \(Fmt.distance(g.follower.total))" }
        return s.isOff ? "Rotanın dışındasınız · \(Fmt.distance(s.off)) uzakta" : "Kalan \(Fmt.distance(s.remaining)) · GPS izleme bitene kadar açık"
    }

    private var gps: String {
        guard recorder.recording else { return "Başlatınca ekran kapalıyken de sürer" }
        if recorder.mode == .sleep { return "GPS uyuyor" }
        guard let f = recorder.lastFix else { return "GPS aranıyor…" }
        return "GPS açık · ±\(Int(f.acc.rounded())) m"
    }
}

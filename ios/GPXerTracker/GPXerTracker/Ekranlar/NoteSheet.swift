import SwiftUI
import TrackerCore

/// Yeni ya da var olan not: yazı ve isteğe bağlı ses.
struct NoteSheet: View {
    @State var note: UserNote
    @State private var voice = VoiceNote()
    @State private var saved = false
    /// Vazgeçilirse silinecek, bu ekranda kaydedilen ses.
    @State private var fresh: String?
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    private var exists: Bool { AppData.shared.notes.contains { $0.id == note.id } }
    private var empty: Bool { note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && note.audio == nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Not", text: $note.text, axis: .vertical).lineLimit(3...8).focused($focused)
                } footer: {
                    Text("\(AppData.shared.name(at: note.lat, note.lon)) · \(Fmt.clock(note.t))")
                }
                Section {
                    if voice.recording {
                        Button("Kaydı bitir", systemImage: "stop.circle.fill") { voice.stop() }.tint(.red)
                    } else if let a = note.audio {
                        Button(voice.playing ? "Durdur" : "Dinle", systemImage: voice.playing ? "stop.fill" : "play.fill") { voice.toggle(a) }
                        Button("Sesi sil", systemImage: "trash", role: .destructive) { note.audio = nil }
                    } else {
                        Button("Ses kaydet", systemImage: "mic.fill") {
                            focused = false
                            Task { if let n = await voice.start() { note.audio = n; fresh = n } }
                        }
                    }
                    if voice.denied { Text("Mikrofon izni kapalı; iPhone Ayarları'ndan açabilirsiniz.").font(.footnote).foregroundStyle(.orange) }
                }
                if exists {
                    Button("Notu sil", role: .destructive) { AppData.shared.delete(note); saved = true; dismiss() }
                }
            }
            .navigationTitle(exists ? "Not" : "Buraya not")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { voice.stop(); AppData.shared.save(note); saved = true; dismiss() }.disabled(empty)
                }
            }
            .onAppear { if !exists { focused = true } }
            .onDisappear {
                voice.stop()
                if !saved, let f = fresh { try? FileManager.default.removeItem(at: AppData.audioFolder.appending(path: f)) }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

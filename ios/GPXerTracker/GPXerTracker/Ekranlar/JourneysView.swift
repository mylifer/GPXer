import SwiftUI
import TrackerCore

/// Birkaç günün bir araya getirildiği geziler.
struct JourneysView: View {
    @State private var editing: Journey?

    private var list: [Journey] { AppData.shared.journeys.sorted { $0.from > $1.from } }

    var body: some View {
        List {
            ForEach(list) { j in
                Section { JourneyCard(journey: j).opens(.journey(j.id)).bareRow() }
            }
        }
        .screenList()
        .stage(MapScene(key: "geziler", fit: .none, fitKey: "geziler"))
        .overlay {
            if list.isEmpty { ContentUnavailableView("Gezi yok", systemImage: "suitcase", description: Text("Birkaç günü bir gezide toplayın; haritası, fotoğrafları ve notlarıyla PDF ya da resim olarak paylaşın.")) }
        }
        .navigationTitle("Geziler")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Yeni Gezi", systemImage: "plus") {
                let today = LogStore.dayName(Date())
                editing = Journey(name: "", from: today, to: today)
            }
        }
        .sheet(item: $editing) { JourneySheet(journey: $0) }
    }
}

/// Gezinin kartı: günlerinin izi.
private struct JourneyCard: View {
    let journey: Journey
    @State private var art: MapArt?

    var body: some View {
        ArtCard(color: .sunset, title: journey.name, subtitle: journey.dates, trailing: { CardArrow() }) {
            if let art { Drawn { RouteDrawing(art: art, progress: $0) } } else { Color.clear.frame(height: 130) }
        }
        .task(id: "\(journey.from)|\(journey.to)|\(History.shared.lines.count)|\(Archive.shared.edition)") {
            let lines = History.shared.lines, records = Archive.shared.byDay, from = journey.from, to = journey.to
            art = await Task.detached {
                var out: [[Double]] = [], seen = Set<String>()
                for d in Set(lines.keys).union(records.keys).filter({ $0 >= from && $0 <= to }).sorted() {
                    if let l = lines[d], !l.isEmpty { out += l } else { for r in records[d] ?? [] where seen.insert(r.id).inserted { out += r.lines } }
                }
                return MapArt.route(out, size: CGSize(width: 361, height: 130))
            }.value
        }
    }
}

extension Journey {
    var dates: String {
        guard let a = LogStore.date(from), let b = LogStore.date(to) else { return "" }
        let s = b.formatted(.dateTime.day().month(.wide).year())
        return from == to ? s : a.formatted(.dateTime.day().month(.wide)) + " – " + s
    }
}

private struct JourneySheet: View {
    @State var journey: Journey
    @State private var from = Date()
    @State private var to = Date()
    @Environment(\.dismiss) private var dismiss

    private var exists: Bool { AppData.shared.journeys.contains { $0.id == journey.id } }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Gezinin adı", text: $journey.name)
                DatePicker("İlk gün", selection: $from, in: ...Date(), displayedComponents: .date)
                DatePicker("Son gün", selection: $to, in: from..., displayedComponents: .date)
                if exists {
                    Section { Button("Geziyi Sil", role: .destructive) { AppData.shared.delete(journey); dismiss() } } footer: { Text("Günler ve izler silinmez.") }
                }
            }
            .navigationTitle("Gezi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        journey.from = LogStore.dayName(from)
                        journey.to = LogStore.dayName(max(from, to))
                        AppData.shared.save(journey)
                        dismiss()
                    }
                    .disabled(journey.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                from = LogStore.date(journey.from) ?? Date()
                to = LogStore.date(journey.to) ?? Date()
            }
            .onChange(of: from) { _, f in if to < f { to = f } }
        }
        .presentationDetents([.medium])
    }
}

struct JourneyView: View {
    let id: String
    @State private var content: JourneyContent?
    @State private var editing: Journey?
    @State private var making: String?
    @State private var shared: SharedFile?
    @State private var error: String?

    private struct SharedFile: Identifiable { let id = UUID(); let url: URL }
    private var journey: Journey? { AppData.shared.journeys.first { $0.id == id } }

    var body: some View {
        Group {
            if let c = content { page(c) } else if journey == nil { ContentUnavailableView("Gezi bulunamadı", systemImage: "suitcase") } else { ProgressView("Günler okunuyor…") }
        }
        .navigationTitle(journey?.name ?? "Gezi")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Düzenle", systemImage: "pencil") { editing = journey }
                Menu("Paylaş", systemImage: "square.and.arrow.up") {
                    Button("PDF Günlük", systemImage: "doc.richtext") { make(pdf: true) }
                    Button("Resim", systemImage: "photo") { make(pdf: false) }
                }
                .disabled(content == nil || making != nil)
            }
        }
        .task(id: journey) {
            guard let j = journey else { return }
            content = await JourneyContent.load(j)
        }
        .sheet(item: $editing) { JourneySheet(journey: $0) }
        .sheet(item: $shared) { ShareSheet(items: [$0.url]) }
        .alert("Hazırlanamadı", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {} message: { Text(error ?? "") }
        .overlay(alignment: .bottom) {
            if let m = making { Label { Text(m) } icon: { ProgressView() }.padding().background(.regularMaterial, in: .capsule).padding() }
        }
    }

    private func page(_ c: JourneyContent) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.journey.dates).font(.headline)
                    Text(c.totals + (c.photoCount > 0 ? " · \(c.photoCount) fotoğraf" : "")).font(.subheadline).foregroundStyle(.secondary)
                }
                if DayPhotos.canAsk {
                    Button("Fotoğrafları Ekle") {
                        Task {
                            await DayPhotos.ask()
                            content = await JourneyContent.load(c.journey)
                        }
                    }
                }
            } footer: { Text("Gizli yerlerin çevresi haritada ve paylaşımda gösterilmez.") }
            ForEach(c.days) { d in
                Section(d.title) {
                    let line = Text(d.line).font(.subheadline)
                    if let s = d.day { NavigationLink(value: Route.day(s)) { line } } else { line }
                    if !d.photos.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) { ForEach(d.photos) { p in PhotoThumb(photo: p).frame(width: 90, height: 90).clipShape(.rect(cornerRadius: 10)) } }
                        }
                    }
                    ForEach(d.notes) { n in Label(n.title, systemImage: "note.text").font(.subheadline) }
                }
            }
        }
        .screenList()
        .stage(scene(c))
    }

    private func scene(_ c: JourneyContent) -> MapScene {
        let key = "gezi-\(c.journey.id)-\(c.journey.from)-\(c.journey.to)"
        return MapScene(key: key, lines: [.init(id: key, parts: c.days.flatMap(\.lines), color: .systemBlue)], fitKey: key)
    }

    private func make(pdf: Bool) {
        guard let c = content else { return }
        making = pdf ? "PDF hazırlanıyor…" : "Resim hazırlanıyor…"
        Task {
            do { shared = SharedFile(url: pdf ? try await JourneyExport.pdf(c) : try await JourneyExport.image(c)) } catch { self.error = error.localizedDescription }
            making = nil
        }
    }
}

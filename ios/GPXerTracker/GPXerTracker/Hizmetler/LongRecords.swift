import Foundation
import Observation
import TrackerCore

/// Günler, aylar süren bilgisayar kayıtları: hangi gün hangi ilçede olunduğu ve
/// uçuşların günü yalnızca dosyada yazar. Dosya bir kez okunur, sonucu saklanır.
/// Yalnızca bunu gösteren ekran açılınca, sırayla ve arka planda çalışır.
@MainActor @Observable
final class LongRecords {
    static let shared = LongRecords()

    private(set) var days: [String: RecordDays] = [:]
    /// Okunanlar çoğaldıkça artar.
    private(set) var edition = 0
    private(set) var busy = false
    /// Bu açılışta denenenler: ulaşılamayan dosya her ekranda yeniden beklenmez.
    @ObservationIgnored private var tried = Set<String>()
    @ObservationIgnored private var last = -1

    private init() {}

    func load() {
        let archive = Archive.shared
        guard !busy else { return }
        if last != archive.edition { last = archive.edition; tried = Set(days.keys) }
        let cal = Calendar.current
        let list = archive.records.filter { !tried.contains($0.id) && First.span($0, cal)?.until != nil }.map(\.id)
        guard !list.isEmpty else { return }
        busy = true
        Task {
            for _ in 0..<100 where AppData.shared.districts == nil { try? await Task.sleep(for: .milliseconds(200)) }
            var new: [String: RecordDays] = [:]
            @MainActor func publish() {
                guard !new.isEmpty else { return }
                days.merge(new) { $1 }
                edition += 1
                new = [:]
            }
            // Arkadayken okunmaz: kalanı ekran yeniden açılınca sürer.
            for id in list where archive.active {
                tried.insert(id)
                if let d = await archive.recordDays(id) { new[id] = d }
                if new.count >= 12 { publish() }
            }
            publish()
            busy = false
        }
    }
}

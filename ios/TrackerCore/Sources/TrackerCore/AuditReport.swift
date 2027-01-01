import Foundation

/// Kayıt Karnesi: günlerin denetimleri bir arada. Konum yoktur.
public struct AuditReport: Equatable, Sendable {
    public struct Day: Equatable, Sendable, Identifiable {
        public var day: String
        public var audit: TrackAudit
        public var id: String { day }
    }

    /// Yola çıkılan son günler, yeniden eskiye. Kesin ölçümü olmayan gün (evde geçen) sayılmaz.
    public var days: [Day]

    public init(_ audits: [String: TrackAudit], last: Int = 30) {
        days = audits.filter { $0.value.fixes > 0 || $0.value.faults > 0 }.sorted { $0.key > $1.key }.prefix(last).map { Day(day: $0.key, audit: $0.value) }
    }

    /// Bakılması gereken yeri olan günler.
    public var faulty: [Day] { days.filter { $0.audit.faults > 0 } }
    public var clean: Int { days.count - faulty.count }

    /// Günlerin ortanca uzaklıklarının ortancası (m).
    public var median: Double? {
        let m = days.filter { $0.audit.fixes > 0 }.map(\.audit.median).sorted()
        return m.isEmpty ? nil : m[m.count / 2]
    }

    /// Gönderilebilecek özet: düzgün gün tek satırdır, ötekilerin yerleri saat ve metreyle yazılır.
    /// - Parameter notes: telefonun durumu gibi, başa eklenen satırlar
    public func summary(title: String, notes: [String] = [], timeZone: TimeZone = .current) -> String {
        let head = ["GPXer karnesi · \(title)", "\(days.count) gün · \(clean) düzgün"] + notes
        return (head + days.map { d in
            // İlk satır uygulamanın adıdır; burada gün yeter.
            let rows = d.audit.summary(title: d.day, timeZone: timeZone).components(separatedBy: "\n").dropFirst()
            let more = max(0, rows.count - 21)
            return ([d.day + " · " + (rows.first ?? "")] + rows.dropFirst().prefix(20) + (more > 0 ? ["… \(more) yer daha"] : [])).joined(separator: "\n")
        }).joined(separator: "\n")
    }
}

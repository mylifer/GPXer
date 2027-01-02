import Foundation

/// Kaydın anlaşılır adı: nereden nereye gidildiği. "WayLog-GPX-2025…" gibi dosya
/// adları bir şey anlatmaz. Yalnızca hesap; yer adını uygulama verir.
public enum TripName {
    /// Uçları bundan (m) yakınsa aynı yere dönülmüştür.
    static let near = 300.0
    /// Aynı yere dönülen yolda bundan (m) uzağa gidildiyse orası da yazılır.
    static let away = 1000.0

    /// Başlangıç ve varış; aynı yere dönüldüyse arada en uzak nokta da. Hep aynı
    /// yerdeyse tek ad. Uçlardan birinin adı bilinmiyorsa boş.
    /// - Parameter lines: parça → [enlem, boylam, enlem, boylam…]
    public static func stops(_ lines: some Sequence<[Double]>, name: (Double, Double) -> String?) -> [String] {
        let l = lines.filter { $0.count >= 2 }
        guard let first = l.first, let last = l.last else { return [] }
        let a = (first[0], first[1]), b = (last[last.count - 2], last[last.count - 1])
        guard let from = name(a.0, a.1) else { return [] }
        if meters(a.0, a.1, b.0, b.1) > near {
            guard let to = name(b.0, b.1) else { return [] }
            if to != from { return [from, to] }
        }
        // Karşılaştırmak için düzlem yeter: binlerce noktada trigonometri yapılmaz.
        let k = cos(a.0 * .pi / 180)
        var far = a, most = 0.0
        for x in l {
            for i in stride(from: 0, to: x.count - 1, by: 2) {
                let dy = x[i] - a.0, dx = (x[i + 1] - a.1) * k, d = dx * dx + dy * dy
                if d > most { most = d; far = (x[i], x[i + 1]) }
            }
        }
        guard meters(a.0, a.1, far.0, far.1) > away, let mid = name(far.0, far.1), mid != from else { return [from] }
        return [from, mid, from]
    }

    private static let empty: Set<String> = ["", "track", "activelog", "log", "gpx", "waylog", "waylog-gpx", "waylog gpx", "kayit", "rota", "route", "untitled", "adsiz", "current track", "currenttrack"]

    /// Ad insanın verdiği bir ad mı? Tarih, saat ve sıra numarasından oluşan ad değildir.
    public static func given(_ s: String) -> Bool {
        guard s.count(where: \.isNumber) < 6 else { return false }
        let words = Finder.fold(s).filter { !$0.isNumber }.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return !empty.contains(words)
    }
}

/// Yolda uydu gelmeyince GPS isteğinin ne zaman yenileneceğine karar verir.
///
/// Gerçek günlüklerde kısa bir tünelden ya da uzun uykudan sonra telefon uyduyu
/// dakikalarca (en çok 14) geri bulamadı; istek yenilenince saniyeler içinde
/// geldi. Uygulama eskiden yalnızca bekliyordu.
public struct SignalGuard: Sendable {
    public enum Nudge: String, Sendable {
        /// Güç birkaç saniye düşürülüp geri verilir: GPS yeniden başlar.
        case dip = "kıs-aç"
        /// Bir süre ikinci ve bağımsız bir konum isteği açılır.
        case second = "ikinci istek"
    }

    public struct Return: Equatable, Sendable {
        public let lost: Double, nudges: Int, kind: Nudge, after: Double
    }

    /// Uydu varken kopunca; GPS uykudan yeni açıldıysa ilk aramaya daha çok süre tanınır.
    static let first = 12.0, firstCold = 35.0
    /// Sonraki denemeler: aramaya da zaman kalsın diye giderek seyrekleşir.
    static let pauses = [30.0, 45, 60, 90]

    private var good = -Double.infinity
    private var on: Double?
    private var last: (t: Double, kind: Nudge)?
    private var count = 0
    private var steady: [Double] = []

    public init() {}

    /// Gelen konum. Uydu, yenilemeden sonra döndüyse nasıl döndüğünü bildirir.
    @discardableResult
    public mutating func fix(t: Double, acc: Double, satellite: Bool) -> Return? {
        guard acc > 0, t > good else { return nil }
        if satellite {
            let since = max(good, on ?? t)
            defer { good = t; last = nil; count = 0; steady.removeAll() }
            return last.map { Return(lost: t - since, nudges: count, kind: $0.kind, after: t - $0.t) }
        }
        // Tünelde telefon konumu saniye saniye kendisi sürdürür: bozulmasın.
        steady.removeAll { t - $0 > 6 || $0 > t }
        if acc <= 1000, t - (steady.last ?? 0) >= 0.5 { steady.append(t) }
        if steady.count >= 5, last == nil { good = t }
        return nil
    }

    /// - Parameters:
    ///   - awake: GPS'ten tam güç isteniyor
    ///   - moving: gidiliyor (dururken, evde aranmaz)
    public mutating func check(t: Double, awake: Bool, moving: Bool) -> Nudge? {
        guard awake else { on = nil; last = nil; count = 0; return nil }
        let start = on ?? t
        on = start
        guard moving else { return nil }
        if let l = last {
            guard t - l.t >= Self.pauses[min(count, Self.pauses.count) - 1] else { return nil }
        } else {
            guard t - max(good, start) >= (good >= start ? Self.first : Self.firstCold) else { return nil }
        }
        let kind: Nudge = count % 2 == 0 ? .dip : .second
        count += 1
        last = (t, kind)
        return kind
    }
}

import Foundation

/// Ayarlar. Değerler saha kayıtlarıyla ayarlanacak; hepsi tek yerde.
public struct EngineConfig: Sendable {
    /// Bundan belirsiz ölçüm ize giremez (m); uçuşta daha gevşek.
    public var maxAcc = 65.0
    public var maxAccFlight = 250.0
    /// Bundan belirsizi, kopan yolu bulmaya da yaramaz (m).
    public var maxAccHint = 350.0
    /// Durma: bu süre boyunca aynı yerde kalınırsa (algılayıcı da
    /// "hareketsiz" diyorsa kısa olanı yeter).
    public var restWindow = 40.0
    public var restWindowStill = 15.0
    /// Son bu kadar saniye kesinleşmez: durulduğu anlaşılınca geriye dönük silinir.
    public var pendingWindow = 90.0
    /// Duruştan ne kadar sonra GPS uykuya geçer.
    public var sleepAfter = 180.0
    public var sleepAfterVehicle = 300.0
    /// Kayıt başlayınca ilk yerin belirlenmesi.
    public var settleTime = 240.0
    public var maxSpeedAcc = 2.5
    /// "Araçta" bildirimi sürerken yola çıkış bu kadar beklenir.
    public var driveWait = 900.0
    /// Araç yavaşlayınca ya da durunca "yolda" bu kadar daha sayılır.
    public var driveHold = 300.0
    /// Uyanınca hareketin doğrulanması için tanınan süre.
    public var probeTime = 75.0
    /// Bu kadar sinyalsizlikten sonra duraklama sayılır (araçta sayılmaz).
    public var lostToRest = 180.0
    /// Sinyalsizken GPS bu düzende yoklanır.
    public var lostFull = 300.0
    /// Araçta giderken kopunca bu kadar hiç uyunmaz: uykuda uydu geri gelse de görülmez.
    public var lostFullDriving = 1800.0
    public var lostCycle = 300.0
    public var lostProbe = 60.0

    public init() {}
}

/// Ham olaylardan iz üretir ve GPS'in hangi güçte çalışacağını söyler.
///
/// Durakta titreme olmaması için iki durum vardır:
/// - `rest`: tek bir çıpa noktası. Ölçümler çıpayı iyileştirir ama ize nokta
///   yazmaz. İzde yalnızca varış ve ayrılış anı bulunur, ikisi de çıpada.
/// - `moving`: noktalar önce bekletilir; durulduğu anlaşılırsa o yerdekiler
///   silinip çıpaya bağlanır.
/// Duruştan çıkmak için uzaklaşmak yetmez, *ilerlemek* gerekir: titreme
/// sıçrar ama ilerlemez.
///
/// Belirlenimlidir: aynı olaylar aynı izi verir.
public struct Engine: Sendable {
    public private(set) var segments: [Segment] = []
    public private(set) var isResting = true
    /// Durulan yer (biliniyorsa).
    public private(set) var anchor: (lat: Double, lon: Double, acc: Double)?
    public private(set) var restSince: Double?
    public private(set) var inFlight = false
    public private(set) var motion: MotionKind = .unknown
    public private(set) var lastFix: Fix?
    /// Yolda, araçta: konumdan en üst güç istenir. Algılayıcı araca bindiğini
    /// iki dakika geç söyleyebildiği için hızdan da anlaşılır; ışıkta ve
    /// trafikte beklerken düşmez. Yalnızca GPS'in gücünü belirler, izi değil.
    public private(set) var isDriving = false
    private var fastFixes = 0
    private var lastDrive = -Double.infinity

    let cfg: EngineConfig
    private var now = 0.0
    private var lastSeenT = -Double.infinity
    private var relaunched = false

    // rest
    private var anchorWeight = 0.0
    private var lastInsideT: Double?
    private var away: [Fix] = []
    private var awakeUntil = 0.0
    private var walkWakes = 0
    private var nextWalkWake = 0.0
    private var motionSince: Double?
    private var motionChanged = -Double.infinity
    private var movedSinceRest = false
    /// Çıpa, gerçekten durulduğu için değil kayıt yeni başladığı için var.
    private var firstAnchor = false
    private var nextCoarseWake = -Double.infinity
    private var early: [Fix] = []

    /// Algılayıcının gördüğü hareketle en çok alınabilecek yol (m, birikir) ve
    /// son kez içerideyken değeri.
    private var reach = 0.0
    private var reachInside = 0.0
    /// Algılayıcı çalışıyor mu (izin yoksa hiç haber gelmez).
    private var senses = false
    /// Süren kısa çıkış: kayma olduğu anlaşılırsa öncesine dönülür.
    private var outing: Outing?

    private struct Outing: Sendable {
        let segments: [Segment], out: Compressor, startSegment: Bool, pendingGap: GapReason?
        let anchor: (lat: Double, lon: Double, acc: Double), weight: Double, since: Double, first: Bool
        let walkWakes: Int, nextWalkWake: Double
        let left: Double, reach: Double
        var path = 0.0
        var last: (lat: Double, lon: Double)
        /// Uydunun kesin hız bildirdiği ölçümler: gerçekten gidiliyordur.
        var sure = 0, seen = 0
        /// Uzakta duruluyor sanılırken eski yerden gelmeye başlayan ölçümler.
        var home: (since: Double, count: Int)?
    }

    // moving
    private var pending: [Fix] = []
    /// Kesinleşen son ölçümler (yumuşatmanın geriye bakışı).
    private var passed: [Fix] = []
    private var odd: [Fix] = []
    private var fastCount = 0
    /// Tünelde gelen tahminler; çıkışta gerçek yere oturtulup ize katılır.
    private var tunnel: [Fix] = []
    private var tunnelOdd: [Fix] = []
    private var pendingGap: GapReason?
    private var startSegment = true
    /// Son kaba konumlar (bkz. `Segment.hints`).
    private var vague: [Fix] = []
    private var out = Compressor()
    private var elevation = ElevationFilter()
    private var sense = FlightSense()

    public init(config: EngineConfig = EngineConfig()) { cfg = config }

    // MARK: Girdi

    public mutating func handle(_ e: RawEvent) {
        if case .heart = e { return }
        if now > 0, e.t > now { reach += Self.pace(motion) * min(e.t - now, 60) }
        now = max(now, e.t)
        switch e {
        case .fix(let f): fix(f)
        case .motion(let t, let kind, let since): setMotion(kind, since: since, t: t)
        case .baro(let t, let rel, let hPa): elevation.baro(t: t, rel: rel); sense.baro(t: t, hPa: hPa)
        case .heart: return
        case .regionExit(let t): wake(until: t + 120)
        case .tick(let t, _):
            // Yürüyüş sürüyorsa (yavaş çıkış) uyuyan GPS yeniden yoklanır.
            if isResting, motion == .walking { walkWake(t) }
            // Araca binildi ama daha yola çıkılmadı: başı kaçmasın diye beklenir.
            if isResting, motion == .automotive, t - motionChanged < cfg.driveWait { wake(until: t + 90) }
        case .note(let t, _, let launch):
            guard launch else { break }
            if lastFix != nil { relaunched = true }
            // Kapalıyken yer değişmiş olabilir.
            wake(until: t + cfg.probeTime)
        }
        if !isResting { checkLost() }
        noteDriving(e)
    }

    private mutating func noteDriving(_ e: RawEvent) {
        let afoot = motion == .walking || motion == .running || motion == .cycling
        // Kapalı yerde hız gelmez: inip yüründüğünü yalnızca algılayıcı söyler.
        if afoot, now - motionChanged >= 20, fastFixes == 0 { isDriving = false }
        if case .fix(let f) = e, let v = f.speed, (f.speedAcc ?? 99) <= cfg.maxSpeedAcc {
            fastFixes = v >= (afoot ? 8 : 4.5) ? fastFixes + 1 : 0
            if afoot, v < 3 { isDriving = false }
        }
        if motion == .automotive || fastFixes >= 3 { isDriving = true; lastDrive = now }
        if isAirborne || now - lastDrive > cfg.driveHold { isDriving = false }
    }

    /// Uçakta: uydu hızından ya da (uydu görülmüyorsa) kabin basıncından.
    public var isAirborne: Bool { inFlight || sense.flying }
    /// Bilinen son yer; inince ilk kesin konum gelene dek kabadır.
    public var place: (lat: Double, lon: Double)? {
        if let l = sense.landing { return (l.lat, l.lon) }
        return isResting ? anchor.map { ($0.lat, $0.lon) } : lastFix.map { ($0.lat, $0.lon) }
    }

    /// Şu anki duruşun ya da uçuşun başı.
    public var since: Double? { sense.landing?.t ?? sense.takeoff ?? restSince }

    /// GPS'in şu anki istenen gücü.
    public var mode: GpsMode { mode(at: now) }

    public func mode(at t: Double) -> GpsMode {
        if isResting { return t < awakeUntil || anchor == nil ? .probe : .sleep }
        // Hareket türü değişince (metrodan çıkıp yürümek) yeniden tam güçle bakılır.
        // Tünelde uyunmaz: çıkışta konum hemen gelsin.
        let since = max(tunnel.last?.t ?? lastFix?.t ?? t, motionChanged)
        let full = lastDrive > (tunnel.last?.t ?? lastFix?.t ?? t) - 60 ? cfg.lostFullDriving : cfg.lostFull
        if t - since > full {
            let phase = (t - since - full).truncatingRemainder(dividingBy: cfg.lostCycle)
            return phase < cfg.lostProbe ? .probe : .sleep
        }
        if inFlight { return .flight }
        return motion == .automotive || (lastFix?.speed ?? 0) > 7 ? .vehicle : .foot
    }

    /// Bütün iz: kesinleşenler ve henüz bekleyenler (ekran ve dosya için).
    public func snapshot() -> [Segment] {
        var e = self
        if !e.tunnel.isEmpty { e.joinTunnel(to: nil) }
        // Uçakta ya da yeni inmiş: duruş kalkışta biter, iz inilen yere (kabaca) varır.
        let away = sense.flying || sense.landing != nil
        if e.isResting { e.closeRest(at: max(away ? sense.left ?? now : now, restSince ?? now)) } else { e.flush(upTo: .infinity) }
        if let l = sense.landing {
            e.breakSegment(.flight)
            e.emit(TrackPoint(t: l.t, lat: l.lat, lon: l.lon, ele: nil, acc: l.acc, motion: .stationary, role: .arrive))
        }
        e.finish()
        return e.segments
    }

    /// Belirtilen andan önce biten parçalar bellekten düşer (ham günlükte durur).
    public mutating func forget(before t: Double) {
        segments.removeAll { ($0.points.last?.t ?? 0) < t }
        // Süzgeçte bekleyen son nokta da düşer: yeni parçaya karışmasın.
        if segments.isEmpty { startSegment = true; _ = out.finish() }
    }

    // MARK: Hareket algılayıcısı

    private mutating func setMotion(_ kind: MotionKind, since: Double, t: Double) {
        let was = motion
        // Algılayıcı geç haber verir: arada yürünen süre de sayılır.
        if kind != .unknown { senses = true }
        reach += max(0, Self.pace(kind) - Self.pace(was)) * min(max(0, t - max(since, motionChanged)), 60)
        motion = kind
        if was != kind { motionChanged = t }
        guard kind.isMoving else { if kind == .stationary { motionSince = nil }; return }
        if !was.isMoving || motionSince == nil { motionSince = since }
        guard isResting else { return }
        movedSinceRest = true
        if kind == .walking { walkWake(t) } else { wake(until: t + cfg.probeTime) }
    }

    /// Bu hareketle saniyede en çok alınabilecek yol (m).
    private static func pace(_ k: MotionKind) -> Double {
        switch k {
        case .walking: 1.7
        case .running: 5
        case .cycling: 12
        case .automotive: 40
        case .stationary, .unknown: 0
        }
    }

    /// Evin içinde her yürüyüşte GPS açılmasın: sonuçsuz kaldıkça seyrekleşir.
    private mutating func walkWake(_ t: Double) {
        guard t >= nextWalkWake else { return }
        let pause = [60.0, 120, 240, 480, 900][min(walkWakes, 4)]
        walkWakes += 1
        wake(until: t + cfg.probeTime)
        nextWalkWake = t + cfg.probeTime + pause
    }

    private mutating func wake(until t: Double) {
        guard isResting else { return }
        awakeUntil = max(awakeUntil, t)
    }

    // MARK: Konum

    private mutating func fix(_ raw: Fix) {
        var f = raw
        f.motion = motion
        // Uydu hızı oturmadan bildirilen değer gerçeğin beşte biri olabiliyor;
        // güvenilmez hız hiç yokmuş sayılır.
        if let va = f.speedAcc, va > cfg.maxSpeedAcc { f.speed = nil; f.speedAcc = nil }
        // Sistem uyanınca eski (önbellekteki) konumu yeniden verebilir.
        guard f.t > lastSeenT, f.acc > 0, abs(f.lat) <= 90, abs(f.lon) <= 180 else { return }
        sense.fix(f, from: isResting ? anchor.map { ($0.lat, $0.lon) } : lastFix.map { ($0.lat, $0.lon) })
        if isResting {
            // Uykuda gelen konum ağdandır, yer yer kayar: ize ve çıpaya
            // karışmaz, yalnızca GPS'i uyandırabilir.
            if anchor != nil, mode(at: f.t) == .sleep { return asleep(f) }
            coarseWake(f)
        }
        if !isResting, inTunnel(f, measured: raw.speed != nil) { lastSeenT = f.t; return }
        guard f.acc <= (inFlight ? cfg.maxAccFlight : cfg.maxAcc) else {
            if f.acc <= cfg.maxAccHint, f.t > vague.last?.t ?? 0 {
                vague.append(f)
                if vague.count > 200 { vague.removeFirst(100) }
            }
            return
        }
        lastSeenT = f.t
        elevation.gps(f, inFlight: inFlight)
        if isResting { restFix(f) } else { movingFix(f) }
    }

    /// Uykuda gelen kaba konum ize girmez, ama kesin olarak uzaktaysa GPS'i
    /// uyandırır. Baz istasyonu yanılabildiği için sonuçsuz kalınca ara verilir.
    private mutating func coarseWake(_ f: Fix) {
        guard f.acc > cfg.maxAcc, let a = anchor, f.t >= nextCoarseWake else { return }
        guard meters(a.lat, a.lon, f.lat, f.lon) > f.acc + 300 else { return }
        wake(until: f.t + 120)
        nextCoarseWake = f.t + 900
    }

    private mutating func asleep(_ f: Fix) {
        lastSeenT = f.t
        // Uydu hızı varsa gerçekten gidiliyordur; bakmak için beklenmez.
        if (f.speed ?? 0) >= 2, (f.speedAcc ?? 99) <= 1.5 { return wake(until: f.t + 60) }
        if f.acc > cfg.maxAcc { return coarseWake(f) }
        checkHome(f)
        guard let a = anchor else { return }
        let d = meters(a.lat, a.lon, f.lat, f.lon)
        guard d > max(150, 4 * f.acc) else {
            // Hâlâ burada: ayrılış anı bundan önce olamaz.
            if d <= max(25, f.acc) { lastInsideT = f.t; reachInside = reach }
            return
        }
        guard f.t >= nextCoarseWake else { return }
        wake(until: f.t + 120)
        nextCoarseWake = f.t + 900
    }

    // MARK: Duruş

    private mutating func restFix(_ f: Fix) {
        settleFirstAnchor(f)
        checkHome(f)
        guard let a = anchor else {
            anchor = (f.lat, f.lon, f.acc)
            anchorWeight = weight(f)
            restSince = f.t
            lastInsideT = f.t
            firstAnchor = true
            early = [f]
            lastFix = f
            awakeUntil = max(awakeUntil, f.t + cfg.settleTime)
            return
        }
        let d = meters(a.lat, a.lon, f.lat, f.lon)
        // Algılayıcı "hareketsiz" diyorsa daha çok kanıt istenir; veto değildir
        // (vapurda, trende telefon da hareketsiz sanılır).
        let still = motion == .stationary
        let radius = still ? max(60, 3 * f.acc) : max(25, 2 * f.acc)
        let fast = (f.speed ?? 0) >= 2 && (f.speedAcc ?? 99) <= 1.5
        guard d > radius || fast else {
            away.removeAll()
            lastInsideT = f.t
            reachInside = reach
            // Çıpa, içerideki ölçümlerin doğruluk ağırlıklı ortalamasıdır.
            if d <= max(20, f.acc) {
                let w = weight(f)
                anchorWeight += w
                let k = w / anchorWeight
                anchor = (a.lat + (f.lat - a.lat) * k, a.lon + (f.lon - a.lon) * k, min(a.acc, f.acc))
            }
            lastFix = f
            return
        }
        // Uykunun iki yanındaki kısa sıçramalar "uzun süredir orada" sayılmasın.
        if let l = away.last, f.t - l.t > 20 { away.removeAll() }
        away.append(f)
        // Bakılırken uyunmasın; ama sıçrama kümesi GPS'i sonsuza dek açık
        // tutmasın. Yer değiştirme şüphesinde kanıt toplayacak kadar beklenir.
        // Hızsız (ağdan gelen) konumun kayması uykuyu ertelemez.
        if away.count == 1, f.speed != nil || f.acc <= 10 { awakeUntil = max(awakeUntil, f.t + (d > 150 && movedSinceRest ? 140 : 30)) }
        if away.count > 600 { away.removeFirst(300) }
        if isDeparture(still: still) {
            depart()
        } else if isRelocation(from: a) {
            relocate()
        }
    }

    /// Kayıt bir sıçrama anında başlamış olabilir: ilk çıpa, ilk
    /// dakikalardaki ölçümlerin en kalabalık kümesidir.
    private mutating func settleFirstAnchor(_ f: Fix) {
        guard firstAnchor, let r = restSince, f.t - r <= cfg.settleTime else { return }
        early.append(f)
        guard early.count % 10 == 0 else { return }
        var best: [Fix] = []
        for x in early {
            let near = early.filter { meters($0, x) <= 30 }
            if near.count > best.count { best = near }
        }
        anchor = center(best)
        anchorWeight = best.reduce(0) { $0 + weight($1) }
    }

    private func weight(_ f: Fix) -> Double { 1 / pow(max(f.acc, 5), 2) }

    /// Uzaktaki son ölçümler gerçekten ilerliyor mu?
    private func isDeparture(still: Bool) -> Bool {
        // Son 60 saniyeye bakılır: başta sıçrama olduysa sonraki gerçek hareketi gizlemesin.
        guard let last = away.last else { return false }
        let w = away.filter { last.t - $0.t <= 60 }
        guard w.count >= 3, last.t - w[0].t >= (still ? 12 : 6) else { return false }
        let accs = w.map(\.acc).sorted()
        let acc = accs[accs.count / 2]
        // Saniyelik titreme yolu şişirmesin diye altıda birlik ortalamalara
        // bakılır (yavaş yürüyüşte adım, gürültüden küçüktür).
        let bin = max(1, (last.t - w[0].t) / 6)
        var steps: [(lat: Double, lon: Double, acc: Double)] = []
        var i = 0
        while i < w.count {
            var j = i
            while j < w.count, w[j].t < w[i].t + bin { j += 1 }
            steps.append(center(Array(w[i..<max(j, i + 1)])))
            i = max(j, i + 1)
        }
        guard steps.count >= 3 else { return false }
        let hops = zip(steps, steps.dropFirst()).map { meters($0.lat, $0.lon, $1.lat, $1.lon) }
        let net = meters(steps[0].lat, steps[0].lon, steps.last!.lat, steps.last!.lon)
        // Konum ne kadar belirsizse o kadar çok yol istenir (bina içi).
        guard net >= max(12, (still ? 3 : 2) * acc), net >= 0.7 * hops.reduce(0, +) else { return false }
        // Sıçrama ilerleme sayılmaz: yolun çoğu tek adımda olamaz.
        guard hops.max()! <= 0.6 * net else { return false }
        // Uydu hızı varsa o da hareketi doğrulamalı.
        let speeds = w.compactMap(\.speed).sorted()
        // Hızı olmayan konum ağdan gelir ve ilerler gibi kayabilir: ya çok
        // kesin olmalı ya da kaymayla açıklanamayacak kadar uzağa gitmeli.
        guard speeds.count * 2 >= w.count || speeds.count >= 5 else { return acc <= 10 || net >= max(150, 6 * acc) }
        let v = speeds[speeds.count / 2]
        // … ve alınan yol o hızla alınabilecek kadar olmalı (sıçrama daha uzağa atar).
        return v >= (still ? 1.2 : 0.4) && net <= 1.6 * v * (last.t - w[0].t) + acc
    }

    /// Uyurken yer değiştirilmiş ve yeni yerde duruluyor (ör. metrodan çıkış).
    private func isRelocation(from a: (lat: Double, lon: Double, acc: Double)) -> Bool {
        guard let first = away.first, let last = away.last, away.count >= 5, last.t - first.t >= 120 else { return false }
        let w = away.filter { last.t - $0.t <= 120 }
        let c = center(w)
        guard w.allSatisfy({ $0.acc <= 25 && meters($0.lat, $0.lon, c.lat, c.lon) <= 40 }) else { return false }
        let d = meters(a.lat, a.lon, c.lat, c.lon)
        return d > 1000 || (d > 150 && movedSinceRest)
    }

    private mutating func depart() {
        let last = away.last!
        var move = away.filter { last.t - $0.t <= 60 }
        // Baştaki sıçrama kalıntısı atılır.
        while move.count > 3, meters(move[0], move[1]) > 25 + 3 * max(move[0].speed ?? 3, move[1].speed ?? 3) * (move[1].t - move[0].t) {
            move.removeFirst()
        }
        let first = move[0]
        // Ayrılış anı: algılayıcının bildirdiği başlangıç, yoksa içerideki son ölçüm.
        let a = anchor!
        let far = meters(a.lat, a.lon, first.lat, first.lon)
        var t = min(lastInsideT ?? first.t, first.t)
        // İnişten sonraki hareket bildirimi kalkış değildir: o kadar kısa sürede
        // buraya gelinemezdi.
        if let s = motionSince, s > (restSince ?? 0), s < first.t, first.t - s < 900, far < 500 || far / (first.t - s) < 70 { t = max(t, s) }
        // Kayıt zaten yürürken başlamışsa başta duruş yoktur.
        if firstAnchor, let s = motionSince, let r = restSince, s <= r, first.t - r < 300 { t = r }
        if far > FlightSense.away / 2, let l = sense.takeoff, l < first.t { t = max(l, restSince ?? l) }
        t = leaving(t, first, far)
        let gap = gapReason(from: (a.lat, a.lon, t), to: first)
        if let o = outing, first.t - o.left > Self.outingTime { outing = nil }
        if outing == nil, far < Self.outingReach {
            outing = Outing(segments: segments, out: out, startSegment: startSegment, pendingGap: pendingGap, anchor: a, weight: anchorWeight,
                            since: restSince ?? t, first: firstAnchor, walkWakes: walkWakes, nextWalkWake: nextWalkWake,
                            left: t, reach: reachInside, last: (a.lat, a.lon))
        }
        closeRest(at: min(t, first.t - 0.001))
        startMoving()
        if far > 500 { breakSegment(gap) }
        land(at: first, gap)
        for f in move { movingFix(f) }
    }

    /// Çıkış anı, alınan yola uymalı. Telefon kapalıyken geçen saatler yolda geçmiş
    /// sayılmaz; 40 metre de bir anda alınmaz (yürüyüş araç sanılıyordu).
    private func leaving(_ t: Double, _ first: Fix, _ far: Double) -> Double {
        guard far <= 500 else { return t }
        let since = restSince ?? t
        if first.t - t > 900 { return max(t, first.t - max(60, far / 0.5)) }
        guard motion == .walking || motion == .running else { return t }
        return max(min(t, first.t - min(60, far / max(first.speed ?? 0, 1.5))), min(t, since))
    }

    private mutating func relocate() {
        let last = away.last!
        let w = away.filter { last.t - $0.t <= 120 }
        outing = nil
        let a = anchor!, c = center(w)
        var leave = min(motionSince.map { max($0, restSince ?? 0) } ?? lastInsideT ?? w[0].t, w[0].t - 0.001)
        if meters(a.lat, a.lon, c.lat, c.lon) > FlightSense.away / 2, let l = sense.takeoff, l < w[0].t { leave = max(l, restSince ?? l) }
        let reason = gapReason(from: (a.lat, a.lon, leave), to: w[0])
        closeRest(at: leave)
        if meters(a.lat, a.lon, c.lat, c.lon) > 500 { breakSegment(reason) }
        let down = reason == .flight ? sense.landing.map { min($0.t, w[0].t) } : nil
        beginRest(at: down ?? w[0].t, center: c, weight: w.reduce(0) { $0 + weight($1) })
        sense = FlightSense()
        lastFix = last
        lastInsideT = last.t
    }

    private mutating func beginRest(at t: Double, center c: (lat: Double, lon: Double, acc: Double), weight: Double) {
        isResting = true
        anchor = c
        anchorWeight = weight
        restSince = t
        lastInsideT = t
        away.removeAll()
        pending.removeAll()
        odd.removeAll()
        fastCount = 0
        inFlight = false
        walkWakes = 0
        nextWalkWake = 0
        movedSinceRest = false
        firstAnchor = false
        early.removeAll()
        awakeUntil = max(max(now, t), t + (motion == .automotive ? cfg.sleepAfterVehicle : cfg.sleepAfter))
    }

    /// Bundan uzağa gidildiyse ya da bu kadar sürdüyse kayma değildir.
    private static let outingReach = 300.0, outingTime = 1800.0

    private mutating func follow(_ f: Fix) {
        guard var o = outing else { return }
        guard !inFlight, f.t - o.left <= Self.outingTime, meters(o.anchor.lat, o.anchor.lon, f.lat, f.lon) <= Self.outingReach else { return outing = nil }
        // Titreme yolu şişirmesin.
        let d = meters(o.last.lat, o.last.lon, f.lat, f.lon)
        if d >= max(10, f.acc) { o.path += d; o.last = (f.lat, f.lon) }
        o.seen += 1
        if f.acc <= 8, let v = f.speed, v >= 0.8, (f.speedAcc ?? 99) <= 0.5 { o.sure += 1 }
        outing = o
    }

    /// Bina içinde konum yüz metre kayıp geri gelebilir; hızı da bildirildiği
    /// için yürüyüş gibi görünür. Aynı yere dönülmüşse ve algılayıcı o yolu
    /// alacak kadar hareket görmemişse hiç çıkılmamıştır: duruş sürer.
    private mutating func undoFalseOuting() {
        guard let o = outing, let c = anchor, meters(o.anchor.lat, o.anchor.lon, c.lat, c.lon) <= 60 else { return }
        outing = nil
        if isFalse(o, path: o.path) { undo(o) }
    }

    private func isFalse(_ o: Outing, path: Double) -> Bool { senses && path > reach - o.reach + 30 && o.sure * 3 < o.seen }

    /// Kayan konum uzakta oturup sonra kendiliğinden eve dönebilir: ölçümler
    /// iki dakika boyunca eski yerden geliyorsa uzaktaki duruş da yanlıştır.
    private mutating func checkHome(_ f: Fix) {
        guard var o = outing, let c = anchor else { return }
        guard f.t - o.left <= Self.outingTime else { return outing = nil }
        let far = meters(o.anchor.lat, o.anchor.lon, c.lat, c.lon), d = meters(o.anchor.lat, o.anchor.lon, f.lat, f.lon)
        if far > 60, d <= 50, d < far / 2 {
            o.home = (o.home?.since ?? f.t, (o.home?.count ?? 0) + 1)
        } else { o.home = nil }
        outing = o
        guard let h = o.home, h.count >= 5, f.t - h.since >= 120 else { return }
        outing = nil
        guard isFalse(o, path: o.path + far) else { return }
        undo(o)
        away.removeAll()
        lastInsideT = f.t
    }

    private mutating func undo(_ o: Outing) {
        segments = o.segments; out = o.out; startSegment = o.startSegment; pendingGap = o.pendingGap
        anchor = o.anchor; anchorWeight = o.weight; restSince = o.since; firstAnchor = o.first
        // Aynı kayma GPS'i açık tutmasın.
        walkWakes = o.walkWakes; nextWalkWake = max(o.nextWalkWake, now + 60)
        awakeUntil = min(awakeUntil, now + 60)
        reachInside = reach
    }

    /// Duruşun izdeki karşılığı: çıpada varış ve ayrılış noktası.
    private mutating func closeRest(at t: Double) {
        guard let a = anchor, let since = restSince else { return }
        let ele = elevation.value(at: since)
        emit(TrackPoint(t: since, lat: a.lat, lon: a.lon, ele: ele, acc: a.acc, motion: .stationary, role: .arrive))
        if t > since + 1 {
            emit(TrackPoint(t: t, lat: a.lat, lon: a.lon, ele: ele, acc: a.acc, motion: .stationary, role: .depart))
        }
    }

    // MARK: Hareket

    private mutating func startMoving() {
        isResting = false
        away.removeAll()
        passed.removeAll()
        anchor = nil
        restSince = nil
        pending.removeAll()
        odd.removeAll()
    }

    private mutating func movingFix(_ f: Fix) {
        if let last = pending.last ?? lastFix, !pending.isEmpty {
            let dt = f.t - last.t
            guard dt > 0 else { return }
            if !plausible(last, f) {
                // Tek tük sıçrama atılır; üst üste tutarlıysa gerçekten oradayız.
                if let o = odd.last, !plausible(o, f) { odd.removeAll() }
                odd.append(f)
                guard odd.count >= 4 else { return }
                let back = odd
                odd.removeAll()
                let reason = gapReason(from: (last.lat, last.lon, last.t), to: back[0])
                flush(upTo: .infinity)
                pending.removeAll()
                breakSegment(reason)
                land(at: back[0], reason)
                for x in back { accept(x) }
                return
            }
            odd.removeAll()
            let d = meters(last, f)
            if relaunched || dt > 60 {
                if d > 100 {
                    let reason = gapReason(from: (last.lat, last.lon, last.t), to: f)
                    flush(upTo: .infinity)
                    pending.removeAll()
                    breakSegment(reason)
                    land(at: f, reason)
                }
                relaunched = false
            }
        }
        accept(f)
    }

    private mutating func accept(_ f: Fix) {
        lastFix = f
        follow(f)
        pending.append(f)
        detectFlight(f)
        if !inFlight, let start = restStart() {
            enterRest(from: start)
        } else {
            flush(upTo: f.t - cfg.pendingWindow)
        }
    }

    // MARK: Tünel

    /// Araçtayken uydu kesilince telefon konumu sensörleriyle saniye saniye
    /// sürdürür: hız bildirmez, belirsizliği hep büyür. Bunlar biriktirilir;
    /// tünel değilse hepsi sırasıyla sıradan konum olarak işlenir.
    private mutating func inTunnel(_ f: Fix, measured: Bool) -> Bool {
        guard !inFlight else { return false }
        if measured {
            guard let z = tunnel.last else { return false }
            guard isTunnel else { leaveTunnel(); return false }
            // Çıkıştaki ilk uydu konumu daha oturmamıştır.
            if f.acc > cfg.maxAcc || f.acc > 25 && f.t - z.t <= 10 { return true }
            joinTunnel(to: f)
            return false
        }
        guard let l = tunnel.last ?? pending.last ?? lastFix else { return false }
        let dt = f.t - l.t
        if !tunnel.isEmpty || motion == .automotive || (l.speed ?? 0) > 7, dt <= 5, f.acc >= l.acc - 1, meters(l, f) <= 45 * dt + 5 {
            tunnel.append(f)
            tunnelOdd.removeAll()
            // Yerinde sayıyorsa park etmiştir, tünelde değil.
            if f.t - tunnel[0].t >= 30, let b = tunnel.last(where: { f.t - $0.t >= 30 }), meters(b, f) < 60 { leaveTunnel() }
            return true
        }
        guard !tunnel.isEmpty else { return false }
        tunnelOdd.append(f)
        if !isTunnel || tunnelOdd.count >= 4 { leaveTunnel() }
        return true
    }

    /// Yeterince uzun ve düzgün ilerliyor mu? Ağ konumları yer yer sıçrar.
    private var isTunnel: Bool {
        guard let a = tunnel.first, let z = tunnel.last, z.t - a.t >= 20 else { return false }
        let long = length(tunnel), rough = length(stride(from: 0, to: tunnel.count, by: 5).map { tunnel[$0] } + [z])
        return rough >= 200 && long <= rough * 1.1
    }

    private func length(_ a: [Fix]) -> Double { zip(a, a.dropFirst()).reduce(0) { $0 + meters($1.0, $1.1) } }

    /// Tünel değilmiş, ya da çıkışı bulunamadı: biriken konumlar normal yoldan geçer.
    private mutating func leaveTunnel() {
        let b = tunnel + tunnelOdd
        tunnel = []
        tunnelOdd = []
        for f in b where f.acc <= cfg.maxAcc {
            elevation.gps(f, inFlight: inFlight)
            if isResting { restFix(f) } else { movingFix(f) }
        }
    }

    /// Tahmin tünelin biçimini tutturur ama hızı bilmez: çıkışın gerisinde ya da
    /// ilerisinde kalır. İlerideyse kesilir, gerideyse çıkışa bağlanır; geçen
    /// süre yola eşit dağıtılır. Uyuşmazsa çizilmez, boşluk kalır.
    /// `exit` yoksa (henüz içerideyken ekrana çizilir) olduğu gibi alınır.
    private mutating func joinTunnel(to exit: Fix?) {
        guard isTunnel, let a = pending.last ?? lastFix else { return leaveTunnel() }
        var b = tunnel
        if let e = exit {
            guard let way = Self.way(b, from: a, to: e) else { return leaveTunnel() }
            b = way
        }
        tunnel = []
        tunnelOdd = []
        for var f in b {
            f.guessed = true
            lastFix = f
            follow(f)
            pending.append(f)
        }
    }

    private static func way(_ b: [Fix], from a: Fix, to e: Fix) -> [Fix]? {
        guard let z = b.last, let q = b.last(where: { z.t - $0.t >= 5 }), e.t - z.t <= 90 else { return nil }
        var b = b
        let near = b.indices.min { meters(b[$0], e) < meters(b[$1], e) }!
        if near < b.count - 1, meters(b[near], e) <= 100 {
            b.removeSubrange(near...)
        } else {
            let c = cos(z.lat * .pi / 180), d = meters(z, e)
            let turn = atan2((e.lon - z.lon) * c, e.lat - z.lat) - atan2((z.lon - q.lon) * c, z.lat - q.lat)
            guard d <= 100 || abs(remainder(turn, 2 * .pi)) <= .pi / 4 else { return nil }
            // Çıkışa dek kalan parça da nokta nokta doldurulur.
            let n = Int(d / 50)
            for i in 0..<n {
                let k = Double(i + 1) / Double(n + 1)
                var f = z
                f.lat += (e.lat - z.lat) * k
                f.lon += (e.lon - z.lon) * k
                b.append(f)
            }
        }
        var done = [0.0], last = a
        for f in b + [e] { done.append(done.last! + meters(last, f)); last = f }
        let time = e.t - a.t, all = done.last!
        guard time > 0, all > 0, all / time <= 45 else { return nil }
        for i in b.indices { b[i].t = a.t + time * done[i + 1] / all }
        return zip(b, done.dropFirst()).filter { $0.1 > 0 }.map(\.0)
    }

    /// Bu hızla oradan buraya gelinebilir mi?
    private func plausible(_ a: Fix, _ b: Fix) -> Bool {
        let dt = max(b.t - a.t, 0.5)
        let known = max(a.speed ?? -1, b.speed ?? -1)
        var v = known >= 0 ? known * 1.5 + 5 : 70
        // Uzun boşlukta aradaki hız bilinmez: uçak hızına kadar olabilir.
        if dt > 20 { v = 340 }
        return meters(a, b) <= a.acc + b.acc + v * dt
    }

    private func gapReason(from: (lat: Double, lon: Double, t: Double), to f: Fix) -> GapReason {
        let d = meters(from.lat, from.lon, f.lat, f.lon)
        // Masaüstündeki uçuş ölçütüyle aynı: 20 km üstü, 300 km/sa üstü.
        if d > 20_000, d / max(f.t - from.t, 1) > 300 / 3.6 { return .flight }
        // Kapıda uzun beklenen kısa uçuşta ortalama hız düşük kalır.
        if d > FlightSense.away / 2, sense.takeoff != nil { return .flight }
        return relaunched ? .app : .signal
    }

    /// Uçaktan sonraki ilk kesin konum: inişten beri buradadır (uçağın içi, terminal).
    private mutating func land(at f: Fix, _ gap: GapReason) {
        defer { sense = FlightSense() }
        guard gap == .flight, let l = sense.landing, f.t - l.t > 60, meters(l, f) <= l.acc + 10_000 else { return }
        for (t, role) in [(l.t, TrackPoint.Role.arrive), (f.t - 0.001, .depart)] {
            emit(TrackPoint(t: t, lat: f.lat, lon: f.lon, ele: f.alt, acc: f.acc, motion: .stationary, role: role))
        }
    }

    private mutating func breakSegment(_ r: GapReason) {
        pendingGap = r
        startSegment = true
        passed.removeAll()
        relaunched = false
    }

    private mutating func detectFlight(_ f: Fix) {
        guard let v = f.speed else { return }
        let fast = v >= 97 || (v >= 70 && (f.alt ?? 0) >= 3000)
        if inFlight {
            fastCount = v < 60 ? fastCount - 1 : 5
            if fastCount <= 0 { inFlight = false }
        } else {
            fastCount = fast ? fastCount + 1 : 0
            if fastCount >= 5 { inFlight = true }
        }
    }

    /// Durulmuşsa duruşun başladığı noktanın `pending` içindeki yeri.
    private func restStart() -> Int? {
        guard let last = pending.last else { return nil }
        let still = motion == .stationary
        let span = still ? cfg.restWindowStill : cfg.restWindow
        guard last.t - pending[0].t >= span else { return nil }
        var i = pending.count - 1
        while i > 0, last.t - pending[i].t < span { i -= 1 }
        let w = Array(pending[i...])
        guard w.count >= 4, !w.contains(where: \.guessed) else { return nil }
        let speeds = w.compactMap(\.speed).sorted()
        if let v = speeds.isEmpty ? nil : speeds[speeds.count / 2], v > (still ? 0.8 : 0.45) { return nil }
        let accs = w.map(\.acc).sorted()
        let acc = accs[accs.count / 2]
        let c = center(w)
        let radius = max(12, 1.2 * acc)
        guard w.allSatisfy({ meters($0.lat, $0.lon, c.lat, c.lon) <= radius + ($0.acc - acc > 0 ? $0.acc : 0) }) else { return nil }
        // Yavaş ama düzenli ilerleme (dik patika) duruş değildir.
        let third = max(1, w.count / 3)
        let head = center(Array(w.prefix(third))), tail = center(Array(w.suffix(third)))
        let net = meters(head.lat, head.lon, tail.lat, tail.lon)
        guard net < (still ? max(12, acc) : max(6, 0.5 * acc)) else { return nil }
        // Duruş pencereden önce başlamış olabilir: aynı yerdekiler de içeri alınır.
        while i > 0, meters(pending[i - 1].lat, pending[i - 1].lon, c.lat, c.lon) <= radius { i -= 1 }
        return i
    }

    private mutating func enterRest(from i: Int) {
        let w = Array(pending[i...])
        let before = Array(pending[..<i])
        pending = before
        flush(upTo: .infinity)
        // Varış noktası: ağırlıklı orta; ilk ölçüm hâlâ yaklaşırken alınmış olabilir.
        beginRest(at: w[0].t, center: center(w), weight: w.reduce(0) { $0 + weight($1) })
        lastInsideT = w.last!.t
        reachInside = reach
        undoFalseOuting()
    }

    /// Hareket halindeyken sinyal kesildi: bir binaya girilmiş olabilir.
    private mutating func checkLost() {
        guard var last = tunnel.last ?? pending.last ?? lastFix, !inFlight else { return }
        let silence = now - max(last.t, motionChanged)
        let limit = motion == .automotive || motion == .cycling ? Double.infinity
            : motion == .unknown ? cfg.lostToRest * 3 : cfg.lostToRest
        guard silence > limit else { return }
        if !tunnel.isEmpty {
            leaveTunnel()
            guard !isResting, let l = pending.last ?? lastFix else { return }
            last = l
        }
        flush(upTo: .infinity)
        beginRest(at: last.t, center: (last.lat, last.lon, last.acc), weight: weight(last))
        awakeUntil = motion.isMoving ? now + cfg.probeTime : now
        movedSinceRest = motion.isMoving
        reachInside = reach
        undoFalseOuting()
    }

    // MARK: Çıktı

    private mutating func flush(upTo t: Double) {
        var n = 0
        let around = passed + pending
        while n < pending.count, pending[n].t <= t {
            let i = passed.count + n
            n += 1
            if isStray(i, in: around) { continue }
            let f = smoothed(i, in: around)
            emit(TrackPoint(t: f.t, lat: f.lat, lon: f.lon, ele: elevation.value(at: f.t) ?? f.alt, acc: f.acc, motion: f.motion, role: .move))
        }
        passed = Array(around[..<(passed.count + n)].suffix(60))
        pending.removeFirst(n)
    }

    /// Kaba konum (Wi-Fi, baz, yüksek binalar): hemen öncesinde ve sonrasında
    /// ondan çok daha kesin ölçüm varsa çizgi onlardan geçer, bu atılır.
    private func isStray(_ i: Int, in a: [Fix]) -> Bool {
        let f = a[i]
        guard f.acc > 20, !inFlight, !f.guessed else { return false }
        // Belirsizliği yüksek yazılsa da düzgün ilerleyen ölçüm atılmaz: köşe onunla döner.
        if f.acc <= 35, f.speed != nil, jitter(i, in: a) < 2 { return false }
        guard let c = a[(i + 1)...].first(where: { $0.acc <= f.acc / 2 }) else { return false }
        // Sinyal yeni geri geldi: çizgi ilk kesin ölçümle başlar, yanlış kuyruk kalmaz.
        if startSegment, pendingGap != nil, c.t - f.t <= 40 { return true }
        guard let b = a[..<i].last(where: { $0.acc <= f.acc / 2 }) else { return false }
        // Arası uzunsa yol dönmüş olabilir: kaba da olsa kalır.
        return c.t - b.t <= 12 || c.t - b.t <= 60 && meters(b, c) <= 60
    }

    /// O sıradaki hız (m/sn); kaba konum bildirmez, komşularınkine bakılır.
    private func speed(_ i: Int, in a: [Fix]) -> Double {
        if let v = a[i].speed { return v }
        let near = a[max(0, i - 15)...min(a.count - 1, i + 15)].compactMap(\.speed).sorted()
        if !near.isEmpty { return near[near.count / 2] }
        return switch a[i].motion {
        case .automotive: 14
        case .cycling: 5
        default: 2
        }
    }

    /// Ölçümlerin saniyeden saniyeye titremesi (m): noktanın, iki komşusunun
    /// ortasına uzaklığı; çevredekilerin ortancası. Viraj bunu büyütmez, zikzak büyütür.
    private func jitter(_ i: Int, in a: [Fix]) -> Double {
        var d: [Double] = []
        for k in max(1, i - 4)...max(1, i + 4) where k < a.count - 1 && a[k + 1].t - a[k - 1].t <= 6 {
            let m = center([a[k - 1], a[k + 1]])
            d.append(meters(a[k].lat, a[k].lon, m.lat, m.lon))
        }
        d.sort()
        return d.count < 3 ? .infinity : d[d.count / 2]
    }

    /// Yavaş harekette saniyelik titreme adımdan büyüktür ve yolu uzatır.
    /// Nokta, iki yanındaki en çok ~4 m'lik yolun ortalamasına çekilir;
    /// hızlandıkça pencere kapanır, araçta ham nokta kalır. Konum kaba ve
    /// titrekse pencere belirsizliği kadar genişler, kesin ölçümler ağır basar;
    /// kaba yazılıp düzgün ilerliyorsa genişlemez, yoksa köşeler kesilir.
    private func smoothed(_ i: Int, in a: [Fix]) -> Fix {
        var f = a[i]
        // Tahmin zaten düzgündür.
        if f.guessed { return f }
        if let d = drifted(i, in: a) { return d }
        let v = speed(i, in: a), shake = f.acc > 15 && !inFlight ? jitter(i, in: a) : 0, rough = shake < 1.5 ? 0 : min(f.acc, 4 * shake)
        // Uçlarda pencere simetrik daralır: baş ve son nokta yerinde kalır.
        let h = min((4 + rough) / max(v, 0.5), 20, f.t - a[0].t, a[a.count - 1].t - f.t)
        guard h >= 1 else { return f }
        var lo = i, hi = i
        while lo > 0, f.t - a[lo - 1].t <= h { lo -= 1 }
        while hi < a.count - 1, a[hi + 1].t - f.t <= h { hi += 1 }
        let k = min(i - lo, hi - i)
        guard k > 0 else { return f }
        let c = center(Array(a[(i - k)...(i + k)]))
        f.lat = c.lat; f.lon = c.lon
        return f
    }

    /// Araçta uydu kaybolurken ve dönerken konum bir saniyede onlarca metre
    /// sıçrar, arada yalnızca seyrek ağ konumu gelir; hepsi birleştirilince
    /// çizgi çengelli olur. Sıçramanın çevresindeki kaba ölçüm, önündeki ve
    /// arkasındakilerin zamana göre gidişine oturtulur. Kesin ölçümler ağır
    /// basar, kendileri yerinden oynamaz.
    private func drifted(_ i: Int, in a: [Fix]) -> Fix? {
        var f = a[i]
        guard f.acc > 15, !inFlight, f.motion == .automotive || speed(i, in: a) >= 3 else { return nil }
        // Ölçüm sıksa dar bakılır ki dönüş düzlenmesin.
        let from = max(0, i - 3), to = min(a.count - 1, i + 3)
        let span = min(max(8, 4 * (a[to].t - a[from].t) / Double(max(1, to - from))), 20)
        var lo = i, hi = i
        while lo > 0, f.t - a[lo - 1].t <= span { lo -= 1 }
        while hi < a.count - 1, a[hi + 1].t - f.t <= span { hi += 1 }
        // Uçta tek yandan bakılmaz: kuyruk uydurulmasın.
        guard hi > i, lo < i, hi - lo >= 4, (lo..<hi).contains(where: { leaps(a[$0], a[$0 + 1]) }) else { return nil }
        // Ağırlıklı doğru: konum = p + q · (t - f.t); sıfırdaki değeri aranır.
        let k = cos(f.lat * .pi / 180)
        var s = 0.0, st = 0.0, stt = 0.0, sx = 0.0, sy = 0.0, stx = 0.0, sty = 0.0
        for g in a[lo...hi] {
            let dt = g.t - f.t, u = 1 - pow(abs(dt) / (span + 1), 3), w = weight(g) * u * u * u
            let x = (g.lon - f.lon) * k, y = g.lat - f.lat
            s += w; st += w * dt; stt += w * dt * dt; sx += w * x; sy += w * y; stx += w * dt * x; sty += w * dt * y
        }
        let q = s * stt - st * st
        guard q > 1e-9 * s * stt else { return nil }
        f.lat += (stt * sy - st * sty) / q
        f.lon += (stt * sx - st * stx) / q / k
        return f
    }

    /// Biri kaba iki ardışık ölçümün arası, bildirilen hızla alınamayacak kadar açık;
    /// ya da uydu yok, konum ağdan geliyor.
    private func leaps(_ a: Fix, _ b: Fix) -> Bool {
        guard max(a.acc, b.acc) > 20 else { return false }
        guard let v = [a.speed, b.speed].compactMap({ $0 }).max() else { return b.t - a.t > 3 }
        return meters(a, b) > (v * 1.5 + 3) * max(b.t - a.t, 1) + 5
    }

    /// Çizgi ölçümlerden en çok bu kadar sapabilir (m). Araçta 3 iken ara
    /// sokaklarda köşeler iki üç noktayla kesiliyordu.
    private static let detail = 0.7

    private mutating func emit(_ p: TrackPoint) {
        if startSegment {
            finish()
            var s = Segment(gap: segments.isEmpty ? nil : pendingGap, points: [])
            if let l = segments.last?.points.last?.t, pendingGap != .flight {
                let h = vague.filter { $0.t > l && $0.t < p.t }
                if !h.isEmpty { s.hints = h.map { TrackPoint(t: $0.t, lat: $0.lat, lon: $0.lon, ele: nil, acc: $0.acc, motion: $0.motion, role: .move) } }
            }
            vague.removeAll { $0.t < p.t }
            segments.append(s)
            pendingGap = nil
            startSegment = false
        }
        let done = out.push(p, tolerance: inFlight ? 100 : Self.detail, maxGap: inFlight ? 30 : 10)
        segments[segments.count - 1].points += done
    }

    private mutating func finish() {
        guard !segments.isEmpty else { return }
        segments[segments.count - 1].points += out.finish()
    }

    private func center(_ w: [Fix]) -> (lat: Double, lon: Double, acc: Double) {
        var s = 0.0, la = 0.0, lo = 0.0
        // ±180°'de ortalama bozulmasın diye ilk noktaya göre farkla.
        let o = w[0]
        for f in w {
            let k = weight(f)
            var dLon = f.lon - o.lon
            if dLon > 180 { dLon -= 360 } else if dLon < -180 { dLon += 360 }
            s += k; la += k * (f.lat - o.lat); lo += k * dLon
        }
        var lon = o.lon + lo / s
        if lon > 180 { lon -= 360 } else if lon < -180 { lon += 360 }
        return (o.lat + la / s, lon, w.map(\.acc).min()!)
    }
}

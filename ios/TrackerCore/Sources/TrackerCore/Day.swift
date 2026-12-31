import Foundation

public enum TravelMode: String, Codable, CaseIterable, Sendable {
    case foot, run, bike, vehicle, train, ferry, flight
}

/// Kullanıcının düzelttiği ulaşım türü.
public struct ModeFix: Codable, Equatable, Sendable {
    public var from: Double
    public var to: Double
    public var mode: TravelMode
    /// Düzeltilen yolculuğun yolu (öğrenmek için); eski düzeltmelerde yok.
    public var route: LearnedRoute?
    /// Kullanıcı değil, öğrenilen yol belirledi.
    public var learned: Bool?
    public init(from: Double, to: Double, mode: TravelMode, route: LearnedRoute? = nil, learned: Bool? = nil) {
        self.from = from; self.to = to; self.mode = mode; self.route = route; self.learned = learned
    }
}

/// Gün akışının bir satırı.
public struct DayItem: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case stay
        case trip(TravelMode)
        /// Kayıt yok: sinyal ya da uygulama.
        case gap(GapReason)
    }

    public var kind: Kind
    public var from: Double
    public var to: Double
    public var start: (lat: Double, lon: Double)
    public var end: (lat: Double, lon: Double)
    public var distance: Double
    /// Uçuşta kalkış ve iniş (bulunabildiyse).
    public var airports: [Airport] = []

    /// Sıfır süreli duruş kendinden sonraki satırla aynı anda başlar.
    public var id: String { to > from ? "\(from)" : "\(from)-\(kind)" }
    public var duration: Double { to - from }

    public static func == (a: DayItem, b: DayItem) -> Bool {
        a.kind == b.kind && a.from == b.from && a.to == b.to && a.start == b.start && a.end == b.end && a.distance == b.distance && a.airports == b.airports
    }
}

/// İzden okunur gün akışı: duruş → yolculuk → duruş.
public enum DayFlow {
    /// Bundan kısa duruş (ışık, yolcu indirme) yolculuğun parçasıdır.
    static let minStay = 300.0
    /// Bundan hızlı giden uçuyordur (m/s).
    static let flightSpeed = 70.0

    public static func items(_ segments: [Segment], fixes: [ModeFix] = [], learned: [ModeFix] = [], airports: Airports? = nil) -> [DayItem] {
        var raw = legs(segments)
        // Konumun sıçraması ya da geç başlayan çizgi birkaç yüz metrelik "uçuş" yazdırmasın.
        for i in raw.indices where raw[i].kind == .trip(.flight) && raw[i].distance < 5000 { raw[i].kind = .trip(.vehicle) }
        merge(&raw)
        // Duruş yerine birkaç saniyelik sıçrama tür belirlemesin; kısa duruş türünü ondan alıyordu.
        smooth(&raw, under: 10, short: 0)
        absorbShortStays(&raw)
        smooth(&raw)
        for i in raw.indices {
            guard case .trip = raw[i].kind else { continue }
            let x = raw[i]
            if let f = fixes.last(where: { min($0.to, x.to) - max($0.from, x.from) > 0.5 * x.duration }) { raw[i].kind = .trip(f.mode); continue }
            if x.kind == .trip(.flight) || learned.isEmpty { continue }
            let own = LearnedRoute(segments, from: x.from, to: x.to)
            if let own, let f = learned.last(where: { $0.route?.matches(own) == true }) { raw[i].kind = .trip(f.mode) }
        }
        merge(&raw)
        for i in raw.indices where raw[i].kind == .trip(.flight) {
            let a = airports?.nearest(lat: raw[i].start.lat, lon: raw[i].start.lon), b = airports?.nearest(lat: raw[i].end.lat, lon: raw[i].end.lon)
            if let a, let b, a != b { raw[i].airports = [a, b] }
        }
        return raw
    }

    /// Öğrenilen yollara uyan, elle düzeltilmemiş yolculukların türleri.
    public static func learn(_ segments: [Segment], fixes: [ModeFix], learned: [ModeFix]) -> [ModeFix] {
        guard !learned.isEmpty else { return [] }
        return items(segments, fixes: fixes).compactMap { x in
            guard case .trip(let m) = x.kind, m != .flight, !fixes.contains(where: { min($0.to, x.to) - max($0.from, x.from) > 0.5 * x.duration }),
                  let own = LearnedRoute(segments, from: x.from, to: x.to), let f = learned.last(where: { $0.route?.matches(own) == true }), f.mode != m else { return nil }
            return ModeFix(from: x.from, to: x.to, mode: f.mode, learned: true)
        }
    }

    private static func legs(_ segments: [Segment]) -> [DayItem] {
        var out: [DayItem] = []
        var prev: TrackPoint?
        for s in segments {
            for (i, p) in s.points.enumerated() {
                defer { prev = p }
                guard let a = prev else {
                    if p.role == .depart || s.points.count == 1 { out.append(item(.stay, p, p, 0)) }
                    continue
                }
                let d = meters(a.lat, a.lon, p.lat, p.lon), dt = p.t - a.t
                let kind: DayItem.Kind
                if i == 0 {
                    if s.gap == .flight || (dt > 0 && d > 20_000 && d / dt > flightSpeed * 0.7) { kind = .trip(.flight) }
                    else if s.gap == .removed { kind = d < 300 && a.role != .move ? .stay : .gap(.removed) }
                    else if d < 300 { kind = .stay }
                    else { kind = .gap(s.gap ?? .signal) }
                } else if a.role == .arrive && p.role == .depart { kind = .stay }
                else { kind = .trip(mode(p.motion, speed: dt > 0 ? d / dt : 0)) }
                push(&out, item(kind, a, p, kind == .stay ? 0 : d))
            }
            if s.points.count == 1, prev?.role == .arrive, out.isEmpty { out.append(item(.stay, prev!, prev!, 0)) }
        }
        return out
    }

    private static func mode(_ m: MotionKind, speed: Double) -> TravelMode {
        if speed > flightSpeed { return .flight }
        switch m {
        // Algılayıcı bir süre eskisini söyleyebilir; hız yalanlarsa hıza bakılır.
        case .walking: return speed > 4 ? .vehicle : .foot
        case .running: return speed > 7 ? .vehicle : .run
        case .cycling: return speed > 16 ? .vehicle : .bike
        case .automotive: return .vehicle
        case .stationary, .unknown: return speed > 3 ? .vehicle : .foot
        }
    }

    private static func item(_ k: DayItem.Kind, _ a: TrackPoint, _ b: TrackPoint, _ d: Double) -> DayItem {
        DayItem(kind: k, from: a.t, to: b.t, start: (a.lat, a.lon), end: (b.lat, b.lon), distance: d)
    }

    private static func push(_ out: inout [DayItem], _ x: DayItem) {
        if let l = out.last, l.kind == x.kind {
            out[out.count - 1].to = x.to
            out[out.count - 1].end = x.end
            out[out.count - 1].distance += x.distance
        } else { out.append(x) }
    }

    private static func merge(_ a: inout [DayItem]) {
        var out: [DayItem] = []
        for x in a { push(&out, x) }
        a = out
    }

    private static func isTrip(_ x: DayItem) -> Bool { if case .trip = x.kind { true } else { false } }

    private static func absorbShortStays(_ a: inout [DayItem]) {
        for i in a.indices.dropFirst().dropLast() where a[i].kind == .stay && a[i].duration < minStay {
            if isTrip(a[i - 1]), isTrip(a[i + 1]) { a[i].kind = a[i - 1].kind }
        }
        merge(&a)
    }

    /// Kısa tür değişimleri (ışıkta yavaşlayan araç) ve yürünemeyecek kadar hızlı
    /// "yürüyüş" (otoparktan ağır ağır çıkan araç) komşusuna katılır.
    private static func smooth(_ a: inout [DayItem], under: Double = 120, short: Double = 100) {
        while let i = a.indices.filter({ i in
            guard isTrip(a[i]), a[i].kind != .trip(.flight) else { return false }
            let near = (i > 0 && isTrip(a[i - 1])) || (i + 1 < a.count && isTrip(a[i + 1]))
            return near && (a[i].duration < under || (a[i].kind == .trip(.foot) && short > 0 && (a[i].distance < short || a[i].distance > 2.1 * a[i].duration)))
        }).min(by: { a[$0].duration < a[$1].duration }) {
            let l = i > 0 && isTrip(a[i - 1]) ? a[i - 1] : nil, r = i + 1 < a.count && isTrip(a[i + 1]) ? a[i + 1] : nil
            a[i].kind = (l?.duration ?? -1) >= (r?.duration ?? -1) ? l!.kind : r!.kind
            merge(&a)
        }
    }
}

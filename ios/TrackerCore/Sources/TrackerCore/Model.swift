import Foundation

/// Telefonun hareket algılayıcısının (CoreMotion) söylediği tür.
public enum MotionKind: String, Codable, Sendable {
    case stationary, walking, running, cycling, automotive, unknown

    var isMoving: Bool { self != .stationary && self != .unknown }
}

/// Tek konum ölçümü. Zamanlar Unix saniyesidir.
public struct Fix: Equatable, Sendable {
    public var t: Double
    public var lat: Double
    public var lon: Double
    /// Yatay doğruluk (m).
    public var acc: Double
    public var alt: Double?
    public var altAcc: Double?
    /// Uydudan ölçülen hız (m/s) ve doğruluğu; bilinmiyorsa nil.
    public var speed: Double?
    public var speedAcc: Double?
    /// Ölçüm anındaki hareket türü (motor doldurur).
    var motion: MotionKind = .unknown
    /// Uydusuz yerde telefonun sensörleriyle tahmin ettiği konum.
    var guessed = false

    public init(t: Double, lat: Double, lon: Double, acc: Double, alt: Double? = nil, altAcc: Double? = nil,
                speed: Double? = nil, speedAcc: Double? = nil) {
        self.t = t; self.lat = lat; self.lon = lon; self.acc = acc
        self.alt = alt; self.altAcc = altAcc; self.speed = speed; self.speedAcc = speedAcc
    }
}

/// Motora giren her şey. Ham günlüğe yazılır; iz bu günlükten yeniden üretilebilir.
public enum RawEvent: Equatable, Sendable {
    case fix(Fix)
    /// `since`: hareketin başladığı an (algılayıcı bunu sonradan bildirir).
    case motion(t: Double, kind: MotionKind, since: Double)
    /// Barometre: göreli yükseklik (m) ve basınç (hPa).
    case baro(t: Double, rel: Double, hPa: Double)
    /// Durulan yerin çevresinden çıkıldı (sistem uyandırdı).
    case regionExit(t: Double)
    /// Dakikalık nabız: uygulamanın yaşadığını ve pili gösterir (0…1).
    case tick(t: Double, battery: Double?)
    /// Uygulama açıldı/kapandı, izin değişti… `launch`: yeni süreç.
    case note(t: Double, text: String, launch: Bool)
    /// Saatten gelen nabız; toplu ve geç gelebilir, izi etkilemez.
    case heart(t: Double, bpm: Double)

    public var t: Double {
        switch self {
        case .fix(let f): f.t
        case .motion(let t, _, _), .baro(let t, _, _), .regionExit(let t), .tick(let t, _), .note(let t, _, _), .heart(let t, _): t
        }
    }
}

/// İzin bir noktası.
public struct TrackPoint: Equatable, Codable, Sendable {
    public enum Role: String, Codable, Sendable { case move, arrive, depart }
    public var t: Double
    public var lat: Double
    public var lon: Double
    public var ele: Double?
    public var acc: Double
    public var motion: MotionKind
    public var role: Role
    public var hr: Double?
    /// Yola oturtuldu ya da kesin ölçümle sağlandı (bkz. `RoadMatcher`): titremez, haritada ince çizilir.
    public var fine: Bool?
    /// Buraya gelen yol ölçülmedi, tahmindir (bkz. `RoadGuess`); haritada soluk çizilir.
    public var guess: Bool?
}

/// Önceki parçayla arada neden kayıt yok.
public enum GapReason: String, Codable, Sendable {
    /// Uydu sinyali yoktu (tünel, metro, bina).
    case signal
    case flight
    /// Uygulama çalışmıyordu.
    case app
    /// Kullanıcı bu parçayı sildi.
    case removed
}

public struct Segment: Equatable, Codable, Sendable {
    public var gap: GapReason?
    public var points: [TrackPoint]
    /// Öncesindeki boşlukta gelen, ize giremeyecek kadar kaba konumlar: kopan yolun
    /// hangi yoldan gittiğini söyler.
    public var hints: [TrackPoint]? = nil
}

/// Motorun konum donanımından istediği.
public enum GpsMode: String, Sendable {
    /// Duruyor: en düşük güç, yalnızca uygulamayı ayakta tutar.
    case sleep
    /// Hareket başladı mı diye tam güçle bakılıyor.
    case probe
    case foot, vehicle, flight
}

/// İki nokta arası (m); küre.
public func meters(_ aLat: Double, _ aLon: Double, _ bLat: Double, _ bLon: Double) -> Double {
    let r = Double.pi / 180
    let dLat = (bLat - aLat) * r, dLon = (bLon - aLon) * r
    let h = sin(dLat / 2) * sin(dLat / 2) + cos(aLat * r) * cos(bLat * r) * sin(dLon / 2) * sin(dLon / 2)
    return 2 * 6_371_008.8 * asin(min(1, h.squareRoot()))
}

func meters(_ a: Fix, _ b: Fix) -> Double { meters(a.lat, a.lon, b.lat, b.lon) }

import XCTest
@testable import TrackerCore

final class EngineTests: XCTestCase {
    /// `SEEDS=300` ile daha çok senaryo.
    let seeds: ClosedRange<UInt64> = 1...(ProcessInfo.processInfo.environment["SEEDS"].flatMap(UInt64.init) ?? 20)

    /// Asıl şart: evde, bina içinde sekiz saat; GPS sıçrasa da tek nokta.
    func testNoSparksWhileResting() {
        var naive = 0.0, on = 0.0, placed = 0
        for seed in seeds {
            var s = Simulator(seed: seed)
            s.motion(.stationary)
            s.go(8 * 3600, sky: .indoor)
            let pts = s.track.flatMap(\.points)
            XCTAssertEqual(s.track.distance, 0, "tohum \(seed)")
            XCTAssertEqual(pts.count, 2, "tohum \(seed)")
            if s.off(pts[0], 0, 0) < 35 { placed += 1 }
            naive += s.naive; on += s.gpsOn
        }
        let n = Double(seeds.count)
        // Kayıt içeride, sıçramaların ortasında başladı: ilk yer çoğunlukla doğru
        // olmalı. (Dışarıdan gelinen duruşta yer testWalkRestWalk'ta sınanır.)
        XCTAssertGreaterThanOrEqual(Double(placed) / n, 0.85)
        print(String(format: "ÖLÇÜM ev 8 sa: iz 0 m · süzmeyen izleyici %.1f km · GPS açık %.1f dk · ilk yer doğru %%%.0f", naive / n / 1000, on / n / 60, Double(placed) / n * 100))
    }

    /// Hareket algılayıcısı hiç bilgi vermese (izin yok) ve GPS hep açık kalsa da.
    func testNoSparksWithoutMotionSensorAndGpsAlwaysOn() {
        var cfg = EngineConfig()
        cfg.sleepAfter = .infinity
        for seed in seeds {
            var s = Simulator(seed: seed)
            s.engine = Engine(config: cfg)
            s.go(10, sky: .open)
            s.engine.handle(.regionExit(t: s.t + 3 * 3600))
            s.go(3 * 3600, sky: .indoor)
            XCTAssertGreaterThan(s.gpsOn, 3 * 3500)
            XCTAssertEqual(s.track.distance, 0, "tohum \(seed)")
        }
    }

    /// Eski günler bellekten düşerken süzgeçte bekleyen nokta yeni parçaya karışmaz.
    func testForgottenPointStaysForgotten() {
        for seed in seeds {
            var s = Simulator(seed: seed)
            s.motion(.walking); s.go(600, vx: 1.35)
            s.motion(.stationary); s.go(3 * 3600)
            let cut = s.t
            s.engine.forget(before: cut)
            XCTAssertTrue(s.engine.segments.isEmpty, "tohum \(seed)")
            s.motion(.walking); s.go(600, vx: 1.35)
            for p in s.track.flatMap(\.points) where p.role == .move { XCTAssertGreaterThan(p.t, cut, "tohum \(seed)") }
        }
    }

    /// Evin içinde dolaşmak iz bırakmaz ve GPS'i sürekli açtırmaz.
    func testPacingAtHome() {
        for seed in seeds {
            var s = Simulator(seed: seed)
            for i in 0..<40 {
                s.motion(.walking, delay: 4)
                s.go(12, vx: i % 2 == 0 ? 0.8 : -0.8, sky: .indoor)
                s.motion(.stationary)
                s.go(300, sky: .indoor)
            }
            XCTAssertEqual(s.track.distance, 0, "tohum \(seed)")
            XCTAssertLessThan(s.gpsOn / (s.t - 1_700_000_000), 0.35, "tohum \(seed)")
        }
    }

    /// Yürü, 20 dakika otur, yürü: mesafe doğru, arada tek nokta.
    func testWalkRestWalk() {
        var worst = 0.0
        for seed in seeds {
            var s = Simulator(seed: seed)
            s.motion(.walking); s.go(600, vx: 1.35)
            let stopX = s.x
            s.motion(.stationary); s.go(1200)
            s.motion(.walking, delay: 6); s.go(600, vy: 1.35)
            let err = abs(s.track.distance - s.truth) / s.truth
            worst = max(worst, err)
            XCTAssertLessThan(err, 0.05, "tohum \(seed)")
            let stops = s.track.flatMap(\.points).filter { $0.role != .move }
            let mid = stops.filter { s.off($0, stopX, 0) < 25 && $0.t > 1_700_000_300 && $0.t < s.t - 300 }
            XCTAssertEqual(mid.count, 2, "tohum \(seed)")
            // Duruş süresi 20 dakikaya yakın.
            XCTAssertEqual(mid[1].t - mid[0].t, 1200, accuracy: 90, "tohum \(seed)")
        }
        print(String(format: "ÖLÇÜM yürü-otur-yürü: en kötü mesafe hatası %%%.1f", worst * 100))
    }

    /// Yavaş, dik patika duruş sanılmaz.
    func testSlowHike() {
        for seed in seeds {
            var s = Simulator(seed: seed)
            s.motion(.walking); s.go(1800, vx: 0.55, climb: 0.15)
            XCTAssertEqual(s.track.distance, s.truth, accuracy: s.truth * 0.12, "tohum \(seed)")
            let rests = zip(s.track[0].points, s.track[0].points.dropFirst()).filter { $0.role == .arrive && $1.role == .depart && $1.t - $0.t > 60 }
            XCTAssertTrue(rests.isEmpty, "tohum \(seed)")
        }
    }

    /// Şehir içi araç: ışıklarda durup kalkmak mesafeyi ve köşeyi bozmaz.
    func testCarWithTrafficLights() {
        for seed in seeds {
            var s = Simulator(seed: seed)
            s.motion(.automotive)
            for i in 0..<12 {
                if i % 2 == 0 { s.go(60, vx: 12) } else { s.go(60, vy: 12) }
                s.go(50)
            }
            XCTAssertEqual(s.track.count, 1, "tohum \(seed)")
            XCTAssertEqual(s.track.distance, s.truth, accuracy: s.truth * 0.03, "tohum \(seed)")
            // Her köşenin 20 m yakınından geçiliyor.
            for k in 1...6 {
                let cx = Double(k) * 720, cy = Double(k - 1) * 720
                XCTAssertLessThan(s.track[0].points.map { s.off($0, cx, cy) }.min()!, 20, "tohum \(seed) köşe \(k)")
            }
        }
    }

    /// İlk metreler: iz evin önünden, hareketin başladığı anda başlar.
    func testDepartureStartsAtAnchor() {
        for seed in seeds {
            var s = Simulator(seed: seed)
            s.motion(.stationary); s.go(3600, sky: .indoor)
            XCTAssertEqual(s.engine.mode, .sleep, "tohum \(seed)")
            let left = s.t
            s.go(8, vx: 1.3)
            s.motion(.walking, delay: 8); s.go(600, vx: 1.3)
            let dep = s.track.flatMap(\.points).last { $0.role == .depart }!
            XCTAssertEqual(dep.t, left, accuracy: 90, "tohum \(seed)")
            XCTAssertEqual(s.track.count, 1, "tohum \(seed)")
            let first = s.track[0].points.first { $0.t > dep.t }!
            XCTAssertLessThan(s.off(first, 0, 0), 110, "tohum \(seed)")
        }
    }

    /// Vapur: telefon "hareketsiz" sanır, ama gidiyoruz.
    func testFerryWithStationarySensor() {
        for seed in seeds {
            var s = Simulator(seed: seed)
            s.motion(.walking); s.go(120, vx: 1.3)
            s.motion(.stationary); s.go(120)
            s.go(1200, vx: 7)
            XCTAssertEqual(s.track.distance, s.truth, accuracy: s.truth * 0.05, "tohum \(seed)")
        }
    }

    /// Metro: sinyal yok; sahte ara nokta yazılmaz, boşluğun nedeni bellidir.
    func testMetroGap() {
        for seed in seeds {
            var s = Simulator(seed: seed)
            s.motion(.walking); s.go(300, vx: 1.3)
            s.motion(.automotive); s.go(900, vx: 15, sky: .none)
            s.motion(.walking); s.go(300, vx: 1.3)
            XCTAssertEqual(s.track.count, 2, "tohum \(seed)")
            XCTAssertEqual(s.track.last?.gap, .signal, "tohum \(seed)")
            XCTAssertEqual(s.track.distance, 780, accuracy: 80, "tohum \(seed)")
        }
    }

    /// Uçuş: kalkış ve iniş izde, arası uçuş boşluğu.
    func testFlight() {
        for seed in seeds {
            var s = Simulator(seed: seed)
            s.motion(.automotive); s.go(300, vx: 8)
            s.go(40, vx: 40); s.go(120, vx: 110, climb: 10)
            XCTAssertTrue(s.engine.inFlight, "tohum \(seed)")
            s.go(3000, vx: 230, sky: .none)
            s.go(120, vx: 110, climb: -10); s.go(40, vx: 40); s.go(300, vx: 8)
            XCTAssertFalse(s.engine.inFlight, "tohum \(seed)")
            XCTAssertEqual(s.track.count, 2, "tohum \(seed)")
            XCTAssertEqual(s.track.last?.gap, .flight, "tohum \(seed)")
        }
    }

    /// Uygulama yeniden açılırsa günlükten aynı iz üretilir.
    func testReplayIsIdentical() {
        var s = Simulator(seed: 7)
        s.motion(.walking); s.go(400, vx: 1.3)
        s.motion(.stationary); s.go(900, sky: .indoor)
        s.motion(.automotive); s.go(400, vy: 14)
        let text = s.log.map(RawLog.encode).joined(separator: "\n") + "\n{\"k\":\"f\",\"t\":17000"
        let back = RawLog.events(in: text)
        XCTAssertEqual(back.count, s.log.count)
        XCTAssertEqual(RawLog.replay(back).snapshot(), s.track)
    }

    func testDayAverage() {
        var on = 0.0, total = 0.0, err = 0.0
        for seed in seeds {
            var s = Simulator(seed: seed)
            s.motion(.stationary); s.go(8 * 3600, sky: .indoor)
            s.motion(.walking, delay: 5); s.go(480, vx: 1.35)
            s.motion(.automotive, delay: 5); s.go(2400, vx: 11)
            s.motion(.stationary); s.go(9 * 3600, sky: .indoor)
            s.motion(.automotive, delay: 5); s.go(2700, vx: -10)
            s.motion(.stationary); s.go(3 * 3600, sky: .indoor)
            on += s.gpsOn; total += s.t - 1_700_000_000
            err = max(err, abs(s.track.distance - s.truth) / s.truth)
            XCTAssertLessThan(abs(s.track.distance - s.truth) / s.truth, 0.04, "tohum \(seed)")
        }
        print(String(format: "ÖLÇÜM iş günü: hareket %%6,3 · GPS açık %%%.1f · en kötü mesafe hatası %%%.1f", on / total * 100, err * 100))
    }

    func testGpxOutput() {
        var s = Simulator(seed: 3)
        s.motion(.walking); s.go(200, vx: 1.3)
        s.motion(.automotive); s.go(900, vx: 15, sky: .none); s.go(200, vx: 12)
        let g = GPX.write(s.track, name: "Gün & gece")
        XCTAssertTrue(g.contains("<name>Gün &amp; gece</name>"))
        XCTAssertTrue(g.contains("<gpxer:gap>signal</gpxer:gap>"))
        XCTAssertFalse(g.contains("lat=\"nan"))
        if let out = ProcessInfo.processInfo.environment["GPX_OUT"] { try? g.write(toFile: out, atomically: true, encoding: .utf8) }
    }

    /// Metroyla gidilip yeni yerde durulursa çıpa oraya taşınır.
    func testRelocationAfterMetro() {
        for seed in seeds {
            var s = Simulator(seed: seed)
            s.motion(.stationary); s.go(1200)
            s.motion(.automotive); s.go(600, vx: 14, sky: .none)
            s.motion(.stationary); s.go(100, sky: .none)
            s.send(.regionExit(t: s.t)); s.go(1800)
            let pts = s.track.flatMap(\.points)
            XCTAssertLessThan(s.off(pts.last!, 8400, 0), 25, "tohum \(seed)")
            XCTAssertEqual(s.track.count, 2, "tohum \(seed)")
            XCTAssertEqual(s.track.distance, 0, accuracy: 15, "tohum \(seed)")
        }
    }

    /// Uygulama 40 dakika ölü kaldıysa boşluğun nedeni budur, sinyal değil.
    func testAppDeathIsMarked() {
        var s = Simulator(seed: 5)
        s.motion(.automotive); s.go(300, vx: 12)
        s.t += 2400; s.x += 20_000
        s.send(.note(t: s.t, text: "açıldı", launch: true))
        s.motion(.automotive); s.go(300, vx: 12)
        XCTAssertEqual(s.track.map(\.gap), [nil, .app])
        XCTAssertEqual(s.track.distance, 7200, accuracy: 250)
    }

    /// Tek tek bozuk ölçümler (kötü doğruluk, geçmiş zaman, ışınlanma) ize girmez.
    func testBadFixesAreIgnored() {
        var s = Simulator(seed: 2)
        s.motion(.automotive); s.go(200, vx: 12)
        let good = s.engine.lastFix!
        var bad = good
        bad.lat += 0.05; bad.t = s.t + 0.5; s.send(.fix(bad))
        bad.acc = 900; bad.t = s.t + 0.6; s.send(.fix(bad))
        bad.acc = 5; bad.t = good.t - 100; s.send(.fix(bad))
        s.go(200, vx: 12)
        XCTAssertEqual(s.track.count, 1)
        XCTAssertEqual(s.track.distance, s.truth, accuracy: s.truth * 0.03)
    }

    /// Hareket algılayıcı ve çit susarsa kaba (baz istasyonu) konum uyandırır.
    func testCoarseFixWakes() {
        var s = Simulator(seed: 4)
        s.motion(.stationary); s.go(3600)
        XCTAssertEqual(s.engine.mode(at: s.t), .sleep)
        // Evin çevresindeki baz istasyonu oynamaları uyandırmaz.
        s.send(.fix(Fix(t: s.t, lat: 41.008, lon: 29, acc: 1400)))
        XCTAssertEqual(s.engine.mode(at: s.t), .sleep)
        s.send(.fix(Fix(t: s.t + 1, lat: 41.03, lon: 29, acc: 1400)))
        XCTAssertEqual(s.engine.mode(at: s.t + 1), .probe)
        // Sonuçsuz kalırsa hemen yeniden uyandırmaz.
        s.t += 200
        s.send(.fix(Fix(t: s.t, lat: 41.03, lon: 29, acc: 1400)))
        XCTAssertEqual(s.engine.mode(at: s.t), .sleep)
        XCTAssertEqual(s.track.distance, 0)
    }

    /// Dururken kapanıp başka yerde açılan uygulama hemen konumuna bakar.
    func testLaunchWhileRestingProbes() {
        var s = Simulator(seed: 4)
        s.motion(.stationary); s.go(3600)
        s.t += 7200
        s.send(.note(t: s.t, text: "açıldı", launch: true))
        XCTAssertEqual(s.engine.mode(at: s.t), .probe)
    }

    /// Sahadan: garaj çıkışında hız ~1 m/sn bildirildi, gerçekte 5 m/sn idi;
    /// gidiş sıçrama sanılıp ilk tur kaybedildi.
    func testDepartureWithUnreliableSpeed() {
        for seed in seeds {
            var s = Simulator(seed: seed)
            s.motion(.stationary); s.go(3600)
            s.motion(.automotive); s.go(40)
            s.badSpeed = true
            s.go(30, vx: 5); s.go(20, vx: -5); s.go(60, vy: 5)
            s.badSpeed = false
            s.go(120, vy: 10)
            XCTAssertEqual(s.track.distance, s.truth, accuracy: s.truth * 0.06, "tohum \(seed)")
        }
    }

    /// Sahadan: "araçta" bildirimi hareketten iki buçuk dakika önce geldi.
    /// O sırada uyunursa yolun başı kaçar.
    func testAutomotiveKeepsGpsAwakeUntilDeparture() {
        for seed in seeds {
            var s = Simulator(seed: seed)
            s.motion(.stationary); s.go(3600)
            s.motion(.automotive); s.go(300)
            s.go(20, vx: 5)
            let fixes = s.log.filter { if case .fix(let f) = $0 { return f.t > s.t - 20 }; return false }
            XCTAssertGreaterThan(fixes.count, 15, "tohum \(seed)")
            // Motoru çalışan araçta uzun beklemek pili bitirmez.
            var p = Simulator(seed: seed)
            p.motion(.stationary); p.go(3600)
            let before = p.gpsOn
            p.motion(.automotive); p.go(7200)
            XCTAssertLessThan(p.gpsOn - before, 1500, "tohum \(seed)")
            XCTAssertEqual(p.track.distance, 0, "tohum \(seed)")
        }
    }

    /// Sahadan: konum işareti gizliyken uykuda da ağ konumu gelir; evde
    /// dururken iz komşu binalara zikzak çiziyordu.
    func testNetworkFixesWhileResting() {
        for seed in seeds {
            var s = Simulator(seed: seed)
            s.wifi = true
            s.motion(.stationary); s.go(3 * 3600, sky: .indoor)
            // Evin içinde ara sıra yürünür.
            for _ in 0..<6 { s.motion(.walking); s.go(40, sky: .indoor); s.motion(.stationary); s.go(1200, sky: .indoor) }
            XCTAssertEqual(s.track.distance, 0, "tohum \(seed)")
            XCTAssertLessThan(s.gpsOn, 2400, "tohum \(seed)")
        }
    }

    /// Aynı durumda gerçek çıkış kaçmaz; algılayıcı sussa bile.
    func testNetworkFixesStillCatchDeparture() {
        for seed in seeds {
            for told in [true, false] {
                var s = Simulator(seed: seed)
                s.wifi = true
                s.motion(.stationary); s.go(2 * 3600, sky: .indoor)
                if told { s.motion(.walking) }
                s.go(1200, vx: 1.4)
                XCTAssertEqual(s.track.distance, s.truth, accuracy: s.truth * (told ? 0.12 : 0.25), "tohum \(seed) \(told)")
            }
        }
    }

    /// Evdeyken GPS'in konumu yüz metre kayıp geri gelir: haritada çizgi kalmaz.
    func testDriftAtHomeLeavesNoSpike() {
        var caught = 0
        for seed in seeds {
            for (hold, walks) in [(0.0, 40.0), (30, 40), (120, 40), (0, 0)] {
                var s = Simulator(seed: seed)
                s.motion(.stationary); s.go(3600); s.wifi = true
                s.motion(.walking); s.drift(40, vx: 1.3)
                // Evin içinde kısa kısa yürünür ya da oturulur.
                if walks > 0 { s.motion(.stationary) }
                s.drift(45, vx: 1.3, vy: 0.3)
                if s.track.distance > 0 { caught += 1 }
                s.drift(hold, vx: 0)
                if walks == 0 { s.motion(.stationary) }
                s.drift(85, vx: -1.3, vy: -0.16)
                s.motion(.stationary); s.drift(600, vx: 0)
                let pts = s.track.flatMap(\.points)
                XCTAssertEqual(s.track.distance, 0, accuracy: 1, "tohum \(seed) \(hold) \(walks)")
                XCTAssertEqual(pts.count, 2, "tohum \(seed) \(hold) \(walks)")
                XCTAssertTrue(s.engine.isResting)
                // Sonrasında gerçek çıkış yine yakalanır.
                s.motion(.walking); s.go(600, vx: 1.35)
                XCTAssertEqual(s.track.distance, 810, accuracy: 110, "tohum \(seed) \(hold) \(walks)")
            }
        }
        XCTAssertGreaterThan(caught, 0, "deneme hatayı yinelemiyor")
    }

    /// Köşedeki bakkala gidip gelmek kısa da olsa silinmez.
    func testShortErrandIsKept() {
        for seed in seeds {
            for (far, stop, told) in [(110.0, 0.0, true), (110, 120, true), (70, 400, true), (110, 0, false), (110, 120, false)] {
                var s = Simulator(seed: seed)
                if told { s.motion(.stationary) }
                s.go(600)
                let n = far / 1.35
                if told { s.motion(.walking, delay: 3) } else { s.send(.regionExit(t: s.t)) }
                s.go(n, vx: 1.35)
                if stop > 0 { if told { s.motion(.stationary) }; s.go(stop); if told { s.motion(.walking) } }
                s.go(n, vx: -1.35)
                if told { s.motion(.stationary) }
                s.go(600)
                XCTAssertEqual(s.track.distance, 2 * far, accuracy: 0.3 * 2 * far, "tohum \(seed) \(far) \(stop) \(told)")
            }
        }
    }
}

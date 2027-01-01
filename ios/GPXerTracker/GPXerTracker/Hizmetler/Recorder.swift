import CoreLocation
import CoreMotion
import Observation
import TrackerCore
import UIKit

/// Konum ve hareket donanımını motora bağlar. Karar vermez: her olayı ham
/// günlüğe yazar, motora verir ve motorun istediği gücü donanıma uygular.
@MainActor @Observable
final class Recorder: NSObject {
    static let shared = Recorder()

    private(set) var recording = Recorder.wanted
    private(set) var mode = GpsMode.sleep
    private(set) var resting = true
    /// Uçakta (uydu görülmese de).
    private(set) var airborne = false
    private(set) var motion = MotionKind.unknown
    private(set) var lastFix: Fix?
    private(set) var today: [Segment] = []
    /// Bugünün ham ölçümleri. İzlenmez: her saniye değişir, ekran `drawn` ile yenilenir.
    @ObservationIgnored private(set) var rawToday: [Fix] = []
    /// Ekrandaki iz değiştikçe artar.
    private(set) var drawn = 0
    /// Haritada ham ölçümler gösterilsin mi.
    var showsRaw = UserDefaults.standard.bool(forKey: "hamGoster") { didSet { UserDefaults.standard.set(showsRaw, forKey: "hamGoster") } }
    private(set) var warnings: [String] = []
    private(set) var battery: Double?
    /// İzlenen rota (yoksa nil).
    private(set) var guide: Guide?
    private(set) var heart: (t: Double, bpm: Double)?

    @ObservationIgnored private var engine = Engine()
    @ObservationIgnored private var store = LogStore()
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let activity = CMMotionActivityManager()
    @ObservationIgnored private let altimeter = CMAltimeter()
    @ObservationIgnored private var service: CLServiceSession?
    @ObservationIgnored private var background: CLBackgroundActivitySession?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var appliedMode: GpsMode?
    @ObservationIgnored private var appliedHot = false
    /// Navigasyon uygulamalarının istediği en üst GPS gücü mü istendi.
    @ObservationIgnored private var appliedTop = false
    /// Hız taşıyan (uydudan gelen) son ölçüm; kopmanın süresi bundan bilinir.
    @ObservationIgnored private var lastSatellite: (t: Double, moving: Bool)?
    @ObservationIgnored private var fromCar = false
    /// Uydu gelmeyince isteği yeniler (bkz. `renew`).
    @ObservationIgnored private var signal = SignalGuard()
    @ObservationIgnored private var wantedAccuracy = kCLLocationAccuracyBest
    @ObservationIgnored private var helper: SecondRequest?
    @ObservationIgnored private var fence: (lat: Double, lon: Double)?
    @ObservationIgnored private var altimeterOn = false
    /// Uykuda tek basınç ölçümü alınıyor.
    @ObservationIgnored private var sniffing = false
    /// Çevresinde havalimanı olan durak.
    @ObservationIgnored private var gate: (lat: Double, lon: Double, near: Bool)?
    @ObservationIgnored private var lastTick = 0.0
    @ObservationIgnored private var lastBaro = 0.0
    @ObservationIgnored private var lastRefresh = 0.0
    @ObservationIgnored private var sceneActive = false
    @ObservationIgnored private var storageAlerted = false
    @ObservationIgnored private var lastPublish = 0.0
    @ObservationIgnored private var published: String?
    @ObservationIgnored private var lastLive = 0.0
    @ObservationIgnored private var liveStatus: String?
    @ObservationIgnored private var liveTurn = 0
    @ObservationIgnored private var drawTurn = 0
    @ObservationIgnored private var publishTurn = 0
    /// Uykuda alınan son konumun anı.
    @ObservationIgnored private var lastAsleep = 0.0
    @ObservationIgnored private var lastHousekeeping = 0.0
    @ObservationIgnored private var watch = WatchLink()
    @ObservationIgnored private var openedLocked = false

    /// Kayıt açık bırakıldı mı. Telefon yeniden başlayıp hiç açılmadan sistem
    /// uygulamayı uyandırırsa ayarlar okunamaz; korumasız boş dosya okunur.
    private static let marker = LogStore.documents.appending(path: "veri/.kayit-acik")
    private static var wanted: Bool { UserDefaults.standard.bool(forKey: "recording") || FileManager.default.fileExists(atPath: marker.path) }

    override init() {
        super.init()
        manager.delegate = self
        manager.pausesLocationUpdatesAutomatically = false
        manager.activityType = .otherNavigation
        UIDevice.current.isBatteryMonitoringEnabled = true
    }

    // MARK: Yaşam döngüsü

    func appLaunched(byLocation: Bool) {
        // Benzetici denemesi: `-autostart YES` ile düğmeye basmadan başlar.
        if UserDefaults.standard.bool(forKey: "autostart") { recording = true }
        watch.onHeart = { [weak self] in self?.addHeart($0) }
        watch.activate()
        if recording {
            resume(note: byLocation ? "sistem açtı (konum)" : "açıldı")
        } else {
            // Kayıt kapalıyken de bugünün izi görünsün.
            engine = savedEngine()
        }
        updateWarnings()
        NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.heatChanged() }
        }
        openedLocked = !UIApplication.shared.isProtectedDataAvailable
        NotificationCenter.default.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.unlocked() }
        }
    }

    /// Kilitliyken açılan uygulama ayarları ve günlükleri şimdi okuyabilir.
    private func unlocked() {
        if !recording, Self.wanted {
            recording = true
            resume(note: "kilit açıldı")
        } else if openedLocked {
            store.flush()
            engine = savedEngine()
            apply()
        }
        openedLocked = false
    }

    func appWillTerminate() {
        guard recording else { return }
        send(.note(t: now, text: "kapatılıyor", launch: false))
        store.flush()
        LiveTrip.endNow()
        Alerts.closed()
    }

    func sceneChanged(active: Bool) {
        sceneActive = active
        Archive.shared.active = active
        if active {
            unlocked()
            if recording {
                openSessions()
                // Eski sürümden gelen kullanıcıya da sorulur; yanıtlandıysa sessizdir.
                Alerts.ask()
            }
            updateWarnings()
            refresh(force: true)
            AppData.shared.reload()
            AppData.shared.retrySeed()
            housekeeping(force: true)
            sendToday()
            Archive.shared.refreshIfOld(after: 900)
            TrackerShortcuts.refreshNames()
            HealthRoutes.shared.refresh()
            if recording { live(start: true) }
        } else {
            store.flush()
        }
    }

    func start() {
        guard !recording else { return }
        recording = true
        UserDefaults.standard.set(true, forKey: "recording")
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() } else { manager.requestAlwaysAuthorization() }
        Alerts.ask()
        resume(note: "kayıt başladı")
        refresh(force: true)
        live(start: true)
    }

    func stop() {
        guard recording else { return }
        send(.note(t: now, text: "kayıt durduruldu", launch: false))
        store.flush()
        guide = nil
        recording = false
        try? FileManager.default.removeItem(at: Self.marker)
        UserDefaults.standard.set(false, forKey: "recording")
        timer?.invalidate()
        manager.stopUpdatingLocation()
        manager.stopMonitoringSignificantLocationChanges()
        manager.stopMonitoringVisits()
        for r in manager.monitoredRegions { manager.stopMonitoring(for: r) }
        helper?.end(); helper = nil
        signal = SignalGuard()
        activity.stopActivityUpdates()
        setAltimeter(false)
        background?.invalidate(); background = nil
        service?.invalidate(); service = nil
        appliedMode = nil
        fence = nil
        Alerts.stopped()
        LiveTrip.end()
        refresh(force: true)
        publish(force: true)
        sendToday()
    }

    /// Kaydı (yeniden) kurar: motorun durumu ham günlükten geri gelir.
    private func resume(note: String) {
        try? FileManager.default.createDirectory(at: Self.marker.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data().write(to: Self.marker, options: .noFileProtection)
        store.flush()
        engine = savedEngine()
        send(.note(t: now, text: note, launch: true))
        openSessions()
        manager.allowsBackgroundLocationUpdates = true
        manager.startMonitoringSignificantLocationChanges()
        manager.startMonitoringVisits()
        startMotion()
        appliedMode = nil
        apply()
        manager.startUpdatingLocation()
        Alerts.started()
        Alerts.alive(force: true)
        publish(force: true)
    }

    private func savedEngine() -> Engine {
        RawLog.replay(LogStore.events(days: [LogStore.utcDay(now - 86_400), LogStore.utcDay(now)]))
    }

    /// Apple: oturumlar önplanda açılır; süreç yeniden başlarsa hemen yenilenir.
    private func openSessions() {
        if service == nil { service = CLServiceSession(authorization: .always, fullAccuracyPurposeKey: "Track") }
        if hidesMark { background?.invalidate(); background = nil } else if background == nil { background = CLBackgroundActivitySession() }
    }

    static let markKey = "konumIsaretiGizli"

    /// `CLBackgroundActivitySession` Island'ın ortasına iOS'un konum işaretini
    /// koyar; Canlı Etkinlik kenara düşer ve basılı tutunca büyümez. İzin "Her
    /// Zaman" ise oturum gerekmez, ama iOS 16.4'ten beri önemli yer değişikliği
    /// de izleyen uygulama, 1 km'den kaba doğrulukta ya da mesafe süzgeciyle
    /// uyutulabilir: bu durumda uykuda da ikisi kullanılmaz (bkz. `apply`).
    private var hidesMark: Bool {
        (UserDefaults.standard.object(forKey: Self.markKey) == nil || UserDefaults.standard.bool(forKey: Self.markKey)) && manager.authorizationStatus == .authorizedAlways
    }

    /// Ayar ya da izin değişti.
    func markChanged() {
        guard recording else { return }
        openSessions()
        appliedMode = nil
        apply()
    }

    private func startMotion() {
        if CMMotionActivityManager.isActivityAvailable() {
            activity.startActivityUpdates(to: .main) { [weak self] a in
                guard let a else { return }
                MainActor.assumeIsolated { self?.motionChanged(a) }
            }
        }
    }

    /// Saniyede bir haber verir; uykuda durdurulur ki işlemciyi uyandırmasın.
    private func setAltimeter(_ on: Bool) {
        guard on != altimeterOn, CMAltimeter.isRelativeAltitudeAvailable() else { return }
        altimeterOn = on
        if on {
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] d, _ in
                guard let d else { return }
                MainActor.assumeIsolated { self?.pressure(rel: d.relativeAltitude.doubleValue, hPa: d.pressure.doubleValue * 10) }
            }
        } else {
            altimeter.stopRelativeAltitudeUpdates()
        }
    }

    /// Havalimanında ve uçakta uyurken de dakikada bir basınca bakılır: kalkış
    /// ondan anlaşılır. Başka yerde uykuda basınç ölçülmez.
    private func sniff() {
        guard mode == .sleep, !altimeterOn, let p = engine.place else { return }
        if gate == nil || meters(gate!.lat, gate!.lon, p.lat, p.lon) > 500 {
            gate = (p.lat, p.lon, AppData.shared.airports?.nearest(lat: p.lat, lon: p.lon, within: 4000) != nil)
        }
        guard gate?.near == true || engine.isAirborne else { return }
        sniffing = true
        setAltimeter(true)
    }

    private func motionChanged(_ a: CMMotionActivity) {
        guard recording, a.confidence != .low else { return }
        // Işıkta bekleyen arabada hem araç hem hareketsiz bildirilir: araç sayılır.
        let kind: MotionKind = a.automotive ? .automotive : a.cycling ? .cycling : a.running ? .running : a.walking ? .walking
            : a.stationary ? .stationary : .unknown
        guard kind != engine.motion else { return }
        send(.motion(t: now, kind: kind, since: min(a.startDate.timeIntervalSince1970, now)))
    }

    private func pressure(rel: Double, hPa: Double) {
        guard recording, now - lastBaro >= 5, mode != .sleep || sniffing else { return }
        lastBaro = now
        if sniffing { sniffing = false; if mode == .sleep { setAltimeter(false) } }
        send(.baro(t: now, rel: rel, hPa: hPa))
    }

    // MARK: Olaylar

    private var now: Double { Date().timeIntervalSince1970 }

    private func send(_ e: RawEvent) {
        store.append(e)
        engine.handle(e)
        apply()
    }

    /// Telefon ısındı: iOS bu durumda bütün uygulamaları yavaşlatır, biz de yükü azaltırız.
    private var hot: Bool {
        let s = ProcessInfo.processInfo.thermalState
        return s == .serious || s == .critical
    }

    private func heatChanged() {
        let state = UIDevice.current.batteryState
        jot("ısı \(ProcessInfo.processInfo.thermalState.rawValue): \(sceneActive ? "önde" : "arkada"), \(mode.rawValue), \(state == .charging || state == .full ? "şarjda" : "pilde"), \(LoadMeter.shared.now)")
        apply()
    }

    /// Uygulamanın kendi hali hakkında ham günlüğe not (konum içermez).
    func jot(_ text: String) {
        guard recording else { return }
        send(.note(t: now, text: text, launch: false))
    }

    private func tick() {
        guard recording else { return }
        if now - lastTick >= 55 {
            lastTick = now
            let level = Double(UIDevice.current.batteryLevel)
            let b = level >= 0 ? level : nil
            if b != battery { battery = b }
            send(.tick(t: now, battery: battery))
            engine.forget(before: now - 2 * 86_400)
            // Uygulama günlerce açılmasa da bellekte yalnızca bugün durur.
            let day = Calendar.current.startOfDay(for: .now).timeIntervalSince1970
            if let f = rawToday.first, f.t < day { rawToday.removeAll { $0.t < day } }
            Alerts.alive()
            if let l = LoadMeter.shared.sample(active: sceneActive) { send(.note(t: now, text: l, launch: false)) }
            if store.isHealthy { storageAlerted = false } else if !storageAlerted, UIApplication.shared.isProtectedDataAvailable {
                storageAlerted = true
                Alerts.storage()
            }
            housekeeping()
            sniff()
        } else {
            apply()
        }
        sendToday()
        guideTick()
        refresh()
    }

    /// Motorun istediği gücü uygular.
    private func apply() {
        guard recording else { return }
        let engineWants = engine.mode(at: now)
        // Rota izlenirken konum hep bilinmelidir: GPS uyumaz.
        let want = guide != nil && engineWants == .sleep ? .foot : engineWants
        // Araçta uydu her şeyden önce gelir: ısınınca güç düşürülünce uydu yolda
        // kopuyordu. Yalnızca telefon kapanma sınırına gelince düşürülür.
        let hot = engine.isDriving ? ProcessInfo.processInfo.thermalState == .critical : self.hot
        // Araçta navigasyon gücü: `Best` ile uydu yolda kopup ağ konumuna
        // düşüyordu. Pili ve ısıyı artırabilir: yürürken, ısınınca ve düşük
        // güçte istenmez.
        let top = engine.isDriving && want != .sleep && want != .flight && !hot && !ProcessInfo.processInfo.isLowPowerModeEnabled
        if want != appliedMode || hot != appliedHot || top != appliedTop {
            if top != appliedTop { store.append(.note(t: now, text: top ? "gps: en üst güç" : "gps: olağan güç", launch: false)) }
            appliedMode = want
            appliedHot = hot
            appliedTop = top
            let activity: CLActivityType = top ? .automotiveNavigation : .otherNavigation
            if manager.activityType != activity { manager.activityType = activity }
            sniffing = false
            setAltimeter(want != .sleep && !hot)
            switch want {
            case .sleep:
                // Tamamen durdurulmaz: durdurulan konum arka planda yeniden
                // başlatılamayabilir ve uygulama uyutulur.
                let hidden = hidesMark
                wantedAccuracy = hidden ? kCLLocationAccuracyHundredMeters : kCLLocationAccuracyThreeKilometers
                manager.distanceFilter = hidden ? kCLDistanceFilterNone : 200
                store.flush()
            case .flight:
                wantedAccuracy = kCLLocationAccuracyNearestTenMeters
                manager.distanceFilter = kCLDistanceFilterNone
            case .probe, .foot, .vehicle:
                wantedAccuracy = hot ? kCLLocationAccuracyNearestTenMeters : top ? kCLLocationAccuracyBestForNavigation : kCLLocationAccuracyBest
                manager.distanceFilter = kCLDistanceFilterNone
            }
            manager.desiredAccuracy = wantedAccuracy
            schedule(every: want == .sleep ? 60 : 15)
        }
        if let n = signal.check(t: now, awake: want != .sleep && want != .flight && !engine.isAirborne, moving: !engine.isResting || engine.isDriving) { renew(n) }
        updateFence()
        // Aynı değer yeniden yazılmaz: her yazış, uygulama arkadayken de ekranı baştan kurdurur.
        if mode != want { mode = want }
        if airborne != engine.isAirborne { airborne = engine.isAirborne; refresh(force: true) }
        if resting != engine.isResting { resting = engine.isResting; refresh(force: true) }
        if motion != engine.motion { motion = engine.motion }
        publish()
        live()
    }

    /// Uydu yolda gelmiyor: GPS'ten yeniden istenir. Konum hiç durdurulmaz,
    /// yoksa sistem uygulamayı uyutabilir; hangi yolun işe yaradığı günlüğe yazılır.
    private func renew(_ n: SignalGuard.Nudge) {
        store.append(.note(t: now, text: "gps yenilendi: \(n.rawValue), ısı \(ProcessInfo.processInfo.thermalState.rawValue)", launch: false))
        switch n {
        case .dip:
            manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.recording else { return }
                    self.manager.desiredAccuracy = self.wantedAccuracy
                }
            }
        case .second:
            helper?.end()
            let h = SecondRequest { [weak self] in self?.helped($0) }
            helper = h
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in
                MainActor.assumeIsolated {
                    h.end()
                    if self?.helper === h { self?.helper = nil }
                }
            }
        }
    }

    /// İkinci isteğin uydudan bulduğu konum; asıl istek de bulduysa yinelenmez.
    private func helped(_ l: CLLocation) {
        guard recording, l.speed >= 0, l.horizontalAccuracy > 0, l.timestamp.timeIntervalSince1970 > (lastSatellite?.t ?? 0) + 2 else { return }
        locationManager(manager, didUpdateLocations: [l])
    }

    private func schedule(every s: Double) {
        timer?.invalidate()
        let t = Timer(timeInterval: s, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = s / 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Durulan yerin çevresine çit: uygulama uyusa ya da kapansa da çıkışta sistem uyandırır.
    private func updateFence() {
        guard engine.isResting, let a = engine.anchor else { return }
        if let f = fence, meters(f.lat, f.lon, a.lat, a.lon) < 30 { return }
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        fence = (a.lat, a.lon)
        let r = CLCircularRegion(center: .init(latitude: a.lat, longitude: a.lon), radius: 100, identifier: "durak")
        r.notifyOnEntry = false
        r.notifyOnExit = true
        manager.startMonitoring(for: r)
    }

    private func updateWarnings() {
        var w: [String] = []
        switch manager.authorizationStatus {
        case .authorizedAlways: break
        case .notDetermined: break
        case .authorizedWhenInUse: w.append("Konum izni “Her Zaman” değil: ekran kapalıyken kayıt kesilebilir.")
        default: w.append("Konum izni kapalı.")
        }
        if manager.authorizationStatus != .notDetermined, manager.accuracyAuthorization == .reducedAccuracy { w.append("Kesin Konum kapalı.") }
        if CMMotionActivityManager.authorizationStatus() == .denied { w.append("Hareket ve Fitness izni kapalı: pil daha çok harcanır.") }
        if UIApplication.shared.backgroundRefreshStatus != .available { w.append("Arka Planda Yenileme kapalı: sistem uygulamayı uyandıramaz.") }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { w.append("Düşük Güç Modu açık.") }
        warnings = w
    }

    /// Bugünün izi düzeltildi ya da düzeltme geri alındı.
    func redraw() { refresh(force: true) }

    /// İki yenileme arası (sn). Dururken iz değişmez; kart haritayı örtüyorsa ya
    /// da telefon ısındıysa seyrekleşir.
    private var pace: Double {
        if resting, lastFix != nil { return 60 }
        let i = ProcessInfo.processInfo
        if hot || i.isLowPowerModeEnabled { return 30 }
        return Nav.shared.detent == .large ? 15 : 5
    }

    /// Ekrandaki izi yeniler (yalnızca ekran açıkken).
    private func refresh(force: Bool = false) {
        guard sceneActive, force || now - lastRefresh >= pace else { return }
        lastRefresh = now
        lastFix = engine.lastFix
        let from = Calendar.current.startOfDay(for: .now).timeIntervalSince1970
        rawToday.removeAll { $0.t < from }
        let track = engine.snapshot(), edits = AppData.shared.edits(from: from, to: .infinity)
        drawTurn += 1
        let turn = drawTurn
        Task {
            let day = await Task.detached(priority: .userInitiated) { edits.apply(GPX.clip(Roads.fit(track), from: from, to: .infinity)) }.value
            guard turn == drawTurn else { return }
            today = day
            drawn += 1
        }
    }
}

// MARK: Rota izleme

struct Guide: Identifiable {
    let id = UUID()
    let name: String
    var follower: RouteFollower
    let started: Double
    var state: RouteFollower.State?
}

extension Recorder {
    /// Eski bir izi izlemeye başlar; kayıt kapalıysa açılır. Rotanın sonuna
    /// daha yakınsak ters yönde izlenir.
    func startGuide(name: String, line: [(lat: Double, lon: Double)]) {
        var l = line
        if let h = here, let a = l.first, let b = l.last, meters(h.lat, h.lon, b.lat, b.lon) + 100 < meters(h.lat, h.lon, a.lat, a.lon) { l.reverse() }
        guard let f = RouteFollower(line: l) else { return }
        if !recording { start() }
        Alerts.ask()
        guide = Guide(name: name, follower: f, started: now)
        if let x = engine.lastFix, now - x.t < 60 { follow(x) }
        apply()
    }

    func stopGuide() {
        guide = nil
        apply()
    }

    private func follow(_ f: Fix) {
        guard var g = guide, f.acc > 0, f.acc <= 60 else { return }
        let before = g.state
        let s = g.follower.update(t: f.t, lat: f.lat, lon: f.lon, acc: f.acc)
        g.state = s
        guide = g
        if s.arrived {
            Alerts.route("Rotanın sonuna geldiniz", g.name)
            stopGuide()
        } else if s.isOff, before?.isOff != true {
            Alerts.route("Rotadan çıktınız", "Yola uzaklık \(Fmt.distance(s.off)).")
        } else if !s.isOff, before?.isOff == true {
            Alerts.route("Rotaya döndünüz", "Kalan \(Fmt.distance(s.remaining)).")
        }
    }

    /// Unutulan izleme pili bitirmesin: yarım saat durulursa ya da 12 saat geçerse biter.
    private func guideTick() {
        guard let g = guide else { return }
        let idle = engine.isResting && now - max(g.started, engine.restSince ?? now) > 1800
        guard idle || now - g.started > 43_200 else { return }
        Alerts.route("Rota izleme bitti", "Uzun süre durduğunuz için GPS dinlenmeye alındı.")
        stopGuide()
    }
}

// MARK: Çevredekiler

extension Recorder {
    /// Durumun ekranda, widget'ta ve saatte görünen adı.
    var statusText: String {
        guard recording else { return "Kayıt kapalı" }
        if airborne { return "Uçuyor" }
        if resting { return "Duruyor" }
        return switch motion {
        case .walking: "Yürüyor"
        case .running: "Koşuyor"
        case .cycling: "Bisiklette"
        case .automotive: "Araçta"
        case .stationary, .unknown: "Hareket ediyor"
        }
    }

    /// Widget'ı durum değişince ve en çok 15 dakikada bir yeniler (sistemin
    /// yenileme hakkı sınırlıdır).
    private func publish(force: Bool = false) {
        let s = resting ? "rest" : "move"
        guard force || s != published || now - lastPublish > 900 else { return }
        published = s
        lastPublish = now
        let from = Calendar.current.startOfDay(for: .now)
        let track = recording || force ? engine.snapshot() : [], edits = AppData.shared.edits(from: from.timeIntervalSince1970, to: .infinity)
        let recording = recording, status = statusText, t = now
        publishTurn += 1
        let turn = publishTurn
        Task {
            // Silinen parça widget'ta da sayılmaz.
            let km = await Task.detached(priority: .utility) { edits.apply(GPX.clip(Roads.fit(track), from: from.timeIntervalSince1970, to: .infinity)).distance }.value
            guard turn == publishTurn else { return }
            WidgetBridge.write(WidgetState(recording: recording, status: status, meters: km, day: LogStore.dayName(from), updated: t))
        }
    }

    /// Kilit ekranındaki gün: durum değişince hemen; yolda uygulama öndeyken yarım
    /// dakikada, arkadayken iki, telefon ısındıysa beş dakikada bir yenilenir.
    /// Açık değilken hiçbir şey hesaplanmaz; hesap arka planda yapılır.
    /// - Parameter again: beklemeden yenile (sıradan gün yeni öğrenildi)
    @discardableResult
    func live(start: Bool = false, again: Bool = false) -> Task<Void, Never>? {
        guard recording, LiveTrip.enabled else { return nil }
        let status = statusText, every = resting ? 600.0 : hot ? 300 : sceneActive ? 30 : 120, t = now
        guard start || again || status != liveStatus || t - lastLive >= every else { return nil }
        lastLive = t
        liveStatus = status
        guard start || LiveTrip.isOn else { return nil }
        if start { LiveTrip.open(LiveTrip.last ?? .init(moving: !resting, status: status, icon: statusIcon, since: .now, meters: 0, today: 0, chart: nil)) }
        let data = AppData.shared, track = engine.snapshot(), resting = resting, icon = statusIcon, restSince = engine.since
        let edits = data.edits(from: track.first?.points.first?.t ?? 0, to: .infinity), fixes = data.fixes, learned = data.learned
        let past = Array(History.shared.days.prefix(60)), midnight = Calendar.current.startOfDay(for: .now), day = LogStore.dayName(midnight)
        liveTurn += 1
        let turn = liveTurn
        return Task {
            let s = await Task.detached(priority: .userInitiated) {
                // Sistem uygulamayı arkada açınca özetler henüz okunmamıştır: son bilinen kullanılır.
                let stored = UserDefaults.standard, usual = DayChart.usual(past, before: day) ?? stored.array(forKey: "siradanGun") as? [Int]
                if !past.isEmpty { stored.set(usual, forKey: "siradanGun") }
                let all = edits.apply(Roads.fit(track)), from = midnight.timeIntervalSince1970
                let items = DayFlow.items(all, fixes: fixes, learned: learned), trip = resting ? nil : CurrentTrip(items: items)
                let today = GPX.clip(all, from: from, to: .infinity)
                return TripActivity.ContentState(
                    moving: !resting, status: status, icon: icon,
                    since: Date(timeIntervalSince1970: resting ? restSince ?? t : trip?.start ?? track.last?.points.last { $0.role == .depart }?.t ?? t),
                    meters: trip?.meters ?? 0, today: today.distance,
                    chart: DayChart(today: today, items: items, midnight: from, now: t, usual: usual)
                )
            }.value
            // Bu sırada yenisi istendiyse ya da kayıt durduysa eskisi yazılmaz.
            guard recording, turn == liveTurn || start else { return }
            if start { LiveTrip.start(s) } else { LiveTrip.update(s) }
        }
    }

    private var statusIcon: String {
        if airborne { return TravelMode.flight.icon }
        if resting { return "mappin.circle.fill" }
        return switch motion {
        case .running: TravelMode.run.icon
        case .cycling: TravelMode.bike.icon
        case .automotive: TravelMode.vehicle.icon
        case .walking: TravelMode.foot.icon
        case .stationary, .unknown: "location.fill"
        }
    }

    /// Yarım saatte bir: biten günleri aktarır.
    private func housekeeping(force: Bool = false) {
        guard force || now - lastHousekeeping > 1800 else { return }
        lastHousekeeping = now
        store.flush()
        Transfer.shared.sendFinishedDays()
        PhoneSync.shared.run()
        History.shared.refresh()
        Backup.shared.auto()
    }

    /// Süren günü bilgisayara: yolda 15 dakikada bir (uygulama öndeyken 5, düşük
    /// güçte ya da telefon ısındıysa 30), varınca hemen. Her yazış bütün günü
    /// mobil internetten yeniden yükletir. Dururken iz değişmediği için yazılmaz.
    private func sendToday() {
        let every: Double = resting || !recording ? 60 : hot || ProcessInfo.processInfo.isLowPowerModeEnabled ? 1800 : sceneActive ? 300 : 900
        Transfer.shared.sendToday(moving: recording && !resting, every: every) { from, to in
            GPX.clip(AppData.shared.edits(from: from, to: to).apply(engine.snapshot()), from: from, to: to)
        }
    }

    /// Bekleyen olayları diske yazar.
    func flush() { store.flush() }

    /// Not için en iyi bilinen yer.
    var here: (lat: Double, lon: Double)? {
        if let l = manager.location, l.horizontalAccuracy > 0, l.horizontalAccuracy <= 30, l.timestamp.timeIntervalSinceNow > -30 {
            return (l.coordinate.latitude, l.coordinate.longitude)
        }
        // Kayıt kapalıyken son bilinen yer saatler öncesinin olabilir.
        guard recording else { return nil }
        return engine.place
    }

    private func addHeart(_ beats: [(t: Double, bpm: Double)]) {
        // Telefonda kayıt olmayan günde nabız tek başına gün açmasın.
        for b in beats where recording || FileManager.default.fileExists(atPath: LogStore.file(day: LogStore.utcDay(b.t)).path) { store.append(.heart(t: b.t, bpm: b.bpm)) }
        if let l = beats.last { heart = l }
        store.flush()
    }
}

extension Recorder: @preconcurrency CLLocationManagerDelegate {
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard recording else { return }
        for l in locations {
            // Süzgeçsiz uykuda sık gelebilir: yirmi saniyede biri yeter, telefon yorulmasın.
            // Kuşku doğunca motor zaten uyanır ve hepsi alınır.
            if appliedMode == .sleep {
                guard abs(l.timestamp.timeIntervalSince1970 - lastAsleep) >= 20 else { continue }
                lastAsleep = l.timestamp.timeIntervalSince1970
            }
            let f = Fix(
                t: l.timestamp.timeIntervalSince1970, lat: l.coordinate.latitude, lon: l.coordinate.longitude, acc: l.horizontalAccuracy,
                alt: l.verticalAccuracy > 0 ? l.altitude : nil, altAcc: l.verticalAccuracy > 0 ? l.verticalAccuracy : nil,
                speed: l.speed >= 0 ? l.speed : nil, speedAcc: l.speedAccuracy >= 0 ? l.speedAccuracy : nil
            )
            noteSignal(l)
            send(.fix(f))
            if f.acc > 0, f.acc <= 200 { rawToday.append(f) }
            follow(f)
            // Uçaktan görülen ilçeye girilmiş sayılmaz.
            if !engine.isResting, !engine.isAirborne, (f.speed ?? 0) < 70, f.acc > 0, f.acc <= 50 { AppData.shared.passed(lat: f.lat, lon: f.lon) }
        }
        if now - lastTick >= 60 { tick() } else { refresh() }
    }

    /// Yolda uydu kopup dönünce o anki koşullar günlüğe yazılır (konum içermez):
    /// kopmanın telefonun durumuyla ilgisi ancak böyle anlaşılır.
    private func noteSignal(_ l: CLLocation) {
        guard l.speed >= 0, l.horizontalAccuracy > 0 else {
            signal.fix(t: l.timestamp.timeIntervalSince1970, acc: l.horizontalAccuracy, satellite: false)
            return
        }
        let t = l.timestamp.timeIntervalSince1970, car = l.sourceInformation?.isProducedByAccessory ?? false
        if car != fromCar { fromCar = car; jot(car ? "konum: araçtan (CarPlay)" : "konum: telefondan") }
        if let r = signal.fix(t: t, acc: l.horizontalAccuracy, satellite: true) {
            jot("uydu döndü: \(Int(r.lost)) sn sonra, \(r.nudges). yenileme (\(r.kind.rawValue)) üstünden \(Int(r.after)) sn")
            helper?.end(); helper = nil
        }
        if let s = lastSatellite, s.moving, appliedMode != .sleep, t - s.t >= 10 {
            let p = ProcessInfo.processInfo
            jot("uydu koptu: \(Int(t - s.t)) sn, güç \(appliedTop ? "en üst" : "olağan"), \(sceneActive ? "önde" : "arkada"), ekran \(UIApplication.shared.isProtectedDataAvailable ? "açık" : "kilitli"), ısı \(p.thermalState.rawValue), düşük güç \(p.isLowPowerModeEnabled ? "açık" : "kapalı")")
        }
        lastSatellite = (t, l.speed >= 2)
    }

    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        guard recording else { return }
        send(.regionExit(t: now))
    }

    func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        guard recording else { return }
        send(.note(t: now, text: visit.departureDate == .distantFuture ? "ziyaret: varış" : "ziyaret: ayrılış", launch: false))
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        updateWarnings()
        guard recording else { return }
        send(.note(t: now, text: "izin: \(manager.authorizationStatus.rawValue)", launch: false))
        if manager.authorizationStatus == .authorizedWhenInUse { manager.requestAlwaysAuthorization() }
        markChanged()
        if manager.authorizationStatus != .authorizedAlways, manager.authorizationStatus != .notDetermined, !sceneActive { Alerts.permission() }
        manager.startUpdatingLocation()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard recording, (error as? CLError)?.code != .locationUnknown else { return }
        send(.note(t: now, text: "hata: \(error.localizedDescription)", launch: false))
    }
}

/// Asıl istekten bağımsız, kısa süreli ikinci konum isteği.
@MainActor
private final class SecondRequest: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let found: (CLLocation) -> Void

    init(found: @escaping (CLLocation) -> Void) {
        self.found = found
        super.init()
        manager.delegate = self
        manager.pausesLocationUpdatesAutomatically = false
        manager.activityType = .otherNavigation
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
    }

    func end() {
        manager.stopUpdatingLocation()
        manager.delegate = nil
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) { locations.forEach(found) }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

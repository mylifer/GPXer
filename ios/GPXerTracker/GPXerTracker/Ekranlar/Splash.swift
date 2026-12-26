import MapKit
import UIKit

/// Açılış: simge çizilir, mavi noktası uçup haritadaki yerinize konar.
///
/// Uygulama sıfırdan açılırken bir kez oynar; arkadan dönerken oynamaz. Ayrı bir
/// penceredir ve dokunuşu tutmaz. Bütün hareket Core Animation'a baştan verilir:
/// uygulama altında yüklenirken ana iş parçacığı meşgul olsa da akıcı kalır.
@MainActor
final class Splash {
    static let shared = Splash()
    /// Perde ekranda: harita altında canlandırmasız yerleşir.
    var covering: Bool { window != nil }
    private var window: UIWindow?
    private var done = false, playing = false

    func start() {
        NotificationCenter.default.addObserver(forName: UIScene.willConnectNotification, object: nil, queue: .main) { n in
            MainActor.assumeIsolated { Splash.shared.cover(n.object as? UIWindowScene) }
        }
    }

    private func cover(_ scene: UIWindowScene?) {
        guard !done, window == nil, let scene else { return }
        let w = UIWindow(windowScene: scene)
        // Face ID kilidinin altında, kartın ve sayfaların üstünde.
        w.windowLevel = .alert
        w.isUserInteractionEnabled = false
        w.accessibilityElementsHidden = true
        w.rootViewController = SplashScreen()
        w.isHidden = false
        window = w
    }

    /// Uygulama öne geldi; kilit açıksa Face ID geçildi.
    func play() {
        guard !playing, let window, let screen = window.rootViewController as? SplashScreen else { return }
        playing = true
        Task {
            if UIAccessibility.isReduceMotionEnabled {
                UIView.animate(withDuration: 0.3) { window.alpha = 0 }
                await Self.wait(0.3)
            } else {
                // İlk karenin ekrana gelmesi beklenir, yoksa başı görünmezdi.
                await Self.wait(0.05)
                await run(screen)
            }
            self.window = nil
            done = true
        }
    }

    private func run(_ screen: SplashScreen) async {
        let art = screen.art
        art.setup()
        #if targetEnvironment(simulator)
        // Benzetici denemesi: `-acilisAn 1.1` o anda donar, resmi çekilir.
        let at = UserDefaults.standard.double(forKey: "acilisAn")
        if at > 0 {
            if at >= SplashArt.drawing {
                await Self.wait(8)
                let to = target()
                to?.dot?.alpha = 0
                art.freeze(at - SplashArt.drawing)
                art.land(to?.at)
            } else {
                art.freeze(at)
                art.draw()
            }
            await Self.wait(600)
            return
        }
        #endif
        art.draw()
        await Self.wait(SplashArt.drawing)
        var to = target()
        // Konum birazdan gelecekse kısa bir süre beklenir.
        for _ in 0..<6 where to == nil && MapStage.shared.map?.showsUserLocation == true {
            await Self.wait(0.05)
            to = target()
        }
        // Haritanın kendi noktası, uçan nokta konana dek görünmez.
        to?.dot?.alpha = 0
        art.land(to?.at)
        await Self.wait(SplashArt.landing / 2)
        screen.landed = true
        await Self.wait(SplashArt.landing / 2)
        to?.dot?.alpha = 1
        await Self.wait(to == nil ? 0 : SplashArt.ripple)
    }

    /// Haritadaki konum noktası, görünen bölgedeyse.
    private func target() -> (at: CGPoint, dot: MKAnnotationView?)? {
        guard let m = MapStage.shared.map, m.window != nil, m.showsUserLocation, let l = m.userLocation.location else { return nil }
        let p = m.convert(l.coordinate, toPointTo: m)
        let seen = m.bounds.inset(by: UIEdgeInsets(top: m.safeAreaInsets.top, left: 12, bottom: m.layoutMargins.bottom, right: 12))
        return seen.contains(p) ? (m.convert(p, to: nil), m.view(for: m.userLocation)) : nil
    }

    private static func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
}

private final class SplashScreen: UIViewController {
    let art = SplashArt()
    /// Harita açıldı: saat ve pil yazısı uygulamanın rengine döner.
    var landed = false { didSet { setNeedsStatusBarAppearanceUpdate() } }
    override var preferredStatusBarStyle: UIStatusBarStyle { landed ? .default : .lightContent }
    override func loadView() { view = art }
}

/// Simgenin parçaları. Ölçüler `assets/icon.svg` ile aynıdır (merkez 0,0; halka 300).
private final class SplashArt: UIView {
    static let drawing = 0.86, landing = 0.47, ripple = 0.65
    private static let ring = 300.0, line = 64.0, dot = 82.0, gap = 118.0
    private static let end = CGPoint(x: 236.4, y: -184.7)

    private let curtain = CALayer(), mark = CALayer(), hole = CAShapeLayer()
    private let circle = CAShapeLayer(), arc = CAShapeLayer(), space = CAShapeLayer()
    private let rim = CAShapeLayer(), ball = CAShapeLayer(), wave = CAShapeLayer()
    private var k = 0.27, mid = CGPoint.zero, home = CGPoint.zero
    private var frozen = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        curtain.backgroundColor = (UIColor(named: "AcilisZemini") ?? .black).cgColor
        layer.addSublayer(curtain)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        quiet { curtain.frame = bounds }
    }

    /// Parçaları kurar; hiçbiri henüz görünmez.
    func setup() {
        layoutIfNeeded()
        k = 0.27 * min(1.3, bounds.width / 393)
        mid = CGPoint(x: bounds.midX, y: bounds.midY)
        home = CGPoint(x: mid.x + Self.end.x * k, y: mid.y + Self.end.y * k)
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: mid.x + x * k, y: mid.y + y * k) }
        quiet {
            // Halka noktanın karşısından başlar: iki yana birden açılabilsin.
            let a = atan2(Self.end.y, Self.end.x)
            circle.path = UIBezierPath(arcCenter: mid, radius: Self.ring * k, startAngle: a + .pi, endAngle: a + 3 * .pi, clockwise: true).cgPath
            let b = UIBezierPath()
            b.move(to: at(-265, 141))
            b.addCurve(to: home, controlPoint1: at(-112, 248), controlPoint2: at(188, 108))
            arc.path = b.cgPath
            for l in [circle, arc] {
                l.fillColor = nil
                l.strokeColor = UIColor.white.cgColor
                l.lineWidth = Self.line * k
                l.lineCap = .round
                l.strokeStart = 0
                l.strokeEnd = 0
            }
            space.path = Self.disc(Self.gap * k)
            space.fillColor = curtain.backgroundColor
            space.position = mid
            ball.fillColor = UIColor(red: 0.24, green: 0.616, blue: 1, alpha: 1).cgColor
            rim.fillColor = UIColor.white.cgColor
            wave.fillColor = UIColor.systemBlue.cgColor
            wave.opacity = 0
            for l in [circle, arc, space] { mark.addSublayer(l) }
            curtain.addSublayer(mark)
            for l in [wave, rim, ball] { l.position = mid; layer.addSublayer(l) }
            for l in [circle, arc, space, wave, rim, ball, hole] { l.contentsScale = traitCollection.displayScale }
        }
    }

    /// Nokta ortada belirir, yerine giderken halkayı ve yolu çizer.
    func draw() {
        let go = 0.12, time = 0.5
        run {
            ball.add(keys("path", 0, 0.22) { [k] in Self.disc(Self.dot * k * Self.back($0)) }, forKey: "r")
            let way: (Double) -> Any = { [mid, home] in Self.mix(mid, home, Self.ease($0)) }
            ball.add(keys("position", go, time, way), forKey: "yer")
            space.add(keys("position", go, time, way), forKey: "yer")
            circle.add(keys("strokeStart", go, time) { 0.5 - Self.ease($0) / 2 }, forKey: "a")
            circle.add(keys("strokeEnd", go, time) { 0.5 + Self.ease($0) / 2 }, forKey: "b")
            // Başlamadan önce uçların yuvarlağı görünmesin.
            for l in [circle, arc] { l.add(keys("opacity", go, 0.02) { $0 }, forKey: "var") }
            arc.add(keys("strokeStart", go, time) { 1 - Self.ease($0) }, forKey: "a")
            arc.add(keys("strokeEnd", go, 0.01) { _ in 1.0 }, forKey: "b")
        }
    }

    /// Nokta haritadaki yerine uçar, perde çevresinden açılır. Yer bilinmiyorsa
    /// nokta olduğu yerde küçülür.
    func land(_ to: CGPoint?) {
        let time = Self.landing, k = k, home = home, goal = to ?? home, all = Double(hypot(bounds.width, bounds.height)), box = bounds
        let way: (Double) -> CGPoint = {
            let e = Self.ease($0), p = Self.mix(home, goal, e)
            return CGPoint(x: p.x + (to == nil ? 0 : sin(.pi * e) * 46), y: p.y)
        }
        let size: (Double) -> Double = { Self.dot * k + ((to == nil ? 0 : 8) - Self.dot * k) * Self.ease($0) }
        quiet {
            for l in [ball, rim, space] { l.position = home }
            circle.strokeStart = 0; circle.strokeEnd = 1; arc.strokeEnd = 1
            ball.path = Self.disc(Self.dot * k)
            hole.frame = box
            hole.fillRule = .evenOdd
            hole.path = CGPath(rect: box, transform: nil)
            curtain.mask = hole
            wave.position = goal
        }
        run {
            mark.add(keys("opacity", 0, 0.2) { 1 - Self.out($0) }, forKey: "sol")
            // Delik noktayla birlikte gider ve bütün ekranı açar.
            let open = 0.34
            hole.add(keys("path", 0, open) {
                let p = CGMutablePath(), c = way($0 * open / time), r = max(0.01, $0 * $0 * $0 * all)
                p.addRect(box)
                p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
                return p
            }, forKey: "ac")
            curtain.add(keys("opacity", open, 0.01) { 1 - $0 }, forKey: "bit")
            for l in [ball, rim] { l.add(keys("position", 0, time) { way($0) }, forKey: "yer") }
            ball.add(keys("path", 0, time) { Self.disc(size($0)) }, forKey: "r")
            ball.add(keys("fillColor", 0, time) { [from = ball.fillColor!] in $0 < 0.5 ? from : UIColor.systemBlue.cgColor }, forKey: "renk")
            guard to != nil else { return }
            rim.add(keys("path", 0, time) { Self.disc(size($0) + 3 * max(0, ($0 - 0.6) / 0.4)) }, forKey: "r")
            // Konunca haritanın kendi noktası görünür, uçan nokta kalkar.
            for l in [ball, rim] { l.add(keys("opacity", time + 0.1, 0.05) { 1 - $0 }, forKey: "bit") }
            wave.add(keys("path", time, Self.ripple) { Self.disc(8 + 36 * Self.out($0)) }, forKey: "r")
            let fade = keys("opacity", time, Self.ripple) { 0.35 * (1 - $0) }
            fade.fillMode = .forwards
            wave.add(fade, forKey: "sol")
        }
    }

    func freeze(_ at: Double) {
        frozen = true
        layer.speed = 0
        layer.timeOffset = at
    }

    // MARK: Yardımcılar

    private func run(_ body: () -> Void) {
        base = frozen ? 0.0001 : layer.convertTime(CACurrentMediaTime(), from: nil)
        CATransaction.begin()
        body()
        CATransaction.commit()
        // Ana iş parçacığı az sonra meşgul olabilir: hareket hemen yola çıkar.
        CATransaction.flush()
    }

    private var base = 0.0

    /// Eğri baştan kare kare hesaplanır, oynatırken uygulamaya iş düşmez.
    private func keys(_ path: String, _ begin: Double, _ time: Double, _ value: (Double) -> Any) -> CAKeyframeAnimation {
        let a = CAKeyframeAnimation(keyPath: path), n = max(1, Int((time * 60).rounded()))
        a.values = (0...n).map { value(Double($0) / Double(n)) }
        a.beginTime = base + begin
        a.duration = time
        a.calculationMode = .linear
        a.fillMode = .both
        a.isRemovedOnCompletion = false
        return a
    }

    private func quiet(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }

    private static func disc(_ r: Double) -> CGPath { let r = max(0.01, r); return CGPath(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r), transform: nil) }
    private static func mix(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
    private static func ease(_ t: Double) -> Double { t < 0.5 ? 4 * t * t * t : 1 - pow(2 - 2 * t, 3) / 2 }
    private static func out(_ t: Double) -> Double { 1 - pow(1 - t, 3) }
    private static func back(_ t: Double) -> Double { 1 + 2.4 * pow(t - 1, 3) + 1.4 * pow(t - 1, 2) }
}

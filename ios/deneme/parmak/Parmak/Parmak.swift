import XCTest

/// Kurulu uygulamayı parmakla dener: kart kısa bir çekişle küçülür, gezinme
/// çubuğu hiç kaybolmaz, ayarlar haritadan açılır. Kaydı da `kareler.swift` dizer.
final class Parmak: XCTestCase {
    @MainActor func testKart() { kart([]) }
    @MainActor func testKartHemen() { kart(["-hemen", "YES"]) }

    @MainActor private func kart(_ more: [String]) {
        continueAfterFailure = true
        let app = XCUIApplication(bundleIdentifier: "com.mylifer.gpxer.tracker")
        app.launchArguments = ["-sekme", "1", "-AppleLanguages", "(tr)", "-AppleLocale", "tr_TR"] + more
        app.launch()
        let bar = app.tabBars.firstMatch, title = app.navigationBars["Geçmiş"], tall = app.frame.height
        XCTAssert(bar.waitForExistence(timeout: 60))
        XCTAssert(title.waitForExistence(timeout: 30))
        sleep(5)

        func at(_ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width / 2, dy: y)) }
        /// Kartın tutamağından yavaşça çeker.
        func pull(_ by: CGFloat) {
            let y = title.frame.minY + 2
            print("AN \(Date().timeIntervalSince1970)")
            print("çekiş \(y) → \(y + by), çubuk \(bar.frame)")
            at(y).press(forDuration: 0.1, thenDragTo: at(y + by), withVelocity: .slow, thenHoldForDuration: 0)
        }
        func check(_ name: String, low: Bool) {
            sleep(2)
            let b = app.tabBars.buttons["Geçmiş"], s = XCUIScreen.main.screenshot().image, size = CGSize(width: 300, height: 300 * s.size.height / s.size.width)
            let small = UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).jpegData(withCompressionQuality: 0.5) { _ in s.draw(in: CGRect(origin: .zero, size: size)) }
            print("EKRAN parmak-\(self.name.contains("Hemen") ? "hemen" : "sonra")-\(name.replacingOccurrences(of: " ", with: "-")) \(small.base64EncodedString())")
            print("\(name): çubuk \(bar.frame), düğme \(b.frame), başlık \(title.exists ? title.frame : .zero), ekran \(tall)")
            XCTAssert(b.isHittable, "\(name): gezinme çubuğu yok")
            XCTAssertGreaterThan(b.frame.midY, tall - 90, "\(name): çubuk yerinde değil")
            if low { XCTAssertFalse(title.exists && title.isHittable, "\(name): kart küçülmedi") } else { XCTAssert(title.isHittable && title.frame.minY < tall * 0.62, "\(name): kart açılmadı") }
        }

        check("açılış", low: false)
        pull(80)
        check("kısa çekiş", low: true)
        // Seçili sekmeye yeniden dokunmak kartı açar.
        app.tabBars.buttons["Geçmiş"].tap()
        check("dokunuş", low: false)
        pull(80)
        check("yine kısa çekiş", low: true)
        // Küçük kart yukarı çekilince açılır.
        at(tall - 88).press(forDuration: 0.1, thenDragTo: at(tall * 0.55), withVelocity: .slow, thenHoldForDuration: 0)
        check("yukarı çekiş", low: false)

        app.buttons["Ayarlar"].tap()
        XCTAssert(app.navigationBars["Ayarlar"].waitForExistence(timeout: 10))
        sleep(2)
        app.buttons["Bitti"].tap()
        check("ayarlardan dönüş", low: false)
    }
}

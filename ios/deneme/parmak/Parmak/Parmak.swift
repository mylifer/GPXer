import XCTest

/// Kurulu uygulamayı parmakla dener: kart kısa bir çekişle küçülür, gezinme
/// çubuğu hiç kaybolmaz, ayarlar haritadan açılır. Kaydı da `kareler.swift` dizer.
final class Parmak: XCTestCase {
    @MainActor func testKart() {
        continueAfterFailure = true
        let app = XCUIApplication(bundleIdentifier: "com.mylifer.gpxer.tracker")
        app.launchArguments = ["-sekme", "1", "-AppleLanguages", "(tr)", "-AppleLocale", "tr_TR"]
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
            print("EKRAN parmak-\(name.replacingOccurrences(of: " ", with: "-")) \(small.base64EncodedString())")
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

    /// Haritada basılı tutunca o yerin günleri açılır; başka yere basınca yerini alır.
    @MainActor func testBasiliTut() {
        let app = XCUIApplication(bundleIdentifier: "com.mylifer.gpxer.tracker")
        app.launchArguments = ["-sekme", "2", "-AppleLanguages", "(tr)", "-AppleLocale", "tr_TR"]
        app.launch()
        let segment = app.buttons["500 m"], home = app.navigationBars["Yerler"]
        XCTAssert(home.waitForExistence(timeout: 60))
        sleep(8)
        for (i, y) in [0.25, 0.35].enumerated() {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: y)).press(forDuration: 1)
            XCTAssert(segment.waitForExistence(timeout: 15), "basılı tutunca ekran açılmadı")
            sleep(4)
            let s = XCUIScreen.main.screenshot().image, size = CGSize(width: 360, height: 360 * s.size.height / s.size.width)
            let small = UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).jpegData(withCompressionQuality: 0.5) { _ in s.draw(in: CGRect(origin: .zero, size: size)) }
            print("EKRAN basili-\(i + 1) \(small.base64EncodedString())")
        }
        // İkinci basış üst üste ekran açmadı: tek geri dönüş Yerler'dir.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssert(home.waitForExistence(timeout: 10), "geri dönünce Yerler açılmadı")
    }

    /// Takvimde birkaç gün, sonra bir hafta seçilir; seçim yazısı ve sonuç her dokunuşta değişmeli.
    @MainActor func testTakvim() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.mylifer.gpxer.tracker")
        app.launchArguments = ["-sekme", "1", "-ac", "takvim", "-takvimTur", "Çoklu", "-takvimGun", "2026-11-15", "-buyuk", "YES", "-AppleLanguages", "(tr)", "-AppleLocale", "tr_TR"]
        app.launch()
        let empty = app.staticTexts["Görmek istediğiniz günlere dokunun."]
        XCTAssert(empty.waitForExistence(timeout: 90), "takvim açılmadı")
        sleep(5)
        func day(_ n: Int) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "\(n) Kasım")).firstMatch }
        func wait(_ text: String) { XCTAssert(app.staticTexts[text].waitForExistence(timeout: 15), "“\(text)” yazmadı") }
        if !day(10).waitForExistence(timeout: 10) { print("TAKVIM düğmeler: " + app.buttons.allElementsBoundByIndex.prefix(60).map { "\($0.label) \($0.frame)" }.joined(separator: " | ")) }
        day(10).tap()
        wait("1 gün seçili")
        day(13).tap()
        wait("2 gün seçili")
        shot("takvim-iki")
        app.buttons["Aradakileri Ekle"].tap()
        wait("4 gün seçili")
        // Yeniden dokunulan gün seçimden çıkar.
        day(11).tap()
        wait("3 gün seçili")
        shot("takvim-uc")
        app.buttons["Temizle"].tap()
        XCTAssert(empty.waitForExistence(timeout: 15), "seçim temizlenmedi")
        app.buttons["Hafta"].tap()
        sleep(2)
        day(18).tap()
        wait("16 – 22 Kasım 2026")
        shot("takvim-hafta")
        func shot(_ name: String) {
            sleep(3)
            let s = XCUIScreen.main.screenshot().image, size = CGSize(width: 400, height: 400 * s.size.height / s.size.width)
            let f = UIGraphicsImageRendererFormat()
            f.scale = 1
            print("EKRAN \(name) \(UIGraphicsImageRenderer(size: size, format: f).jpegData(withCompressionQuality: 0.6) { _ in s.draw(in: CGRect(origin: .zero, size: size)) }.base64EncodedString())")
        }
    }

    /// Bugün'ün başlığına dokununca açılan seçici her türde aynı boydadır; haftaya dokununca kapanır, o hafta açılır.
    @MainActor func testTarihSec() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.mylifer.gpxer.tracker"), bar = app.navigationBars["Tarih Seç"]
        app.launchArguments = ["-sekme", "0", "-AppleLanguages", "(tr)", "-AppleLocale", "tr_TR"]
        app.launch()
        let head = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Bugün,")).firstMatch
        XCTAssert(head.waitForExistence(timeout: 90), "başlık yok")
        sleep(5)
        head.tap()
        XCTAssert(bar.waitForExistence(timeout: 15), "seçici açılmadı")
        sleep(3)
        let top = bar.frame.minY
        shot("tarih-gun")
        for name in ["Hafta", "Ay", "Çoklu", "Gün", "Hafta"] {
            app.buttons[name].firstMatch.tap()
            sleep(2)
            print("TAKVIM \(name): başlık \(bar.frame.minY), ekran \(app.frame.height)")
            XCTAssertEqual(bar.frame.minY, top, accuracy: 2, "\(name): seçicinin boyu değişti")
        }
        XCTAssertGreaterThan(top, app.frame.height * 0.2, "seçici bütün ekranı kapladı")
        let day = Date().formatted(Date.FormatStyle(locale: Locale(identifier: "tr_TR")).month(.wide))
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "15 " + day)).firstMatch.tap()
        XCTAssert(bar.waitForNonExistence(timeout: 15), "haftaya dokununca seçici kapanmadı")
        shot("tarih-hafta")
        func shot(_ name: String) {
            sleep(3)
            let s = XCUIScreen.main.screenshot().image, size = CGSize(width: 400, height: 400 * s.size.height / s.size.width)
            let f = UIGraphicsImageRendererFormat()
            f.scale = 1
            print("EKRAN \(name) \(UIGraphicsImageRenderer(size: size, format: f).jpegData(withCompressionQuality: 0.6) { _ in s.draw(in: CGRect(origin: .zero, size: size)) }.base64EncodedString())")
        }
    }

    /// Saat Kaydırıcısı: basılı tutunca ve yana kaydırınca gezilir, dokunulan yolculuk bütün
    /// eni kaplar; aşağı yukarı çekiş listeyi kaydırır, sağa çekiş sayfayı kapatmaz.
    @MainActor func testSaat() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.mylifer.gpxer.tracker"), day = ProcessInfo.processInfo.environment["GUN"] ?? ""
        app.launchArguments = ["-sekme", "0", "-gun", day, "-buyuk", "YES", "-AppleLanguages", "(tr)", "-AppleLocale", "tr_TR"]
        app.launch()
        let strip = app.descendants(matching: .any).matching(identifier: "saatler").firstMatch, whole = app.buttons["Tüm Gün"]
        XCTAssert(strip.waitForExistence(timeout: 90), "kaydırıcı yok")
        sleep(6)
        func at(_ x: Double) -> XCUICoordinate { strip.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.3)) }
        func clock() -> String { strip.value as? String ?? "" }
        func say(_ s: String) { print("SAAT \(s): \(clock()), cetvel \(strip.frame)") }
        shot("saat-gun")
        at(0.2).press(forDuration: 0.5, thenDragTo: at(0.5), withVelocity: .slow, thenHoldForDuration: 0.5)
        say("basılı")
        let first = clock()
        XCTAssertFalse(first.isEmpty, "basılı tutunca gezilmedi")
        sleep(2)
        at(0.5).press(forDuration: 0, thenDragTo: at(0.9), withVelocity: .default, thenHoldForDuration: 0.3)
        say("yana")
        XCTAssertGreaterThan(clock(), first, "yana kaydırınca gezilmedi")
        XCTAssert(strip.exists, "sağa kaydırınca sayfa kapandı")
        sleep(3)
        XCTAssertFalse(whole.exists, "gezinirken büyüdü")
        // Yolculuğun üstü aranır: duruşa dokununca bir şey olmaz.
        for x in [0.2, 0.3, 0.12, 0.4] where !whole.exists { at(x).tap(); sleep(2) }
        XCTAssert(whole.exists, "dokununca yolculuk büyümedi")
        sleep(3)
        shot("saat-yolculuk")
        at(0.1).press(forDuration: 0.5, thenDragTo: at(0.3), withVelocity: .slow, thenHoldForDuration: 0.5)
        let a = clock()
        at(0.3).press(forDuration: 0.5, thenDragTo: at(0.95), withVelocity: .slow, thenHoldForDuration: 0.5)
        say("yolculukta \(a) →")
        XCTAssertGreaterThan(clock(), a, "büyüyen yolculukta gezilmedi")
        whole.tap()
        XCTAssert(whole.waitForNonExistence(timeout: 10), "günün tamamına dönülmedi")
        sleep(3)
        shot("saat-donus")
        // Cetvelin üstünden başlayan dikey çekiş listenindir.
        let y = strip.frame.minY
        at(0.5).press(forDuration: 0, thenDragTo: strip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -3)), withVelocity: .fast, thenHoldForDuration: 0)
        sleep(2)
        // Cetvel ekrandan çıktıysa okunacak değeri de yoktur.
        print("SAAT dikey, önce \(y): \(strip.exists ? "\(strip.frame.minY)" : "ekrandan çıktı")")
        XCTAssert(!strip.exists || strip.frame.minY < y - 20, "cetvelin üstünden liste kaymadı")
        XCTAssert(app.buttons["Fotoğraflar"].exists, "dikey çekince sayfa kapandı")
        func shot(_ name: String) {
            let s = XCUIScreen.main.screenshot().image, size = CGSize(width: 400, height: 400 * s.size.height / s.size.width)
            let f = UIGraphicsImageRendererFormat()
            f.scale = 1
            print("EKRAN \(name) \(UIGraphicsImageRenderer(size: size, format: f).jpegData(withCompressionQuality: 0.6) { _ in s.draw(in: CGRect(origin: .zero, size: size)) }.base64EncodedString())")
        }
    }

    /// Canlı Etkinlik'in üç hâli: Dynamic Island, basılı tutunca, kilit ekranı (uydurma gün).
    /// Yalnızca resim çeker; bakmak insana kalır.
    @MainActor func testAda() {
        let app = XCUIApplication(bundleIdentifier: "com.mylifer.gpxer.tracker"), home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func shot(_ name: String) {
            let s = XCUIScreen.main.screenshot().image, size = CGSize(width: 560, height: 560 * s.size.height / s.size.width)
            let f = UIGraphicsImageRendererFormat()
            f.scale = 1
            let small = UIGraphicsImageRenderer(size: size, format: f).jpegData(withCompressionQuality: 0.6) { _ in s.draw(in: CGRect(origin: .zero, size: size)) }
            print("EKRAN ada-\(name) \(small.base64EncodedString())")
        }
        app.launchArguments = ["-autostart", "YES", "-canliOrnek", "YES", "-sekme", "0", "-AppleLanguages", "(tr)", "-AppleLocale", "tr_TR"]
        app.launch()
        XCTAssert(app.tabBars.firstMatch.waitForExistence(timeout: 60))
        // Hemen çıkılır: etkinlik günün hesabını beklemeden başlamalı.
        XCUIDevice.shared.press(.home)
        sleep(15)
        shot("kucuk")
        sleep(25)
        shot("kucuk-gec")
        // Kısa dokunuş uygulamayı açar (iOS'un kuralı); büyüten basılı tutmaktır.
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).press(forDuration: 1.5)
        sleep(4)
        shot("acik")
        XCUIDevice.shared.press(.home)
        sleep(6)
        shot("kucuk-sonra")
        let lock = NSSelectorFromString("pressLockButton")
        XCUIDevice.shared.perform(lock)
        sleep(3)
        XCUIDevice.shared.perform(lock)
        sleep(8)
        shot("kilit")
        XCUIDevice.shared.press(.home)
        sleep(3)
        // Etkinlik kapalıyken Island'da ne kalıyor, basılı tutunca büyüyor mu?
        app.terminate()
        app.launchArguments = ["-autostart", "YES", "-canliEtkinlik", "NO", "-sekme", "0", "-AppleLanguages", "(tr)", "-AppleLocale", "tr_TR"]
        app.launch()
        XCTAssert(app.tabBars.firstMatch.waitForExistence(timeout: 60))
        sleep(5)
        XCUIDevice.shared.press(.home)
        sleep(30)
        shot("isaret")
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).press(forDuration: 1.5)
        sleep(4)
        shot("isaret-basili")
    }

    /// Binlerce bilgisayar kaydı açıkken haritada gezinir; süreleri uygulama
    /// günlüğe yazar (`FrameMeter`). Önce yeni çizim, sonra karşılaştırmak için eskisi.
    @MainActor func testHarita() {
        // Şehir sayfası haritayı 2.500 izin üst üste bindiği yere ortalar; Geçmiş'te harita günün
        // uçuşuna da sığmak için izlerden uzağa kayıyordu. Keşif haritası da aynı yükle ölçülür.
        for (name, more) in [("yeni", ["-sekme", "2", "-ac", "sehir"]), ("eski", ["-sekme", "2", "-ac", "sehir", "-eskiCizim", "YES"]), ("kesif", ["-sekme", "2", "-ac", "kesif"])] {
            let app = XCUIApplication(bundleIdentifier: "com.mylifer.gpxer.tracker")
            app.launchArguments = more + ["-kapali", "YES", "-kareOlc", "YES", "-AppleLanguages", "(tr)", "-AppleLocale", "tr_TR"]
            app.launch()
            XCTAssert(app.tabBars.firstMatch.waitForExistence(timeout: 90))
            sleep(20)
            func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
            shot("harita-\(name)-bas")
            print("HARITA \(name) başladı \(Date())")
            for _ in 1...3 {
                at(0.7, 0.5).press(forDuration: 0.05, thenDragTo: at(0.3, 0.3), withVelocity: .fast, thenHoldForDuration: 0)
                at(0.3, 0.3).press(forDuration: 0.05, thenDragTo: at(0.7, 0.5), withVelocity: .fast, thenHoldForDuration: 0)
                at(0.5, 0.4).doubleTap()
                sleep(1)
            }
            print("HARITA \(name) bitti \(Date())")
            shot("harita-\(name)")
            app.terminate()
        }
        func shot(_ name: String) {
            let s = XCUIScreen.main.screenshot().image, size = CGSize(width: 400, height: 400 * s.size.height / s.size.width)
            let f = UIGraphicsImageRendererFormat()
            f.scale = 1
            print("EKRAN \(name) \(UIGraphicsImageRenderer(size: size, format: f).jpegData(withCompressionQuality: 0.6) { _ in s.draw(in: CGRect(origin: .zero, size: size)) }.base64EncodedString())")
        }
    }

    /// Uygulama açılır açılmaz çekilince de küçülmeli: üç ayrı açılışta denenir.
    @MainActor func testIlkCekis() {
        continueAfterFailure = true
        let app = XCUIApplication(bundleIdentifier: "com.mylifer.gpxer.tracker")
        app.launchArguments = ["-sekme", "1", "-AppleLanguages", "(tr)", "-AppleLocale", "tr_TR"]
        for i in 1...3 {
            let title = app.navigationBars["Geçmiş"], bar = app.tabBars.firstMatch
            // Deneme aracı bazen bütün ölçüleri üçte bir veriyor (386 yerine 129): çekiş karta değil
            // haritaya düşer, uygulama denenmemiş olur. O açılış sayılmaz, yeniden açılır.
            for _ in 1...4 {
                app.launch()
                XCTAssert(title.waitForExistence(timeout: 60))
                if bar.frame.width > 300 { break }
                print("ilk çekiş \(i): ölçek yanlış, çubuk \(bar.frame); yeniden açılıyor")
            }
            XCTAssertGreaterThan(bar.frame.width, 300, "\(i). açılışta ölçek düzelmedi")
            let y = title.frame.minY + 2, from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width / 2, dy: y))
            from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 80)), withVelocity: .slow, thenHoldForDuration: 0)
            sleep(3)
            // Küçülen kartta başlık çubuğun hizasına iner.
            let top = title.exists ? title.frame.minY : app.frame.height
            let low = top > app.frame.height * 0.8 && !(title.exists && title.isHittable)
            print("ilk çekiş \(i): \(low ? "küçüldü" : "KÜÇÜLMEDİ"), çubuk \(bar.frame), başlık \(top)")
            XCTAssert(low, "\(i). açılışta ilk çekiş kartı küçültmedi")
            XCTAssert(app.tabBars.buttons["Geçmiş"].isHittable, "\(i). açılışta gezinme çubuğu yok")
        }
    }
}

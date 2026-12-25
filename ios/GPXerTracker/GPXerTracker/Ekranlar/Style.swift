import CoreLocation
import SwiftUI
import TrackerCore

extension TravelMode {
    var title: String {
        switch self {
        case .foot: "Yürüyüş"
        case .run: "Koşu"
        case .bike: "Bisiklet"
        case .vehicle: "Araç"
        case .train: "Tren / metro"
        case .ferry: "Vapur"
        case .flight: "Uçuş"
        }
    }

    var icon: String {
        switch self {
        case .foot: "figure.walk"
        case .run: "figure.run"
        case .bike: "bicycle"
        case .vehicle: "car.fill"
        case .train: "tram.fill"
        case .ferry: "ferry.fill"
        case .flight: "airplane"
        }
    }

    var color: Color {
        switch self {
        case .foot: .green
        case .run: .orange
        case .bike: .teal
        case .vehicle: .blue
        case .train: .purple
        case .ferry: .cyan
        case .flight: .pink
        }
    }
}

extension GapReason {
    var title: String {
        switch self {
        case .signal: "Sinyal yoktu"
        case .flight: "Uçuş"
        case .app: "Uygulama kapalıydı"
        case .removed: "Silindi"
        }
    }
}

enum Fmt {
    static func distance(_ m: Double) -> String {
        m < 950 ? "\(Int((m / 10).rounded()) * 10) m" : "\((m / 1000).formatted(.number.precision(.fractionLength(m < 100_000 ? 1 : 0)))) km"
    }

    static func duration(_ s: Double) -> String {
        let m = Int((s / 60).rounded())
        return m < 60 ? "\(m) dk" : m % 60 == 0 ? "\(m / 60) sa" : "\(m / 60) sa \(m % 60) dk"
    }

    /// "Bugün", "Dün", "23 Aralık Çarşamba"; başka yılda yıl da yazılır.
    static func day(_ d: Date) -> String {
        let c = Calendar.current
        if c.isDateInToday(d) { return "Bugün" }
        if c.isDateInYesterday(d) { return "Dün" }
        return c.isDate(d, equalTo: Date(), toGranularity: .year) ? d.formatted(.dateTime.day().month(.wide).weekday(.wide)) : d.formatted(.dateTime.day().month(.wide).year())
    }

    /// Havalimanının bilinen şehri: "Arnavutköy, Istanbul" → "İstanbul".
    static func city(_ a: Airport) -> String {
        let c = a.city.components(separatedBy: ", ").last ?? a.city
        return ["Istanbul": "İstanbul", "Izmir": "İzmir"][c] ?? c
    }

    static func clock(_ t: Double) -> String { Date(timeIntervalSince1970: t).formatted(date: .omitted, time: .shortened) }
}

extension [Segment] {
    /// Verilen aralıktaki çizgi parçaları.
    func lines(from: Double, to: Double) -> [[CLLocationCoordinate2D]] {
        compactMap { s in
            let p = s.points.filter { $0.t >= from && $0.t <= to }.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
            return p.count > 1 ? p : nil
        }
    }
}

/// Uygulamanın teması. Pencereye verilir: açık sayfalar ve harita da uyar.
enum Theme: String, CaseIterable {
    case system, light, dark
    static let key = "tema"
    static var current: Theme { Theme(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system }

    var title: String {
        switch self {
        case .system: "Sistem"
        case .light: "Açık"
        case .dark: "Koyu"
        }
    }

    @MainActor func apply() {
        let s: UIUserInterfaceStyle = self == .system ? .unspecified : self == .light ? .light : .dark
        for case let x as UIWindowScene in UIApplication.shared.connectedScenes { for w in x.windows where w.overrideUserInterfaceStyle != s { w.overrideUserInterfaceStyle = s } }
    }
}

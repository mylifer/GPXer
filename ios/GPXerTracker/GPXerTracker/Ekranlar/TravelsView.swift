import SwiftUI

/// Yolculuklar: şehirler arasındaki yollar ve uçuşlar.
struct TravelsView: View {
    enum Kind: String, CaseIterable { case roads = "Yollar", flights = "Uçuşlar" }

    /// Hesaplanan liste ekran kapanana dek durur: iki tür arasında gidip gelince beklenmez.
    @MainActor final class Kept<T> { var key = ""; var value: T? }

    @Bindable private var nav = Nav.shared
    @State private var roads = Kept<RoadsView.Sums>()
    @State private var flights = Kept<FlightsView.Sums>()

    var body: some View {
        Group { if nav.travels == .roads { RoadsView(kept: roads) } else { FlightsView(kept: flights) } }
            .navigationTitle("Yolculuklar")
            .navigationBarTitleDisplayMode(.inline)
    }

    /// İki listenin de ilk satırı.
    struct Choice: View {
        @Bindable private var nav = Nav.shared
        var body: some View { Section { Segments(title: "Tür", selection: $nav.travels, options: Kind.allCases.map { ($0, $0.rawValue) }).bareRow() } }
    }
}

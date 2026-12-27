import SwiftUI

/// İzlerin haritadaki görünümü: kalınlık, renk ve stil (Ayarlar > Harita Çizgileri).
struct LineLook: Equatable {
    enum Style: String, CaseIterable {
        case edged, plain, glow, dashed, dotted
        var title: String {
            switch self {
            case .edged: "Beyaz Kenarlı"
            case .plain: "Düz"
            case .glow: "Işıltılı"
            case .dashed: "Kesikli"
            case .dotted: "Noktalı"
            }
        }
    }

    enum Tint: String, CaseIterable {
        case blue, cyan, green, yellow, orange, red, pink, purple, indigo, black
        var title: String {
            switch self {
            case .blue: "Mavi"
            case .cyan: "Camgöbeği"
            case .green: "Yeşil"
            case .yellow: "Sarı"
            case .orange: "Turuncu"
            case .red: "Kırmızı"
            case .pink: "Pembe"
            case .purple: "Mor"
            case .indigo: "Lacivert"
            case .black: "Siyah"
            }
        }
        /// Siyah, koyu temada beyazdır: koyu haritada görünsün.
        var ui: UIColor {
            switch self {
            case .blue: .systemBlue
            case .cyan: .systemCyan
            case .green: .systemGreen
            case .yellow: .systemYellow
            case .orange: .systemOrange
            case .red: .systemRed
            case .pink: .systemPink
            case .purple: .systemPurple
            case .indigo: .systemIndigo
            case .black: .label
            }
        }
    }

    /// Çizginin üst üste geçişlerinden biri, alttaki önce.
    struct Pass {
        var color: UIColor
        var width: Double
        /// Dolu ve boş uzunluklar; boşsa kesintisiz.
        var dash: [Double] = []
    }

    static let widths = 1.0...8.0

    var width = 3.0
    var main = Tint.blue
    var computer = Tint.indigo
    var style = Style.edged
    /// Günün haritasında yolculuklar ulaşım türünün rengindedir.
    var byMode = true

    static var saved: LineLook {
        let d = UserDefaults.standard
        var l = LineLook()
        if d.object(forKey: "cizgiKalinlik") != nil { l.width = min(widths.upperBound, max(widths.lowerBound, d.double(forKey: "cizgiKalinlik"))) }
        l.main = d.string(forKey: "cizgiRengi").flatMap(Tint.init) ?? l.main
        l.computer = d.string(forKey: "cizgiRengiBilgisayar").flatMap(Tint.init) ?? l.computer
        l.style = d.string(forKey: "cizgiStili").flatMap(Style.init) ?? l.style
        if d.object(forKey: "cizgiTureGore") != nil { l.byMode = d.bool(forKey: "cizgiTureGore") }
        return l
    }

    func save() {
        let d = UserDefaults.standard
        d.set(width, forKey: "cizgiKalinlik")
        d.set(main.rawValue, forKey: "cizgiRengi")
        d.set(computer.rawValue, forKey: "cizgiRengiBilgisayar")
        d.set(style.rawValue, forKey: "cizgiStili")
        d.set(byMode, forKey: "cizgiTureGore")
    }

    /// Çok sayıda izin olduğu haritada bir izin kalınlığı.
    var many: Double { max(1, width / 2) }

    func color(_ p: MapScene.Paint) -> UIColor {
        switch p {
        case .main: main.ui
        case .computer: computer.ui
        // Uydu görüntüsünün üstünde sistemin mavisi seçilmiyor.
        case .passport: main == .blue ? UIColor(red: 0.45, green: 0.85, blue: 1, alpha: 1) : main.ui
        case .mode(let c): byMode ? c : main.ui
        case .own(let c): c
        }
    }

    func passes(_ color: UIColor) -> [Pass] {
        switch style {
        case .edged: [Self.edge(width), Pass(color: color, width: width)]
        case .plain: [Pass(color: color, width: width)]
        case .glow: [Pass(color: color.withAlphaComponent(0.3), width: width * 2 + 3), Pass(color: color, width: width)]
        // Yuvarlak uçlar kesiği kalınlık kadar uzatır.
        case .dashed: [Pass(color: color, width: width, dash: [4 + 2 * width, 3 + 1.6 * width])]
        // Noktalar arası boş olduğu için çizgi soluk kalır: noktalar biraz iridir.
        case .dotted: [Pass(color: color, width: 1.4 * width, dash: [0.01, 2.6 * width + 1])]
        }
    }

    /// Açık renk kenar: uydu görüntüsünde de okunur.
    static func edge(_ w: Double) -> Pass { Pass(color: .white.withAlphaComponent(0.85), width: 1.4 * w + 1) }
}

/// Ayarlar > Harita Çizgileri.
struct LineSettings: View {
    @State private var look = MapStage.shared.lineLook
    /// Kaydırıcı sürüklenirken harita her adımda yeniden boyanmaz.
    @State private var sliding = false

    var body: some View {
        Form {
            Section {
                Slider(value: $look.width, in: LineLook.widths, step: 0.5) { Text("Kalınlık") } minimumValueLabel: {
                    Image(systemName: "line.diagonal").font(.footnote.weight(.ultraLight)).accessibilityHidden(true)
                } maximumValueLabel: {
                    Image(systemName: "line.diagonal").font(.title2.weight(.black)).accessibilityHidden(true)
                } onEditingChanged: { on in
                    sliding = on
                    if !on { commit() }
                }
            } header: { Text("Kalınlık") } footer: { Text("Çok sayıda izin göründüğü haritalarda çizgiler bunun yarısı kalınlıkta ve düzdür.") }
            Section {
                TintGrid(title: "iPhone Kayıtları", tint: look.main) { look.main = $0; look.byMode = false }
                TintGrid(title: "Bilgisayar Kayıtları", tint: look.computer) { look.computer = $0 }
                Toggle("Günde Ulaşım Türüne Göre", isOn: $look.byMode)
            } header: { Text("Renk") } footer: { Text("Açıkken günün haritasında yürüyüş, araç ve vapur kendi rengindedir. iPhone kayıtları için renk seçince kapanır.") }
            Section("Stil") {
                Picker("Stil", selection: $look.style) {
                    ForEach(LineLook.Style.allCases, id: \.self) { s in
                        HStack(spacing: 16) { sample(s).frame(width: 64, height: 28); Text(s.title) }.tag(s)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Section { Button("Varsayılana Dön") { look = LineLook() }.disabled(look == LineLook()) }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            LinePreview(look: look)
                .frame(height: 140)
                .clipShape(.rect(cornerRadius: 20))
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(Color(.systemGroupedBackground))
        }
        .navigationTitle("Harita Çizgileri")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: look) { if !sliding { commit() } }
    }

    private func commit() { if MapStage.shared.lineLook != look { MapStage.shared.lineLook = look } }

    private func sample(_ s: LineLook.Style) -> some View {
        var l = look
        l.style = s
        l.width = min(l.width, 5)
        return LineCanvas { [l] size in
            var p = Path()
            p.move(to: CGPoint(x: 6, y: size.height / 2))
            p.addLine(to: CGPoint(x: size.width - 6, y: size.height / 2))
            return [(p, l.passes(l.main.ui))]
        }
        .background(Color(.systemGray5), in: .rect(cornerRadius: 8))
    }
}

/// Seçilebilen renkler, iki sıra.
private struct TintGrid: View {
    let title: String
    let tint: LineLook.Tint
    let pick: (LineLook.Tint) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 5), spacing: 0) {
                ForEach(LineLook.Tint.allCases, id: \.self) { t in
                    Button { pick(t) } label: {
                        Circle().fill(Color(t.ui)).frame(width: 30, height: 30)
                            .overlay { if t == tint { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(t == .black ? Color(.systemBackground) : .white) } }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(t.title)
                    .accessibilityAddTraits(t == tint ? .isSelected : [])
                }
            }
        }
    }
}

/// Yolların üstünden geçen iki örnek iz: alttaki bilgisayarın, üstteki telefonun.
private struct LinePreview: View {
    let look: LineLook

    var body: some View {
        LineCanvas { size in
            let w = size.width, h = size.height
            func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * w, y: y * h) }
            func line(_ p: [CGPoint]) -> Path { Path { $0.addLines(p) } }
            let main = Path {
                $0.move(to: at(0.06, 0.8))
                $0.addLine(to: at(0.26, 0.8))
                $0.addQuadCurve(to: at(0.32, 0.66), control: at(0.32, 0.8))
                $0.addLine(to: at(0.32, 0.42))
                $0.addQuadCurve(to: at(0.38, 0.28), control: at(0.32, 0.28))
                $0.addLine(to: at(0.6, 0.28))
                $0.addCurve(to: at(0.94, 0.2), control1: at(0.76, 0.28), control2: at(0.78, 0.5))
            }
            let other = line([at(0.5, 0.92), at(0.5, 0.62), at(0.72, 0.62), at(0.72, 0.84), at(0.94, 0.84)])
            // Sokaklar, sonra izler.
            var out: [(path: Path, passes: [LineLook.Pass])] = []
            for y in [0.28, 0.62, 0.8] { out.append((line([at(0, y), at(1, y)]), [.init(color: .systemBackground, width: y < 0.5 ? 10 : 5)])) }
            for x in [0.32, 0.5, 0.72] { out.append((line([at(x, 0), at(x, 1)]), [.init(color: .systemBackground, width: x < 0.4 ? 10 : 5)])) }
            out.append((other, look.passes(look.computer.ui)))
            out.append((main, look.passes(look.main.ui)))
            return out
        }
        .background(Color(.systemGray5))
        .accessibilityHidden(true)
    }
}

private struct LineCanvas: View {
    let paths: (CGSize) -> [(path: Path, passes: [LineLook.Pass])]

    var body: some View {
        Canvas { c, size in
            for l in paths(size) {
                for p in l.passes {
                    c.stroke(l.path, with: .color(Color(p.color)), style: StrokeStyle(lineWidth: p.width, lineCap: .round, lineJoin: .round, dash: p.dash.map { CGFloat($0) }))
                }
            }
        }
    }
}

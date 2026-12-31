import SwiftUI

// Il cielo della Home: la luce di quest'ora e la curva del sole coi tuoi impegni sopra.
// È l'unico sfondo colorato di Life, e lo è perché dice qualcosa: che ora è della giornata.

/// L'ora che la Home sta mostrando. Trascinando il sole si guarda avanti; lasciandolo si torna ad adesso.
final class OraHome: ObservableObject {
    @Published var adesso = Date()
    @Published var guardata: Double?

    static func ore(_ d: Date) -> Double {
        let c = Tempo.calRoma.dateComponents([.hour, .minute], from: d)
        return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
    }
    var ora: Double { guardata ?? Self.ore(adesso) }
}

/// Alba e tramonto di oggi, a Roma.
struct LuceDelGiorno: Equatable {
    let alba: Double
    let tramonto: Double
    var mezzo: Double { (alba + tramonto) / 2 }

    static func di(_ d: Date) -> LuceDelGiorno {
        let n = Double(Tempo.calRoma.ordinality(of: .day, in: .year, for: d) ?? 1)
        let lat = 41.9 * Double.pi / 180
        let decl = -23.44 * cos(2 * Double.pi * (n + 10) / 365) * Double.pi / 180
        let b = 2 * Double.pi * (n - 81) / 364
        let equazione = (9.87 * sin(2 * b) - 7.53 * cos(b) - 1.5 * sin(b)) / 60
        let coseno = (sin(-0.833 * Double.pi / 180) - sin(lat) * sin(decl)) / (cos(lat) * cos(decl))
        let mezza = acos(min(1, max(-1, coseno))) * 180 / Double.pi / 15
        let fuso = Double(Tempo.roma.secondsFromGMT(for: d)) / 3600
        let culmine = 12 - 12.5 / 15 + fuso - equazione
        return LuceDelGiorno(alba: culmine - mezza, tramonto: culmine + mezza)
    }

    /// La stessa luce, sull'orologio di un giorno d'inverno: i colori del cielo sono presi da lì.
    func comeInverno(_ h: Double) -> Double {
        let da = [0, alba, mezzo, tramonto, 24]
        let a = [0, 7.6, 12.2, 16.8, 24]
        for i in 0..<4 where h <= da[i + 1] {
            return a[i] + (a[i + 1] - a[i]) * (h - da[i]) / max(0.01, da[i + 1] - da[i])
        }
        return 24
    }
}

struct Cielo: View, Animatable {
    var ora: Double
    let luce: LuceDelGiorno

    var animatableData: Double {
        get { ora }
        set { ora = newValue }
    }

    private typealias Tinta = (r: Double, g: Double, b: Double)
    private static func tinta(_ v: Int) -> Tinta { (Double((v >> 16) & 255) / 255, Double((v >> 8) & 255) / 255, Double(v & 255) / 255) }
    private static let grezzi: [(Double, Int, Int)] = [
        (0, 0x060608, 0x101014), (6, 0x0D0E16, 0x30283A), (7.6, 0x223A70, 0xC9774F), (9.5, 0x174F8C, 0x5E93BD),
        (13, 0x145092, 0x4F8FC2), (15.4, 0x1F4F88, 0xA98A72), (16.8, 0x26356C, 0xCF6843), (18.4, 0x101018, 0x40303E),
        (21, 0x08080B, 0x17171C), (24, 0x060608, 0x101014),
    ]
    private static let momenti: [(h: Double, alto: Tinta, basso: Tinta)] = grezzi.map { v in (h: v.0, alto: tinta(v.1), basso: tinta(v.2)) }

    private static func mescola(_ a: Tinta, _ b: Tinta, _ t: Double) -> Color {
        Color(red: a.r + (b.r - a.r) * t, green: a.g + (b.g - a.g) * t, blue: a.b + (b.b - a.b) * t)
    }

    private var colori: (alto: Color, basso: Color) {
        let h = min(24, max(0, luce.comeInverno(ora)))
        let m = Self.momenti
        let i = max(0, min(m.count - 2, (m.firstIndex { $0.h > h } ?? m.count - 1) - 1))
        let t = (h - m[i].h) / (m[i + 1].h - m[i].h)
        return (Self.mescola(m[i].alto, m[i + 1].alto, t), Self.mescola(m[i].basso, m[i + 1].basso, t))
    }

    /// Quanto è notte: 0 col sole alto, 1 a buio fatto.
    private var buio: Double {
        let distanza = max(luce.alba - ora, ora - luce.tramonto)
        return min(1, max(0, (distanza + 0.2) / 1.6))
    }

    private static let stelle: [(x: Double, y: Double, r: Double, a: Double)] = {
        var seme: UInt64 = 7
        func caso() -> Double {
            seme = seme &* 6364136223846793005 &+ 1442695040888963407
            return Double(seme >> 33) / Double(UInt64(1) << 31)
        }
        return (0..<70).map { _ in (caso(), caso(), 0.4 + caso() * 0.7, 0.25 + caso() * 0.6) }
    }()

    var body: some View {
        let c = colori
        let notte = buio
        LinearGradient(stops: [
            .init(color: c.alto, location: 0),
            .init(color: c.basso, location: 0.72),
            .init(color: Color.sfondoLife, location: 1),
        ], startPoint: .top, endPoint: .bottom)
        .overlay {
            Canvas { ctx, m in
                guard notte > 0.01 else { return }
                for s in Self.stelle {
                    let y = s.y * m.height * 0.62
                    let sfuma = 1 - s.y * 0.8
                    ctx.fill(Path(ellipseIn: CGRect(x: s.x * m.width, y: y, width: s.r * 2, height: s.r * 2)), with: .color(.white.opacity(s.a * notte * sfuma)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// La giornata dalle 6 a mezzanotte: il percorso del sole, l'orizzonte, e gli impegni segnati sopra.
struct CurvaSole: View, Animatable {
    struct Tratto: Hashable {
        let da: Double
        let a: Double
        let colore: Color
    }

    var ora: Double
    let luce: LuceDelGiorno
    let tratti: [Tratto]

    static let altezza: CGFloat = 150
    private static let orizzonte: CGFloat = 92
    private static let inizio = 6.0
    private static let fine = 24.0

    var animatableData: Double {
        get { ora }
        set { ora = newValue }
    }

    static func ora(a x: CGFloat, larghezza: CGFloat) -> Double { min(fine, max(inizio, inizio + (fine - inizio) * Double(x / max(1, larghezza)))) }

    private func punto(_ h: Double, _ w: CGFloat) -> CGPoint {
        let x = CGFloat((h - Self.inizio) / (Self.fine - Self.inizio)) * w
        let base = cos((luce.alba - luce.mezzo) / 12 * Double.pi)
        let colmo = 1 - base
        let c = cos((h - luce.mezzo) / 12 * Double.pi) - base
        let su = 76 / colmo
        // Sotto l'orizzonte la curva si adagia, senza spigolo nel punto in cui lo attraversa
        let y = c >= 0 ? Double(Self.orizzonte) - su * c : Double(Self.orizzonte) + 42 * (1 - exp(su * c / 42))
        return CGPoint(x: x, y: CGFloat(y))
    }

    private func percorso(_ da: Double, _ a: Double, _ w: CGFloat) -> Path {
        var p = Path()
        guard a > da else { return p }
        let passi = max(2, Int((a - da) * 8))
        for i in 0...passi {
            let q = punto(da + (a - da) * Double(i) / Double(passi), w)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        return p
    }

    var body: some View {
        Canvas { ctx, m in
            let w = m.width
            let giorno = ora >= luce.alba && ora <= luce.tramonto
            var linea = Path()
            linea.move(to: CGPoint(x: 0, y: Self.orizzonte))
            linea.addLine(to: CGPoint(x: w, y: Self.orizzonte))
            ctx.stroke(linea, with: .color(.white.opacity(0.18)), lineWidth: 0.5)

            let filo = StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
            ctx.stroke(percorso(Self.inizio, luce.alba, w), with: .color(.white.opacity(0.16)), style: filo)
            ctx.stroke(percorso(luce.alba, luce.tramonto, w), with: .color(.white.opacity(0.34)), style: filo)
            ctx.stroke(percorso(luce.tramonto, Self.fine, w), with: .color(.white.opacity(0.16)), style: filo)

            for t in tratti {
                let passato = t.a <= ora
                ctx.stroke(percorso(max(Self.inizio, t.da), min(Self.fine, t.a), w), with: .color(t.colore.opacity(passato ? 0.4 : 1)), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
            }

            for (h, testo) in [(luce.alba, etichetta(luce.alba)), (luce.tramonto, etichetta(luce.tramonto))] {
                let q = punto(h, w)
                let sinistra = h < 12
                ctx.draw(Text(testo).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundColor(.white.opacity(0.62)), at: CGPoint(x: q.x + (sinistra ? 8 : -8), y: Self.orizzonte + 12), anchor: sinistra ? .leading : .trailing)
            }

            let q = punto(min(Self.fine, max(Self.inizio, ora)), w)
            let r: CGFloat = 11
            let disco = CGRect(x: min(w - r, max(r, q.x)) - r, y: q.y - r, width: r * 2, height: r * 2)
            let luna = Color(red: 0.86, green: 0.89, blue: 0.97)
            let sole = Color(red: 1, green: 0.86, blue: 0.47)
            ctx.drawLayer { strato in
                strato.addFilter(.shadow(color: (giorno ? sole : luna).opacity(giorno ? 0.55 : 0.3), radius: giorno ? 14 : 8))
                strato.fill(Path(ellipseIn: disco), with: .color(giorno ? sole : luna))
            }
        }
        .frame(height: Self.altezza)
    }

    private func etichetta(_ h: Double) -> String {
        let m = Int((h * 60).rounded())
        return String(format: "%d:%02d", m / 60, m % 60)
    }
}

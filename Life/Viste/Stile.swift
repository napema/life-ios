import SwiftUI
import UIKit

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        if s.count == 3 {
            self.init(red: Double((v >> 8) & 0xF) / 15, green: Double((v >> 4) & 0xF) / 15, blue: Double(v & 0xF) / 15)
        } else {
            self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
        }
    }

    /// Colore di progetti e calendari: esadecimale o chiave storica.
    static func life(_ c: String?) -> Color {
        let chiavi = ["blue": "#0A84FF", "purple": "#AF52DE", "green": "#34C759", "orange": "#FF9500", "pink": "#FF2D55", "yellow": "#FFCC00", "gray": "#8E8E93"]
        guard let c, !c.isEmpty else { return Color(hex: "#8E8E93") }
        return Color(hex: c.hasPrefix("#") ? c : chiavi[c] ?? "#8E8E93")
    }

    static let accentoLife = Color(hex: "#0A84FF")
    /// Nero neutro, non pece e senza blu: il colore lo mette solo la luce della pagina.
    static let sfondoLife = doppio("#F2F2F6", "#0B0B0D")
    static let cartaLife = doppio("#FFFFFF", "#1A1A1D")

    /// Quanto è chiaro all'occhio, da 0 a 1: un giallo pesa molto più di un indaco.
    var chiarezza: Double {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func l(_ c: CGFloat) -> Double { c <= 0.03928 ? Double(c) / 12.92 : pow((Double(c) + 0.055) / 1.055, 2.4) }
        return 0.2126 * l(r) + 0.7152 * l(g) + 0.0722 * l(b)
    }
    /// Il giallo, sfumato sul nero, diventa oliva: come luce si usa la sua ambra.
    var comeLuce: Color {
        var (h, s, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(self).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return h > 0.1 && h < 0.2 ? Color(hue: 0.085, saturation: Double(s), brightness: Double(b)) : self
    }
    /// Lo stesso colore, schiarito solo se è troppo scuro per leggersi sul nero.
    var leggibileSulNero: Color { mix(with: .white, by: min(0.36, max(0, (0.40 - chiarezza) * 1.2))) }

    private static func doppio(_ chiaro: String, _ scuro: String) -> Color {
        let a = UIColor(Color(hex: chiaro)), b = UIColor(Color(hex: scuro))
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? b : a })
    }
    static let secondarioLife = Color(uiColor: .secondaryLabel)
    static let terziarioLife = Color(uiColor: .tertiaryLabel)
    static let lineaLife = Color(uiColor: .separator)
    static let pericoloLife = Color(hex: "#FF453A")
    static let successoLife = Color(hex: "#34C759")
    static let rosaLife = Color(hex: "#F23D5C")
}

/// I moduli: nome, colore e icona (come src/atlas/registro.ts).
struct Modulo: Identifiable, Hashable {
    let id: String
    let nome: String
    let colore: String
    let icona: String

    /// Moduli in pausa: spariscono dalla home ma i dati restano (come IN_PAUSA in src/atlas/registro.ts).
    /// Sezione: in pausa dal 9/11, fuori servizio. Per riattivarlo basta toglierlo da qui.
    static let inPausa: Set<String> = ["sezione"]
    static let elenco = [
        Modulo(id: "finanze", nome: "Finanze", colore: "#FF9500", icona: "eurosign.circle.fill"),
        Modulo(id: "abitudini", nome: "Abitudini", colore: "#5E5CE6", icona: "checkmark.seal.fill"),
        Modulo(id: "allenamenti", nome: "Allenamento", colore: "#FF453A", icona: "figure.run"),
        Modulo(id: "mobilita", nome: "Mobilità", colore: "#30B0C7", icona: "figure.flexibility"),
        Modulo(id: "pasti", nome: "Pasti", colore: "#FF2D55", icona: "fork.knife"),
        Modulo(id: "sezione", nome: "Sezione", colore: "#A2845E", icona: "person.3.fill"),
        Modulo(id: "rank", nome: "Rank", colore: "#FFD60A", icona: "graduationcap.fill"),
    ]
    /// Moduli che sul telefono vivono in Perf: niente icona in Life, i dati restano gli stessi.
    static let inPerf: Set<String> = ["allenamenti", "mobilita", "pasti"]
    static let tutti = elenco.filter { !inPausa.contains($0.id) && !inPerf.contains($0.id) }
    static let todo = Modulo(id: "todo", nome: "To do", colore: "#34C759", icona: "checkmark.square.fill")
    static let calendario = Modulo(id: "calendario", nome: "Calendario", colore: "#FF453A", icona: "calendar")
    /// Tutte le mini-app di Life, con la stessa dignità.
    /// Il vassoio condiviso col notch di Life sul PC
    static let vassoio = Modulo(id: "vassoio", nome: "Vassoio", colore: "#0A84FF", icona: "tray.and.arrow.down.fill")
    static let app = [todo, calendario] + tutti + [vassoio]
    static func di(_ id: String) -> Modulo? { ([todo, calendario] + elenco + [vassoio]).first { $0.id == id } }
}

extension EnvironmentValues {
    /// Il colore del modulo aperto: lo prendono anche i suoi fogli.
    @Entry var accentoPagina: Color? = nil
}

/// Il fondo di ogni pagina: nero, con una luce sola in alto a sinistra, dello stesso colore di quello che
/// c'è sullo schermo (il posto è quello di Perf). I colori chiari si dosano meno, gli scuri di più.
struct SfondoLife: View {
    var colore: Color? = nil
    /// 1 è la dose normale; il Calendario la muove con quanto è pieno il giorno.
    var forza: Double = 1
    private static let gradini: [(quanto: Double, dove: CGFloat)] = [(1, 0), (0.78, 0.18), (0.50, 0.38), (0.25, 0.58), (0.08, 0.80), (0, 1)]
    @Environment(\.accentoPagina) private var pagina
    @Environment(\.colorScheme) private var schema

    var body: some View {
        let luce = (colore ?? pagina)?.comeLuce
        let dose = self.dose(luce)
        GeometryReader { g in
            ZStack {
                Color.sfondoLife
                if let luce {
                    // Si spegne a gradini morbidi: niente bordo del cerchio
                    RadialGradient(
                        stops: Self.gradini.map { Gradient.Stop(color: luce.opacity(dose * $0.quanto), location: $0.dove) },
                        center: UnitPoint(x: 0.2, y: 0), startRadius: 0, endRadius: max(1, g.size.width * 1.05)
                    )
                }
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.5), value: luce)
        .animation(.easeInOut(duration: 0.5), value: forza)
        .accessibilityHidden(true)
    }

    private func dose(_ c: Color?) -> Double {
        guard let c else { return 0 }
        let peso = pow(0.32 / max(0.05, c.chiarezza), 0.4)
        return min(0.24, max(0.12, 0.18 * peso)) * forza * (schema == .dark ? 1 : 0.6)
    }
}

private struct SuperficieVetro: ViewModifier {
    let raggio: CGFloat
    /// La carta sul nero, già mescolata: una superficie piena costa meno di una trasparente.
    private static let piena = Color(hex: "#19191B")
    @Environment(\.colorScheme) private var schema

    func body(content: Content) -> some View {
        let forma = RoundedRectangle(cornerRadius: raggio, style: .continuous)
        return content
            .background { forma.fill(schema == .dark ? Self.piena : Color.cartaLife) }
            .overlay(forma.strokeBorder(Color.white.opacity(schema == .dark ? 0.055 : 0.5), lineWidth: 0.75))
            .contentShape(forma)
    }
}

extension View {
    /// La superficie delle carte: piena e quieta. Il vetro vero sta solo sui comandi.
    func vetroLife(_ raggio: CGFloat = 22) -> some View {
        modifier(SuperficieVetro(raggio: raggio))
    }

    /// Liste e moduli sullo stesso fondo delle altre pagine.
    func fondoLife() -> some View {
        scrollContentBackground(.hidden).background { SfondoLife() }
    }
}

/// Pressione tattile morbida e reattiva per card e pulsanti.
struct StilePremuto: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.90 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

/// Una scheda di vetro.
struct Carta<Contenuto: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var contenuto: () -> Contenuto
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { contenuto() }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .vetroLife()
    }
}

/// Titoletto di sezione in stile iOS.
struct Sezione<Contenuto: View, Coda: View>: View {
    let titolo: String
    var coda: Coda
    @ViewBuilder var contenuto: () -> Contenuto

    init(_ titolo: String, @ViewBuilder coda: () -> Coda, @ViewBuilder contenuto: @escaping () -> Contenuto) {
        self.titolo = titolo
        self.coda = coda()
        self.contenuto = contenuto
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(titolo).font(.title3.weight(.semibold))
                Spacer()
                coda.font(.footnote).foregroundStyle(Color.secondarioLife)
            }
            .padding(.horizontal, 4)
            contenuto()
        }
    }
}

extension Sezione where Coda == EmptyView {
    init(_ titolo: String, @ViewBuilder contenuto: @escaping () -> Contenuto) {
        self.init(titolo, coda: { EmptyView() }, contenuto: contenuto)
    }
}

/// Riga etichetta · valore.
struct RigaValore: View {
    let etichetta: String
    let valore: String
    var colore: Color? = nil
    var body: some View {
        HStack {
            Text(etichetta).foregroundStyle(Color.secondarioLife)
            Spacer()
            Text(valore).monospacedDigit().foregroundStyle(colore ?? Color.primary)
        }
        .font(.subheadline)
    }
}

/// L'anello di avanzamento.
struct Anello: View {
    let valore: Double
    var misura: CGFloat = 46
    var spessore: CGFloat = 6
    var colore: Color = .accentoLife
    var body: some View {
        ZStack {
            Circle().stroke(colore.opacity(0.18), lineWidth: spessore)
            Circle()
                .trim(from: 0, to: CGFloat(min(1, max(0, valore.isNaN ? 0 : valore))))
                .stroke(colore, style: StrokeStyle(lineWidth: spessore, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.35), value: valore)
        }
        .frame(width: misura, height: misura)
    }
}

/// Barra di avanzamento sottile.
struct Barra: View {
    let valore: Double
    var colore: Color = .accentoLife
    var altezza: CGFloat = 6
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(colore.opacity(0.16))
                Capsule().fill(colore).frame(width: g.size.width * CGFloat(min(1, max(0, valore.isNaN ? 0 : valore))))
                    .animation(.spring(response: 0.45, dampingFraction: 0.82), value: valore)
            }
        }
        .frame(height: altezza)
    }
}

/// Una pillola selezionabile.
struct Pillola: View {
    let testo: String
    var attiva: Bool = false
    var colore: Color = .accentoLife
    var azione: () -> Void = {}
    var body: some View {
        Button(action: { toccoSelezione(); azione() }) {
            Text(testo)
                .font(.footnote.weight(attiva ? .semibold : .regular))
                .padding(.horizontal, 12)
                .frame(height: 32)
                .foregroundStyle(attiva ? Color.white : Color.primary)
                .background(attiva ? colore : Color(uiColor: .tertiarySystemFill), in: Capsule())
                .animation(.snappy(duration: 0.2), value: attiva)
        }
        .buttonStyle(StilePremuto())
    }
}

/// Un grosso numero con la sua etichetta.
struct Dato: View {
    let etichetta: String
    let valore: String
    var colore: Color? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(etichetta).font(.caption).foregroundStyle(Color.secondarioLife)
            Text(valore).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(colore ?? Color.primary).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Pulsante d'azione pieno.
struct PulsantePieno: View {
    let testo: String
    var colore: Color = .accentoLife
    var icona: String? = nil
    var azione: () -> Void
    var body: some View {
        Button(action: { tocco(); azione() }) {
            HStack(spacing: 6) {
                if let icona { Image(systemName: icona) }
                Text(testo).fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .foregroundStyle(.white)
            .background(colore, in: Capsule())
        }
        .buttonStyle(StilePremuto())
    }
}

private let generatoreTocco = UIImpactFeedbackGenerator(style: .light)
private let generatoreToccoForte = UIImpactFeedbackGenerator(style: .medium)
private let generatoreSelezione = UISelectionFeedbackGenerator()
private let generatoreNotifica = UINotificationFeedbackGenerator()

func tocco() {
    generatoreTocco.impactOccurred()
}

func toccoForte() {
    generatoreToccoForte.impactOccurred()
}

func toccoSelezione() {
    generatoreSelezione.selectionChanged()
}

func toccoSuccesso() {
    generatoreNotifica.notificationOccurred(.success)
}

/// Foglio con «Annulla» e «Fatto» in alto, usato da tutti i moduli.
struct Foglio<Contenuto: View>: View {
    let titolo: String
    var fatto: String = "Fatto"
    var puoFare: Bool = true
    var azione: (() -> Void)? = nil
    @ViewBuilder var contenuto: () -> Contenuto
    @Environment(\.dismiss) private var chiudi

    var body: some View {
        NavigationStack {
            contenuto()
                .navigationTitle(titolo)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(azione == nil ? "Chiudi" : "Annulla") { chiudi() }
                    }
                    if let azione {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(fatto) {
                                azione()
                                chiudi()
                            }
                            .fontWeight(.semibold)
                            .disabled(!puoFare)
                        }
                    }
                }
        }
    }
}

/// Il contenitore ordinato delle schermate dei moduli (LazyVStack per fluidità a 120Hz).
struct Pagina<Contenuto: View>: View {
    var colore: Color? = nil
    @ViewBuilder var contenuto: () -> Contenuto
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) { contenuto() }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 40)
        }
        .background { SfondoLife(colore: colore) }
        .scrollDismissesKeyboard(.interactively)
    }
}

private let fmtEuroIntero: NumberFormatter = {
    let f = NumberFormatter()
    f.locale = Locale(identifier: "it_IT")
    f.numberStyle = .decimal
    f.minimumFractionDigits = 0
    f.maximumFractionDigits = 0
    return f
}()

private let fmtEuroCentesimi: NumberFormatter = {
    let f = NumberFormatter()
    f.locale = Locale(identifier: "it_IT")
    f.numberStyle = .decimal
    f.minimumFractionDigits = 2
    f.maximumFractionDigits = 2
    return f
}()

/// Un importo in euro scritto a mano → centesimi (nativo Swift, zero chiamate JS sul thread principale).
func centesimi(_ testo: String) -> Int? {
    var pulito = testo.replacingOccurrences(of: "€", with: "").replacingOccurrences(of: " ", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    if pulito.contains(",") {
        pulito = pulito.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
    }
    guard let n = Double(pulito), n.isFinite, n > 0 else { return nil }
    return Int((n * 100).rounded())
}

/// Formatta centesimi in euro nativamente (stesso identico output di ui.euro in JS, ~4000× più veloce).
func euro(_ c: Double, segno: Bool = false, tondo: Bool = false) -> String {
    let cent = c.isFinite ? Int(c.rounded()) : 0
    let n = abs(Double(cent)) / 100.0
    let num: String
    if tondo {
        num = fmtEuroIntero.string(from: NSNumber(value: n.rounded())) ?? "\(Int(n.rounded()))"
    } else {
        num = fmtEuroCentesimi.string(from: NSNumber(value: n)) ?? String(format: "%.2f", n)
    }
    let s = "\(num) €"
    if segno { return (cent < 0 ? "−" : "+") + s }
    return cent < 0 ? "−\(s)" : s
}
func euro(_ v: J, segno: Bool = false, tondo: Bool = false) -> String { euro(v.d, segno: segno, tondo: tondo) }

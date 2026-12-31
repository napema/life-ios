import Charts
import SwiftUI
import UniformTypeIdentifiers

// Finanze: Riepilogo, Movimenti, Analisi, Altro. I conti sono quelli di ATLAS, nel bundle JS.

/// Abbreviazioni per chiamare la logica di Finanze.
private let L = Logica.s
func fin(_ f: String, _ a: J...) -> J { Logica.s.chiama("finanze.\(f)", argomenti: a) }

/// Quale foglio è aperto (uno alla volta, come fogli.ts).
struct FoglioFinanze: Identifiable {
    enum Tipo {
        case movimento(J?, String, J?)
        case dettaglio(String)
        case arrivo(J)
        case categoria(String, String)
        case sub(String, String, String)
        case ricarica(String)
        case pocket
        case lista
        case obiettivo
        case paga(String, Double?)
        case stipendio
        case previsto
        case ricorrente(String, J?)
        case chiusura
        /// il perché di una mossa di «Da fare»: la mossa, il piano, lo stipendio da dividere (o null)
        case perche(J, J, J)
    }
    let id = UUID()
    let tipo: Tipo
}

final class Fogli: ObservableObject {
    static let s = Fogli()
    @Published var aperto: FoglioFinanze?

    func apri(_ t: FoglioFinanze.Tipo) {
        // Un foglio aperto da un altro: prima si chiude quello, poi si apre questo
        if aperto != nil {
            aperto = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.aperto = FoglioFinanze(tipo: t) }
        } else {
            aperto = FoglioFinanze(tipo: t)
        }
    }
    func chiudi() { aperto = nil }
}

// MARK: Aiuti (come comune.ts)

let accentoFinanze = Color(hex: "#FF9500")
let verdeEntrata = Color(hex: "#34C759")
let arancioneAvviso = Color(hex: "#FF9F0A")

func coloreCat(_ id: String?) -> Color {
    let c = ["fisse": "#8E8E93", "casa": "#0A84FF", "auto": "#FF9500", "spesa": "#30B0C7", "trasporti": "#5E5CE6", "cibo": "#FF2D55", "cura": "#AF52DE", "svago": "#FFCC00", "acc": "#5AC8FA", "risp": "#2E7D32"]
    return Color(hex: c[id ?? ""] ?? "#8E8E93")
}
func nomePocket(_ id: String?) -> String {
    ["principale": "Principale", "contanti": "Contanti", "cassa": "Cassa", "fisse": "Fisse", "ing": "ING", "fondo": "Fondo", "cassa.vita": "Cassa · vita", "cassa.riserva": "Riserva", "cassa.desideri": "Desideri", "invest": "Trade Republic"][id ?? ""] ?? id ?? ""
}
private let nomiTipo: [String: String] = [
    "out": "Uscita",
    "in": "Entrata",
    "rimb": "Rimborso",
    "reso": "Reso",
    "giro": "Giroconto",
    "extra": "Ricarica extra",
]

private let emojiCategorie: [String: String] = [
    "fisse": "📄",
    "casa": "🏠",
    "auto": "🚗",
    "spesa": "🛒",
    "trasporti": "🚆",
    "cibo": "🍝",
    "cura": "🧼",
    "svago": "🎟️",
    "acc": "🏦",
    "risp": "🌱",
]

func etichettaTipo(_ t: String) -> String { nomiTipo[t] ?? t }
func emojiCat(_ id: String?) -> String { emojiCategorie[id ?? ""] ?? "•" }
func testoDa(_ c: Double) -> String { c == 0 ? "" : String(format: "%.2f", c / 100).replacingOccurrences(of: ".", with: ",") }
func pulisciImporto(_ v: String) -> String {
    var s = v.replacingOccurrences(of: ".", with: ",").filter { $0.isNumber || $0 == "," }
    if let i = s.firstIndex(of: ",") {
        let dopo = s[s.index(after: i)...].filter { $0 != "," }
        s = String(s[...i]) + String(dopo.prefix(2))
    }
    return s
}
private func parteData(_ iso: String) -> (String, Int, String, Int) {
    let (y, m, d) = Tempo.parti(iso)
    return (Tempo.settimanaBreve[Tempo.giornoSettimana(iso)], d, Tempo.mesiBrevi[max(0, m - 1)], y)
}
func gg(_ iso: String) -> String { let p = parteData(iso); return "\(p.0) \(p.1)" }
func gm(_ iso: String) -> String { let p = parteData(iso); return "\(p.1) \(p.2)" }
func glm(_ iso: String) -> String { let p = parteData(iso); return "\(p.0) \(p.1) \(p.2)" }
func glma(_ iso: String) -> String { let p = parteData(iso); return "\(p.1) \(p.2) \(p.3)" }
func plurale(_ n: Double, _ a: String, _ b: String) -> String { "\(Int(n)) \(Int(n) == 1 ? a : b)" }
func plurale(_ v: J, _ a: String, _ b: String) -> String { plurale(v.d, a, b) }
func dataUmana(_ iso: String) -> String { Tempo.etichetta(iso) }
func dataBreve(_ iso: String) -> String { Tempo.breve(iso) }
func nuovoIdLogica(_ p: String) -> String { Logica.s.chiama("ui.nuovoId", .str(p)).t }
func avviso(_ t: String, errore: Bool = false) { Logica.s.mostra(t, errore ? "errore" : "info") }
func celebra(_ t: String) { Logica.s.mostra(t, "festa") }

/// Riga di un blocco: titolo a sinistra, valore a destra, tocco opzionale.
struct RigaFin: View {
    let titolo: String
    var sotto: String? = nil
    var valore: String? = nil
    var coloreValore: Color? = nil
    var accento = false
    var freccia = false
    var azione: (() -> Void)? = nil

    var body: some View {
        let corpo = HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(titolo).font(.subheadline).foregroundStyle(accento ? accentoFinanze : Color.primary)
                if let sotto, !sotto.isEmpty { Text(sotto).font(.caption).foregroundStyle(Color.secondarioLife) }
            }
            Spacer(minLength: 8)
            if let valore { Text(valore).font(.subheadline).monospacedDigit().foregroundStyle(coloreValore ?? Color.primary).multilineTextAlignment(.trailing) }
            if freccia { Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(Color.terziarioLife) }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        if let azione {
            Button(action: azione) { corpo }.buttonStyle(.plain)
        } else {
            corpo
        }
    }
}

/// Blocco con etichetta in maiuscolo e nota a destra.
struct Blocco<Contenuto: View>: View {
    var eti: String? = nil
    var etiDx: String? = nil
    var tono: Color? = nil
    @ViewBuilder var contenuto: () -> Contenuto
    var body: some View {
        Carta {
            if eti != nil || etiDx != nil {
                HStack {
                    if let eti { Text(eti.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(tono ?? Color.secondarioLife) }
                    Spacer()
                    if let etiDx { Text(etiDx).font(.caption).monospacedDigit().foregroundStyle(Color.secondarioLife) }
                }
            }
            contenuto()
        }
    }
}

// MARK: - La schermata

struct VistaFinanze: View {
    private static var migrato = false
    init(scheda: String) { self.scheda = scheda }

    @ObservedObject private var logica = Logica.s
    @ObservedObject private var fogli = Fogli.s
    let scheda: String
    @State private var ciclo = ""
    @State private var filtro = "tutti"

    private let filtri = [("tutti", "Tutti"), ("out", "Uscite"), ("ecc", "Straordinari"), ("in", "Entrate"), ("extra", "Sforamenti"), ("altri", "Altri")]

    var body: some View {
        let _ = logica.versione
        return Pagina(colore: accentoFinanze) {

            if scheda == "movimenti" || scheda == "analisi" { selettoreCiclo }

            switch scheda {
            case "movimenti":
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(filtri, id: \.0) { f in
                            Pillola(testo: f.1, attiva: filtro == f.0, colore: accentoFinanze) {
                                withAnimation(.snappy(duration: 0.22)) { filtro = f.0 }
                            }
                        }
                    }
                }
                ListaMovimenti(indice: cicloCorrente, filtro: filtro)
            case "analisi":
                AnalisiFinanze(indice: cicloCorrente)
            case "altro":
                ImpostazioniFinanze()
            default:
                Riepilogo()
            }
        }
        .refreshable { Logica.s.sincronizza() }
        .toolbarTitleDisplayMode(.inlineLarge)
        .navigationTitle(scheda == "movimenti" ? "Movimenti" : scheda == "analisi" ? "Analisi" : scheda == "altro" ? "Altro" : "Finanze")
        .toolbar {
            Button { fogli.apri(.pocket) } label: { Image(systemName: "wallet.pass") }.accessibilityLabel("Saldi")
        }
        .onAppear {
            if !Self.migrato {
                Self.migrato = true
                fin("dati.migra")
            }
            if ciclo.isEmpty { ciclo = fin("calcolo.cicloDi").indice.t }
        }
    }

    private var cicloCorrente: String { ciclo.isEmpty ? fin("calcolo.cicloDi").indice.t : ciclo }

    private var selettoreCiclo: some View {
        let ora = fin("calcolo.cicloDi").indice.t
        let primo = fin("analisi.primoCiclo").indice.t
        let visto = fin("calcolo.spostaCiclo", .str(cicloCorrente), 0)
        return HStack {
            Button {
                toccoSelezione()
                withAnimation(.snappy(duration: 0.25)) {
                    ciclo = fin("calcolo.spostaCiclo", .str(cicloCorrente), -1).indice.t
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 40, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(StilePremuto())
            .disabled(cicloCorrente <= primo)
            Spacer()
            Button {
                toccoSelezione()
                withAnimation(.snappy(duration: 0.25)) { ciclo = ora }
            } label: {
                (Text(fin("calcolo.nomeCiclo", visto).t).font(.subheadline.weight(.semibold)).monospacedDigit()
                    + Text(cicloCorrente == ora ? " · in corso" : "").font(.subheadline).foregroundColor(Color.secondarioLife))
                    .contentTransition(.numericText())
            }
            .buttonStyle(StilePremuto())
            Spacer()
            Button {
                toccoSelezione()
                withAnimation(.snappy(duration: 0.25)) {
                    ciclo = fin("calcolo.spostaCiclo", .str(cicloCorrente), 1).indice.t
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 40, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(StilePremuto())
            .disabled(cicloCorrente >= ora)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
        .vetroLife(16)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 28)
                .onEnded { g in
                    guard abs(g.translation.width) > abs(g.translation.height) else { return }
                    if g.translation.width > 36, cicloCorrente > primo {
                        toccoSelezione()
                        withAnimation(.snappy(duration: 0.25)) {
                            ciclo = fin("calcolo.spostaCiclo", .str(cicloCorrente), -1).indice.t
                        }
                    } else if g.translation.width < -36, cicloCorrente < ora {
                        toccoSelezione()
                        withAnimation(.snappy(duration: 0.25)) {
                            ciclo = fin("calcolo.spostaCiclo", .str(cicloCorrente), 1).indice.t
                        }
                    }
                }
        )
        .tint(accentoFinanze)
    }
}

/// Apre il foglio giusto.
struct FoglioFinanzeVista: View {
    let foglio: FoglioFinanze
    var body: some View {
        switch foglio.tipo {
        case .movimento(let m, let t, let p): FoglioMovimento(movimento: m, tipoIniziale: t, preset: p)
        case .dettaglio(let id): FoglioDettaglio(id: id)
        case .arrivo(let v): FoglioArrivo(voce: v)
        case .categoria(let c, let m): FoglioCategoria(catId: c, mese: m)
        case .sub(let c, let s, let m): FoglioSub(catId: c, sub: s, mese: m)
        case .ricarica(let q): FoglioRicariche(quale: q)
        case .pocket: FoglioPocket()
        case .lista: FoglioLista()
        case .obiettivo:
            if fin("piano.eCuscinetto").vero { FoglioCuscinetto() } else { FoglioObiettivo() }
        case .paga(let d, let e): FoglioPaga(dataStip: d, entrata: e)
        case .stipendio: FoglioStipendio()
        case .previsto: FoglioRicorrente(genere: "previsto", esistente: nil)
        case .ricorrente(let g, let e): FoglioRicorrente(genere: g, esistente: e)
        case .chiusura: FoglioChiusura()
        case .perche(let m, let p, let s): FoglioPerche(m: m, piano: p, stipendioId: s)
        }
    }
}

// MARK: - Riepilogo: in FinanzeNuova.swift

func rigaElenco(data: String?, nome: String, nota: String? = nil, notaMale: Bool = false, cifra: String, coloreCifra: Color? = nil, smorzata: Bool = false, azione: @escaping () -> Void) -> some View {
    Button(action: azione) {
        HStack(spacing: 10) {
            if let data { Text(data).font(.caption).monospacedDigit().foregroundStyle(Color.secondarioLife).frame(width: 54, alignment: .leading) }
            VStack(alignment: .leading, spacing: 1) {
                Text(nome).font(.subheadline).lineLimit(1)
                if let nota, !nota.isEmpty { Text(nota).font(.caption).foregroundStyle(notaMale ? Color.pericoloLife : Color.secondarioLife).lineLimit(1) }
            }
            Spacer(minLength: 6)
            Text(cifra).font(.subheadline).monospacedDigit().foregroundStyle(coloreCifra ?? Color.primary)
        }
        .opacity(smorzata ? 0.55 : 1)
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
}

struct VistaPianoTravasi: View {
    let piano: J
    var fatto: (() -> Void)? = nil

    var body: some View {
        if piano.esito.t != "stipendio" {
            let f = piano.f
            let quando = f.tronca.vero ? "fino allo stipendio" : f.prepara.vero ? "settimana \(gg(f.da.t)) – \(gg(f.a.t))" : "fino a \(gg(f.a.t))"
            let esito = piano.esito.t
            if piano.mosse.list.isEmpty, esito != "non-basta" {
                let stretto = esito == "stretto"
                Carta {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: stretto ? "exclamationmark.circle.fill" : "checkmark.circle.fill").font(.title3).foregroundStyle(stretto ? arancioneAvviso : Color.successoLife)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Niente da spostare").font(.subheadline.weight(.semibold))
                            Text(stretto ? "ma fino allo stipendio sono \(euro(piano.razione)) al giorno" : "il Principale arriva \(f.tronca.vero ? "allo stipendio" : "a \(gg(f.a.t))")").font(.footnote).foregroundStyle(Color.secondarioLife)
                        }
                    }
                }
            } else {
                Blocco(eti: "Da spostare", etiDx: quando, tono: esito == "non-basta" ? .pericoloLife : esito == "stretto" ? arancioneAvviso : nil) {
                    ForEach(piano.mosse.list, id: \.self) { m in mossa(m) }
                    if esito == "non-basta" {
                        Label {
                            Text("Mancano \(euro(piano.manca, tondo: true))").fontWeight(.semibold) + Text(" anche con tutta la Cassa. ") + Text("O li prendi dalla Riserva, o stringi a \(euro(piano.razioneMinima)) al giorno.").foregroundColor(Color.secondarioLife)
                        } icon: { Image(systemName: "exclamationmark.octagon") }
                        .font(.footnote)
                        .foregroundStyle(Color.pericoloLife)
                    } else {
                        HStack {
                            Text("\(euro(piano.razione)) al giorno fino allo stipendio").foregroundStyle(esito == "stretto" ? arancioneAvviso : Color.primary)
                            Spacer()
                            Text("La Riserva non si tocca").foregroundStyle(Color.secondarioLife)
                        }
                        .font(.footnote)
                    }
                    if !piano.mosse.list.isEmpty {
                        PulsantePieno(testo: "Fatto su Revolut", colore: accentoFinanze) {
                            fin("travasi.eseguiTravasi", piano)
                            celebra("Travasi registrati")
                            fatto?()
                        }
                    }
                }
            }
        }
    }

    private func mossa(_ m: J) -> some View {
        let da = m.da.t
        return HStack(spacing: 8) {
            scatola(nomePocket(da), piano.dopo[da], piano.prima[da], tinta: false)
            VStack(spacing: 0) {
                Text(euro(m.imp, tondo: true)).font(.caption.weight(.semibold)).monospacedDigit()
                Image(systemName: "arrow.right")
            }
            .foregroundStyle(accentoFinanze)
            scatola(nomePocket(m.a.t), piano.dopo[m.a.t], piano.prima[m.a.t], tinta: true)
        }
    }

    private func scatola(_ n: String, _ dopo: J, _ prima: J, tinta: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(n).font(.caption2).foregroundStyle(Color.secondarioLife)
            Text(euro(dopo)).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text("era \(euro(prima))").font(.caption2).foregroundStyle(Color.terziarioLife).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(tinta ? accentoFinanze.opacity(0.12) : Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - Movimenti

struct RigaMovimento: View {
    let m: J
    var catNome: String? = nil
    var importoEffettivo: Double? = nil
    var origineNota: String? = nil

    var body: some View {
        let tipo = m.tipo.t
        let nomeCat = catNome ?? fin("dati.categoriaPerId", m.cat).nome.str
        let eff = importoEffettivo ?? (tipo == "out" ? fin("calcolo.importoEffettivo", m).d : m.imp.d)
        let notaOrigine: String? = {
            if let origineNota { return origineNota.isEmpty ? nil : origineNota }
            guard m.rif.vero else { return nil }
            return fin("dati.movimentiVivi").list.first { $0.id == m.rif }?.nota.str
        }()
        let segno = ["in": "+", "out": "−", "extra": "−", "giro": "", "rimb": "+", "reso": "+"][tipo] ?? "−"
        let tinta: Color = tipo == "out" ? coloreCat(m.cat.str) : tipo == "in" ? verdeEntrata : tipo == "extra" ? .pericoloLife : Color(hex: "#8E8E93")
        let simbolo = tipo == "out" ? emojiCat(m.cat.str) : tipo == "in" ? "↓" : tipo == "extra" ? "!" : tipo == "giro" ? "⇄" : "↩"
        let entra = ["in", "rimb", "reso"].contains(tipo)
        Button {
            tocco()
            Fogli.s.apri(.dettaglio(m.id.t))
        } label: {
            HStack(spacing: 10) {
                Text(simbolo).font(.subheadline).foregroundStyle(tinta).frame(width: 32, height: 32).background(tinta.opacity(0.18), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(m.nota.vero ? m.nota.t : etichettaTipo(tipo)).font(.subheadline.weight(.medium)).lineLimit(1)
                        if tipo == "out", m.ecc.vero { etichetta("straordinaria", arancioneAvviso) }
                        if tipo == "extra" { etichetta("sforamento", .pericoloLife) }
                        if m.rivedi.vero { etichetta("da rivedere", Color(hex: "#AF52DE")) }
                    }
                    Text(descrivi(tipo, nomeCat, notaOrigine)).font(.caption).foregroundStyle(Color.secondarioLife).lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(segno)\(euro(tipo == "out" ? eff : m.imp.d))").font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(entra ? verdeEntrata : Color.primary)
                    if tipo == "out", eff != m.imp.d { Text("lordo \(euro(m.imp))").font(.caption2).foregroundStyle(Color.secondarioLife) }
                }
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(StilePremuto())
        .contextMenu {
            Button { Fogli.s.apri(.dettaglio(m.id.t)) } label: { Label("Apri", systemImage: "arrow.up.forward.square") }
            Button { Fogli.s.apri(.movimento(m, tipo, nil)) } label: { Label("Modifica", systemImage: "pencil") }
            Button {
                Fogli.s.apri(.movimento(nil, tipo, ["imp": m.imp, "nota": m.nota, "cat": m.cat, "sub": m.sub, "pocket": m.pocket, "pocketTo": m.pocketTo]))
            } label: { Label("Duplica a oggi", systemImage: "plus.square.on.square") }
            Button { UIPasteboard.general.string = euro(m.imp) } label: { Label("Copia l'importo", systemImage: "doc.on.doc") }
            Button(role: .destructive) { fin("dati.eliminaMovimento", m.id) } label: { Label("Elimina", systemImage: "trash") }
        }
    }

    private func etichetta(_ t: String, _ c: Color) -> some View {
        Text(t).font(.caption2.weight(.medium)).foregroundStyle(c).padding(.horizontal, 5).padding(.vertical, 1).background(c.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
    }

    private func descrivi(_ t: String, _ nomeCat: String?, _ notaOrigine: String?) -> String {
        switch t {
        case "out": return (nomeCat ?? "—") + (m.sub.vero ? " · \(m.sub.t)" : "")
        case "in": return "Entrata"
        case "giro": return "Giroconto tra pocket"
        case "extra": return "Ricarica fuori budget"
        default: return etichettaTipo(t) + (notaOrigine.map { " → \($0)" } ?? " · non agganciato")
        }
    }
}

struct ListaMovimenti: View {
    let indice: String
    let filtro: String

    private struct GruppoGiorno: Identifiable {
        let giorno: String
        let movs: [J]
        let netto: Double
        var id: String { giorno }
    }

    var body: some View {
        let stato = fin("dati.stato")
        let ciclo = fin("analisi.cicloPerIndice", .str(indice))
        let da = ciclo["da"].t
        let a = ciclo["a"].t

        var catsPerId: [String: String] = [:]
        for c in stato.cats.list {
            if let id = c.id.str, let nome = c.nome.str { catsPerId[id] = nome }
        }

        var rimborsiPerRif: [String: Double] = [:]
        var notaPerId: [String: String] = [:]
        var delCiclo: [J] = []
        for m in stato.movs.list where !m.del.vero {
            let id = m.id.t
            notaPerId[id] = m.nota.t
            let tipo = m.tipo.t
            if (tipo == "rimb" || tipo == "reso"), let rif = m.rif.str, !rif.isEmpty {
                rimborsiPerRif[rif, default: 0] += m.imp.d
            }
            let d = m.data.t
            if d >= da && d <= a {
                delCiclo.append(m)
            }
        }
        delCiclo.sort { x, y in
            if x.data.t != y.data.t { return x.data.t > y.data.t }
            return x.ts.d > y.ts.d
        }

        let filtrati: [J]
        switch filtro {
        case "altri": filtrati = delCiclo.filter { ["giro", "rimb", "reso"].contains($0.tipo.t) }
        case "ecc": filtrati = delCiclo.filter { $0.tipo.t == "out" && $0.ecc.vero }
        case "out": filtrati = delCiclo.filter { $0.tipo.t == "out" && !$0.ecc.vero }
        case "tutti": filtrati = delCiclo
        default: filtrati = delCiclo.filter { $0.tipo.t == filtro }
        }

        func eff(_ m: J) -> Double {
            m.tipo.t == "out" ? max(0, m.imp.d - (rimborsiPerRif[m.id.t] ?? 0)) : m.imp.d
        }

        var gruppi: [GruppoGiorno] = []
        var correnti: [J] = []
        var giornoCorrente = ""
        var nettoCorrente = 0.0
        var totaleNetto = 0.0

        func chiudi() {
            guard !giornoCorrente.isEmpty else { return }
            gruppi.append(GruppoGiorno(giorno: giornoCorrente, movs: correnti, netto: nettoCorrente))
            correnti = []
            nettoCorrente = 0
        }

        for m in filtrati {
            let g = m.data.t
            if g != giornoCorrente {
                chiudi()
                giornoCorrente = g
            }
            correnti.append(m)
            let d = m.tipo.t == "in" ? m.imp.d : (m.tipo.t == "out" && !m.ecc.vero ? -eff(m) : 0)
            nettoCorrente += d
            totaleNetto += d
        }
        chiudi()

        return Group {
            if gruppi.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "tray")
                        .font(.system(size: 30, weight: .medium))
                        .foregroundStyle(accentoFinanze)
                        .frame(width: 60, height: 60)
                        .background(accentoFinanze.opacity(0.14), in: Circle())
                    Text("Nessun movimento")
                        .font(.headline)
                    Text("Col + qui in basso ne registri uno.")
                        .font(.subheadline)
                        .foregroundStyle(Color.secondarioLife)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
            } else {
                HStack {
                    Text(plurale(Double(filtrati.count), "movimento", "movimenti"))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.secondarioLife)
                        .contentTransition(.numericText())
                    Spacer()
                    if totaleNetto != 0 {
                        Text(euro(totaleNetto, segno: true))
                            .font(.footnote.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(totaleNetto > 0 ? verdeEntrata : Color.secondarioLife)
                            .contentTransition(.numericText())
                    }
                }
                .padding(.horizontal, 4)

                ForEach(gruppi) { g in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(dataUmana(g.giorno).maiuscola).font(.footnote.weight(.semibold)).foregroundStyle(Color.secondarioLife)
                            Spacer()
                            if g.netto != 0 { Text(euro(g.netto, segno: true)).font(.footnote).monospacedDigit().foregroundStyle(g.netto > 0 ? verdeEntrata : Color.secondarioLife) }
                        }
                        .padding(.horizontal, 4)
                        Carta(padding: 12) {
                            ForEach(Array(g.movs.enumerated()), id: \.element.id) { i, m in
                                if i > 0 { Divider().padding(.leading, 42) }
                                RigaMovimento(
                                    m: m,
                                    catNome: m.cat.str.flatMap { catsPerId[$0] },
                                    importoEffettivo: eff(m),
                                    origineNota: m.rif.str.flatMap { notaPerId[$0] } ?? ""
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Grafici

struct GraficoBarre: View {
    let valori: [Double]
    let etichette: [String]
    var evidenzia = -1
    var retta: Double? = nil
    var colore: Color = accentoFinanze
    var body: some View {
        Chart {
            ForEach(valori.indices, id: \.self) { i in
                BarMark(x: .value("Ciclo", "\(i)·\(etichette.indices.contains(i) ? etichette[i] : "")"), y: .value("Euro", valori[i] / 100))
                    .foregroundStyle(i == evidenzia ? colore : Color.secondary.opacity(0.35))
                    .cornerRadius(5)
            }
            if let retta {
                RuleMark(y: .value("Budget", retta / 100)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4])).foregroundStyle(Color.secondary)
            }
        }
        .chartXAxis {
            AxisMarks { v in
                AxisValueLabel {
                    if let s = v.as(String.self) { Text(s.split(separator: "·").last.map(String.init)?.uppercased() ?? "").font(.caption2) }
                }
            }
        }
        .chartYAxis(.hidden)
        .frame(height: 140)
    }
}

struct GraficoCumulato: View {
    let cum: [Double]
    let budget: Double
    let giornoOggi: Int?
    let giorniMese: Int
    let punti: [J]
    var body: some View {
        let fino = min(giornoOggi ?? giorniMese, giorniMese)
        let sopra = budget > 0 && giornoOggi != nil && fino > 0 && fino <= cum.count && cum[fino - 1] > budget * Double(fino) / Double(max(1, giorniMese))
        let colore: Color = sopra ? .pericoloLife : .successoLife
        return Chart {
            if budget > 0 {
                LineMark(x: .value("Giorno", 1), y: .value("Piano", 0), series: .value("s", "piano")).foregroundStyle(Color.secondary).lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 5]))
                LineMark(x: .value("Giorno", giorniMese), y: .value("Piano", budget / 100), series: .value("s", "piano")).foregroundStyle(Color.secondary).lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 5]))
            }
            ForEach(0..<min(fino, cum.count), id: \.self) { i in
                AreaMark(x: .value("Giorno", i + 1), y: .value("Euro", cum[i] / 100)).foregroundStyle(colore.opacity(0.15))
                LineMark(x: .value("Giorno", i + 1), y: .value("Euro", cum[i] / 100), series: .value("s", "speso")).foregroundStyle(colore).lineStyle(StrokeStyle(lineWidth: 2.5))
            }
            ForEach(punti, id: \.self) { p in
                PointMark(x: .value("Giorno", p.giorno.int ?? 1), y: .value("Euro", p["y"].d / 100)).foregroundStyle(arancioneAvviso)
            }
        }
        .chartYAxis { AxisMarks(position: .trailing) }
        .frame(height: 170)
    }
}

struct GraficoFondo: View {
    let punti: [J]
    let target: Double
    var body: some View {
        let reali = punti.enumerated().filter { !$0.element.reale.isNull }
        let indietro = reali.last.map { $0.element.reale.d < $0.element.piano.d } ?? false
        let colore: Color = indietro ? arancioneAvviso : .successoLife
        return Chart {
            RuleMark(y: .value("Traguardo", target / 100)).foregroundStyle(accentoFinanze).lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
            ForEach(punti.indices, id: \.self) { i in
                LineMark(x: .value("i", i), y: .value("Piano", punti[i].piano.d / 100), series: .value("s", "piano")).foregroundStyle(Color.secondary).lineStyle(StrokeStyle(lineWidth: 2, dash: [3, 4]))
            }
            ForEach(reali, id: \.offset) { r in
                LineMark(x: .value("i", r.offset), y: .value("Reale", r.element.reale.d / 100), series: .value("s", "reale")).foregroundStyle(colore).lineStyle(StrokeStyle(lineWidth: 2.5))
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { v in
                AxisValueLabel {
                    if let i = v.as(Int.self), punti.indices.contains(i) {
                        let q = punti[i].quando.t
                        Text("\(q.dropFirst(5).prefix(2))/\(q.dropFirst(2).prefix(2))").font(.caption2)
                    }
                }
            }
        }
        .frame(height: 170)
    }
}

// MARK: - Analisi: in FinanzeNuova.swift

// MARK: - Movimento

struct FoglioMovimento: View {
    let movimento: J?
    let tipoIniziale: String
    let preset: J?
    @State private var b: J = .null
    @State private var testo = ""
    @State private var manuale = false
    @State private var auto = false
    @State private var inLista = false
    @State private var inAttesa: (imp: Int, ecc: Bool)?
    @FocusState private var fuoco: Bool
    @Environment(\.dismiss) private var chiudi

    private var nuovo: Bool { movimento == nil }
    private var tipo: String { b.tipo.t }
    private var doppio: Bool { tipo == "giro" || tipo == "extra" }

    private let segnaposto = ["out": "Cosa hai pagato?", "in": "Da dove arriva?", "rimb": "Chi ti ha rimborsato?", "reso": "Cosa hai reso?", "giro": "Da quale a quale pocket?", "extra": "Da quale carta?"]

    private func predefiniti(_ t: String) -> (J, J) {
        switch t {
        // Dal 10 dicembre lo sforamento esce dalla busta riserva della Cassa (la busta la mette `bustaDi`)
        case "extra": return (fin("calcolo.conBuste").vero ? "cassa" : "ing", "principale")
        case "giro": return ("cassa", "principale")
        default: return ("principale", nil)
        }
    }

    private var pockets: [J] { fin("dati.stato").pockets.list.filter { !$0.archiviato.vero } }

    private var valido: Bool {
        centesimi(testo) != nil
            && (doppio || !b.nota.t.trimmingCharacters(in: .whitespaces).isEmpty)
            && !(tipo == "out" && !b.cat.vero)
            && !(doppio && (!b.pocket.vero || !b.pocketTo.vero || b.pocket == b.pocketTo))
            && b.data.vero
    }

    var body: some View {
        NavigationStack {
            Group {
                if inLista, let attesa = inAttesa { faseLista(attesa) } else { modulo }
            }
            .navigationTitle(inLista ? "Era in lista?" : !nuovo ? "Modifica" : tipo == "out" ? "Nuova uscita" : tipo == "in" ? "Nuova entrata" : "Nuovo movimento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annulla") { chiudi() } } }
        }
        .onAppear(perform: carica)
    }

    private func carica() {
        guard b.isNull else { return }
        if let movimento {
            b = movimento
            manuale = movimento.cat.vero
        } else {
            let (da, a) = predefiniti(tipoIniziale)
            var n: J = ["id": .str(nuovoIdLogica("m")), "tipo": .str(tipoIniziale), "imp": 0, "nota": "", "cat": nil, "sub": nil, "rif": nil, "ecc": false, "data": Logica.s.chiama("ui.oggiISO"), "rimborsoDi": nil, "pocket": da, "pocketTo": a, "busta": tipoIniziale == "extra" && da.t == "cassa" ? "riserva" : nil]
            for (k, v) in preset?.dict ?? [:] { n[k] = v }
            b = n
            manuale = preset?.cat.vero ?? false
        }
        testo = testoDa(b.imp.d)
        fuoco = true
        // (mentre il foglio sta ancora salendo il fuoco non attacca: si ripete appena è su,
        // così la tastiera dei numeri c'è sempre, anche arrivando da un widget)
        if nuovo { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { fuoco = true } }
    }

    private var modulo: some View {
        Form {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(fin("dati.TIPI").dict.keys).sorted { ordineTipo($0) < ordineTipo($1) }, id: \.self) { k in
                            Pillola(testo: etichettaTipo(k), attiva: tipo == k, colore: k == "out" ? .pericoloLife : k == "in" ? .successoLife : accentoFinanze) { cambiaTipo(k) }
                        }
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    TextField("0,00", text: $testo)
                        .keyboardType(.decimalPad)
                        .focused($fuoco)
                        .font(.system(size: 44, weight: .semibold))
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                        .foregroundStyle(["in", "rimb", "reso"].contains(tipo) ? verdeEntrata : Color.primary)
                        .onChange(of: testo) { _, v in
                            let p = pulisciImporto(v)
                            if p != v { testo = p }
                        }
                    Text("€").font(.title2).foregroundStyle(Color.secondarioLife)
                }
                TextField(segnaposto[tipo] ?? "Nota", text: Binding(get: { b.nota.t }, set: { cambiaNota($0) }))
            }
            if tipo == "out" {
                Section {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                        ForEach(fin("dati.stato").cats.list, id: \.id) { c in
                            let scelta = b.cat == c.id
                            Button {
                                tocco()
                                b["cat"] = c.id
                                b["sub"] = nil
                                auto = false
                                manuale = true
                            } label: {
                                VStack(spacing: 3) {
                                    Text(fin("dati.emojiCat", c.id).t).font(.title3)
                                    Text(c.nome.t).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(scelta ? coloreCat(c.id.str).opacity(0.18) : Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(scelta ? coloreCat(c.id.str) : .clear))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text("Categoria")
                } footer: {
                    if auto { Text("Assegnata in automatico dalla nota: toccane un'altra per cambiarla.") }
                }
                let sotto = fin("dati.categoriaPerId", b.cat).sub.list
                if !sotto.isEmpty {
                    Section("Sottocategoria") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(sotto, id: \.self) { s in
                                    Pillola(testo: s.t, attiva: b.sub == s, colore: accentoFinanze) {
                                        b["sub"] = b.sub == s ? nil : s
                                        manuale = true
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if tipo == "rimb" || tipo == "reso" {
                Section {
                    let recenti = fin("dati.movimentiVivi").list.filter { $0.tipo.t == "out" }.sorted { $0.data.t == $1.data.t ? $0.ts.d > $1.ts.d : $0.data.t > $1.data.t }.prefix(12)
                    if recenti.isEmpty {
                        Text("Nessuna spesa recente da agganciare.").font(.footnote).foregroundStyle(Color.secondarioLife)
                    }
                    ForEach(Array(recenti), id: \.id) { m in
                        Button { b["rif"] = b.rif == m.id ? nil : m.id } label: {
                            HStack {
                                Text("\(m.nota.t) · \(euro(m.imp))").font(.subheadline).foregroundStyle(Color.primary).lineLimit(1)
                                Spacer()
                                if b.rif == m.id { Image(systemName: "checkmark").foregroundStyle(accentoFinanze) }
                            }
                        }
                    }
                } header: {
                    Text("Aggancia alla spesa")
                } footer: {
                    Text("Senza aggancio il rimborso abbassa il totale ma non si sa da quale spesa venga.")
                }
            }
            Section(doppio ? "Da quale pocket esce" : tipo == "in" ? "Su quale pocket entra" : "Da quale pocket") {
                sceltaPocket(escludi: nil, valore: b.pocket) { v in
                    b["pocket"] = v
                    if doppio, b.pocketTo == v {
                        b["pocketTo"] = pockets.first { $0.id != v && $0.id.t == "principale" }?.id ?? pockets.first { $0.id != v }?.id ?? nil
                    }
                }
            }
            if doppio {
                Section("E su quale entra") {
                    sceltaPocket(escludi: b.pocket, valore: b.pocketTo) { b["pocketTo"] = $0 }
                }
            }
            Section {
                DatePicker("Data", selection: Binding(get: { Tempo.istante(b.data.str ?? Tempo.oggi(), "12:00") }, set: { b["data"] = .str(Tempo.dataRoma($0)) }), displayedComponents: .date)
                if tipo == "in" {
                    Toggle(isOn: Binding(get: { b.stip.vero }, set: { b["stip"] = .bool($0) })) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("È lo stipendio")
                            Text(b.stip.vero ? "Alla conferma si apre la checklist dei travasi." : "Il ciclo parte da questa data.").font(.caption).foregroundStyle(Color.secondarioLife)
                        }
                    }
                }
            }
            .environment(\.timeZone, Tempo.roma)
            if tipo == "out" {
                Section {} footer: {
                    Text("Ordinaria: capita spesso, conta nel budget. Straordinaria: una volta tanto, fuori dal budget.")
                }
            }
        }
        .fondoLife()
        .environment(\.timeZone, Tempo.roma)
        // Salva sta sempre a portata di dito, sopra la tastiera: prima era in fondo al modulo, nascosto
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 8) {
                if tipo == "out" {
                    PulsantePieno(testo: "Ordinaria", colore: accentoFinanze) { salva(false) }
                    PulsantePieno(testo: "Straordinaria", colore: Color(hex: "#FF9F0A").opacity(0.8)) { salva(true) }
                } else {
                    PulsantePieno(testo: "Salva", colore: accentoFinanze) { salva(false) }
                }
            }
            .disabled(!valido)
            .opacity(valido ? 1 : 0.4)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }

    private func ordineTipo(_ k: String) -> Int { ["out", "in", "rimb", "reso", "giro", "extra"].firstIndex(of: k) ?? 9 }

    private func sceltaPocket(escludi: J?, valore: J, _ scegli: @escaping (J) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(pockets.filter { escludi == nil || $0.id != escludi }, id: \.id) { p in
                    Pillola(testo: p.nome.t, attiva: valore == p.id, colore: accentoFinanze) { scegli(p.id) }
                }
            }
        }
    }

    private func cambiaTipo(_ t: String) {
        let (da, a) = predefiniti(t)
        b["tipo"] = .str(t)
        b["busta"] = t == "extra" && da.t == "cassa" ? "riserva" : nil
        b["cat"] = nil
        b["sub"] = nil
        b["rif"] = nil
        b["pocket"] = da
        b["pocketTo"] = a
        auto = false
        manuale = false
    }

    /// La categoria proposta dalla nota (per un'uscita nuova, finché non l'hai scelta tu).
    private func cambiaNota(_ v: String) {
        b["nota"] = .str(v)
        guard tipo == "out", nuovo, !manuale else { return }
        let g = Logica.s.chiama("finanze.indovina", .str(v))
        if !g.isNull {
            b["cat"] = g.cat
            b["sub"] = g.sub
            auto = true
        } else if auto {
            b["cat"] = nil
            b["sub"] = nil
            auto = false
        }
    }

    private func scrivi(_ imp: Int, _ ecc: Bool, extra: [String: J] = [:]) {
        var m = b
        for (k, v) in extra { m[k] = v }
        m["imp"] = .n(imp)
        m["ecc"] = .bool(tipo == "out" ? ecc : false)
        fin("dati.salvaMovimento", m)
        if manuale, b.nota.vero, b.cat.vero { fin("dati.impara", b.nota, b.cat, b.sub) }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        avviso(nuovo ? "Registrato." : "Aggiornato.")
        if tipo == "in", b.stip.vero {
            Fogli.s.apri(.paga(b.data.t, Double(imp)))
        } else {
            chiudi()
        }
    }

    private func salva(_ ecc: Bool) {
        guard let imp = centesimi(testo) else { return avviso("Manca l'importo.", errore: true) }
        if tipo == "out", !b.cat.vero { return avviso("Manca la categoria.", errore: true) }
        let st = fin("dati.stato")
        let soglia = st.soglie.fuoriPiano.num ?? fin("dati.SOGLIE_PREDEFINITE").fuoriPiano.d
        if nuovo, tipo == "out", !b.pian.vero, !b.lista.vero, b.cat.t != "spesa", Double(imp) >= soglia {
            inAttesa = (imp, ecc)
            inLista = true
            return
        }
        scrivi(imp, ecc)
    }

    private func faseLista(_ attesa: (imp: Int, ecc: Bool)) -> some View {
        let q = fin("piano.quotaDi")
        let gq = q.quota.d > 0 ? Double(attesa.imp) / q.quota.d : 0
        let adesso = Date().timeIntervalSince1970 * 1000
        var candidate: [J] = []
        for v in fin("dati.vociLista").list {
            var c = v
            let vista = fin("dati.statoVoce", v, .num(adesso))
            c["vista"] = vista
            let stato = vista.t
            if stato == "attesa" || stato == "sbloccata" {
                candidate.append(c)
            }
        }
        let impAtteso = Double(attesa.imp)
        candidate.sort { abs($0.imp.d - impAtteso) < abs($1.imp.d - impAtteso) }
        return Pagina {
            VStack(spacing: 4) {
                Text(euro(Double(attesa.imp))).font(.system(size: 42, weight: .semibold)).monospacedDigit()
                Text("\(gq >= 1 ? "\(String(format: "%.1f", gq).replacingOccurrences(of: ".", with: ",")) giorni di quota" : "il \(Int((gq * 100).rounded()))% della quota di oggi") · quota \(euro(q.quota))/g").font(.footnote).foregroundStyle(Color.secondarioLife)
            }
            .frame(maxWidth: .infinity)
            if !candidate.isEmpty {
                Sezione("Dalla lista") {
                    Carta(padding: 12) {
                        ForEach(candidate, id: \.id) { v in
                            RigaFin(titolo: v.nome.t, sotto: v.vista.t == "sbloccata" ? "sbloccata" : "in attesa", valore: euro(v.imp)) {
                                fin("dati.cambiaStatoVoce", v.id, "comprata")
                                scrivi(attesa.imp, attesa.ecc, extra: ["lista": v.id, "fuoriPiano": false])
                            }
                        }
                    }
                }
                Text("Una voce in lista da almeno ventiquattro ore è il piano, non uno strappo: la spesa resta dentro.").font(.caption).foregroundStyle(Color.secondarioLife)
            }
            HStack(spacing: 8) {
                PulsantePieno(testo: "Mettila in lista", colore: Color(uiColor: .systemGray)) {
                    fin("dati.salvaVoce", ["id": .str(nuovoIdLogica("w")), "nome": .str(b.nota.t.isEmpty ? "Spesa" : b.nota.t), "imp": .n(attesa.imp)])
                    avviso("In lista. Sbloccata fra 24 ore.")
                    chiudi()
                }
                PulsantePieno(testo: "No, registra", colore: accentoFinanze) { scrivi(attesa.imp, attesa.ecc, extra: ["fuoriPiano": true]) }
            }
            Text("«No, registra» la segna fuori piano. Non è un rimprovero: è l'unica voce su cui si può fare qualcosa, e per farci qualcosa deve essere contata.").font(.caption).foregroundStyle(Color.secondarioLife)
            Button("Torna indietro") { inLista = false }.frame(maxWidth: .infinity)
        }
    }
}

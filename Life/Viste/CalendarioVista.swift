import SwiftUI

// Il calendario: i giorni scorrono sotto il dito, la griglia è una sola, gli eventi hanno i colori di Windows.

let margineOreCalendario: CGFloat = 50

extension Color {
    /// Un rosso solo in tutto il Calendario: lo stesso dell'app, dei pulsanti e della barra.
    static let rossoCalendario = Color(hex: Modulo.calendario.colore)
}

/// Il giorno guardato, lo zoom delle ore e i dati già pronti per ogni giorno.
final class StatoCalendario: ObservableObject {
    static let s = StatoCalendario()

    @Published var ancora: String?
    @Published var altezzaOra: CGFloat = {
        let v = UserDefaults.standard.double(forKey: "calendario.altezzaOra")
        return v > 0 ? v : 60
    }() {
        didSet { UserDefaults.standard.set(altezzaOra, forKey: "calendario.altezzaOra") }
    }

    /// Com'erano le date in ogni vista: solo la settimana o tutto il mese. Il Mese parte aperto, le altre chiuse.
    static func meseAperto(_ modo: String) -> Bool {
        UserDefaults.standard.object(forKey: "calendario.meseAperto.\(modo)") as? Bool ?? (modo == "month")
    }
    static func ricorda(meseAperto a: Bool, _ modo: String) { UserDefaults.standard.set(a, forKey: "calendario.meseAperto.\(modo)") }

    /// La luce della pagina: il colore che occupa più ore nel giorno, e più è pieno più si vede.
    func luce(_ g: String) -> (colore: Color, forza: Double) {
        var minuti: [String: Int] = [:]
        for b in giorno(g).blocchi { if let e = b.evento { minuti[colore(e) ?? "", default: 0] += max(0, b.fine - b.inizio) } }
        guard let primo = minuti.max(by: { ($0.value, $0.key) < ($1.value, $1.key) }) else { return (.rossoCalendario, 0.5) }
        return (Color.life(primo.key), 0.6 + 0.5 * min(1, Double(minuti.values.reduce(0, +)) / 480))
    }

    /// Il primo giorno in vista all'apertura.
    func partenza(_ modo: String) -> String {
        let g = ancora ?? Tempo.oggi()
        return modo == "week" ? Tempo.lunediDi(g) : g
    }

    struct Giorno {
        var blocchi: [BloccoEvento] = []
        var interi: [VoceIntera] = []
        var eventi: [J] = []
        var tasks: [J] = []
        var haQualcosa: Bool { !blocchi.isEmpty || !interi.isEmpty }
    }

    private var versioneDati = -1
    private var versioneTraining = -1
    private var conPromemoria = true
    private var finestra: ClosedRange<String>?
    private var perGiorno: [String: [J]] = [:]
    private var taskPerGiorno: [String: [J]] = [:]
    private var pronti: [String: Giorno] = [:]
    private(set) var colori: [String: String] = [:]

    /// Le sedute del Training hanno il colore della loro categoria; gli altri quello del calendario.
    func colore(_ e: J) -> String? { e.colore.str ?? colori[e.subscription_id.t] }

    /// Tre mesi prima e dopo: il resto si carica quando ci arrivi.
    private func prepara(_ g: String) {
        let da = Tempo.piuGiorni(g, -92)
        let a = Tempo.piuGiorni(g, 92)
        let (x, _) = Tempo.intervallo(da)
        let (_, y) = Tempo.intervallo(a)
        colori = Dictionary(Azioni.sorgenti.map { ($0.id, $0.colore) }, uniquingKeysWith: { p, _ in p })
        var mappa: [String: [J]] = [:]
        for e in Azioni.eventi(da: x, a: y) {
            guard var d = Tempo.dataRoma(e.start_at.str), let f = Tempo.data(e.end_at.str) else { continue }
            let ultimo = Tempo.dataRoma(f.addingTimeInterval(-1))
            if d < da { d = da }
            var passi = 0
            while d <= ultimo, d <= a, passi < 200 {
                mappa[d, default: []].append(e)
                d = Tempo.piuGiorni(d, 1)
                passi += 1
            }
        }
        var compiti: [String: [J]] = [:]
        if Preferenze.s.promemoriaInCalendario {
            for t in Azioni.tasks where t.deleted_at.isNull {
                if let d = Azioni.giorno(t) { compiti[d, default: []].append(t) }
            }
        }
        perGiorno = mappa
        taskPerGiorno = compiti
        pronti = [:]
        finestra = da...a
    }

    func giorno(_ g: String) -> Giorno {
        if versioneDati != Archivio.s.versione || versioneTraining != Logica.s.versione || conPromemoria != Preferenze.s.promemoriaInCalendario {
            versioneDati = Archivio.s.versione
            versioneTraining = Logica.s.versione
            conPromemoria = Preferenze.s.promemoriaInCalendario
            finestra = nil
        }
        if finestra?.contains(g) != true { prepara(g) }
        if let p = pronti[g] { return p }
        let eventi = perGiorno[g] ?? []
        let tasks = taskPerGiorno[g] ?? []
        let (x, y) = Tempo.intervallo(g)
        var voci: [BloccoEvento] = []
        var interi: [VoceIntera] = []
        for e in eventi {
            if e.all_day.vero {
                interi.append(VoceIntera(id: "e:\(e.id.t)", titolo: Lezione.di(e)?.titolo ?? e.summary.t, colore: colore(e), evento: e, task: nil))
            } else {
                let dentroInizio = e.start_at.t < x ? 0 : minutiCalendario(Tempo.oraRoma(e.start_at.str) ?? "00:00")
                let dentroFine = e.end_at.t >= y ? 24 * 60 : minutiCalendario(Tempo.oraRoma(e.end_at.str) ?? "23:59")
                voci.append(BloccoEvento(id: "e:\(e.id.t)", inizio: dentroInizio, fine: dentroFine, evento: e, task: nil))
            }
        }
        for t in tasks {
            if t.due_has_time.vero, let o = Azioni.ora(t) {
                let m = minutiCalendario(o)
                voci.append(BloccoEvento(id: "t:\(t.id.t)", inizio: m, fine: m + 30, evento: nil, task: t))
            } else {
                interi.append(VoceIntera(id: "t:\(t.id.t)", titolo: t.title.t, colore: nil, evento: nil, task: t))
            }
        }
        let g2 = Giorno(blocchi: disponi(voci), interi: interi, eventi: eventi, tasks: tasks)
        pronti[g] = g2
        return g2
    }
}

func minutiCalendario(_ hhmm: String) -> Int {
    let p = hhmm.split(separator: ":").map { Int($0) ?? 0 }
    return (p.first ?? 0) * 60 + (p.count > 1 ? p[1] : 0)
}

struct VoceIntera: Identifiable {
    let id: String
    let titolo: String
    let colore: String?
    let evento: J?
    let task: J?
}

struct BloccoEvento: Identifiable {
    let id: String
    let inizio: Int
    let fine: Int
    let evento: J?
    let task: J?
    var colonna = 0
    var colonne = 1
    var larghezza = 1
    /// Sotto questa durata il blocco si disegna comunque leggibile: conta anche per le sovrapposizioni.
    var fineVisiva: Int { max(fine, inizio + 25) }
}

/// Colonne per gli eventi sovrapposti; ogni evento si allarga nelle colonne libere alla sua destra.
private func disponi(_ voci: [BloccoEvento]) -> [BloccoEvento] {
    let ordinati = voci.sorted { $0.inizio == $1.inizio ? $0.fine > $1.fine : $0.inizio < $1.inizio }
    var out: [BloccoEvento] = []
    var gruppo: [BloccoEvento] = []
    var fineGruppo = -1
    func chiudi() {
        let n = max(1, (gruppo.map(\.colonna).max() ?? 0) + 1)
        for i in gruppo.indices {
            gruppo[i].colonne = n
            var l = 1
            while gruppo[i].colonna + l < n, !gruppo.contains(where: { $0.colonna == gruppo[i].colonna + l && $0.inizio < gruppo[i].fineVisiva && $0.fineVisiva > gruppo[i].inizio }) { l += 1 }
            gruppo[i].larghezza = l
        }
        out += gruppo
        gruppo = []
    }
    for var b in ordinati {
        if b.inizio >= fineGruppo, !gruppo.isEmpty {
            chiudi()
            fineGruppo = -1
        }
        let occupate = Set(gruppo.filter { $0.fineVisiva > b.inizio }.map(\.colonna))
        var c = 0
        while occupate.contains(c) { c += 1 }
        b.colonna = c
        gruppo.append(b)
        fineGruppo = max(fineGruppo, b.fineVisiva)
    }
    if !gruppo.isEmpty { chiudi() }
    return out
}

/// I colori di un evento, con le stesse dosi di Windows: fondo pieno, testo scuro o chiaro, linea piena.
struct TintaEvento {
    let fondo: Color
    let testo: Color
    let linea: Color

    private static var memo: [String: TintaEvento] = [:]

    static func di(_ c: String?) -> TintaEvento {
        let chiave = c ?? ""
        if let t = memo[chiave] { return t }
        let base = UIColor(Color.life(c))
        let mescola: (UIColor, CGFloat, UIColor) -> UIColor = { a, q, b in
            var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
            b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
            return UIColor(red: r1 * q + r2 * (1 - q), green: g1 * q + g2 * (1 - q), blue: b1 * q + b2 * (1 - q), alpha: 1)
        }
        let baseScura = UIColor(red: 0x10 / 255, green: 0x10 / 255, blue: 0x10 / 255, alpha: 1)
        let inchiostro = UIColor(red: 0x10 / 255, green: 0x16 / 255, blue: 0x1F / 255, alpha: 1)
        let fondo = UIColor { $0.userInterfaceStyle == .dark ? mescola(base, 0.26, baseScura) : mescola(base, 0.16, .white) }
        let testo = UIColor { $0.userInterfaceStyle == .dark ? mescola(base, 0.62, .white) : mescola(base, 0.50, inchiostro) }
        let t = TintaEvento(fondo: Color(uiColor: fondo), testo: Color(uiColor: testo), linea: Color(uiColor: base))
        memo[chiave] = t
        return t
    }
}

/// Lo scorrimento orizzontale, a parte: così a ogni frame si ridisegna solo la testata.
private final class ScorrimentoCalendario: ObservableObject {
    @Published var x: CGFloat = 0
}

// MARK: - Il nastro

/// Una fila di pezzi tutti larghi uguali che scorre di lato. Dove sta ognuno è un conto, non una stima:
/// con le file pigre di sistema, aprendo a metà di centinaia di giorni, la griglia finiva spostata rispetto alle date.
/// Esistono solo i pezzi in vista e i due accanto.
private struct Nastro<Pezzo: View>: View {
    let chiavi: [String]
    let indice: [String: Int]
    let larghezza: CGFloat
    /// Quanti pezzi stanno sullo schermo.
    let inVista: Int
    /// Si ferma su ogni pezzo (3 giorni) o a schermate intere.
    let unoAllaVolta: Bool
    @Binding var visibile: String?
    let segue: (CGFloat) -> Void
    /// Il dito l'ha spostato e si è fermato.
    let fermo: () -> Void
    let pezzo: (String) -> Pezzo

    private final class Memoria {
        var x: CGFloat = 0
        var dito = false
        /// L'ultima chiave decisa dal dito: non va inseguita.
        var scritta: String?
    }

    @State private var posizione: ScrollPosition
    @State private var primo: Int
    @State private var memoria = Memoria()

    init(chiavi: [String], indice: [String: Int], larghezza: CGFloat, inVista: Int = 1, unoAllaVolta: Bool = false, visibile: Binding<String?>,
         segue: @escaping (CGFloat) -> Void = { _ in }, fermo: @escaping () -> Void = {}, @ViewBuilder pezzo: @escaping (String) -> Pezzo) {
        self.chiavi = chiavi
        self.indice = indice
        self.larghezza = larghezza
        self.inVista = inVista
        self.unoAllaVolta = unoAllaVolta
        _visibile = visibile
        self.segue = segue
        self.fermo = fermo
        self.pezzo = pezzo
        let i = visibile.wrappedValue.flatMap { indice[$0] } ?? 0
        _primo = State(initialValue: i)
        _posizione = State(initialValue: ScrollPosition(point: CGPoint(x: CGFloat(i) * larghezza, y: 0)))
    }

    private var passo: Int { unoAllaVolta ? 1 : inVista }

    var body: some View {
        let da = max(0, primo - 1)
        let a = min(chiavi.count - 1, primo + inVista + 1)
        let fila = ScrollView(.horizontal) {
            ZStack(alignment: .topLeading) {
                Color.clear.frame(width: CGFloat(chiavi.count) * larghezza, height: 1)
                ForEach(chiavi[da...a], id: \.self) { k in
                    pezzo(k)
                        .frame(width: larghezza)
                        .offset(x: CGFloat(indice[k] ?? 0) * larghezza)
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollPosition($posizione)
        .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.x }, action: { _, x in passa(x) })
        .onScrollPhaseChange { _, fase in
            switch fase {
            case .interacting: memoria.dito = true
            case .idle:
                guard memoria.dito else { return }
                scrivi(memoria.x)
                memoria.dito = false
                fermo()
            default: break
            }
        }
        .onAppear {
            memoria.x = CGFloat(primo) * larghezza
            segue(memoria.x)
        }
        .onChange(of: larghezza) { _, w in
            guard let i = visibile.flatMap({ indice[$0] }) else { return }
            posizione.scrollTo(x: CGFloat(i) * w)
        }
        .onChange(of: visibile) { _, v in
            guard let v, v != memoria.scritta, let i = indice[v] else { return }
            memoria.scritta = nil
            let x = CGFloat(i) * larghezza
            guard abs(memoria.x - x) > 0.5 else { return }
            if abs(memoria.x - x) <= larghezza * CGFloat(inVista) * 1.5 {
                Ritmo.s.sveglia()
                withAnimation(.snappy(duration: 0.28)) { posizione.scrollTo(x: x) }
            } else {
                posizione.scrollTo(x: x)
            }
        }

        if unoAllaVolta {
            fila.scrollTargetBehavior(PassoNastro(passo: larghezza))
        } else {
            fila.scrollTargetBehavior(.paging)
        }
    }

    private func passa(_ x: CGFloat) {
        memoria.x = x
        segue(x)
        let i = min(chiavi.count - 1, max(0, Int((x / larghezza + 0.001).rounded(.down))))
        if i != primo { primo = i }
        if memoria.dito { scrivi(x) }
    }

    private func scrivi(_ x: CGFloat) {
        let i = min(chiavi.count - 1, max(0, Int((x / (larghezza * CGFloat(passo))).rounded()) * passo))
        guard visibile != chiavi[i] else { return }
        memoria.scritta = chiavi[i]
        visibile = chiavi[i]
    }
}

private struct PassoNastro: ScrollTargetBehavior {
    let passo: CGFloat
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard passo > 0 else { return }
        target.rect.origin.x = (target.rect.origin.x / passo).rounded() * passo
    }
}

// MARK: - La schermata

struct VistaCalendario: View {
    let modo: String
    @ObservedObject private var archivio = Archivio.s
    @ObservedObject private var logica = Logica.s
    @ObservedObject private var preferenze = Preferenze.s
    @ObservedObject private var stato = StatoCalendario.s
    @Namespace private var zoom
    @State private var aperto: EventoAperto?
    @State private var taskAperto: TaskAperto?
    @State private var editor: NuovoEventoBersaglio?
    // Già al loro posto dal primo fotogramma: posizionarle dopo, mentre il modulo si apre, le lascia a metà strada
    @State private var visibile: String? = StatoCalendario.s.partenza(Preferenze.s.modoCalendario)
    @State private var scelto: String = StatoCalendario.s.ancora ?? Tempo.oggi()
    @State private var targetScrollAgenda: String?
    @State private var meseAperto = StatoCalendario.meseAperto(Preferenze.s.modoCalendario)
    @State private var calendari = false
    @State private var ora = Date()

    /// Anche una seduta si apre qui: si sposta come un evento, e da lì si va in Perf.
    private func apriVoce(_ e: J) { aperto = EventoAperto(evento: e) }

    private var eMese: Bool { modo == "month" }

    var body: some View {
        let _ = archivio.versione
        let _ = logica.versione
        let oggi = Tempo.oggi()
        let luce = stato.luce(scelto)

        VStack(spacing: 0) {
            // Le date, uguali in ogni vista: una riga di settimana che tirata giù diventa il mese
            PannelloDate(scelto: scelto, meseAperto: $meseAperto, margine: modo == "week" ? margineOreCalendario : 0, scegli: scegli)
            Divider()
            if eMese {
                AgendaCalendario(
                    scelto: scelto,
                    targetScroll: targetScrollAgenda,
                    versioneDati: archivio.versione,
                    versioneTraining: logica.versione,
                    oraMin: minutiCalendario(Tempo.oraRoma(ora)),
                    selezionaGiorno: { g in
                        toccoSelezione()
                        scegli(g)
                    },
                    apriGiorno: { g in
                        toccoSelezione()
                        scegli(g)
                        withAnimation(.snappy(duration: 0.25)) { preferenze.modoCalendario = "day" }
                    },
                    apriEvento: { apriVoce($0) },
                    apriTask: { taskAperto = TaskAperto(task: $0) },
                    nuovo: { editor = $0 }
                )
                .equatable()
            } else {
                GrigliaGiorni(
                    quanti: modo == "week" ? 7 : modo == "three" ? 3 : 1,
                    visibile: $visibile,
                    zoom: zoom,
                    apriEvento: { apriVoce($0) },
                    apriTask: { taskAperto = TaskAperto(task: $0) },
                    nuovo: { editor = $0 },
                    bozza: editor
                )
                .id(modo)
                .overlay(alignment: .bottom) {
                    BarraBloccoScelto { aperto = EventoAperto(evento: $0) }
                        .padding(.bottom, altezzaBarraLife + 34)
                }
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .background { SfondoLife(colore: luce.colore, forza: luce.forza) }
        .overlay(alignment: .topLeading) {
            if ProcessInfo.processInfo.environment["LIFE_DEMO"] != nil {
                Color.clear.frame(width: 2, height: 2)
                    .accessibilityElement()
                    .accessibilityIdentifier("calendario.visibile")
                    .accessibilityLabel(eMese ? scelto : visibile ?? "")
                EtichettaBlocchi()
            }
        }
        .navigationTitle(titolo)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { calendari = true } label: { Image(systemName: "line.3.horizontal.decrease") }
                    .accessibilityLabel("Calendari")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Oggi") {
                    toccoSelezione()
                    targetScrollAgenda = nil
                    scegli(oggi)
                }
            }
        }
        .sheet(isPresented: $calendari) { FoglioCalendari() }
        .sheet(item: $aperto) { a in
            DettaglioEvento(evento: a.evento) { id in
                editor = NuovoEventoBersaglio(idEvento: id)
            }
            .presentationDetents([.medium, .large])
            .navigationTransition(.zoom(sourceID: a.evento.id.t, in: zoom))
        }
        .sheet(item: $taskAperto) { a in SchedaTask(idTask: a.task.id.t) }
        .sheet(item: $editor) { b in EditorEvento(bersaglio: b) }
        .onAppear {
            let partenza = stato.ancora ?? visibile ?? oggi
            scelto = partenza
            targetScrollAgenda = partenza
            if visibile == nil { visibile = allinea(partenza) }
        }
        .onChange(of: modo) { _, m in
            visibile = allinea(scelto)
            targetScrollAgenda = scelto
            meseAperto = StatoCalendario.meseAperto(m)
        }
        .onChange(of: meseAperto) { _, a in StatoCalendario.ricorda(meseAperto: a, preferenze.modoCalendario) }
        .onChange(of: visibile) { _, v in
            guard let v, !eMese else { return }
            // Scorrendo la griglia il giorno scelto la segue, se è uscito da quello che si vede
            let fine = Tempo.piuGiorni(v, (modo == "week" ? 7 : modo == "three" ? 3 : 1) - 1)
            if scelto < v || scelto > fine {
                scelto = v
                targetScrollAgenda = v
                stato.ancora = v
            }
        }
        .onChange(of: stato.ancora) { _, a in
            guard let a else { return }
            if scelto != a {
                scelto = a
                targetScrollAgenda = a
            }
            if !dentro(a) { visibile = allinea(a) }
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { ora = $0 }
    }

    private func scegli(_ g: String) {
        scelto = g
        targetScrollAgenda = g
        if !eMese, !dentro(g) || modo == "three" { withAnimation(.snappy(duration: 0.28)) { visibile = allinea(g) } }
        stato.ancora = g
    }

    /// Il giorno è già sotto gli occhi.
    private func dentro(_ g: String) -> Bool {
        guard let v = visibile else { return false }
        return g >= v && g <= Tempo.piuGiorni(v, (modo == "week" ? 7 : modo == "three" ? 3 : 1) - 1)
    }

    private func allinea(_ g: String) -> String { modo == "week" ? Tempo.lunediDi(g) : g }

    private var titolo: String {
        let (y, m, _) = Tempo.parti(scelto)
        return "\(Tempo.mesiLunghi[m - 1]) \(y)"
    }
}

/// La settimana che, tirata giù, diventa il mese: è la stessa griglia, che si scopre riga per riga.
/// Ai due estremi si sfoglia di lato, per settimane o per mesi.
private struct PannelloDate: View {
    let scelto: String
    @Binding var meseAperto: Bool
    /// Nella vista settimana i giorni stanno sopra le loro colonne.
    let margine: CGFloat
    let scegli: (String) -> Void

    @ObservedObject private var stato = StatoCalendario.s
    @State private var altezza: CGFloat = 46
    /// Mentre si tira si vede una griglia ferma; da fermi, quella che si sfoglia.
    @State private var inMoto = false
    @State private var partenza: CGFloat?
    @State private var settimana: String? = Tempo.lunediDi(StatoCalendario.s.ancora ?? Tempo.oggi())
    @State private var mese: String? = {
        let (y, m, _) = Tempo.parti(StatoCalendario.s.ancora ?? Tempo.oggi())
        return Tempo.ymd(y, m, 1)
    }()

    private static let riga: CGFloat = 46
    private static let settimane: [String] = {
        let primo = Tempo.lunediDi(Tempo.piuGiorni(Tempo.oggi(), -7 * 60))
        return (0..<120).map { Tempo.piuGiorni(primo, $0 * 7) }
    }()
    private static let mesi: [String] = {
        let (y, m, _) = Tempo.parti(Tempo.oggi())
        let primo = Tempo.piuMesi(Tempo.ymd(y, m, 1), -36)
        return (0..<72).map { Tempo.piuMesi(primo, $0) }
    }()
    private static let indiceSettimane = Dictionary(uniqueKeysWithValues: settimane.enumerated().map { ($1, $0) })
    private static let indiceMesi = Dictionary(uniqueKeysWithValues: mesi.enumerated().map { ($1, $0) })
    private static let lettere = ["L", "M", "M", "G", "V", "S", "D"]

    private func primo(_ g: String) -> String {
        let (y, m, _) = Tempo.parti(g)
        return Tempo.ymd(y, m, 1)
    }

    /// In che riga del suo mese cade il giorno scelto.
    private var rigaScelta: Int {
        let inizio = Tempo.lunediDi(primo(scelto))
        let l = Tempo.lunediDi(scelto)
        return (0..<6).first { Tempo.piuGiorni(inizio, $0 * 7) == l } ?? 0
    }

    var body: some View {
        let quota = min(1, max(0, (altezza - Self.riga) / (Self.riga * 5)))
        let rientro = margine * (1 - quota)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(Self.lettere[i])
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(i >= 5 ? Color.terziarioLife : Color.secondarioLife)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.leading, rientro)
            .frame(height: 20)

            ZStack(alignment: .top) {
                grigliaMese(primo(scelto), attenua: quota)
                    .padding(.leading, rientro)
                    .offset(y: -CGFloat(rigaScelta) * Self.riga * (1 - quota))
                    .opacity(inMoto ? 1 : 0)
                    .animation(nil, value: inMoto)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                if !inMoto {
                    Group {
                        if meseAperto { paginaMesi } else { paginaSettimane }
                    }
                    .transition(.identity)
                }
            }
            .frame(height: altezza, alignment: .top)
            .clipped()

            Capsule()
                .fill(Color.primary.opacity(0.22))
                .frame(width: 34, height: 4.5)
                .frame(maxWidth: .infinity)
                .frame(height: 17)
                .contentShape(Rectangle())
                .onTapGesture {
                    toccoSelezione()
                    vai(meseAperto: !meseAperto)
                }
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(meseAperto ? "Mostra la settimana" : "Mostra il mese")
        }
        .contentShape(Rectangle())
        .simultaneousGesture(tira)
        .onAppear {
            altezza = meseAperto ? Self.riga * 6 : Self.riga
            allineaPagine()
        }
        .onChange(of: meseAperto) { _, a in
            guard partenza == nil, altezza != (a ? Self.riga * 6 : Self.riga) else { return }
            vai(meseAperto: a)
        }
        .onChange(of: scelto) { _, _ in
            guard !inMoto else { return allineaPagine() }
            withAnimation(.snappy(duration: 0.28)) { allineaPagine() }
        }
    }

    private func allineaPagine() {
        let s = Tempo.lunediDi(scelto)
        let m = primo(scelto)
        if settimana != s { settimana = s }
        if mese != m { mese = m }
    }

    private func vai(meseAperto a: Bool) {
        inMoto = true
        withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
            altezza = a ? Self.riga * 6 : Self.riga
        } completion: {
            guard partenza == nil else { return }
            inMoto = false
        }
        meseAperto = a
    }

    private var tira: some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { g in
                if partenza == nil {
                    // Di lato si sfoglia, in su e in giù si apre
                    guard abs(g.translation.height) > abs(g.translation.width) * 1.3 else { return }
                    partenza = altezza - g.translation.height
                    inMoto = true
                }
                guard let base = partenza else { return }
                let massimo = Self.riga * 6
                let grezza = base + g.translation.height
                altezza = grezza > massimo ? massimo + (grezza - massimo) * 0.12 : max(Self.riga, grezza)
            }
            .onEnded { g in
                guard let base = partenza else { return }
                partenza = nil
                let prevista = base + g.predictedEndTranslation.height
                let apre = prevista > Self.riga * (meseAperto ? 4.5 : 2.5)
                if apre != meseAperto { toccoSelezione() }
                vai(meseAperto: apre)
            }
    }

    private var paginaSettimane: some View {
        GeometryReader { geo in
            if geo.size.width > 0 {
                Nastro(chiavi: Self.settimane, indice: Self.indiceSettimane, larghezza: geo.size.width, visibile: $settimana, fermo: {
                    guard let s = settimana, s != Tempo.lunediDi(scelto) else { return }
                    // Stesso giorno della settimana, come nel Calendario di Apple
                    let giorno = (0..<7).first { Tempo.piuGiorni(Tempo.lunediDi(scelto), $0) == scelto } ?? 0
                    toccoSelezione()
                    scegli(Tempo.piuGiorni(s, giorno))
                }) { l in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { i in cella(Tempo.piuGiorni(l, i), fuori: 0) }
                    }
                }
            }
        }
        .frame(height: Self.riga)
        .padding(.leading, margine)
    }

    private var paginaMesi: some View {
        GeometryReader { geo in
            if geo.size.width > 0 {
                Nastro(chiavi: Self.mesi, indice: Self.indiceMesi, larghezza: geo.size.width, visibile: $mese, fermo: {
                    guard let m = mese, m != primo(scelto) else { return }
                    toccoSelezione()
                    scegli(m == primo(Tempo.oggi()) ? Tempo.oggi() : m)
                }) { m in grigliaMese(m, attenua: 1) }
            }
        }
        .frame(height: Self.riga * 6)
    }

    private func grigliaMese(_ m: String, attenua: Double) -> some View {
        let inizio = Tempo.lunediDi(m)
        let nome = String(m.prefix(7))
        return VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { c in
                        let g = Tempo.piuGiorni(inizio, r * 7 + c)
                        cella(g, fuori: g.hasPrefix(nome) ? 0 : attenua)
                    }
                }
            }
        }
    }

    private func cella(_ g: String, fuori: Double) -> some View {
        let (_, _, n) = Tempo.parti(g)
        let oggi = g == Tempo.oggi()
        let sua = g == scelto
        return VStack(spacing: 2) {
            Text("\(n)")
                .font(.system(size: 17, weight: sua || oggi ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(sua ? (oggi ? Color.white : Color.sfondoLife) : oggi ? Color.rossoCalendario : Color.primary)
                .frame(width: 32, height: 32)
                .background(sua ? (oggi ? Color.rossoCalendario : Color.primary) : Color.clear, in: Circle())
            HStack(spacing: 3) {
                ForEach(Array(colori(g).enumerated()), id: \.offset) { _, c in
                    Circle().fill(c).frame(width: 4.5, height: 4.5)
                }
            }
            .frame(height: 5)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.riga)
        .opacity(1 - fuori * 0.65)
        .contentShape(Rectangle())
        .onTapGesture {
            tocco()
            scegli(g)
        }
        .accessibilityElement()
        .accessibilityLabel(Tempo.etichetta(g))
        .accessibilityAddTraits(sua ? [.isButton, .isSelected] : .isButton)
    }

    /// Fino a tre pallini, un colore per calendario: di cosa è fatto il giorno, non quanto è pieno.
    private func colori(_ g: String) -> [Color] {
        let d = stato.giorno(g)
        var visti: [String] = []
        for c in d.interi.map({ $0.task == nil ? $0.colore ?? "" : "task" }) + d.blocchi.map({ b in b.evento.map { stato.colore($0) ?? "" } ?? "task" }) where !visti.contains(c) {
            visti.append(c)
        }
        return visti.prefix(3).map { $0 == "task" ? Color.accentoLife : TintaEvento.di($0.isEmpty ? nil : $0).linea }
    }
}

// MARK: - La griglia

private struct GrigliaGiorni: View {
    let quanti: Int
    @Binding var visibile: String?
    let zoom: Namespace.ID
    let apriEvento: (J) -> Void
    let apriTask: (J) -> Void
    let nuovo: (NuovoEventoBersaglio) -> Void
    let bozza: NuovoEventoBersaglio?

    @ObservedObject private var stato = StatoCalendario.s
    @StateObject private var scorrimento = ScorrimentoCalendario()
    @State private var altezzaInizio: CGFloat?

    /// Una riga di giorni che comincia di lunedì: la settimana si aggancia giusta.
    private static let giorni: [String] = {
        let primo = Tempo.lunediDi(Tempo.piuGiorni(Tempo.oggi(), -7 * 60))
        return (0..<(7 * 120)).map { Tempo.piuGiorni(primo, $0) }
    }()
    private static let indice: [String: Int] = Dictionary(uniqueKeysWithValues: giorni.enumerated().map { ($1, $0) })

    var body: some View {
        GeometryReader { geo in
            let larghezzaGiorni = geo.size.width - margineOreCalendario
            let colonna = larghezzaGiorni / CGFloat(quanti)
            VStack(spacing: 0) {
                if quanti == 3 {
                    TestataGiorni(giorni: Self.giorni, indice: Self.indice, colonna: colonna, quanti: quanti, visibile: $visibile, scorrimento: scorrimento)
                }
                RigaIntera(giorni: Self.giorni, indice: Self.indice, colonna: colonna, quanti: quanti, visibile: visibile, scorrimento: scorrimento, apriEvento: apriEvento, apriTask: apriTask)
                Divider()
                if colonna > 0 { corpo(colonna: colonna) }
            }
        }
    }

    private func corpo(colonna: CGFloat) -> some View {
        ScrollViewReader { lettore in
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 0) {
                    ColonnaOre(altezza: stato.altezzaOra)
                    orizzontale(colonna: colonna)
                }
                .frame(height: stato.altezzaOra * 24)
                .background(AgganciaDito(giorni: Self.giorni, colonna: colonna, quanti: quanti, scorrimento: scorrimento, visibile: $visibile))
            }
            .scrollIndicators(.hidden)
            .contentMargins(.bottom, altezzaBarraLife + 46, for: .scrollContent)
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { v in
                        let base = altezzaInizio ?? stato.altezzaOra
                        altezzaInizio = base
                        stato.altezzaOra = min(130, max(34, base * v.magnification))
                    }
                    .onEnded { _ in altezzaInizio = nil }
            )
            .onAppear {
                centraSuOraAttuale(lettore)
            }
            .task(id: quanti) {
                try? await Task.sleep(for: .milliseconds(80))
                centraSuOraAttuale(lettore)
            }
            .onChange(of: stato.ancora) { _, a in
                if a == nil || a == Tempo.oggi() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                        centraSuOraAttuale(lettore, animato: true)
                    }
                }
            }
        }
    }

    private func centraSuOraAttuale(_ lettore: ScrollViewProxy, animato: Bool = false) {
        let h = min(23, max(0, minutiCalendario(Tempo.oraRoma(Date())) / 60))
        if animato {
            withAnimation(.snappy) { lettore.scrollTo("ora\(h)", anchor: .center) }
        } else {
            lettore.scrollTo("ora\(h)", anchor: .center)
        }
    }

    private func orizzontale(colonna: CGFloat) -> some View {
        Nastro(chiavi: Self.giorni, indice: Self.indice, larghezza: colonna, inVista: quanti, unoAllaVolta: quanti == 3, visibile: $visibile, segue: { scorrimento.x = $0 }) { g in
            ColonnaGiorno(g: g, altezza: stato.altezzaOra, unica: quanti == 1, zoom: zoom, apriEvento: apriEvento, apriTask: apriTask, nuovo: nuovo, bozza: bozza?.giorno == g ? bozza : nil)
        }
    }
}

/// Le ore a sinistra e, sopra, l'ora di adesso.
private struct ColonnaOre: View {
    let altezza: CGFloat
    var body: some View {
        ZStack(alignment: .topTrailing) {
            TimelineView(.periodic(from: .now, by: 60)) { c in
                let adesso = minutiCalendario(Tempo.oraRoma(c.date))
                VStack(spacing: 0) {
                    ForEach(0..<24, id: \.self) { h in
                        Text(h == 0 ? "" : String(format: "%02d:00", h))
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Color.secondarioLife)
                            .opacity(abs(adesso - h * 60) < 16 ? 0 : 1)
                            .frame(width: margineOreCalendario - 8, height: altezza, alignment: .topTrailing)
                            .offset(y: -7)
                            .id("ora\(h)")
                    }
                }
            }
            TimelineView(.periodic(from: .now, by: 30)) { c in
                let ora = Tempo.oraRoma(c.date)
                Text(ora)
                    .font(.system(size: 11, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .frame(height: 17)
                    .background(Color.rossoCalendario, in: Capsule())
                    .offset(x: -3, y: CGFloat(minutiCalendario(ora)) / 60 * altezza - 8.5)
            }
            OraPresa(altezza: altezza)
        }
        .frame(width: margineOreCalendario, height: altezza * 24, alignment: .topTrailing)
    }
}

/// Un giorno: le linee delle ore, gli eventi, il tocco sul vuoto.
private struct ColonnaGiorno: View {
    let g: String
    let altezza: CGFloat
    let unica: Bool
    let zoom: Namespace.ID
    let apriEvento: (J) -> Void
    let apriTask: (J) -> Void
    let nuovo: (NuovoEventoBersaglio) -> Void
    let bozza: NuovoEventoBersaglio?

    private var oggi: Bool { g == Tempo.oggi() }

    var body: some View {
        let dati = StatoCalendario.s.giorno(g)
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                sfondo
                ForEach(dati.blocchi) { b in
                    let w = (geo.size.width - 2) / CGFloat(b.colonne)
                    let altezzaBlocco = max(22, CGFloat(b.fineVisiva - b.inizio) / 60 * altezza - 1.5)
                    bloccoVista(b, larghezza: w * CGFloat(b.larghezza) - 1.5, altezza: altezzaBlocco)
                        .offset(x: w * CGFloat(b.colonna) + 1, y: CGFloat(b.inizio) / 60 * altezza + 0.75)
                }
                if let bozza, let i = bozza.inizio, let f = bozza.fine, bozza.idEvento == nil {
                    let m = minutiCalendario(i)
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.accentoLife.opacity(0.22))
                        .overlay(alignment: .topLeading) {
                            Text("Nuovo evento").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.accentoLife).padding(6)
                        }
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.accentoLife, lineWidth: 1))
                        .frame(width: geo.size.width - 2, height: CGFloat(minutiCalendario(f) - m) / 60 * altezza)
                        .offset(x: 1, y: CGFloat(m) / 60 * altezza)
                        .allowsHitTesting(false)
                }
                if oggi { lineaAdesso(larghezza: geo.size.width) }
                StratoPresa(g: g, altezza: altezza, larghezza: geo.size.width)
            }
        }
        .frame(height: altezza * 24)
    }

    private var sfondo: some View {
        Canvas { ctx, misura in
            var linee = Path()
            for h in 0...24 {
                let y = CGFloat(h) * altezza
                linee.move(to: CGPoint(x: 0, y: y))
                linee.addLine(to: CGPoint(x: misura.width, y: y))
            }
            ctx.stroke(linee, with: .color(Color.lineaLife.opacity(0.55)), lineWidth: 0.5)
            if !unica {
                var sinistra = Path()
                sinistra.move(to: .zero)
                sinistra.addLine(to: CGPoint(x: 0, y: misura.height))
                ctx.stroke(sinistra, with: .color(Color.lineaLife.opacity(0.55)), lineWidth: 0.5)
            }
        }
        .background(oggi && !unica ? Color.rossoCalendario.opacity(0.035) : Color.clear)
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture().onEnded { v in
            tocco()
            let m = Int(v.location.y / altezza * 60) / 30 * 30
            let f = min(24 * 60 - 1, m + 60)
            nuovo(NuovoEventoBersaglio(giorno: g, inizio: String(format: "%02d:%02d", m / 60, m % 60), fine: String(format: "%02d:%02d", f / 60, f % 60)))
        })
    }

    private func lineaAdesso(larghezza: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: 30)) { c in
            let y = CGFloat(minutiCalendario(Tempo.oraRoma(c.date))) / 60 * altezza
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.rossoCalendario).frame(width: larghezza, height: 1.5)
                Circle().fill(Color.rossoCalendario).frame(width: 8, height: 8)
            }
            .frame(height: 8)
            .offset(y: y - 4)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func bloccoVista(_ b: BloccoEvento, larghezza: CGFloat, altezza h: CGFloat) -> some View {
        if let e = b.evento {
            SeNonPreso(id: b.id) {
                BloccoEventoVista(evento: e, larghezza: larghezza, altezza: h, durata: b.fine - b.inizio, colonna: b.colonna)
                    .frame(width: max(10, larghezza), height: h)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        tocco()
                        apriEvento(e)
                    }
                    // Tenendo premuto: chi si sposta col dito ha la barra delle azioni (BarraBloccoScelto),
                    // gli altri (lezioni, calendari esterni, ricorrenti) il menu di sistema
                    .menuEvento(e, se: !eventoSpostabile(e)) { apriEvento(e) }
                    .matchedTransitionSource(id: e.id.t, in: zoom)
            }
        } else if let t = b.task {
            SeNonPreso(id: b.id) {
                BloccoTaskVista(task: t, stretto: larghezza < 70)
                    .frame(width: max(10, larghezza), height: min(h, 26))
                    .onTapGesture { apriTask(t) }
            }
        }
    }
}

/// Si può spostare col dito: un evento tuo, non ricorrente, dentro una sola giornata; o una seduta del Training.
private func eventoSpostabile(_ e: J) -> Bool {
    guard !e.own_event_id.isNull || !e.seduta_id.isNull, !e.id.t.contains("@"), !e.all_day.vero, let f = Tempo.data(e.end_at.str) else { return false }
    return Tempo.dataRoma(e.start_at.str) == Tempo.dataRoma(f.addingTimeInterval(-1))
}

private extension View {
    @ViewBuilder
    func menuEvento(_ e: J, se attivo: Bool, apri: @escaping () -> Void) -> some View {
        if attivo { contextMenu { MenuEvento(e: e, apri: apri) } } else { self }
    }
}

/// Con un blocco selezionato (tieni premuto e lascia): le sue azioni, in una barra di vetro in basso.
private struct BarraBloccoScelto: View {
    let apri: (J) -> Void
    @ObservedObject private var t = Trascinamento.s

    var body: some View {
        if t.selezionata, let e = t.presa?.evento, let seduta = e.seduta_id.str {
            HStack(spacing: 2) {
                voce("Apri", "arrow.up.forward.square") { apri(e) }
                voce("+1 giorno", "sunrise") {
                    if let g = Tempo.dataRoma(e.start_at.str) {
                        Logica.s.chiama("allenamenti.regole.spostaSeduta", .str(seduta), .str(Tempo.piuGiorni(g, 1)), nil, .str("calendario"))
                        GarminBridge.inviaSubito(seduta)
                    }
                }
                voce("Fine", "xmark") {}
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.bottom, 10)
        } else if t.selezionata, let e = t.presa?.evento, let id = e.own_event_id.str {
            HStack(spacing: 2) {
                voce("Apri", "arrow.up.forward.square") { apri(e) }
                voce("Duplica", "plus.square.on.square") { Azioni.duplicaEvento(id) }
                voce("+1 giorno", "sunrise") { Azioni.spostaEvento(id, giorni: 1) }
                voce("Elimina", "trash", rosso: true) { Azioni.eliminaEvento(id) }
                voce("Fine", "xmark") {}
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.bottom, 10)
            .accessibilityIdentifier("calendario.azioni")
        }
    }

    private func voce(_ titolo: String, _ icona: String, rosso: Bool = false, _ fai: @escaping () -> Void) -> some View {
        Button {
            tocco()
            ControlloreDito.ultimo?.lascia()
            fai()
        } label: {
            VStack(spacing: 2) {
                Image(systemName: icona).font(.system(size: 17, weight: .medium))
                Text(titolo).font(.caption2)
            }
            .frame(width: 60, height: 44)
            .foregroundStyle(rosso ? Color.pericoloLife : Color.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Spostare con il dito

/// Il blocco preso: tieni premuto e trascina per spostarlo (anche su un altro giorno); tieni premuto e
/// lascia per tirarne i bordi. Si muove di 5 minuti, di 1 con le ore ingrandite.
private final class Trascinamento: ObservableObject {
    static let s = Trascinamento()

    struct Presa: Equatable {
        let id: String
        let evento: J?
        let task: J?
        let giornoOrigine: String
        let inizioOrigine: Int
        let fineOrigine: Int
        var giorno: String
        var inizio: Int
        var fine: Int
        var cambiata: Bool { giorno != giornoOrigine || inizio != inizioOrigine || fine != fineOrigine }
    }

    @Published var presa: Presa?
    @Published var selezionata = false
}

/// A parte, così i blocchi fermi non si ridisegnano a ogni passo del dito.
private final class BloccoPreso: ObservableObject {
    static let s = BloccoPreso()
    @Published var id: String?
}

/// Solo per le prove automatiche: dice dove sono i blocchi sullo schermo.
private struct EtichettaBlocchi: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            Color.clear.frame(width: 2, height: 2).accessibilityElement().accessibilityIdentifier("calendario.blocchi").accessibilityLabel(ControlloreDito.ultimo?.blocchiSulloSchermo() ?? "")
        }
    }
}

private func oraCalendario(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }

private struct SeNonPreso<Contenuto: View>: View {
    let id: String
    @ViewBuilder var contenuto: () -> Contenuto
    @ObservedObject private var preso = BloccoPreso.s
    var body: some View { contenuto().opacity(preso.id == id ? 0.3 : 1) }
}

/// Il blocco che segue il dito, nel giorno e all'ora in cui cadrebbe.
private struct StratoPresa: View {
    let g: String
    let altezza: CGFloat
    let larghezza: CGFloat
    @ObservedObject private var t = Trascinamento.s

    var body: some View {
        if let p = t.presa, p.giorno == g {
            let w = larghezza - 2
            let h = max(22, CGFloat(p.fine - p.inizio) / 60 * altezza - 1.5)
            Group {
                if let e = p.evento.map({ conOrari($0, p) }) {
                    BloccoEventoVista(evento: e, larghezza: w, altezza: h, durata: p.fine - p.inizio, sollevato: true)
                        .frame(width: w, height: h)
                        .overlay(alignment: .topLeading) { if t.selezionata { bordo(e, "calendario.bordo.inizio").offset(x: 14, y: -5) } }
                        .overlay(alignment: .bottomTrailing) { if t.selezionata { bordo(e, "calendario.bordo.fine").offset(x: -14, y: 5) } }
                } else if let task = p.task {
                    BloccoTaskVista(task: task, stretto: w < 70).frame(width: w, height: 26)
                }
            }
            .scaleEffect(t.selezionata ? 1 : 1.02)
            .shadow(color: .black.opacity(0.28), radius: 10, y: 5)
            .offset(x: 1, y: CGFloat(p.inizio) / 60 * altezza + 0.75)
            .animation(.interactiveSpring(duration: 0.12), value: p.inizio)
            .allowsHitTesting(false)
        }
    }

    /// L'evento con l'ora a cui cadrebbe: il blocco la scrive mentre si muove.
    private func conOrari(_ evento: J, _ p: Trascinamento.Presa) -> J {
        let inizio = Tempo.istante(g, oraCalendario(p.inizio))
        var e = evento
        e["start_at"] = .str(Tempo.iso(inizio))
        e["end_at"] = .str(Tempo.iso(inizio.addingTimeInterval(Double(p.fine - p.inizio) * 60)))
        return e
    }

    private func bordo(_ e: J, _ id: String) -> some View {
        Circle()
            .fill(Color.sfondoLife)
            .overlay(Circle().strokeBorder(TintaEvento.di(StatoCalendario.s.colore(e)).linea, lineWidth: 2))
            .frame(width: 11, height: 11)
            .accessibilityElement()
            .accessibilityIdentifier(id)
    }
}

/// L'ora a cui cadrà, nella colonna delle ore.
private struct OraPresa: View {
    let altezza: CGFloat
    @ObservedObject private var t = Trascinamento.s

    var body: some View {
        if let p = t.presa {
            let tinta = TintaEvento.di(p.evento.flatMap { StatoCalendario.s.colore($0) })
            let tiraLaFine = p.inizio == p.inizioOrigine && p.fine != p.fineOrigine
            let m = tiraLaFine ? p.fine : p.inizio
            Text(oraCalendario(m == 24 * 60 ? 0 : m))
                .font(.system(size: 11, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .frame(height: 17)
                .background(p.evento == nil ? Color.accentoLife : tinta.linea, in: Capsule())
                .offset(x: -3, y: CGFloat(m) / 60 * altezza - 8.5)
        }
    }
}

/// Il gesto vive sulla ScrollView delle ore: resta vivo anche quando i giorni scorrono sotto il dito,
/// e se sotto non c'è niente da prendere la ScrollView scorre come sempre.
private struct AgganciaDito: UIViewRepresentable {
    let giorni: [String]
    let colonna: CGFloat
    let quanti: Int
    let scorrimento: ScorrimentoCalendario
    @Binding var visibile: String?

    func makeUIView(context: Context) -> SondaDito { SondaDito() }

    func updateUIView(_ v: SondaDito, context: Context) {
        let dito = v.dito
        dito.giorni = giorni
        dito.colonna = colonna
        dito.quanti = quanti
        dito.scorrimentoX = { [scorrimento] in scorrimento.x }
        let visibile = $visibile
        dito.vai = { g in withAnimation(.snappy) { visibile.wrappedValue = g } }
    }
}

private final class SondaDito: UIView {
    let dito = ControlloreDito()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            dito.lascia()
            return
        }
        var v = superview
        while let c = v {
            if let s = c as? UIScrollView {
                dito.aggancia(s, superficie: self)
                return
            }
            v = c.superview
        }
    }
}

private final class ControlloreDito: NSObject, UIGestureRecognizerDelegate {
    enum Gesto { case sposta, inizio, fine }

    var giorni: [String] = []
    var colonna: CGFloat = 1
    var quanti = 1
    var scorrimentoX: () -> CGFloat = { 0 }
    var vai: (String) -> Void = { _ in }

    private weak var scroll: UIScrollView?
    private weak var interno: UIScrollView?
    /// La griglia stessa: le sue coordinate sono ore e colonne, comunque scorra.
    private weak var superficie: UIView?
    /// Tieni premuto su un blocco per prenderlo.
    private let lunga = UILongPressGestureRecognizer()
    /// Con un blocco selezionato, ogni tocco è per lui: i bordi, lo spostamento, o lasciarlo.
    private let subito = UILongPressGestureRecognizer()
    private weak var attivo: UIGestureRecognizer?
    private var gesto = Gesto.sposta
    private var appiglio = 0.0
    private var partenza = CGPoint.zero
    private var mosso = false
    private var mia = false
    private var collegamento: CADisplayLink?
    private var alBordoDa: CFTimeInterval?
    private let passi = UISelectionFeedbackGenerator()

    private var stato: Trascinamento { .s }
    private var altezza: CGFloat { StatoCalendario.s.altezzaOra }

    override init() {
        super.init()
        lunga.minimumPressDuration = 0.28
        lunga.allowableMovement = 10
        lunga.delegate = self
        lunga.addTarget(self, action: #selector(gestoLungo(_:)))
        subito.minimumPressDuration = 0
        subito.allowableMovement = .greatestFiniteMagnitude
        subito.isEnabled = false
        subito.addTarget(self, action: #selector(gestoSubito(_:)))
    }

    func aggancia(_ s: UIScrollView, superficie: UIView) {
        ControlloreDito.ultimo = self
        self.superficie = superficie
        guard scroll !== s else { return }
        scroll = s
        s.addGestureRecognizer(lunga)
        s.addGestureRecognizer(subito)
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive tocco: UITouch) -> Bool {
        guard let superficie, stato.presa == nil else { return false }
        return bloccoSotto(tocco.location(in: superficie)) != nil
    }

    // MARK: Cosa c'è sotto il dito

    private func indiceColonna(_ x: CGFloat) -> Int {
        Int(((x - margineOreCalendario + scorrimentoX()) / max(1, colonna)).rounded(.down))
    }

    private func spostabile(_ b: BloccoEvento) -> Bool {
        if b.task != nil { return true }
        guard let e = b.evento, !e.own_event_id.isNull || !e.seduta_id.isNull, !e.id.t.contains("@"), !e.all_day.vero, let f = Tempo.data(e.end_at.str) else { return false }
        return Tempo.dataRoma(e.start_at.str) == Tempo.dataRoma(f.addingTimeInterval(-1))
    }

    private func bloccoSotto(_ p: CGPoint) -> (blocco: BloccoEvento, giorno: String)? {
        guard p.x >= margineOreCalendario else { return nil }
        let i = indiceColonna(p.x)
        guard giorni.indices.contains(i) else { return nil }
        let x = p.x - margineOreCalendario + scorrimentoX() - CGFloat(i) * colonna
        for b in StatoCalendario.s.giorno(giorni[i]).blocchi.reversed() {
            let w = (colonna - 2) / CGFloat(b.colonne)
            let sinistra = w * CGFloat(b.colonna) + 1
            let alto = CGFloat(b.inizio) / 60 * altezza
            let h = b.task != nil ? 26 : max(22, CGFloat(b.fineVisiva - b.inizio) / 60 * altezza)
            if x >= sinistra, x <= sinistra + w * CGFloat(b.larghezza), p.y >= alto, p.y <= alto + h {
                return spostabile(b) ? (b, giorni[i]) : nil
            }
        }
        return nil
    }

    private func rettangoloPresa() -> CGRect? {
        guard let p = stato.presa, let i = giorni.firstIndex(of: p.giorno) else { return nil }
        let x = margineOreCalendario + CGFloat(i) * colonna - scorrimentoX() + 1
        let y = CGFloat(p.inizio) / 60 * altezza
        return CGRect(x: x, y: y, width: colonna - 2, height: max(22, CGFloat(p.fine - p.inizio) / 60 * altezza))
    }

    // MARK: I gesti

    @objc private func gestoLungo(_ g: UILongPressGestureRecognizer) {
        guard let superficie else { return }
        let p = g.location(in: superficie)
        switch g.state {
        case .began:
            guard let (b, giorno) = bloccoSotto(p) else {
                g.isEnabled = false
                g.isEnabled = true
                return
            }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            stato.presa = Trascinamento.Presa(id: b.id, evento: b.evento, task: b.task, giornoOrigine: giorno, inizioOrigine: b.inizio, fineOrigine: b.fine, giorno: giorno, inizio: b.inizio, fine: b.fine)
            BloccoPreso.s.id = b.id
            mia = true
            comincia(g, .sposta, p)
        case .changed: muovi(p)
        case .ended: rilascia()
        case .cancelled, .failed: lascia()
        default: break
        }
    }

    @objc private func gestoSubito(_ g: UILongPressGestureRecognizer) {
        guard let superficie else { return }
        let p = g.location(in: superficie)
        switch g.state {
        case .began:
            guard let r = rettangoloPresa(), stato.presa != nil else {
                lascia()
                return
            }
            let conBordi = stato.presa?.evento != nil
            if conBordi, abs(p.y - r.minY) < 22, r.insetBy(dx: -10, dy: -22).contains(p) {
                comincia(g, .inizio, p)
            } else if conBordi, abs(p.y - r.maxY) < 22, r.insetBy(dx: -10, dy: -22).contains(p) {
                comincia(g, .fine, p)
            } else if r.contains(p) {
                comincia(g, .sposta, p)
            } else {
                lascia()
            }
        case .changed: muovi(p)
        case .ended: rilascia()
        case .cancelled, .failed: if attivo != nil { fermaDito() }
        default: break
        }
    }

    private func comincia(_ g: UIGestureRecognizer, _ tipo: Gesto, _ p: CGPoint) {
        attivo = g
        gesto = tipo
        partenza = p
        mosso = false
        alBordoDa = nil
        appiglio = Double(p.y) / Double(altezza) * 60 - Double(stato.presa?.inizio ?? 0)
        interno = interno ?? primaScrollDentro(scroll)
        scroll?.isScrollEnabled = false
        interno?.isScrollEnabled = false
        passi.prepare()
        let c = CADisplayLink(target: self, selector: #selector(battito))
        c.add(to: .main, forMode: .common)
        collegamento = c
    }

    private func primaScrollDentro(_ v: UIView?) -> UIScrollView? {
        for s in v?.subviews ?? [] {
            if let x = s as? UIScrollView { return x }
            if let x = primaScrollDentro(s) { return x }
        }
        return nil
    }

    private func arrotonda(_ m: Double) -> Int {
        let passo = altezza >= 90 ? 1.0 : 5.0
        return Int((m / passo).rounded() * passo)
    }

    private func muovi(_ p: CGPoint) {
        guard var n = stato.presa else { return }
        // Un dito fermo trema: finché non parte davvero, il blocco non si muove
        if !mosso {
            guard hypot(p.x - partenza.x, p.y - partenza.y) > 8 else { return }
            mosso = true
        }
        let minuti = Double(p.y) / Double(altezza) * 60
        switch gesto {
        case .sposta:
            let durata = n.fine - n.inizio
            n.inizio = min(24 * 60 - durata, max(0, arrotonda(minuti - appiglio)))
            n.fine = n.inizio + durata
            let primo = Int((scorrimentoX() / max(1, colonna)).rounded())
            let i = min(primo + quanti - 1, max(primo, indiceColonna(p.x)))
            if giorni.indices.contains(i) { n.giorno = giorni[i] }
        case .inizio:
            n.inizio = max(0, min(n.fine - 5, arrotonda(minuti)))
        case .fine:
            n.fine = min(24 * 60, max(n.inizio + 5, arrotonda(minuti)))
        }
        if n != stato.presa {
            stato.presa = n
            passi.selectionChanged()
        }
    }

    /// Al bordo la griglia va avanti da sola: su e giù per le ore, di lato per i giorni.
    @objc private func battito() {
        guard let scroll, let superficie, let attivo else { return }
        let p = attivo.location(in: scroll)
        let visibile = scroll.bounds.height - scroll.adjustedContentInset.bottom
        let y = p.y - scroll.contentOffset.y
        let fascia: CGFloat = 56
        var v: CGFloat = 0
        if y < fascia { v = -(fascia - y) / fascia * 9 } else if y > visibile - fascia { v = (y - (visibile - fascia)) / fascia * 9 }
        if v != 0, mosso {
            let massimo = max(-scroll.adjustedContentInset.top, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
            scroll.contentOffset.y = min(massimo, max(-scroll.adjustedContentInset.top, scroll.contentOffset.y + v))
        }
        if gesto == .sposta, mosso {
            let aSinistra = p.x < margineOreCalendario + 20
            let aDestra = p.x > scroll.bounds.width - 20
            if aSinistra || aDestra {
                let ora = CACurrentMediaTime()
                if let da = alBordoDa {
                    if ora - da > 0.55 {
                        alBordoDa = ora
                        let primo = Int((scorrimentoX() / max(1, colonna)).rounded())
                        let salto = quanti == 7 ? 7 : 1
                        let i = primo + (aDestra ? salto : -salto)
                        if giorni.indices.contains(i) {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            vai(giorni[i])
                        }
                    }
                } else {
                    alBordoDa = ora
                }
            } else {
                alBordoDa = nil
            }
        }
        muovi(attivo.location(in: superficie))
    }

    // MARK: Per le prove automatiche

    static weak var ultimo: ControlloreDito?

    /// Dove sono davvero i blocchi sullo schermo: «nome=x,y,l,a;…».
    func blocchiSulloSchermo() -> String {
        guard let superficie, colonna > 1 else { return "" }
        let primo = Int((scorrimentoX() / colonna).rounded())
        var out: [String] = []
        for i in primo..<(primo + quanti) where giorni.indices.contains(i) {
            for b in StatoCalendario.s.giorno(giorni[i]).blocchi {
                let w = (colonna - 2) / CGFloat(b.colonne)
                let locale = CGRect(x: margineOreCalendario + CGFloat(i) * colonna - scorrimentoX() + w * CGFloat(b.colonna) + 1, y: CGFloat(b.inizio) / 60 * altezza, width: w * CGFloat(b.larghezza), height: max(22, CGFloat(b.fineVisiva - b.inizio) / 60 * altezza))
                let r = superficie.convert(locale, to: nil)
                out.append("\(b.evento?.summary.t ?? b.task?.title.t ?? "")=\(r.minX),\(r.minY),\(r.width),\(r.height)")
            }
        }
        return out.joined(separator: ";")
    }

    private func fermaDito() {
        collegamento?.invalidate()
        collegamento = nil
        attivo = nil
        scroll?.isScrollEnabled = true
        interno?.isScrollEnabled = true
    }

    private func rilascia() {
        fermaDito()
        guard let p = stato.presa else { return }
        if p.cambiata {
            salva(p)
            lascia()
        } else if !stato.selezionata {
            // Preso e lasciato lì: si possono tirare i bordi
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if p.evento != nil {
                stato.selezionata = true
                subito.isEnabled = true
            } else {
                lascia()
            }
        }
    }

    func lascia() {
        fermaDito()
        subito.isEnabled = false
        guard mia else { return }
        mia = false
        stato.presa = nil
        stato.selezionata = false
        BloccoPreso.s.id = nil
    }

    private func salva(_ p: Trascinamento.Presa) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let inizio = Tempo.istante(p.giorno, oraCalendario(p.inizio))
        if let e = p.evento, let seduta = e.seduta_id.str {
            // Una seduta: cambia giorno e ora nel Training (e va subito sull'orologio)
            Logica.s.chiama("allenamenti.regole.modificaSeduta", .str(seduta), ["data": .str(p.giorno), "ora": .str(oraCalendario(p.inizio)), "minuti": .num(Double(max(15, p.fine - p.inizio)))])
            GarminBridge.inviaSubito(seduta)
        } else if let e = p.evento, let id = e.own_event_id.str {
            let fine = inizio.addingTimeInterval(Double(p.fine - p.inizio) * 60)
            Azioni.salvaEvento(id: id, valori: ["start_at": .str(Tempo.iso(inizio)), "end_at": .str(Tempo.iso(fine))], minutiPromemoria: Azioni.promemoria(evento: id).compactMap { $0.offset_minutes.int })
        } else if let t = p.task {
            Azioni.modifica(t.id.t, ["due_at": .str(Tempo.iso(inizio)), "due_has_time": true], "Task spostato")
        }
    }
}

/// Un evento nella griglia, come su Windows: fondo tinto, linea di lato dritta, solo le righe che
/// entrano intere (titolo, aula e docente, gruppi, ora).
private struct BloccoEventoVista: View {
    let evento: J
    let larghezza: CGFloat
    let altezza: CGFloat
    let durata: Int
    var colonna = 0
    var sollevato = false

    var body: some View {
        let lezione = evento.own_event_id.isNull ? Lezione.di(evento) : nil
        let tinta = TintaEvento.di(StatoCalendario.s.colore(evento))
        let passato = evento.end_at.t < Tempo.iso(Date())
        let forma = RoundedRectangle(cornerRadius: 6, style: .continuous)
        ZStack(alignment: .leading) {
            tinta.fondo
            tinta.linea.frame(width: 3)
            testi(lezione)
                .foregroundStyle(tinta.testo)
                .padding(.leading, stretto ? 6 : 8)
                .padding(.trailing, stretto ? 2 : 6)
                .padding(.top, compatto ? 0 : 3)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: compatto ? .leading : .topLeading)
        }
        .clipShape(forma)
        .overlay {
            // Solo chi si sovrappone a un altro ha il contorno che li separa
            if colonna > 0 { forma.strokeBorder(Color.sfondoLife, lineWidth: 1.5) }
        }
        .opacity(passato && !sollevato ? 0.6 : 1)
    }

    private var stretto: Bool { larghezza < 70 }
    private var compatto: Bool { altezza < 34 }
    private var riga: CGFloat { stretto ? 13.5 : 15 }
    private var posti: Int { max(1, Int((altezza - (compatto ? 2 : 6)) / riga)) }
    private var grande: CGFloat { stretto ? 11 : 12 }
    private var piccolo: CGFloat { stretto ? 10 : 11 }

    private func titolo(_ t: String, righe: Int) -> some View {
        Text(t)
            .font(.system(size: grande, weight: .semibold))
            .lineLimit(righe)
            .minimumScaleFactor(stretto ? 0.8 : 1)
    }

    private func dettaglio(_ t: String) -> some View {
        Text(t).font(.system(size: piccolo)).monospacedDigit().opacity(0.75).lineLimit(1).frame(height: riga)
    }

    @ViewBuilder
    private func testi(_ lezione: Lezione?) -> some View {
        let orario = "\(Tempo.oraRoma(evento.start_at.str) ?? "") – \(Tempo.oraRoma(evento.end_at.str) ?? "")"
        if let lezione {
            let righeTitolo = posti >= 3 ? 2 : 1
            let dove = lezione.dove
            let gruppi = lezione.gruppi.joined(separator: ", ")
            let resto = posti - righeTitolo
            let conDove = !dove.isEmpty && resto >= 1
            let usate = conDove ? 1 : 0
            let conGruppi = !gruppi.isEmpty && resto - usate >= 1
            let conOra = resto - usate - (conGruppi ? 1 : 0) >= 1
            VStack(alignment: .leading, spacing: 0) {
                titolo(lezione.titolo, righe: righeTitolo)
                if conDove { dettaglio(dove) }
                if conGruppi { dettaglio(gruppi) }
                if conOra { dettaglio(orario) }
            }
        } else {
            let nome = evento.summary.t.isEmpty ? "(senza titolo)" : evento.summary.t
            let righeTitolo = posti >= 2 ? min(3, posti - 1) : 1
            VStack(alignment: .leading, spacing: 0) {
                titolo(nome, righe: righeTitolo)
                if posti >= 2 { dettaglio(orario) }
            }
        }
    }
}

private struct BloccoTaskVista: View {
    let task: J
    var stretto = false
    var body: some View {
        HStack(spacing: 4) {
            if !stretto {
                Casella(task: task, lato: 15).frame(width: 18, height: 18)
            }
            Text(task.title.t).font(.system(size: stretto ? 10 : 11.5, weight: .medium)).foregroundStyle(Color.accentoLife).lineLimit(1).minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 5)
        .frame(maxHeight: .infinity)
        .background(Color.sfondoLife, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.accentoLife.opacity(0.65), lineWidth: 1))
        .opacity(task.completed_at.isNull ? 1 : 0.5)
    }
}

// MARK: - Sopra la griglia

/// Più giorni: i numeri seguono la griglia mentre scorre.
private struct TestataGiorni: View {
    let giorni: [String]
    let indice: [String: Int]
    let colonna: CGFloat
    let quanti: Int
    @Binding var visibile: String?
    @ObservedObject var scorrimento: ScorrimentoCalendario

    var body: some View {
        let base = Int(scorrimento.x / max(1, colonna))
        let da = max(0, base - 2)
        let a = min(giorni.count - 1, base + quanti + 2)
        ZStack(alignment: .topLeading) {
            ForEach(da...a, id: \.self) { i in
                cella(giorni[i])
                    .frame(width: colonna)
                    .offset(x: CGFloat(i) * colonna - scorrimento.x)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: 50, alignment: .top)
        .clipped()
        .padding(.leading, margineOreCalendario)
    }

    private func cella(_ g: String) -> some View {
        let (_, _, n) = Tempo.parti(g)
        let oggi = g == Tempo.oggi()
        return Button {
            tocco()
            StatoCalendario.s.ancora = g
            Preferenze.s.modoCalendario = "day"
        } label: {
            VStack(spacing: 1) {
                Text(Tempo.settimanaBreve[Tempo.giornoSettimana(g)].prefix(quanti == 7 ? 1 : 3).uppercased())
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(oggi ? Color.rossoCalendario : Color.secondarioLife)
                Text("\(n)")
                    .font(.system(size: 16, weight: oggi ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(oggi ? Color.white : Color.primary)
                    .frame(width: 30, height: 30)
                    .background(oggi ? Color.rossoCalendario : Color.clear, in: Circle())
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Le cose di tutto il giorno, sempre in vista.
private struct RigaIntera: View {
    let giorni: [String]
    let indice: [String: Int]
    let colonna: CGFloat
    let quanti: Int
    let visibile: String?
    @ObservedObject var scorrimento: ScorrimentoCalendario
    let apriEvento: (J) -> Void
    let apriTask: (J) -> Void
    @State private var espansa = false

    var body: some View {
        let base = Int((scorrimento.x / max(1, colonna)).rounded())
        let da = max(0, base - 1)
        let a = min(giorni.count - 1, base + quanti + 1)
        let dati = (da...a).map { (i: $0, voci: StatoCalendario.s.giorno(giorni[$0]).interi) }
        let massimo = dati.filter { $0.i >= base && $0.i < base + quanti }.map(\.voci.count).max() ?? 0
        let tetto = espansa ? 8 : 2
        let righe = min(massimo, tetto) + (massimo > tetto ? 1 : 0)
        if righe > 0 {
            VStack(spacing: 0) {
                Divider()
                ZStack(alignment: .topLeading) {
                    ForEach(dati, id: \.i) { d in
                        colonnaVoci(d.voci, tetto: tetto)
                            .frame(width: colonna)
                            .offset(x: CGFloat(d.i) * colonna - scorrimento.x)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: CGFloat(righe) * 25 + 6, alignment: .top)
                .clipped()
                .padding(.leading, margineOreCalendario)
                .overlay(alignment: .topLeading) {
                    Text("tutto il\ngiorno")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Color.secondarioLife)
                        .multilineTextAlignment(.trailing)
                        .frame(width: margineOreCalendario - 8, alignment: .trailing)
                        .padding(.top, 5)
                }
            }
            .animation(.snappy(duration: 0.2), value: espansa)
        }
    }

    private func colonnaVoci(_ voci: [VoceIntera], tetto: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(voci.prefix(tetto)) { v in
                pillola(v)
            }
            if voci.count > tetto {
                Button {
                    tocco()
                    espansa = true
                } label: {
                    Text("+\(voci.count - tetto)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.secondarioLife).frame(height: 21)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 3)
        .padding(.horizontal, 1)
    }

    private func pillola(_ v: VoceIntera) -> some View {
        let tinta = TintaEvento.di(v.colore)
        let task = v.task
        return Button {
            tocco()
            if let e = v.evento { apriEvento(e) } else if let task { apriTask(task) }
        } label: {
            HStack(spacing: 4) {
                if let task, colonna >= 70 { Casella(task: task, lato: 14).frame(width: 17, height: 17) }
                Text(v.titolo.isEmpty ? "(senza titolo)" : v.titolo).font(.system(size: colonna < 70 ? 10 : 11.5, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(height: 22)
            .foregroundStyle(task != nil ? Color.accentoLife : tinta.testo)
            .background(task != nil ? Color.accentoLife.opacity(0.12) : tinta.fondo, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .opacity(task?.completed_at.isNull == false ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let e = v.evento { MenuEvento(e: e) { apriEvento(e) } }
        }
    }
}

// MARK: - Agenda: i giorni in fila sotto il mese (Equatable: mentre si tira il pannello non si ridisegna)

private struct AgendaCalendario: View, Equatable {
    let scelto: String
    let targetScroll: String?
    let versioneDati: Int
    let versioneTraining: Int
    let oraMin: Int
    let selezionaGiorno: (String) -> Void
    let apriGiorno: (String) -> Void
    let apriEvento: (J) -> Void
    let apriTask: (J) -> Void
    let nuovo: (NuovoEventoBersaglio) -> Void

    static func == (lhs: AgendaCalendario, rhs: AgendaCalendario) -> Bool {
        lhs.scelto == rhs.scelto
            && lhs.targetScroll == rhs.targetScroll
            && lhs.versioneDati == rhs.versioneDati
            && lhs.versioneTraining == rhs.versioneTraining
            && lhs.oraMin == rhs.oraMin
    }

    var body: some View {
        let _ = versioneDati
        let _ = versioneTraining
        let oggi = Tempo.oggi()
        let domani = Tempo.piuGiorni(oggi, 1)
        let start: String = {
            if scelto < oggi { return scelto }
            if scelto > Tempo.piuGiorni(oggi, 14) { return Tempo.piuGiorni(scelto, -3) }
            return oggi
        }()
        let giorni = (0..<21).map { Tempo.piuGiorni(start, $0) }

        let sezioni: [(g: String, dati: StatoCalendario.Giorno)] = giorni.compactMap { g in
            let d = StatoCalendario.s.giorno(g)
            let mostra = !d.eventi.isEmpty || !d.tasks.isEmpty || g == scelto || g == oggi || g == domani
            return mostra ? (g, d) : nil
        }

        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(sezioni, id: \.g) { s in
                        sezioneGiorno(s.g, dati: s.dati, oggi: oggi, domani: domani)
                            .id(s.g)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, altezzaBarraLife + 60)
            }
            .scrollIndicators(.hidden)
            .onChange(of: targetScroll) { _, g in
                guard let g else { return }
                withAnimation(.snappy(duration: 0.28)) {
                    proxy.scrollTo(g, anchor: .top)
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    proxy.scrollTo(scelto, anchor: .top)
                }
            }
        }
    }

    private func sezioneGiorno(_ g: String, dati d: StatoCalendario.Giorno, oggi: String, domani: String) -> some View {
        let eOggi = g == oggi
        let eDomani = g == domani
        let (_, m, num) = Tempo.parti(g)
        let nomeSett = Tempo.settimanaLunga[Tempo.giornoSettimana(g)].maiuscola
        let etichettaData = "\(num) \(Tempo.mesiLunghi[max(0, m - 1)].lowercased())"
        let ordinati = d.eventi.sorted { a, b in
            if a.all_day.vero != b.all_day.vero { return a.all_day.vero }
            return a.start_at.t < b.start_at.t
        }

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Button {
                    selezionaGiorno(g)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(eOggi ? "Oggi" : eDomani ? "Domani" : nomeSett)
                            .font(.headline)
                            .foregroundStyle(eOggi ? Color.rossoCalendario : Color.primary)
                        Text(eOggi || eDomani ? "\(nomeSett.lowercased()) \(etichettaData)" : etichettaData)
                            .font(.subheadline)
                            .foregroundStyle(Color.secondarioLife)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()
                if g == scelto {
                    Button {
                        apriGiorno(g)
                    } label: {
                        Text("Vedi le ore")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.rossoCalendario)
                    }
                    .buttonStyle(StilePremuto())
                }
            }
            .padding(.horizontal, 4)

            if ordinati.isEmpty && d.tasks.isEmpty {
                Button {
                    tocco()
                    nuovo(NuovoEventoBersaglio(giorno: g, inizio: "09:00", fine: "10:00"))
                } label: {
                    HStack(spacing: 10) {
                        Circle()
                            .strokeBorder(Color.terziarioLife.opacity(0.5), lineWidth: 1.2)
                            .frame(width: 8, height: 8)
                        Text("Libero")
                            .font(.subheadline)
                            .foregroundStyle(Color.terziarioLife)
                        Spacer()
                        Image(systemName: "plus")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.terziarioLife)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .vetroLife(16)
                }
                .buttonStyle(StilePremuto())
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(ordinati.enumerated()), id: \.element.id) { i, e in
                        if i > 0 { Divider().padding(.leading, 68) }
                        rigaEventoAgenda(e, eOggi: eOggi)
                    }
                    if !ordinati.isEmpty && !d.tasks.isEmpty {
                        Divider().padding(.leading, 68)
                    }
                    ForEach(Array(d.tasks.enumerated()), id: \.element.id) { i, t in
                        if i > 0 { Divider().padding(.leading, 46) }
                        Button {
                            tocco()
                            apriTask(t)
                        } label: {
                            HStack(spacing: 10) {
                                Casella(task: t, lato: 19)
                                Text(t.title.t.isEmpty ? "Task" : t.title.t)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(t.completed_at.isNull ? Color.primary : Color.secondarioLife)
                                    .strikethrough(!t.completed_at.isNull)
                                    .lineLimit(1)
                                Spacer()
                                if let o = Azioni.ora(t) {
                                    Text(o).font(.caption).monospacedDigit().foregroundStyle(Color.secondarioLife)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(StilePremuto())
                    }
                }
                .vetroLife(18)
            }
        }
    }

    private func rigaEventoAgenda(_ e: J, eOggi: Bool) -> some View {
        let l = e.own_event_id.isNull ? Lezione.di(e) : nil
        let tinta = TintaEvento.di(StatoCalendario.s.colore(e))
        let inizioStr = Tempo.oraRoma(e.start_at.str) ?? ""
        let fineStr = Tempo.oraRoma(e.end_at.str) ?? ""
        let inCorso: Bool = {
            guard eOggi, !e.all_day.vero else { return false }
            let m0 = minutiCalendario(inizioStr)
            let m1 = minutiCalendario(fineStr)
            return m0 <= oraMin && m1 > oraMin
        }()
        let fraMinuti: Int? = {
            guard eOggi, !e.all_day.vero, !inCorso else { return nil }
            let diff = minutiCalendario(inizioStr) - oraMin
            return (diff > 0 && diff <= 90) ? diff : nil
        }()
        let sotto = l?.dove ?? e.location.t

        return Button {
            tocco()
            apriEvento(e)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .trailing, spacing: 1) {
                    if e.all_day.vero {
                        Text("Tutto")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.secondarioLife)
                    } else {
                        Text(inizioStr)
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(inCorso ? Color.rossoCalendario : Color.primary)
                        Text(fineStr)
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(Color.terziarioLife)
                    }
                }
                .frame(width: 42, alignment: .trailing)

                Capsule()
                    .fill(tinta.linea)
                    .frame(width: 3.5, height: 34)

                VStack(alignment: .leading, spacing: 2) {
                    Text(l?.titolo ?? (e.summary.t.isEmpty ? "(senza titolo)" : e.summary.t))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    if !sotto.isEmpty {
                        Text(sotto)
                            .font(.caption)
                            .foregroundStyle(Color.secondarioLife)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if inCorso {
                    Text("adesso")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.rossoCalendario)
                } else if let fra = fraMinuti {
                    Text("fra \(fra) min")
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(StilePremuto())
        .contextMenu { MenuEvento(e: e) { apriEvento(e) } }
    }
}

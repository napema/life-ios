import Combine
import SwiftUI

/// Dove sei in Life: la Home o un modulo, e su quale pagina. Da qui passano anche widget e notifiche.
final class Instradatore: ObservableObject {
    static let s = Instradatore()

    struct Apertura: Identifiable, Equatable {
        let modulo: Modulo
        /// Nuovo a ogni apertura: il modulo riparte sempre dalla sua pagina principale.
        let id = UUID()
    }
    struct LinkEvento: Identifiable, Equatable {
        let id: String
        let giorno: String
    }
    struct LinkTask: Identifiable, Equatable {
        let id: String
    }

    @Published private(set) var aperta: Apertura?
    /// La pagina del modulo aperto (per il Calendario è il suo modo di vista).
    @Published private(set) var pagina = ""
    @Published var task: LinkTask?
    @Published var evento: LinkEvento?
    @Published var nuovoTask = false
    @Published var piu: FoglioPiu?
    @Published var movimento: String?
    /// Dove finisce il task del «+»: la lista che stai guardando.
    var contestoTask: [String: J] = [:]
    var contestoNuovo: [String: J] = [:]
    /// La scheda con cui si apre il prossimo modulo, se non la prima.
    var schedaIniziale: String?

    /// Apre un modulo dalla sua pagina principale. Se è già aperto resta dov'è.
    func apri(_ m: Modulo) {
        if Modulo.inPerf.contains(m.id) {
            ApriPerf.modulo(m.id)
            return
        }
        guard aperta?.modulo != m else { return }
        var partenza = schedaIniziale ?? m.pagine.first?.id ?? ""
        if m == .calendario {
            // Il Calendario è l'eccezione: riapre nella vista in cui l'hai lasciato
            StatoCalendario.s.ancora = nil
            if schedaIniziale == nil, m.pagine.contains(where: { $0.id == Preferenze.s.modoCalendario }) { partenza = Preferenze.s.modoCalendario }
            Preferenze.s.modoCalendario = partenza
        }
        schedaIniziale = nil
        contestoTask = [:]
        pagina = partenza
        aperta = Apertura(modulo: m)
    }

    func vai(_ p: String) {
        if aperta?.modulo == .calendario { Preferenze.s.modoCalendario = p }
        pagina = p
    }

    /// Il Calendario fermo su un giorno.
    func apriGiorno(_ g: String) {
        apri(.calendario)
        StatoCalendario.s.ancora = g
    }

    func chiudi() {
        withAnimation(.easeOut(duration: 0.2)) { aperta = nil }
        Scena.s.scopri()
    }

    func apri(url: URL) {
        guard url.scheme == "life" else { return }
        let parti = url.pathComponents.filter { $0 != "/" }
        switch url.host() ?? "" {
        case "todo": apri(.todo)
        case "calendario": apri(.calendario)
        // Dai widget: apri sempre la mini-app giusta (To do, Calendario, Finanze) e il foglio sopra,
        // così chiudendo il foglio resti dentro l'app invece di tornare alla Home di Life.
        case "nuovo-task":
            apri(.todo)
            contestoNuovo = [:]
            nuovoTask = true
        case "task":
            apri(.todo)
            if let id = parti.first { task = LinkTask(id: id) }
        case "evento":
            let giorno = parti.count > 1 ? parti[1] : Tempo.oggi()
            apriGiorno(giorno)
            if let id = parti.first { evento = LinkEvento(id: id, giorno: giorno) }
        case "finanze":
            if let m = Modulo.di("finanze") { apri(m) }
            movimento = parti.first == "entrata" ? "in" : "out"
        case "modulo":
            if let id = parti.first, let m = Modulo.di(id) { apri(m) }
        // Le sedute si aprono in Perf.
        case "seduta":
            ApriPerf.seduta(parti.first)
        // la notifica «Il PC ti ha mandato un file»
        case "vassoio": apri(.vassoio)
        default: break
        }
    }
}

/// Che cosa si vede davvero. Un modulo prima si prepara da invisibile, già a tutto schermo, e solo quando è
/// fermo compare: così l'animazione non si divide in due e non aspetta i calcoli.
/// Mai ingrandirlo o spostarlo mentre si apre: iOS ricalcolerebbe i margini e il contenuto salterebbe.
final class Scena: ObservableObject {
    static let s = Scena()
    @Published private(set) var modulo: Instradatore.Apertura?
    /// La Home è tutta coperta e si può spegnere.
    @Published private(set) var homeCoperta = false

    @MainActor
    func mostra(_ a: Instradatore.Apertura) async {
        try? await Task.sleep(for: .milliseconds(40))
        guard !Task.isCancelled, Instradatore.s.aperta == a else { return }
        Ritmo.s.dove = a.modulo.nome
        Ritmo.s.sveglia()
        withAnimation(.easeOut(duration: 0.24)) {
            modulo = a
        } completion: {
            if Instradatore.s.aperta == a { self.homeCoperta = true }
        }
    }

    func scopri() {
        homeCoperta = false
        Ritmo.s.dove = "Home"
        Ritmo.s.sveglia()
        withAnimation(.easeOut(duration: 0.2)) { modulo = nil }
    }
}

/// L'evento di un collegamento (widget, notifica). All'avvio a freddo i dati possono non esserci
/// ancora: si aspetta che arrivino invece di mostrare un foglio vuoto.
struct EventoDaLink: View {
    let link: Instradatore.LinkEvento
    let modifica: (String) -> Void
    @ObservedObject private var archivio = Archivio.s
    @State private var scaduto = false

    var body: some View {
        let _ = archivio.versione
        let (da, a) = Tempo.intervallo(link.giorno)
        if let e = Azioni.eventi(da: da, a: a).first(where: { $0.id.t == link.id || $0.own_event_id.t == link.id }) {
            DettaglioEvento(evento: e, modifica: modifica)
        } else if scaduto {
            ContentUnavailableView("Evento non trovato", systemImage: "calendar.badge.exclamationmark", description: Text("Forse è stato spostato o cancellato."))
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .task {
                    try? await Task.sleep(for: .seconds(4))
                    scaduto = true
                }
        }
    }
}

/// Un modulo: le sue pagine restano vive finché è aperto, e alla prossima apertura si riparte da capo.
struct MiniApp: View {
    let modulo: Modulo
    @ObservedObject private var instradatore = Instradatore.s
    @ObservedObject private var preferenze = Preferenze.s
    @State private var viste: Set<String> = []

    var body: some View {
        ZStack {
            Color.sfondoLife.ignoresSafeArea()
            switch modulo.id {
            case "todo": VistaTodo()
            case "calendario":
                NavigationStack { VistaCalendario(modo: preferenze.modoCalendario == "agenda" ? "month" : preferenze.modoCalendario) }
            case "vassoio":
                NavigationStack { VistaVassoio().spazioBarra() }
            default:
                ForEach(modulo.pagine) { p in
                    let sua = p.id == instradatore.pagina
                    if sua || viste.contains(p.id) {
                        NavigationStack { contenuto(p.id).spazioBarra() }
                            .opacity(sua ? 1 : 0)
                            .allowsHitTesting(sua)
                            .accessibilityHidden(!sua)
                            .zIndex(sua ? 1 : 0)
                    }
                }
            }
        }
        .tint(Color(hex: modulo.colore))
        .environment(\.accentoPagina, Color(hex: modulo.colore))
        .onChange(of: instradatore.pagina, initial: true) { _, p in viste.insert(p) }
        // la carta del ciclo e il consiglio del Riepilogo portano all'Analisi
        .onReceive(NotificationCenter.default.publisher(for: .finanzeVaiAnalisi)) { _ in
            guard modulo.id == "finanze" else { return }
            withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) { instradatore.vai("analisi") }
        }
    }

    @ViewBuilder
    private func contenuto(_ s: String) -> some View {
        switch modulo.id {
        case "finanze": VistaFinanze(scheda: s)
        case "abitudini": VistaAbitudini(scheda: s)
        case "sezione": VistaSezione(scheda: s)
        case "rank": VistaRank(scheda: s)
        default: EmptyView()
        }
    }
}

/// Gli avvisi stanno in una finestra sopra a tutto (anche sopra i fogli aperti), che non prende i tocchi.
enum FinestraAvvisi {
    private static var finestra: UIWindow?
    private static var ascolto: AnyCancellable?
    private static var spegni: DispatchWorkItem?
    @MainActor static func installa() {
        guard finestra == nil, let scena = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let w = UIWindow(windowScene: scena)
        let h = UIHostingController(rootView: StratoBanner())
        h.view.backgroundColor = .clear
        w.rootViewController = h
        w.windowLevel = .alert + 1
        w.overrideUserInterfaceStyle = .dark
        w.isUserInteractionEnabled = false
        w.isHidden = true
        finestra = w
        // C'è solo quando c'è un avviso: una finestra sempre stesa sopra tutto si paga a ogni fotogramma
        ascolto = Avvisi.s.$avviso.receive(on: DispatchQueue.main).sink { a in
            spegni?.cancel()
            if a != nil {
                finestra?.isHidden = false
                Ritmo.s.sveglia()
            } else {
                let d = DispatchWorkItem { finestra?.isHidden = true }
                spegni = d
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: d)
            }
        }
    }
}

private struct StratoBanner: View {
    @ObservedObject private var avvisi = Avvisi.s
    var body: some View {
        VStack {
            if let a = avvisi.avviso {
                AvvisoBanner(avviso: a)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .padding(.top, 8)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(duration: 0.3), value: avvisi.avviso)
    }
}

/// «Annulla» sta sopra qualsiasi mini-app; gli avvisi li disegna FinestraAvvisi.
struct StratoAvvisi: ViewModifier {
    @ObservedObject private var annulla = Annulla.s

    func body(content: Content) -> some View {
        content
            .onAppear {
                FinestraAvvisi.installa()
                Ritmo.s.installa()
            }
            .overlay(alignment: .bottom) {
                if let e = annulla.etichetta {
                    HStack(spacing: 12) {
                        Text(e).font(.subheadline).lineLimit(1)
                        Spacer(minLength: 8)
                        Button("Annulla") { annulla.esegui() }.font(.subheadline.weight(.semibold))
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 46)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.horizontal, 16)
                    .padding(.bottom, altezzaBarraLife + 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.3), value: annulla.etichetta)
    }
}

struct IconaApp: View {
    let modulo: Modulo
    var lato: CGFloat = 60
    var body: some View {
        Image(systemName: modulo.icona)
            .font(.system(size: lato * 0.43, weight: .medium))
            .foregroundStyle(Color(hex: modulo.colore))
            .frame(width: lato, height: lato)
            .background(Color(hex: modulo.colore).opacity(0.14), in: RoundedRectangle(cornerRadius: lato * 0.24, style: .continuous))
    }
}

// MARK: - La ricerca di tutta Life

struct VistaCerca: View {
    @State private var testo = ""
    @Environment(\.dismiss) private var chiudi
    @State private var cercando = true
    @ObservedObject private var archivio = Archivio.s

    var body: some View {
        let _ = archivio.versione
        let q = testo.trimmingCharacters(in: .whitespaces).lowercased()
        let app = q.isEmpty ? Modulo.app : Modulo.app.filter { $0.nome.lowercased().contains(q) }
        let task = q.isEmpty ? [] : Azioni.tasks.filter { $0.title.t.lowercased().contains(q) }.prefix(20)
        let eventi = q.isEmpty ? [] : cercaEventi(q)
        let movimenti = q.isEmpty ? [] : cercaMovimenti(q)
        List {
            if !app.isEmpty {
                Section("App") {
                    ForEach(app) { m in
                        Button { esciE { Instradatore.s.apri(m) } } label: {
                            HStack(spacing: 12) {
                                IconaApp(modulo: m, lato: 32)
                                Text(m.nome).foregroundStyle(Color.primary)
                            }
                        }
                    }
                }
            }
            if !task.isEmpty {
                Section("To do") {
                    ForEach(Array(task), id: \.id) { t in
                        Button { esciE { Instradatore.s.apri(url: LinkLife.task(t.id.str)) } } label: {
                            riga("checkmark.square.fill", "#34C759", t.title.t, Azioni.giorno(t))
                        }
                    }
                }
            }
            if !eventi.isEmpty {
                Section("Calendario") {
                    ForEach(eventi, id: \.self) { e in
                        Button {
                            let giorno = Tempo.dataRoma(Tempo.data(e.start_at.t) ?? Date())
                            esciE {
                                Instradatore.s.apriGiorno(giorno)
                                Instradatore.s.evento = Instradatore.LinkEvento(id: e.id.t, giorno: giorno)
                            }
                        } label: {
                            riga("calendar", "#FF453A", e.summary.t, Tempo.data(e.start_at.t).map { Tempo.dataRoma($0) })
                        }
                    }
                }
            }
            if !movimenti.isEmpty {
                Section("Finanze") {
                    ForEach(movimenti, id: \.self) { m in
                        Button { esciE { Modulo.di("finanze").map { Instradatore.s.apri($0) } } } label: {
                            riga("eurosign.circle.fill", "#FF9500", m.nota.t, "\(m.data.t) · \(euro(m.imp))")
                        }
                    }
                }
            }
            if !q.isEmpty, app.isEmpty, task.isEmpty, eventi.isEmpty, movimenti.isEmpty {
                ContentUnavailableView.search(text: testo)
            }
        }
        .fondoLife()
        .navigationTitle("Cerca")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { chiudi() } }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { VistaImpostazioni() } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Impostazioni")
            }
        }
        .searchable(text: $testo, isPresented: $cercando, placement: .navigationBarDrawer(displayMode: .always), prompt: "Task, eventi, movimenti, app")
    }

    /// Prima si chiude il foglio, poi si va: due fogli insieme non si aprono.
    private func esciE(_ fai: @escaping () -> Void) {
        tocco()
        chiudi()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: fai)
    }

    private func riga(_ icona: String, _ colore: String, _ titolo: String, _ sotto: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icona).foregroundStyle(Color(hex: colore)).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(titolo.isEmpty ? "Senza titolo" : titolo).foregroundStyle(Color.primary).lineLimit(1)
                if let sotto, !sotto.isEmpty { Text(sotto).font(.caption).foregroundStyle(Color.secondarioLife) }
            }
        }
    }

    private func cercaEventi(_ q: String) -> [J] {
        let oggi = Tempo.oggi()
        let (da, _) = Tempo.intervallo(Tempo.piuGiorni(oggi, -30))
        let (_, a) = Tempo.intervallo(Tempo.piuGiorni(oggi, 120))
        return Array(Azioni.eventi(da: da, a: a).filter { $0.summary.t.lowercased().contains(q) }.prefix(20))
    }

    private func cercaMovimenti(_ q: String) -> [J] {
        let tutti = Logica.s.chiama("finanze.dati.movimentiVivi").list
        return Array(tutti.filter { $0.nota.t.lowercased().contains(q) }.sorted { $0.data.t > $1.data.t }.prefix(20))
    }
}

// MARK: - I widget visti dentro l'app (per controllarli sul simulatore)

struct AnteprimaWidget: View {
    private var voce: VoceWidget { VoceWidget(date: Date(), dati: .esempio) }

    private func cornice<C: View>(_ larghezza: CGFloat, _ altezza: CGFloat, @ViewBuilder _ c: () -> C) -> some View {
        c()
            .padding(14)
            .frame(width: larghezza, height: altezza, alignment: .topLeading)
            .background(Color.sfondoLife, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                cornice(358, 170) { VistaOggiWidget(v: voce, forza: .systemMedium) }
                cornice(358, 170) { VistaPromemoriaWidget(v: voce, forza: .systemMedium) }
                HStack(spacing: 12) {
                    cornice(170, 170) { VistaTodoWidget(v: voce, forza: .systemSmall) }
                    cornice(170, 170) { VistaCalendarioWidget(v: voce, forza: .systemSmall) }
                }
                HStack(spacing: 12) {
                    cornice(170, 170) { VistaFinanzeWidget(forza: .systemSmall) }
                    cornice(170, 170) { VistaEventiWidget(v: voce, forza: .systemSmall) }
                }
                cornice(358, 76) { BloccoEventoWidget(v: voce, forza: .accessoryRectangular) }
            }
            .padding()
        }
        .background { SfondoLife() }
    }
}

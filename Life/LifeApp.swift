import BackgroundTasks
import SwiftUI
import WidgetKit

@main
struct LifeApp: App {
    @Environment(\.scenePhase) private var fase
    @StateObject private var rete = Rete.s
    @StateObject private var preferenze = Preferenze.s
    private let demo = ProcessInfo.processInfo.environment["LIFE_DEMO"]

    init() {
        // JavaScript e archivio si preparano in parallelo, fuori dal thread principale
        DispatchQueue.global(qos: .userInteractive).async { _ = Logica.s }
        DispatchQueue.global(qos: .userInteractive).async { _ = Archivio.s }
        Notifiche.s.avvia()
        Notifiche.s.registraAttivita()
        Misure.s.avviaSentinella()
        // I pulsanti della Live Activity dell'allenamento (serie fatta, +15", salta)
        AzioniAllenamento.gestore = { SessionePalestra.azioneDaFuori($0) }
        // Gli avvisi dal PC (vassoio): Life resta in ascolto anche in sottofondo
        DispatchQueue.main.async { AscoltoPC.s.avvia() }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if demo == "login" {
                    Accesso()
                } else if rete.connesso || demo != nil {
                    Radice(demo: demo).onAppear(perform: avvia)
                } else {
                    Accesso()
                }
            }
            .onOpenURL { url in
                if rete.connesso || demo != nil { Instradatore.s.apri(url: url) }
            }
            // I pulsanti dei widget (Uscita, Entrata, Nuovo task) arrivano da qui
            .onAppear {
                LinkLife.gestore = { url in
                    if Rete.s.connesso || ProcessInfo.processInfo.environment["LIFE_DEMO"] != nil { Instradatore.s.apri(url: url) }
                }
                if let u = LinkLife.prendiInAttesa() { LinkLife.gestore?(u) }
            }
            .preferredColorScheme(preferenze.aspetto == "light" ? .light : preferenze.aspetto == "dark" ? .dark : nil)
            .tint(.accentoLife)
        }
        .onChange(of: fase) { _, nuova in
            switch nuova {
            case .active:
                if let u = LinkLife.prendiInAttesa() { LinkLife.gestore?(u) }
                Logica.s.visibile(true)
                Logica.s.battito()
                Archivio.s.applicaCompletatiDalWidget()
                Archivio.s.segnaEventiSporchi()
                Archivio.s.avvia()
                Archivio.s.aggiornaWidgetPresto()
                Notifiche.s.aggiornaPermesso()
                Task { await Notifiche.s.controllaVassoio() }
                Task { await AggiornaLogica.controlla() }
                Task { await collegaWidget() }
                // L'orologio: corse nuove coi giri, sedute da mandare, icone verdi solo se vero
                GarminBridge.nuovaApertura()
                Task { await GarminBridge.giro() }
            case .background:
                Logica.s.visibile(false)
                Archivio.s.ferma()
                Archivio.s.salvaOra()
                Archivio.s.aggiornaWidgetOra()
                Logica.s.salvaMemoriaOra()
                Notifiche.s.riprogramma()
                Notifiche.s.pianificaAttivita()
            default:
                break
            }
        }
    }

    /// I widget parlano da soli col server, all'indirizzo personale di questo account.
    private func collegaWidget() async {
        guard rete.connesso, let r = try? await Rete.s.righe("widget_chiave", "select=indirizzo", da: 0, a: 0).first else { return }
        ClienteWidget.collega(indirizzo: r.indirizzo.str)
    }

    private func avvia() {
        Misure.s.traguardo("primo frame")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Logica.s.preparaLetture() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { Misure.s.salva() }
        Task { await collegaWidget() }
        if demo != nil { Dimostrazione.carica() }
        Logica.s.avvia()
        Archivio.s.avvia()
        Notifiche.s.riprogramma()
    }
}

private struct VoceAdesso: Equatable {
    let modulo: Modulo
    let titolo: String
    let sotto: String
}

/// Life è il contenitore: la sua barra porta alla giornata, alle app e alla ricerca.
/// To do, Calendario e i moduli sono mini-app: ognuna si apre con la sua barra.
struct Radice: View {
    var demo: String? = nil
    @ObservedObject private var notifiche = Notifiche.s
    @ObservedObject private var instradatore = Instradatore.s
    @ObservedObject private var fogli = Fogli.s
    @Namespace private var zoom
    @State private var editorEvento: NuovoEventoBersaglio?
    @State private var scheda = "oggi"
    @State private var impostazioni = false
    @State private var anteprimaWidget = false
    @State private var adesso: VoceAdesso?

    var body: some View {
        TabView(selection: $scheda) {
            Tab("Oggi", systemImage: "sun.max", value: "oggi") {
                NavigationStack { Home() }
            }
            Tab("App", systemImage: "square.grid.2x2", value: "app") {
                NavigationStack { GrigliaApp(zoom: zoom) }
            }
            Tab(value: "cerca", role: .search) {
                NavigationStack { VistaCerca() }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: adesso != nil) {
            if let adesso {
                Button {
                    tocco()
                    if ["allenamenti", "mobilita"].contains(adesso.modulo.id) { instradatore.allenati() } else { instradatore.apri(adesso.modulo) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: adesso.modulo.icona).foregroundStyle(Color(hex: adesso.modulo.colore))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(adesso.titolo).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(adesso.sotto).font(.caption2).foregroundStyle(Color.secondarioLife).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .modifier(StratoAvvisi())
        .fullScreenCover(item: $instradatore.aperta) { a in
            MiniApp(modulo: a.modulo)
                .navigationTransition(.zoom(sourceID: a.idZoom, in: zoom))
        }
        .sheet(isPresented: $impostazioni) {
            NavigationStack { VistaImpostazioni() }
        }
        .sheet(isPresented: $anteprimaWidget) { AnteprimaWidget() }
        // I collegamenti (widget, notifiche) aprono subito il loro foglio, qui sulla Home. Se è aperta
        // una mini-app li mostra lei, che sta sopra: per questo qui valgono solo quando non ce n'è.
        .sheet(item: seFuori($instradatore.task)) { t in SchedaTask(idTask: t.id) }
        .sheet(isPresented: Binding(get: { instradatore.aperta == nil && instradatore.nuovoTask }, set: { instradatore.nuovoTask = $0 })) { NuovoTask(contesto: [:]) }
        .sheet(item: seFuori($instradatore.evento)) { link in
            EventoDaLink(link: link) { id in
                instradatore.evento = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { editorEvento = NuovoEventoBersaglio(idEvento: id) }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $editorEvento) { b in EditorEvento(bersaglio: b) }
        .sheet(item: seFuori($fogli.aperto)) { f in FoglioFinanzeVista(foglio: f) }
        .onReceive(instradatore.$movimento) { tipo in
            guard let tipo, instradatore.aperta == nil else { return }
            instradatore.movimento = nil
            fogli.apri(.movimento(nil, tipo, nil))
        }
        .onChange(of: notifiche.daAprire) { _, apri in
            gestisciNotifica(apri)
        }
        .onAppear {
            applicaDemo()
            aggiornaAdesso()
            gestisciNotifica(notifiche.daAprire)
        }
        .onReceive(Logica.s.$versione) { _ in aggiornaAdesso() }
        .onReceive(Archivio.s.$versione) { _ in aggiornaAdesso() }
        // Ogni minuto il giorno può cambiare; i moduli lo sanno da qui
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in
            Logica.s.battito()
            aggiornaAdesso()
            Task { await AggiornaLogica.controlla() }
        }
        .task { await AggiornaLogica.controlla() }
    }

    private func gestisciNotifica(_ apri: String?) {
        guard let apri else { return }
        notifiche.daAprire = nil
        // I promemoria di allenamenti e mobilità li manda Life, ma si aprono in Perf
        if apri == "modulo:allenamenti" || apri == "modulo:mobilita" {
            instradatore.allenati()
            return
        }
        // «tipo:resto» → life://tipo/resto: il task, l'evento (col suo giorno), la seduta, il modulo
        if let due = apri.firstIndex(of: ":"), let u = URL(string: "life://\(apri[..<due])/\(apri[apri.index(after: due)...])") {
            instradatore.apri(url: u)
        }
    }

    private func seFuori<T>(_ b: Binding<T?>) -> Binding<T?> {
        Binding(get: { instradatore.aperta == nil ? b.wrappedValue : nil }, set: { b.wrappedValue = $0 })
    }

    private func aggiornaAdesso() {
        let nuovo = cosaAdesso()
        if nuovo != adesso { adesso = nuovo }
    }

    /// Quello che conta adesso, sopra la barra: la cosa in ritardo o il prossimo evento di oggi.
    private func cosaAdesso() -> VoceAdesso? {
        if let v = Logica.s.chiama("home.quadro").prio.list.first, let m = Modulo.di(v.modulo.t) {
            return VoceAdesso(modulo: m, titolo: v.nome.t, sotto: v.quando.str == "tardi" ? "In ritardo · \(m.nome)" : "Adesso · \(m.nome)")
        }
        let (da, a) = Tempo.intervallo(Tempo.oggi())
        let ora = Tempo.iso(Date())
        guard let e = Azioni.eventi(da: da, a: a).first(where: { !$0.all_day.vero && $0.end_at.t > ora }) else { return nil }
        return VoceAdesso(modulo: .calendario, titolo: e.summary.t, sotto: "Alle \(Tempo.oraRoma(e.start_at.str) ?? "")")
    }

    private func applicaDemo() {
        guard let demo else { return }
        let parti = demo.split(separator: ":").map(String.init)
        let vista = parti.first ?? ""
        instradatore.schedaIniziale = parti.count > 1 ? parti[1] : nil
        switch vista {
        case "app", "cerca", "oggi": scheda = vista
        case "todo": instradatore.apri(.todo)
        case "calendario":
            if let modo = instradatore.schedaIniziale { Preferenze.s.modoCalendario = modo } else { Preferenze.s.modoCalendario = "day" }
            instradatore.schedaIniziale = nil
            instradatore.apri(.calendario)
        case "impostazioni": impostazioni = true
        case "widget": anteprimaWidget = true
        default:
            if let m = Modulo.di(vista) { instradatore.apri(m) }
        }
    }
}

struct TaskAperto: Identifiable {
    let task: J
    var id: String { task.id.t }
}

struct AvvisoBanner: View {
    let avviso: Logica.Avviso
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: avviso.tipo == "errore" ? "exclamationmark.triangle.fill" : avviso.tipo == "festa" ? "party.popper.fill" : "checkmark.circle.fill")
                .foregroundStyle(avviso.tipo == "errore" ? Color.pericoloLife : Color.successoLife)
            Text(avviso.testo).font(.subheadline).lineLimit(3)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .padding(.horizontal, 16)
    }
}

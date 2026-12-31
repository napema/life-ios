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
        // Gli avvisi dal PC (vassoio): Life resta in ascolto anche in sottofondo
        if demo == nil { DispatchQueue.main.async { AscoltoPC.s.avvia() } }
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
                Notifiche.s.riprogrammaPresto(0.4)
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
        if demo != nil { Dimostrazione.finanze() }
        Archivio.s.avvia()
        Notifiche.s.riprogrammaPresto(0.6)
        if demo == nil, Notifiche.s.permesso == .notDetermined {
            Notifiche.s.chiediPermesso()
        }
    }
}

/// Life: la Home sotto, il modulo aperto sopra, e una barra sola che li tiene insieme.
struct Radice: View {
    var demo: String? = nil
    @ObservedObject private var notifiche = Notifiche.s
    @ObservedObject private var instradatore = Instradatore.s
    @ObservedObject private var scena = Scena.s
    @ObservedObject private var fogli = Fogli.s
    @State private var editorEvento: NuovoEventoBersaglio?
    @State private var cerca = false
    @State private var impostazioni = false
    @State private var anteprimaWidget = false

    var body: some View {
        let inHome = instradatore.aperta == nil
        ZStack {
            Home(cerca: $cerca, impostazioni: $impostazioni)
                .opacity(scena.homeCoperta ? 0 : 1)
                .allowsHitTesting(inHome)
                .accessibilityHidden(!inHome)
            if let a = instradatore.aperta {
                MiniApp(modulo: a.modulo)
                    .opacity(scena.modulo == a ? 1 : 0)
                    .task { await scena.mostra(a) }
                    .id(a.id)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
        }
        .overlay(alignment: .bottom) { BarraLife() }
        .modifier(StratoAvvisi())
        .sheet(isPresented: $cerca) { NavigationStack { VistaCerca() } }
        .sheet(isPresented: $impostazioni) { NavigationStack { VistaImpostazioni() } }
        .sheet(isPresented: $anteprimaWidget) { AnteprimaWidget() }
        // Il «+» e i collegamenti (widget, notifiche): i fogli stanno qui, una volta sola per tutta l'app
        .sheet(item: $instradatore.piu) { f in
            switch f {
            case .evento(let b): EditorEvento(bersaglio: b)
            case .abitudine: ModificaAbitudine(id: nil)
            case .prova(let soloVoto): FoglioNuovaProva(soloVoto: soloVoto)
            }
        }
        .sheet(item: $instradatore.task) { t in SchedaTask(idTask: t.id) }
        .sheet(isPresented: $instradatore.nuovoTask) { NuovoTask(contesto: instradatore.contestoNuovo) }
        .sheet(item: $instradatore.evento) { link in
            EventoDaLink(link: link) { id in
                instradatore.evento = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { editorEvento = NuovoEventoBersaglio(idEvento: id) }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $editorEvento) { b in EditorEvento(bersaglio: b) }
        .sheet(item: $fogli.aperto) { f in FoglioFinanzeVista(foglio: f) }
        .onReceive(instradatore.$movimento) { tipo in
            guard let tipo else { return }
            instradatore.movimento = nil
            fogli.apri(.movimento(nil, tipo, nil))
        }
        .onChange(of: notifiche.daAprire) { _, apri in
            gestisciNotifica(apri)
        }
        .onAppear {
            applicaDemo()
            gestisciNotifica(notifiche.daAprire)
        }
        // Ogni minuto il giorno può cambiare; i moduli lo sanno da qui
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in
            Logica.s.battito()
            Task { await AggiornaLogica.controlla() }
        }
        .task { await AggiornaLogica.controlla() }
    }

    private func gestisciNotifica(_ apri: String?) {
        guard let apri else { return }
        notifiche.daAprire = nil
        // «tipo:resto» → life://tipo/resto: il task, l'evento (col suo giorno), la seduta, il modulo
        if let due = apri.firstIndex(of: ":"), let u = URL(string: "life://\(apri[..<due])/\(apri[apri.index(after: due)...])") {
            instradatore.apri(url: u)
        }
    }

    private func applicaDemo() {
        guard let demo else { return }
        let parti = demo.split(separator: ":").map(String.init)
        let vista = parti.first ?? ""
        instradatore.schedaIniziale = parti.count > 1 ? parti[1] : nil
        switch vista {
        case "oggi": instradatore.schedaIniziale = nil
        case "cerca": cerca = true
        case "impostazioni": impostazioni = true
        case "widget": anteprimaWidget = true
        case "nuovo":
            instradatore.schedaIniziale = nil
            instradatore.apri(.todo)
            instradatore.nuovoTask = true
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

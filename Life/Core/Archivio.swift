import Foundation
import Observation
import SwiftUI

/// Stato della sincronizzazione separato dai dati: aggiornare «in corso»/«fermo»/ora ogni 30 s
/// non deve ridisegnare Home, Liste, Calendario e Radice.
final class StatoArchivio: ObservableObject {
    static let s = StatoArchivio()
    @Published var stato: Archivio.StatoSync = .fermo
    @Published var inCoda = 0
    @Published var ultimaSync: Date?
}

/// Come src/data/db.ts + sync.ts: copia locale, coda delle modifiche, push e pull verso Supabase.
/// L'app legge sempre da qui, anche offline. Vince l'ultima scrittura che arriva;
/// le modifiche locali ancora in coda non vengono mai sovrascritte.
final class Archivio: ObservableObject, Observable {
    static let s = Archivio()

    static let tabelle = ["areas", "projects", "headings", "tasks", "calendars", "events", "reminders", "calendar_subscriptions"]
    private static let colonne: [String: [String]] = [
        "areas": ["id", "name", "sort_order", "deleted_at"],
        "projects": ["id", "name", "color", "emoji", "is_inbox", "sort_order", "area_id", "notes", "completed_at", "archived_at", "deleted_at"],
        "headings": ["id", "project_id", "title", "sort_order", "archived_at", "deleted_at"],
        "tasks": ["id", "project_id", "heading_id", "title", "notes", "due_at", "due_has_time", "evening", "someday", "deadline", "checklist", "tags", "priority", "rrule", "series_id", "completed_at", "sort_order", "deleted_at"],
        "calendars": ["id", "name", "color", "is_default", "hidden", "sort_order", "deleted_at"],
        "events": ["id", "calendar_id", "title", "notes", "location", "start_at", "end_at", "all_day", "rrule", "deleted_at", "origine"],
        "reminders": ["id", "task_id", "event_id", "remind_at", "offset_minutes", "deleted_at"],
        "calendar_subscriptions": ["id", "name", "url", "color", "enabled", "hidden", "deleted_at"],
    ]

    enum StatoSync: Equatable { case fermo, inCorso, offline, errore(String) }

    /// Cresce SOLO a ogni modifica reale dei dati: le schermate non si ridisegnano a vuoto ogni 30 s.
    @Published private(set) var versione = 0 {
        didSet { registro.withMutation(of: self, keyPath: \.versione) {} }
    }
    /// Come in `Logica`: chi legge i dati mentre si disegna si aggiorna da solo.
    private let registro = ObservationRegistrar()
    var stato: StatoSync {
        get { StatoArchivio.s.stato }
        set {
            let aggiorna = { if StatoArchivio.s.stato != newValue { StatoArchivio.s.stato = newValue } }
            if Thread.isMainThread { aggiorna() } else { DispatchQueue.main.async(execute: aggiorna) }
        }
    }
    var inCoda: Int {
        get { StatoArchivio.s.inCoda }
        set {
            let aggiorna = { if StatoArchivio.s.inCoda != newValue { StatoArchivio.s.inCoda = newValue } }
            if Thread.isMainThread { aggiorna() } else { DispatchQueue.main.async(execute: aggiorna) }
        }
    }
    var ultimaSync: Date? {
        get { StatoArchivio.s.ultimaSync }
        set {
            let aggiorna = { StatoArchivio.s.ultimaSync = newValue }
            if Thread.isMainThread { aggiorna() } else { DispatchQueue.main.async(execute: aggiorna) }
        }
    }

    private var righe: [String: [String: J]] {
        get {
            serratura.lock()
            defer { serratura.unlock() }
            return righeInterne
        }
        set {
            serratura.lock()
            righeInterne = newValue
            serratura.unlock()
        }
    }
    private let serratura = NSLock()
    private var righeInterne: [String: [String: J]] = [:]
    private var eventiIcs: [J] = []
    private var coda: [String] = [] // "tabella|id"
    private var cursori: [String: String] = [:]
    private var eventiSporchi = true
    private var eventiScaricati = Date.distantPast
    private var salvataggio: DispatchWorkItem?
    private var aggWidget: DispatchWorkItem?
    private var inEsecuzione = false
    private var ancora = false
    private var timerSync: Timer?
    private var attesa: DispatchWorkItem?

    private let cartella: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("archivio", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    init() { carica() }

    // MARK: Lettura

    func tutte(_ tabella: String) -> [J] {
        registro.access(self, keyPath: \.versione)
        return Array((righe[tabella] ?? [:]).values)
    }
    func riga(_ tabella: String, _ id: String) -> J? {
        registro.access(self, keyPath: \.versione)
        return righe[tabella]?[id]
    }
    var ics: [J] {
        registro.access(self, keyPath: \.versione)
        return eventiIcs
    }

    // MARK: Scrittura

    /// Scrive in locale e mette in coda per il server.
    func scrivi(_ tabella: String, _ nuove: [J], sincronizza: Bool = true) {
        var t = righe[tabella] ?? [:]
        for r in nuove {
            guard let id = r.id.str else { continue }
            t[id] = r
            coda.append("\(tabella)|\(id)")
        }
        righe[tabella] = t
        inCoda = coda.count
        tocca()
        if tabella == "events" { Logica.s.eventiCambiati() }
        if tabella == "reminders" || tabella == "tasks" || tabella == "events" { Notifiche.s.riprogrammaPresto() }
        if sincronizza { pianifica(0.4) }
    }

    func scrivi(_ tabella: String, _ r: J) { scrivi(tabella, [r]) }

    private func tocca() {
        versione &+= 1
        Logica.s.datiCambiati()
        salvaPresto()
        aggiornaWidgetPresto()
    }

    /// Aggiorna i widget di iOS direttamente dai dati locali (0 ms, sempre identici all'app, anche offline).
    func aggiornaWidgetPresto() {
        let sched = { [weak self] in
            self?.aggWidget?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.aggiornaWidgetOra() }
            self?.aggWidget = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
        }
        if Thread.isMainThread { sched() } else { DispatchQueue.main.async(execute: sched) }
    }

    func aggiornaWidgetOra() {
        let esegui = {
            let oggi = Tempo.oggi()
            let domani = Tempo.piuGiorni(oggi, 1)
            let (anno, mese, giorno) = Tempo.parti(oggi)
            let primo = Tempo.ymd(anno, mese, 1)
            let giorniMese = Tempo.giorniNelMese(anno, mese)
            let ultimo = Tempo.ymd(anno, mese, giorniMese)
            let sette = Tempo.piuGiorni(oggi, 7)
            let finePeriodo = sette > ultimo ? sette : ultimo
            let daPeriodo = primo < oggi ? primo : oggi
            let (daIso, _) = Tempo.intervallo(daPeriodo)
            let (_, aIso) = Tempo.intervallo(finePeriodo)

            let progetti = Azioni.progetti
            let chiaviColore: [String: String] = ["blue": "#0A84FF", "purple": "#AF52DE", "green": "#34C759", "orange": "#FF9500", "pink": "#FF2D55", "yellow": "#FFCC00", "gray": "#8E8E93"]
            let hex: (String?) -> String = { c in
                guard let c, !c.isEmpty else { return "#8E8E93" }
                return c.hasPrefix("#") ? c : (chiaviColore[c.lowercased()] ?? "#8E8E93")
            }
            let nomiProg = Dictionary(uniqueKeysWithValues: progetti.map { ($0.id.t, $0.is_inbox.vero ? "In entrata" : $0.name.t) })
            let colProg = Dictionary(uniqueKeysWithValues: progetti.map { ($0.id.t, hex($0.color.str)) })

            let tasksOggi = Azioni.tasks
                .filter { Azioni.inOggi($0, oggi) }
                .sorted { x, y in
                    let rx = Azioni.inRitardo(x, oggi), ry = Azioni.inRitardo(y, oggi)
                    if rx != ry { return rx }
                    let sx = x.evening.vero, sy = y.evening.vero
                    if sx != sy { return !sx }
                    let ox = Azioni.ora(x) ?? "99", oy = Azioni.ora(y) ?? "99"
                    if ox != oy { return ox < oy }
                    return Azioni.ordina(x, y)
                }
                .map { t in
                    DatiWidget.Task(
                        id: t.id.str,
                        titolo: t.title.t.isEmpty ? "(senza titolo)" : t.title.t,
                        ora: Azioni.ora(t),
                        lista: t.project_id.str.flatMap { nomiProg[$0] },
                        colore: t.project_id.str.flatMap { colProg[$0] } ?? "#0A84FF",
                        inRitardo: Azioni.inRitardo(t, oggi),
                        sera: t.evening.vero
                    )
                }

            let sorgenti = Azioni.sorgenti
            let nomeCal = Dictionary(uniqueKeysWithValues: sorgenti.map { ($0.id, $0.nome) })
            let colCal = Dictionary(uniqueKeysWithValues: sorgenti.map { ($0.id, hex($0.colore)) })
            let eventiRaw = Azioni.eventi(da: daIso, a: aIso)

            var conEventi = Set<Int>()
            var eventiOggi: [DatiWidget.Evento] = []
            var eventiDomani: [DatiWidget.Evento] = []
            var prossimi: [DatiWidget.Evento] = []

            for e in eventiRaw {
                guard let dStart = Tempo.dataRoma(e.start_at.str) else { continue }
                let dEndRaw = Tempo.dataRoma(e.end_at.str) ?? dStart
                let dEnd = e.all_day.vero ? max(dStart, Tempo.piuGiorni(dEndRaw, -1)) : dEndRaw
                var cur = max(dStart, primo)
                while cur <= min(dEnd, ultimo) {
                    conEventi.insert(Tempo.parti(cur).2)
                    cur = Tempo.piuGiorni(cur, 1)
                }
                let sid = e.subscription_id.t
                let colore = e.colore.str.map(hex) ?? colCal[sid] ?? "#8E8E93"
                let titolo = e.summary.t.isEmpty ? "(senza titolo)" : e.summary.t
                let inizio = e.all_day.vero ? nil : Tempo.oraRoma(e.start_at.str)
                let fine = e.all_day.vero ? nil : Tempo.oraRoma(e.end_at.str)
                let cal = nomeCal[sid]
                let luogo = e.location.str

                if dStart <= oggi && dEnd >= oggi {
                    eventiOggi.append(DatiWidget.Evento(id: e.id.str, titolo: titolo, inizio: inizio, fine: fine, colore: colore, calendario: cal, luogo: luogo, data: oggi, giorno: "Oggi"))
                }
                if dStart <= domani && dEnd >= domani {
                    eventiDomani.append(DatiWidget.Evento(id: e.id.str, titolo: titolo, inizio: inizio, fine: fine, colore: colore, calendario: cal, luogo: luogo, data: domani, giorno: "Domani"))
                }
                if dStart >= oggi && dStart <= sette {
                    let gLabel: String
                    if dStart == oggi { gLabel = "Oggi" }
                    else if dStart == domani { gLabel = "Domani" }
                    else { gLabel = "\(Tempo.settimanaBreve[Tempo.giornoSettimana(dStart)].maiuscola) \(Tempo.parti(dStart).2)" }
                    prossimi.append(DatiWidget.Evento(id: e.id.str, titolo: titolo, inizio: inizio, fine: fine, colore: colore, calendario: cal, luogo: luogo, data: dStart, giorno: gLabel))
                }
            }

            let dati = DatiWidget(
                oggi: oggi,
                titolo: "\(Tempo.settimanaLunga[Tempo.giornoSettimana(oggi)].maiuscola) \(giorno) \(Tempo.mesiLunghi[max(0, mese - 1)].lowercased())",
                mese: DatiWidget.Mese(
                    nome: Tempo.mesiLunghi[max(0, mese - 1)].lowercased(),
                    anno: anno,
                    giorni: giorniMese,
                    primoGiornoSettimana: (Tempo.giornoSettimana(primo) + 6) % 7,
                    conEventi: conEventi.sorted()
                ),
                prossimi: prossimi,
                eventi: eventiOggi,
                domani: eventiDomani,
                task: tasksOggi
            )
            ClienteWidget.salvaDaApp(dati)
        }
        if Thread.isMainThread { esegui() } else { DispatchQueue.main.async(execute: esegui) }
    }

    /// Applica subito nell'app i task spuntati dai widget mentre l'app era chiusa.
    func applicaCompletatiDalWidget() {
        let ids = ClienteWidget.completatiDalWidget()
        guard !ids.isEmpty else { return }
        for id in ids {
            if let t = riga("tasks", id), t.completed_at.isNull {
                Azioni.completa(t)
            }
        }
    }

    // MARK: Persistenza

    private func file(_ nome: String) -> URL { cartella.appendingPathComponent("\(nome).json") }

    private func carica() {
        for t in Self.tabelle {
            guard let d = try? Data(contentsOf: file(t)) else { continue }
            var mappa: [String: J] = [:]
            for r in J.parse(d).list { if let id = r.id.str { mappa[id] = r } }
            righe[t] = mappa
        }
        if let d = try? Data(contentsOf: file("calendar_events")) { eventiIcs = J.parse(d).list }
        if let d = try? Data(contentsOf: file("meta")) {
            let m = J.parse(d)
            coda = m.coda.list.compactMap(\.str)
            cursori = m.cursori.dict.compactMapValues(\.str)
        }
        inCoda = coda.count
    }

    private func salvaPresto() {
        salvataggio?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.salvaOra() }
        salvataggio = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: w)
    }

    func salvaOra() {
        salvataggio?.cancel()
        let istantanea = righe
        let ics = eventiIcs
        let meta: J = ["coda": .arr(coda.map { .str($0) }), "cursori": .obj(cursori.mapValues { .str($0) })]
        let dir = cartella
        DispatchQueue.global(qos: .utility).async {
            for (t, m) in istantanea {
                try? J.arr(Array(m.values)).codificato.write(to: dir.appendingPathComponent("\(t).json"), options: .atomic)
            }
            try? J.arr(ics).codificato.write(to: dir.appendingPathComponent("calendar_events.json"), options: .atomic)
            try? meta.codificato.write(to: dir.appendingPathComponent("meta.json"), options: .atomic)
        }
    }

    func svuota() {
        righe = [:]
        eventiIcs = []
        coda = []
        cursori = [:]
        inCoda = 0
        for t in Self.tabelle + ["calendar_events", "meta"] { try? FileManager.default.removeItem(at: file(t)) }
        versione &+= 1
    }

    // MARK: Sincronizzazione

    func avvia() {
        timerSync?.invalidate()
        // Rete di sicurezza: il realtime qui non c'è, si guarda ogni 30 secondi con l'app aperta
        timerSync = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.pianifica(0) }
        pianifica(0)
    }

    func ferma() { timerSync?.invalidate() }

    func segnaEventiSporchi() { eventiSporchi = true }

    func pianifica(_ ritardo: TimeInterval) {
        attesa?.cancel()
        let w = DispatchWorkItem { [weak self] in
            Task { @MainActor in await self?.sincronizza() }
        }
        attesa = w
        DispatchQueue.main.asyncAfter(deadline: .now() + ritardo, execute: w)
    }

    @MainActor
    func sincronizza() async {
        if inEsecuzione {
            ancora = true
            return
        }
        guard Rete.s.connesso else { return }
        inEsecuzione = true
        stato = .inCorso
        var modificato = false
        var erroreSync: Error?
        do {
            let inviato = try await push()
            if inviato { modificato = true }
        } catch {
            erroreSync = error
        }
        do {
            // Anche se push fallisce (es. una riga in coda rifiutata), pull continua così gli aggiornamenti arrivano lo stesso
            let ricevuto = try await pull()
            if ricevuto { modificato = true }
        } catch {
            if erroreSync == nil { erroreSync = error }
        }
        if let error = erroreSync {
            let e = error as NSError
            stato = e.domain == NSURLErrorDomain ? .offline : .errore(error.localizedDescription)
        } else {
            stato = .fermo
            ultimaSync = Date()
        }
        if modificato { Notifiche.s.riprogramma() }
        inEsecuzione = false
        inCoda = coda.count
        if modificato { salvaPresto() }
        if ancora {
            ancora = false
            pianifica(1)
        }
    }

    @MainActor
    private func push() async throws -> Bool {
        let inviati = coda
        guard !inviati.isEmpty else { return false }
        for t in Self.tabelle {
            let ids = Set(inviati.filter { $0.hasPrefix("\(t)|") }.map { String($0.dropFirst(t.count + 1)) })
            guard !ids.isEmpty, let cols = Self.colonne[t] else { continue }
            let lista: [J] = ids.compactMap { righe[t]?[$0] }.map { r in
                var o: [String: J] = [:]
                for c in cols {
                    if let v = r.dict[c] { o[c] = v }
                }
                return .obj(o)
            }
            var i = 0
            while i < lista.count {
                try await Rete.s.upsert(t, Array(lista[i..<min(i + 200, lista.count)]))
                i += 200
            }
        }
        // Ciò che è arrivato in coda mentre si inviava resta per il prossimo giro
        coda.removeFirst(min(inviati.count, coda.count))
        inCoda = coda.count
        return true
    }

    @MainActor
    private func pull() async throws -> Bool {
        var cambiati = false
        for t in Self.tabelle {
            let cursore = cursori[t] ?? "1970-01-01T00:00:00Z"
            // 2 minuti di sovrapposizione: transazioni che terminano fuori ordine
            let base = Tempo.data(cursore) ?? Date(timeIntervalSince1970: 0)
            let da = Tempo.iso(base.addingTimeInterval(-120))
            var ultimo = cursore
            var inizio = 0
            while true {
                let enc = da.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? da
                let pagina = try await Rete.s.righe(t, "select=*&updated_at=gt.\(enc)&order=updated_at.asc", da: inizio, a: inizio + 999)
                if pagina.isEmpty { break }
                let normalizzate = await Task.detached(priority: .utility) { pagina.map(Tempo.normalizza) }.value
                // Il controllo della coda va fatto adesso, non a inizio giro: un tocco arrivato mentre
                // la rete rispondeva verrebbe sovrascritto dalla copia vecchia del server
                let inAttesa = Set(coda)
                var mappa = righe[t] ?? [:]
                for n in normalizzate {
                    guard let id = n.id.str, !inAttesa.contains("\(t)|\(id)") else { continue }
                    // la sovrapposizione di 2 minuti riporta righe già note: uguali non ridisegnano niente
                    if mappa[id] == n { continue }
                    mappa[id] = n
                    cambiati = true
                    if t == "calendar_subscriptions" { eventiSporchi = true }
                }
                righe[t] = mappa
                if let u = pagina.last?.updated_at.str, u > ultimo { ultimo = u }
                if pagina.count < 1000 { break }
                inizio += 1000
            }
            cursori[t] = ultimo
        }
        if cambiati {
            tocca()
            Logica.s.eventiCambiati()
        }

        // Eventi di calendario .ics: finestra completa, se cambiati o ogni 15 minuti
        guard eventiSporchi || Date().timeIntervalSince(eventiScaricati) > 15 * 60 else { return cambiati }
        eventiSporchi = false
        eventiScaricati = Date()
        let daData = Tempo.iso(Date().addingTimeInterval(-31 * 86400))
        let enc = daData.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? daData
        var tutti: [J] = []
        var inizio = 0
        while true {
            let pagina = try await Rete.s.righe("calendar_events", "select=id,subscription_id,uid,summary,description,location,start_at,end_at,all_day,status&end_at=gte.\(enc)&order=start_at.asc", da: inizio, a: inizio + 999)
            let norm = await Task.detached(priority: .utility) { pagina.map(Tempo.normalizza) }.value
            tutti += norm
            if pagina.count < 1000 { break }
            inizio += 1000
        }
        guard tutti != eventiIcs else { return cambiati }
        eventiIcs = tutti
        tocca()
        return true
    }

    /// Chiede al server di riscaricare subito i calendari.
    @MainActor
    func aggiornaCalendari() async throws {
        await sincronizza()
        try await Rete.s.funzione("refresh-calendars")
        eventiSporchi = true
        pianifica(0)
    }

    /// Svuota il cestino davvero, anche dal server.
    @MainActor
    func eliminaDefinitivamente(tasks ids: [String]) async throws {
        await sincronizza()
        var i = 0
        while i < ids.count {
            let pezzo = Array(ids[i..<min(i + 100, ids.count)])
            try await Rete.s.elimina("tasks", ids: pezzo)
            for id in pezzo { righe["tasks"]?[id] = nil }
            i += 100
        }
        tocca()
    }
}

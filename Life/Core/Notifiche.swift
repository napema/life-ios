import BackgroundTasks
import Foundation
import UserNotifications

/// I promemoria come notifiche locali: con un Apple ID gratuito le push da server non esistono.
/// iOS ne tiene in coda al massimo 64, quindi si programmano le più vicine a ogni modifica o sincronizzazione.
final class Notifiche: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let s = Notifiche()
    static let attivita = "life.aggiornamento"
    private static let massimo = 60
    private static let prefisso = "promemoria:"
    private static let fusoRoma = TimeZone(identifier: "Europe/Rome") ?? .current

    static let giorno: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = fusoRoma
        return f
    }()
    private static let oraFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.timeZone = fusoRoma
        return f
    }()
    private static let calendarioRoma: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = fusoRoma
        return c
    }()

    @Published private(set) var permesso: UNAuthorizationStatus = .notDetermined
    @Published private(set) var programmate: Int = 0
    @Published private(set) var prossima: Date?
    @Published private(set) var ultimoErrore: String?
    /// Un task, evento, seduta o modulo aperto toccando la notifica.
    @Published var daAprire: String?

    private var lavoroRiprogramma: DispatchWorkItem?
    private var lavoroSync: Task<Void, Never>?

    func avvia() {
        let centro = UNUserNotificationCenter.current()
        centro.delegate = self
        aggiornaPermesso()
        aggiornaStatoCoda()
    }

    func aggiornaPermesso() {
        UNUserNotificationCenter.current().getNotificationSettings { impostazioni in
            DispatchQueue.main.async { self.permesso = impostazioni.authorizationStatus }
        }
    }

    func aggiornaStatoCoda() {
        Task {
            let attesa = await UNUserNotificationCenter.current().pendingNotificationRequests()
            let prossime = attesa.compactMap { ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? ($0.trigger as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate() }.sorted()
            await MainActor.run {
                self.programmate = attesa.count
                self.prossima = prossime.first
            }
        }
    }

    func chiediPermesso() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, err in
            DispatchQueue.main.async {
                if let err { self.ultimoErrore = err.localizedDescription }
                self.aggiornaPermesso()
                self.riprogramma()
            }
        }
    }

    /// Invia una notifica di test locale tra 5 secondi per verificare permessi, audio e banner.
    func inviaTest() async -> String {
        let centro = UNUserNotificationCenter.current()
        do {
            let ok = try await centro.requestAuthorization(options: [.alert, .sound, .badge])
            let settings = await centro.notificationSettings()
            await MainActor.run { self.permesso = settings.authorizationStatus }
            guard ok, settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional || settings.authorizationStatus == .ephemeral else {
                let msg = "Permesso negato: abilita le notifiche nelle Impostazioni di iOS."
                await MainActor.run { self.ultimoErrore = msg }
                return msg
            }
            let c = UNMutableNotificationContent()
            c.title = "Notifiche attive"
            c.body = "Oggi, \(Self.oraFmt.string(from: Date())) · Tutto pronto su Life"
            c.sound = .default
            c.interruptionLevel = .active
            c.threadIdentifier = "test"
            let req = UNNotificationRequest(
                identifier: "test:\(Int(Date().timeIntervalSince1970))",
                content: c,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
            )
            try await centro.add(req)
            await MainActor.run { self.ultimoErrore = nil }
            aggiornaStatoCoda()
            return "Notifica di test in arrivo fra 5 secondi (blocca pure lo schermo per provarla)."
        } catch {
            let msg = "Errore test notifiche: \(error.localizedDescription)"
            await MainActor.run { self.ultimoErrore = msg }
            return msg
        }
    }

    /// Riprogramma con un breve debounce (0,25 s) così modifiche ravvicinate non si accavallano
    /// e ogni promemoria appena creato/spostato è subito in coda anche offline.
    func riprogrammaPresto(_ ritardo: TimeInterval = 0.25) {
        let sched = { [weak self] in
            self?.lavoroRiprogramma?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.riprogramma() }
            self?.lavoroRiprogramma = w
            DispatchQueue.main.asyncAfter(deadline: .now() + ritardo, execute: w)
        }
        if Thread.isMainThread { sched() } else { DispatchQueue.main.async(execute: sched) }
    }

    // MARK: - Formattazione notifiche

    private struct Voce {
        let id: String
        let quando: Date
        let titolo: String
        let sottotitolo: String
        let corpo: String
        let testoBreve: String
        let apri: String
        let gruppo: String
        let rilevanza: Double
        /// true per promemoria a minuto esatto (17:01 -> 17:01:00 spaccato)
        let alMinutoEsatto: Bool
    }

    private static func quandoBreve(_ d: Date) -> String {
        let g = Tempo.dataRoma(d)
        let oggi = Tempo.dataRoma(Date())
        let nome = g == oggi ? "Oggi" : g == Tempo.piuGiorni(oggi, 1) ? "Domani" : Tempo.etichetta(g).maiuscola
        return "\(nome), \(Self.oraFmt.string(from: d))"
    }

    private static func estratto(_ testo: String?, maxLen: Int = 160) -> String? {
        guard let raw = testo?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let pulito = raw.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        if pulito.count <= maxLen { return pulito }
        return String(pulito.prefix(maxLen - 1)) + "…"
    }

    private static func titolo(_ t: String?) -> String {
        let pulito = t?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return pulito.isEmpty ? "Promemoria" : pulito
    }

    /// "Tra 15 minuti, alle 10:00", "Domani alle 10:00", "Domani, tutto il giorno".
    private static func quando(_ evento: J, da avviso: Date) -> String {
        guard let inizio = Tempo.data(evento.start_at.str) else { return "" }
        let giorno = Tempo.dataRoma(inizio), quello = Tempo.dataRoma(avviso)
        let nome = giorno == quello ? "Oggi" : giorno == Tempo.piuGiorni(quello, 1) ? "Domani" : Tempo.etichetta(giorno).maiuscola
        if evento.all_day.vero { return "\(nome), tutto il giorno" }
        let minuti = Int((inizio.timeIntervalSince(avviso) / 60).rounded()), ora = Tempo.oraRoma(inizio)
        if minuti <= 0 { return "Adesso · \(ora)" }
        return minuti < 60 ? "Tra \(minuti) min · \(ora)" : "\(nome), \(ora)"
    }

    /// Più promemoria nello stesso minuto diventano uno solo, che apre la lista giusta.
    private static func unisci(_ voci: [Voce]) -> [Voce] {
        Dictionary(grouping: voci) { Int($0.quando.timeIntervalSince1970 / 60) }.values.flatMap { insieme -> [Voce] in
            guard insieme.count > 1, let prima = insieme.min(by: { $0.id < $1.id }) else { return insieme }
            let task = insieme.allSatisfy { $0.gruppo == "todo" }, eventi = insieme.allSatisfy { $0.gruppo == "calendario" }
            let etichetta = "\(insieme.count) \(task ? "promemoria" : eventi ? "impegni" : "avvisi") · \(Self.quandoBreve(prima.quando))"
            let elenco = insieme.map(\.testoBreve).sorted().map { "• \($0)" }.joined(separator: "\n")
            return [Voce(id: prima.id, quando: prima.quando, titolo: etichetta, sottotitolo: "",
                         corpo: elenco, testoBreve: etichetta, apri: eventi ? "calendario:oggi" : "todo:oggi", gruppo: prima.gruppo, rilevanza: 1.0, alMinutoEsatto: true)]
        }
    }

    /// Mette in coda i promemoria futuri non cancellati e toglie quelli che non valgono più.
    func riprogramma() {
        let adesso = Date()
        let archivio = Archivio.s
        var voci: [Voce] = []

        // 1. Task e impegni in stile Apple Reminders: titolo sempre leggibile per intero, mai testo generico.
        var taskConReminder = Set<String>()
        for r in archivio.tutte("reminders") {
            guard r.deleted_at.isNull, let id = r.id.str, let quando = Tempo.data(r.remind_at.str), quando > adesso else { continue }
            if let t = r.task_id.str, let task = archivio.riga("tasks", t) {
                if !task.deleted_at.isNull || !task.completed_at.isNull { continue }
                taskConReminder.insert(t)
                let nome = Self.titolo(task.title.str)
                let progetto = task.project_id.str.flatMap { archivio.riga("projects", $0) }
                let lista = progetto?.is_inbox.vero == true ? nil : progetto?.name.str
                let scade = task.due_has_time.vero ? Tempo.data(task.due_at.str) : nil
                let momento = Self.quandoBreve(scade ?? quando)
                let meta = [momento, lista].compactMap { $0 }.joined(separator: " · ")
                let aperte = task.checklist.list.filter { !$0.done.vero }.count
                let extra = Self.estratto(task.notes.str) ?? (aperte > 0 ? "\(aperte == 1 ? "1 voce" : "\(aperte) voci") in checklist" : nil)
                if nome.count <= 30 && extra == nil {
                    voci.append(Voce(id: id, quando: quando, titolo: nome, sottotitolo: "", corpo: meta, testoBreve: nome,
                                     apri: "task:\(t)", gruppo: "todo", rilevanza: 1.0, alMinutoEsatto: true))
                } else {
                    let testa = lista.map { "\($0) · \(momento)" } ?? momento
                    let corpo = extra.map { "\(nome)\n\($0)" } ?? nome
                    voci.append(Voce(id: id, quando: quando, titolo: testa, sottotitolo: "", corpo: corpo, testoBreve: nome,
                                     apri: "task:\(t)", gruppo: "todo", rilevanza: 1.0, alMinutoEsatto: true))
                }
            } else if let e = r.event_id.str, let evento = archivio.riga("events", e) {
                if !evento.deleted_at.isNull { continue }
                let nome = Self.titolo(evento.title.str)
                let giorno = Tempo.dataRoma(evento.start_at.str) ?? Tempo.oggi()
                let luogo = evento.location.str?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let momento = Self.quando(evento, da: quando)
                let meta = [momento, luogo].filter { !$0.isEmpty }.joined(separator: " · ")
                let noteEv = Self.estratto(evento.notes.str)
                if nome.count <= 30 && noteEv == nil {
                    voci.append(Voce(id: id, quando: quando, titolo: nome, sottotitolo: "", corpo: meta.isEmpty ? Self.quandoBreve(quando) : meta,
                                     testoBreve: nome, apri: "evento:\(e)/\(giorno)", gruppo: "calendario", rilevanza: 1.0, alMinutoEsatto: true))
                } else {
                    let testa = momento.isEmpty ? Self.quandoBreve(quando) : momento
                    let corpo = noteEv.map { "\(nome)\n\($0)" } ?? nome
                    voci.append(Voce(id: id, quando: quando, titolo: testa, sottotitolo: luogo, corpo: corpo,
                                     testoBreve: nome, apri: "evento:\(e)/\(giorno)", gruppo: "calendario", rilevanza: 1.0, alMinutoEsatto: true))
                }
            }
        }
        // Copertura automatica: se un task aperto ha un orario ma manca la riga in reminders, avvisa comunque all'ora di scadenza.
        if Preferenze.s.promemoriaAutomatico {
            for task in archivio.tutte("tasks") {
                guard task.deleted_at.isNull, task.completed_at.isNull, task.due_has_time.vero,
                      let tid = task.id.str, !taskConReminder.contains(tid),
                      let quando = Tempo.data(task.due_at.str), quando > adesso else { continue }
                let nome = Self.titolo(task.title.str)
                let progetto = task.project_id.str.flatMap { archivio.riga("projects", $0) }
                let lista = progetto?.is_inbox.vero == true ? nil : progetto?.name.str
                let momento = Self.quandoBreve(quando)
                let meta = [momento, lista].compactMap { $0 }.joined(separator: " · ")
                let aperte = task.checklist.list.filter { !$0.done.vero }.count
                let extra = Self.estratto(task.notes.str) ?? (aperte > 0 ? "\(aperte == 1 ? "1 voce" : "\(aperte) voci") in checklist" : nil)
                if nome.count <= 30 && extra == nil {
                    voci.append(Voce(id: "auto-\(tid)", quando: quando, titolo: nome, sottotitolo: "", corpo: meta, testoBreve: nome,
                                     apri: "task:\(tid)", gruppo: "todo", rilevanza: 1.0, alMinutoEsatto: true))
                } else {
                    let testa = lista.map { "\($0) · \(momento)" } ?? momento
                    let corpo = extra.map { "\(nome)\n\($0)" } ?? nome
                    voci.append(Voce(id: "auto-\(tid)", quando: quando, titolo: testa, sottotitolo: "", corpo: corpo, testoBreve: nome,
                                     apri: "task:\(tid)", gruppo: "todo", rilevanza: 1.0, alMinutoEsatto: true))
                }
            }
        }
        voci = Self.unisci(voci)

        // 2. Rank: che cosa studiare la mattina, il debito la sera (al massimo due al giorno).
        // Corpo, allenamento e pasti non stanno qui: li segue Perf, così non arriva mai la stessa cosa due volte.
        for n in Logica.s.chiama("rank.notifiche").list {
            guard let id = n.id.str, let g = n.giorno.str, let o = n.ora.str else { continue }
            let quando = Tempo.istante(g, o)
            if quando <= adesso { continue }
            let sera = o > "17:00"
            let titoloRank = sera ? "Sei indietro con lo studio" : "Da studiare oggi"
            let corpoRank = n.corpo.t.replacingOccurrences(of: "Oggi per Rank: ", with: "").replacingOccurrences(of: " · ", with: ", ")
            voci.append(Voce(id: id, quando: quando, titolo: titoloRank, sottotitolo: "",
                             corpo: corpoRank, testoBreve: titoloRank, apri: "modulo:rank", gruppo: "rank", rilevanza: 0.8, alMinutoEsatto: true))
        }
        DispatchQueue.main.async { GarminBridge.inviaAutomatico() }

        voci.sort { $0.quando < $1.quando }
        let scelte = Array(voci.prefix(Self.massimo))
        let centro = UNUserNotificationCenter.current()
        lavoroSync?.cancel()
        lavoroSync = Task {
            let attesa = await centro.pendingNotificationRequests()
            guard !Task.isCancelled else { return }
            let giusti = Set(scelte.map { Self.prefisso + $0.id })
            let via = attesa.map(\.identifier).filter { $0.hasPrefix(Self.prefisso) && !giusti.contains($0) }
            if !via.isEmpty { centro.removePendingNotificationRequests(withIdentifiers: via) }

            var primoErrore: String?
            let oraAttuale = Date()
            for v in scelte {
                guard !Task.isCancelled else { return }
                guard v.quando > oraAttuale else { continue }

                var bersaglio = v.quando
                if v.alMinutoEsatto {
                    var c0 = Self.calendarioRoma.dateComponents([.year, .month, .day, .hour, .minute], from: v.quando)
                    c0.second = 0
                    if let arrotondata = Self.calendarioRoma.date(from: c0), arrotondata.timeIntervalSince(oraAttuale) >= 2 {
                        bersaglio = arrotondata
                    }
                }
                let distanza = bersaglio.timeIntervalSince(oraAttuale)
                guard distanza > 0 else { continue }

                let c = UNMutableNotificationContent()
                c.title = v.titolo
                if v.corpo.isEmpty {
                    c.body = v.sottotitolo.isEmpty ? Self.quandoBreve(bersaglio) : v.sottotitolo
                } else {
                    if !v.sottotitolo.isEmpty { c.subtitle = v.sottotitolo }
                    c.body = v.corpo
                }
                c.sound = .default
                c.interruptionLevel = .active
                c.threadIdentifier = v.gruppo
                c.relevanceScore = v.rilevanza
                c.userInfo = ["apri": v.apri]

                let trigger: UNNotificationTrigger
                if distanza <= 120 {
                    trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, distanza), repeats: false)
                } else {
                    var comp = Self.calendarioRoma.dateComponents([.year, .month, .day, .hour, .minute, .second], from: bersaglio)
                    comp.timeZone = Self.fusoRoma
                    trigger = UNCalendarNotificationTrigger(dateMatching: comp, repeats: false)
                }
                let q = UNNotificationRequest(identifier: Self.prefisso + v.id, content: c, trigger: trigger)
                do {
                    try await centro.add(q)
                } catch {
                    if primoErrore == nil { primoErrore = error.localizedDescription }
                }
            }

            let dopo = await centro.pendingNotificationRequests()
            let prossime = dopo.compactMap { ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? ($0.trigger as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate() }.sorted()
            await MainActor.run {
                self.programmate = dopo.count
                self.prossima = prossime.first
                self.ultimoErrore = primoErrore
            }
        }
    }

    // MARK: In primo piano e al tocco

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let apri = response.notification.request.content.userInfo["apri"] as? String
        await MainActor.run { self.daAprire = apri }
    }

    // MARK: Il vassoio: «Il PC ti ha mandato un file»

    private static let chiaveVassoio = "vassoio.avvisati"

    /// I file arrivati dal PC che non hai ancora visto: una notifica (toccandola si apre il vassoio).
    /// Gira in sottofondo (quando iOS lo concede) e ogni volta che Life torna in primo piano.
    func controllaVassoio() async {
        guard Rete.s.connesso, let righe = try? await Rete.s.righe("vassoio", "select=id,nome&da=eq.pc&ritirato_iphone=eq.false&order=creato.desc", da: 0, a: 19) else { return }
        let visti = Set(UserDefaults.standard.stringArray(forKey: Self.chiaveVassoio) ?? [])
        let nuovi = righe.filter { !visti.contains($0.id.t) }
        guard let primo = nuovi.first else { return }
        segnaVassoioVisto(nuovi.map { $0.id.t })
        let c = UNMutableNotificationContent()
        c.title = nuovi.count == 1 ? "Un file dal PC" : "\(nuovi.count) file dal PC"
        c.body = nuovi.prefix(3).map { $0.nome.t }.joined(separator: ", ")
        c.sound = .default
        c.threadIdentifier = "vassoio"
        c.relevanceScore = 0.9
        c.userInfo = ["apri": "vassoio:apri"]
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "vassoio:\(primo.id.t)", content: c, trigger: nil))
    }

    func segnaVassoioVisto(_ id: [String]) {
        var visti = UserDefaults.standard.stringArray(forKey: Self.chiaveVassoio) ?? []
        for i in id where !visti.contains(i) { visti.append(i) }
        UserDefaults.standard.set(Array(visti.suffix(300)), forKey: Self.chiaveVassoio)
    }

    // MARK: Aggiornamento in background

    func registraAttivita() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.attivita, using: nil) { attivita in
            guard let a = attivita as? BGAppRefreshTask else { return }
            self.pianificaAttivita()
            let lavoro = Task { @MainActor in
                await Archivio.s.sincronizza()
                GarminBridge.nuovaApertura()
                await GarminBridge.giro()
                Archivio.s.salvaOra()
                await self.controllaVassoio()
                a.setTaskCompleted(success: true)
            }
            a.expirationHandler = { lavoro.cancel() }
        }
    }

    /// iOS decide quando: chiediamo ogni mezz'ora, senza garanzie.
    func pianificaAttivita() {
        let q = BGAppRefreshTaskRequest(identifier: Self.attivita)
        q.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(q)
    }
}

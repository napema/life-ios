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
    /// Un task, evento, seduta o modulo aperto toccando la notifica.
    @Published var daAprire: String?

    private var lavoroRiprogramma: DispatchWorkItem?
    private let codaCentro = DispatchQueue(label: "life.notifiche.centro")

    func avvia() {
        let centro = UNUserNotificationCenter.current()
        centro.delegate = self
        aggiornaPermesso()
    }

    func aggiornaPermesso() {
        UNUserNotificationCenter.current().getNotificationSettings { impostazioni in
            DispatchQueue.main.async { self.permesso = impostazioni.authorizationStatus }
        }
    }

    func chiediPermesso() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
            DispatchQueue.main.async {
                self.aggiornaPermesso()
                self.riprogramma()
            }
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
        let apri: String
        let gruppo: String
        let rilevanza: Double
        /// true per promemoria a minuto esatto (17:01 -> 17:01:00 spaccato)
        let alMinutoEsatto: Bool
    }

    private static func estratto(_ testo: String?, maxLen: Int = 130) -> String? {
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
        if minuti <= 0 { return "Comincia adesso" }
        return minuti < 60 ? "Tra \(minuti) minuti, alle \(ora)" : "\(nome) alle \(ora)"
    }

    /// Più promemoria nello stesso minuto diventano uno solo, che apre la lista giusta.
    private static func unisci(_ voci: [Voce]) -> [Voce] {
        Dictionary(grouping: voci) { Int($0.quando.timeIntervalSince1970 / 60) }.values.flatMap { insieme -> [Voce] in
            guard insieme.count > 1, let prima = insieme.min(by: { $0.id < $1.id }) else { return insieme }
            let task = insieme.allSatisfy { $0.gruppo == "todo" }, eventi = insieme.allSatisfy { $0.gruppo == "calendario" }
            return [Voce(id: prima.id, quando: prima.quando, titolo: "\(insieme.count) \(task ? "task" : eventi ? "impegni" : "promemoria") adesso", sottotitolo: "",
                         corpo: insieme.map(\.titolo).sorted().joined(separator: ", "), apri: eventi ? "calendario:oggi" : "todo:oggi", gruppo: prima.gruppo, rilevanza: 1.0, alMinutoEsatto: true)]
        }
    }

    /// Mette in coda i promemoria futuri non cancellati e toglie quelli che non valgono più.
    func riprogramma() {
        let adesso = Date()
        let archivio = Archivio.s
        var voci: [Voce] = []

        // 1. Task e impegni: gli orari li ha scelti lui. Il titolo dice che cosa, sotto quando e dove.
        for r in archivio.tutte("reminders") {
            guard r.deleted_at.isNull, let id = r.id.str, let quando = Tempo.data(r.remind_at.str), quando > adesso else { continue }
            if let t = r.task_id.str, let task = archivio.riga("tasks", t) {
                if !task.deleted_at.isNull || !task.completed_at.isNull { continue }
                let progetto = task.project_id.str.flatMap { archivio.riga("projects", $0) }
                let lista = progetto?.is_inbox.vero == true ? nil : progetto?.name.str
                let scade = task.due_has_time.vero ? Tempo.data(task.due_at.str) : nil
                let ora = scade.flatMap { $0.timeIntervalSince(quando) > 60 ? "Entro le \(Tempo.oraRoma($0))" : nil }
                let aperte = task.checklist.list.filter { !$0.done.vero }.count
                let corpo = Self.estratto(task.notes.str) ?? (aperte > 0 ? "\(aperte == 1 ? "Una voce" : "\(aperte) voci") da spuntare." : "")
                voci.append(Voce(id: id, quando: quando, titolo: Self.titolo(task.title.str), sottotitolo: [ora, lista].compactMap { $0 }.joined(separator: ", "), corpo: corpo,
                                 apri: "task:\(t)", gruppo: "todo", rilevanza: 1.0, alMinutoEsatto: true))
            } else if let e = r.event_id.str, let evento = archivio.riga("events", e) {
                if !evento.deleted_at.isNull { continue }
                let giorno = Tempo.dataRoma(evento.start_at.str) ?? Tempo.oggi()
                let luogo = evento.location.str?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                voci.append(Voce(id: id, quando: quando, titolo: Self.titolo(evento.title.str), sottotitolo: [Self.quando(evento, da: quando), luogo].filter { !$0.isEmpty }.joined(separator: ", "),
                                 corpo: Self.estratto(evento.notes.str) ?? "", apri: "evento:\(e)/\(giorno)", gruppo: "calendario", rilevanza: 1.0, alMinutoEsatto: true))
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
            voci.append(Voce(id: id, quando: quando, titolo: sera ? "Sei indietro con lo studio" : "Da studiare oggi", sottotitolo: "",
                             corpo: n.corpo.t.replacingOccurrences(of: "Oggi per Rank: ", with: "").replacingOccurrences(of: " · ", with: ", "),
                             apri: "modulo:rank", gruppo: "rank", rilevanza: 0.8, alMinutoEsatto: true))
        }
        DispatchQueue.main.async { GarminBridge.inviaAutomatico() }

        voci.sort { $0.quando < $1.quando }
        let scelte = Array(voci.prefix(Self.massimo))
        let centro = UNUserNotificationCenter.current()
        codaCentro.async {
            let semaforo = DispatchSemaphore(value: 0)
            centro.getPendingNotificationRequests { attesa in
                let giusti = Set(scelte.map { Self.prefisso + $0.id })
                let via = attesa.map(\.identifier).filter { $0.hasPrefix(Self.prefisso) && !giusti.contains($0) }
                if !via.isEmpty { centro.removePendingNotificationRequests(withIdentifiers: via) }
                for v in scelte {
                    let c = UNMutableNotificationContent()
                    c.title = v.titolo
                    if !v.sottotitolo.isEmpty { c.subtitle = v.sottotitolo }
                    c.body = v.corpo
                    c.sound = .default
                    c.threadIdentifier = v.gruppo
                    c.relevanceScore = v.rilevanza
                    c.userInfo = ["apri": v.apri]
                    var comp = Self.calendarioRoma.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: v.quando)
                    if v.alMinutoEsatto { comp.second = 0 }
                    let q = UNNotificationRequest(
                        identifier: Self.prefisso + v.id,
                        content: c,
                        trigger: UNCalendarNotificationTrigger(dateMatching: comp, repeats: false)
                    )
                    centro.add(q)
                }
                semaforo.signal()
            }
            semaforo.wait()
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

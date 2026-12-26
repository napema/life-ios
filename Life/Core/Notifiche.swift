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

    /// Le notifiche del Training, ognuna spegnibile (UserDefaults «notifica.tr.<chiave>», accese di base).
    static let tipiTraining: [(chiave: String, nome: String, quando: String)] = [
        ("mattina", "Palestra: la borsa", "07:15 nei giorni feriali con la palestra"),
        ("aula", "Dall'aula dritto in palestra", "16:45 nei giorni feriali con una seduta"),
        ("minima", "Non è partita: la minima", "18:30 (o un'ora dopo l'orario) se non è fatta"),
        ("weekend", "La corsa del weekend", "09:30 sabato e domenica"),
        ("test", "La vigilia del test", "21:30 la sera prima"),
        ("checkin", "Check-in", "domenica 20:00"),
        ("collo", "2' di collo", "21:00 nei giorni di riposo"),
        ("note", "Note del coach", "quando Claude ti scrive"),
    ]
    static func trainingAttiva(_ chiave: String) -> Bool {
        UserDefaults.standard.object(forKey: "notifica.tr.\(chiave)") as? Bool ?? true
    }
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

    private static func emojiSeduta(_ s: J) -> String {
        switch s.tipo.t {
        case "test", "gara": return "🏁"
        case "palestra": return "🏋️‍♂️"
        case "mista": return "⚡️"
        default: return s.pista.vero ? "🏟️" : "🏃‍♂️"
        }
    }

    private static func dettagliSeduta(_ s: J) -> String {
        var parti: [String] = []
        if let m = s.minuti.int, m > 0 { parti.append("\(m)'") }
        let km = s.km.d
        if km > 0.1 { parti.append(String(format: "%.1f km", km).replacingOccurrences(of: ".", with: ",")) }
        if s.tipo.t == "palestra" || s.tipo.t == "mista" {
            let nEs = s.esercizi.list.count
            if nEs > 0 { parti.append("\(nEs) es.") }
        } else if s.tapis.vero {
            parti.append("Tapis")
        } else if s.pista.vero {
            parti.append("Pista 400m")
        }
        return parti.isEmpty ? "45'" : parti.joined(separator: " · ")
    }

    private static func estratto(_ testo: String?, maxLen: Int = 130) -> String? {
        guard let raw = testo?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let pulito = raw.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        if pulito.count <= maxLen { return pulito }
        return String(pulito.prefix(maxLen - 1)) + "…"
    }

    private static func iniziaConEmoji(_ s: String) -> Bool {
        guard let first = s.unicodeScalars.first else { return false }
        return first.properties.isEmojiPresentation || first.properties.generalCategory == .otherSymbol
    }

    /// Mette in coda i promemoria futuri non cancellati e toglie quelli che non valgono più.
    func riprogramma() {
        let adesso = Date()
        let archivio = Archivio.s
        var voci: [Voce] = []

        // 1. Promemoria di Task e Eventi del Calendario
        for r in archivio.tutte("reminders") {
            guard r.deleted_at.isNull, let id = r.id.str, let quando = Tempo.data(r.remind_at.str), quando > adesso else { continue }
            if let t = r.task_id.str, let task = archivio.riga("tasks", t) {
                if !task.deleted_at.isNull || !task.completed_at.isNull { continue }
                let titoloRaw = task.title.str?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Promemoria"
                let prio = task.priority.int ?? 4
                let emoji = Self.iniziaConEmoji(titoloRaw) ? "" : (prio <= 2 ? "🔥 " : "✅ ")
                let progetto = task.project_id.str.flatMap { archivio.riga("projects", $0) }
                let nomeLista = progetto?.is_inbox.vero == true ? "In entrata" : (progetto?.name.str ?? "To do")
                let oraTask = task.due_has_time.vero ? Tempo.oraRoma(task.due_at.str) : Tempo.oraRoma(r.remind_at.str)
                let sottotitolo = oraTask.map { "\(nomeLista) · Alle \($0)" } ?? nomeLista
                let checklistAperte = task.checklist.list.filter { !$0.done.vero }.count
                let corpo: String
                if let nota = Self.estratto(task.notes.str) {
                    corpo = nota
                } else if checklistAperte > 0 {
                    corpo = "📋 \(checklistAperte == 1 ? "1 voce" : "\(checklistAperte) voci") da spuntare · tocca per aprire"
                } else {
                    corpo = "Tocca per aprire il promemoria in Life."
                }
                voci.append(Voce(
                    id: id, quando: quando,
                    titolo: "\(emoji)\(titoloRaw)", sottotitolo: sottotitolo, corpo: corpo,
                    apri: "task:\(t)", gruppo: "todo", rilevanza: 1.0, alMinutoEsatto: true
                ))
            } else if let e = r.event_id.str, let evento = archivio.riga("events", e) {
                if !evento.deleted_at.isNull { continue }
                let titoloRaw = evento.title.str?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Evento"
                let emoji = Self.iniziaConEmoji(titoloRaw) ? "" : "📅 "
                let giornoEv = Tempo.dataRoma(evento.start_at.str) ?? Tempo.oggi()
                let inizio = evento.all_day.vero
                    ? "Tutto il giorno · \(Tempo.etichetta(giornoEv))"
                    : "Alle \(Tempo.oraRoma(evento.start_at.str) ?? Self.oraFmt.string(from: quando))"
                let luogo = evento.location.str?.trimmingCharacters(in: .whitespacesAndNewlines)
                let sottotitolo = (luogo != nil && !luogo!.isEmpty) ? "\(inizio) · 📍 \(luogo!)" : inizio
                let corpo = Self.estratto(evento.notes.str) ?? (evento.all_day.vero ? "In calendario oggi." : "Sta per iniziare · tocca per i dettagli.")
                voci.append(Voce(
                    id: id, quando: quando,
                    titolo: "\(emoji)\(titoloRaw)", sottotitolo: sottotitolo, corpo: corpo,
                    apri: "evento:\(e)/\(giornoEv)", gruppo: "calendario", rilevanza: 1.0, alMinutoEsatto: true
                ))
            }
        }

        // 2. Rank: «oggi per Rank» la mattina, il debito la sera (al massimo 2 al giorno)
        for n in Logica.s.chiama("rank.notifiche").list {
            guard let id = n.id.str, let g = n.giorno.str, let o = n.ora.str else { continue }
            let quando = Tempo.istante(g, o)
            if quando <= adesso { continue }
            let t = n.titolo.t
            let titolo = Self.iniziaConEmoji(t) ? t : "🎓 \(t)"
            voci.append(Voce(
                id: id, quando: quando,
                titolo: titolo, sottotitolo: "Rank · Obiettivo di oggi", corpo: n.corpo.t,
                apri: "modulo:rank", gruppo: "rank", rilevanza: 0.8, alMinutoEsatto: true
            ))
        }

        // 3. Training: il personal trainer. Al massimo 3 al giorno, ognuna spegnibile in Training → Impostazioni.
        let oggi = Tempo.oggi()
        let sedute = Logica.s.chiama("allenamenti.coach.seduteVive").list
        let corseFatte = Set(Logica.s.chiama("allenamenti.dati.corseVive").list.map { $0.data.t })
        let palestraFatta = Set(Logica.s.chiama("allenamenti.coach.palestraLogVivi").list.map { $0.data.t })
        let attiva: (String) -> Bool = { Notifiche.trainingAttiva($0) }
        var training: [Voce] = []
        for g in (0...6).map({ Tempo.piuGiorni(oggi, $0) }) {
            let delGiorno = sedute.filter { $0.data.t == g }
            let aperte = delGiorno.filter { $0.stato.t == "aperto" && !($0.tipo.t == "palestra" ? palestraFatta.contains(g) : corseFatte.contains(g)) }
            let gs = Tempo.giornoSettimana(g) // 0 = domenica
            let feriale = gs >= 1 && gs <= 5
            if let x = aperte.first, let id = x.id.str {
                let ora = x.ora.str ?? (feriale ? "17:30" : "10:30")
                let emoji = Self.emojiSeduta(x)
                let dett = Self.dettagliSeduta(x)
                let palestra = x.tipo.t == "palestra" || x.tipo.t == "mista"
                let notaCoach = Self.estratto(x.nota_coach.str) ?? Self.estratto(x.perche.str) ?? Self.estratto(x.sottotitolo.str)

                if feriale && palestra && attiva("mattina") {
                    let corpo = notaCoach != nil
                        ? "Prepara la borsa prima di uscire. \(notaCoach!)"
                        : "Oggi si spinge! Metti tutto nello zaino così stasera vai dritto in palestra. 💪"
                    training.append(Voce(
                        id: "tr-m-\(id)", quando: Tempo.istante(g, "07:15"),
                        titolo: "🎒 Borsa nello zaino", sottotitolo: "\(emoji) \(x.titolo.t) · alle \(ora) (\(dett))",
                        corpo: corpo, apri: "seduta:\(id)", gruppo: "training", rilevanza: 0.85, alMinutoEsatto: true
                    ))
                }
                if feriale && attiva("aula") {
                    let corpo: String
                    if let nc = notaCoach {
                        corpo = nc
                    } else if palestra {
                        corpo = "Dall'aula dritto in palestra, testa libera e si parte. 💪"
                    } else {
                        let dove = x.tapis.vero ? "Sul tapis" : (x.pista.vero ? "In pista" : "Fuori")
                        corpo = "\(dove), allenamento pronto sul Garmin. Scarpe ai piedi e via! 🔥"
                    }
                    training.append(Voce(
                        id: "tr-v-\(id)", quando: Tempo.istante(g, "16:45"),
                        titolo: "\(emoji) Ci siamo: \(x.titolo.t)", sottotitolo: "Alle \(ora) · \(dett)",
                        corpo: corpo, apri: "seduta:\(id)", gruppo: "training", rilevanza: 0.95, alMinutoEsatto: true
                    ))
                }
                if !feriale && x.tipo.t != "palestra" && attiva("weekend") {
                    let dove = x.tapis.vero ? "Sul tapis" : (x.pista.vero ? "In pista 400m" : "All'aperto")
                    let extra = notaCoach.map { " \($0)" } ?? ""
                    training.append(Voce(
                        id: "tr-w-\(id)", quando: Tempo.istante(g, "09:30"),
                        titolo: "\(emoji) Corsa del weekend", sottotitolo: "\(x.titolo.t) · \(dett)",
                        corpo: "\(dove), già sul Garmin.\(extra)", apri: "seduta:\(id)", gruppo: "training", rilevanza: 0.9, alMinutoEsatto: true
                    ))
                }
                if attiva("minima") {
                    let dopo = Tempo.istante(g, ora).addingTimeInterval(60 * 60)
                    let quando = max(Tempo.istante(g, "18:30"), dopo)
                    let m = x.versioneMinima
                    let minima = m.isNull ? "20' facile" : (m.descrizione.str ?? m.titolo.t)
                    if (m.minuti.int ?? 1) > 0 {
                        training.append(Voce(
                            id: "tr-s-\(id)", quando: quando,
                            titolo: "⚡️ Non saltare: versione minima", sottotitolo: "\(x.titolo.t) · basta poco",
                            corpo: "Anche solo \(minima) tiene viva la striscia. Tocca e falla partire ora.",
                            apri: "seduta:\(id)", gruppo: "training", rilevanza: 0.9, alMinutoEsatto: true
                        ))
                    }
                }
            }
            // La vigilia di un test
            if let t = delGiorno.first(where: { ($0.tipo.t == "test" || $0.tipo.t == "gara") && $0.stato.t == "aperto" }), let id = t.id.str, attiva("test") {
                let ora = t.ora.str ?? "10:00"
                let colazione = Tempo.istante(g, ora).addingTimeInterval(-3 * 3600)
                training.append(Voce(
                    id: "tr-t-\(id)", quando: Tempo.istante(Tempo.piuGiorni(g, -1), "21:30"),
                    titolo: "🏁 Domani è giorno di test", sottotitolo: "\(t.titolo.t) · ore \(ora)",
                    corpo: "A letto entro le 23:30 😴 · Colazione alle \(Self.oraFmt.string(from: colazione)). Le gambe sono pronte.",
                    apri: "seduta:\(id)", gruppo: "training", rilevanza: 0.95, alMinutoEsatto: true
                ))
            }
            // Il riposo: 2' di collo
            if delGiorno.isEmpty, !sedute.isEmpty, attiva("collo") {
                training.append(Voce(
                    id: "tr-r-\(g)", quando: Tempo.istante(g, "21:00"),
                    titolo: "🧘‍♂️ 2 minuti di mobilità collo", sottotitolo: "Giorno di riposo · recupero attivo",
                    corpo: "Due minuti adesso valgono oro domani. Scarica spalle e cervicale prima di dormire.",
                    apri: "modulo:mobilita", gruppo: "training", rilevanza: 0.65, alMinutoEsatto: true
                ))
            }
            // La domenica: il check-in
            if gs == 0, !sedute.isEmpty, attiva("checkin") {
                training.append(Voce(
                    id: "tr-c-\(g)", quando: Tempo.istante(g, "20:00"),
                    titolo: "📝 Check-in della settimana", sottotitolo: "Training · 1 minuto per il coach",
                    corpo: "Sonno, peso, energie e sensazioni: compilalo ora così il coach adatta la prossima settimana.",
                    apri: "modulo:allenamenti", gruppo: "training", rilevanza: 0.8, alMinutoEsatto: true
                ))
            }
        }
        // Al massimo 3 al giorno (le prime in ordine di ora), mai nel passato
        var perGiorno: [String: Int] = [:]
        for v in training.sorted(by: { $0.quando < $1.quando }) where v.quando > adesso {
            let g = Notifiche.giorno.string(from: v.quando)
            if perGiorno[g, default: 0] >= 3 { continue }
            perGiorno[g, default: 0] += 1
            voci.append(v)
        }

        // 4. Le note nuove del coach (Claude): subito
        if attiva("note") {
            let viste = Set(UserDefaults.standard.stringArray(forKey: "coach.noteViste") ?? [])
            let nuove = Logica.s.chiama("allenamenti.regole.noteCoach").list.filter { !viste.contains($0.id.t) }
            if !nuove.isEmpty {
                if !viste.isEmpty {
                    for n in nuove.prefix(3) {
                        let sedId = n.sedutaId.str
                        let dest = (sedId != nil && !sedId!.isEmpty) ? "seduta:\(sedId!)" : "modulo:allenamenti"
                        let sotto = n.azione.str.map { "Piano aggiornato · \($0)" } ?? "Nota dal tuo coach"
                        voci.append(Voce(
                            id: "tr-n-\(n.id.t)", quando: adesso.addingTimeInterval(3),
                            titolo: "🧠 Messaggio dal Coach", sottotitolo: sotto,
                            corpo: n.testo.t, apri: dest, gruppo: "training", rilevanza: 1.0, alMinutoEsatto: false
                        ))
                    }
                }
                UserDefaults.standard.set(Array((Array(viste) + nuove.map { $0.id.t }).suffix(300)), forKey: "coach.noteViste")
            } else if viste.isEmpty {
                UserDefaults.standard.set(["-"], forKey: "coach.noteViste")
            }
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
        c.title = "📥 Dal PC su iPhone"
        c.subtitle = nuovi.count == 1 ? primo.nome.t : "\(nuovi.count) nuovi file pronti"
        c.body = nuovi.count == 1 ? "Tocca per aprire subito il Vassoio." : nuovi.prefix(3).map { $0.nome.t }.joined(separator: " · ")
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

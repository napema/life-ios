import BackgroundTasks
import Foundation
import UserNotifications

/// I promemoria come notifiche locali: con un Apple ID gratuito le push da server non esistono.
/// iOS ne tiene in coda al massimo 64, quindi si programmano le più vicine a ogni sincronizzazione.
final class Notifiche: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let s = Notifiche()
    static let attivita = "life.aggiornamento"
    private static let massimo = 60
    private static let prefisso = "promemoria:"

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
        f.timeZone = TimeZone(identifier: "Europe/Rome")
        return f
    }()

    @Published private(set) var permesso: UNAuthorizationStatus = .notDetermined
    /// Un task o un evento aperto toccando la notifica.
    @Published var daAprire: String?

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

    /// Mette in coda i promemoria futuri non cancellati e toglie quelli che non valgono più.
    func riprogramma() {
        let adesso = Date()
        let archivio = Archivio.s
        struct Voce { let id: String; let quando: Date; let titolo: String; let corpo: String; let apri: String }
        var voci: [Voce] = []
        for r in archivio.tutte("reminders") {
            guard r.deleted_at.isNull, let id = r.id.str, let quando = Tempo.data(r.remind_at.str), quando > adesso else { continue }
            if let t = r.task_id.str, let task = archivio.riga("tasks", t) {
                if !task.deleted_at.isNull || !task.completed_at.isNull { continue }
                var corpo = "Promemoria"
                if task.due_has_time.vero, let o = Tempo.oraRoma(task.due_at.str) { corpo = "Alle \(o)" }
                voci.append(Voce(id: id, quando: quando, titolo: task.title.str ?? "Task", corpo: corpo, apri: "task:\(t)"))
            } else if let e = r.event_id.str, let evento = archivio.riga("events", e) {
                if !evento.deleted_at.isNull { continue }
                let inizio = evento.all_day.vero ? Tempo.etichetta(Tempo.dataRoma(evento.start_at.str) ?? "") : (Tempo.oraRoma(evento.start_at.str) ?? "")
                voci.append(Voce(id: id, quando: quando, titolo: evento.title.str ?? "Evento", corpo: inizio, apri: "evento:\(e)/\(Tempo.dataRoma(evento.start_at.str) ?? Tempo.oggi())"))
            }
        }
        // Rank: «oggi per Rank» la mattina, il debito la sera (al massimo 2 al giorno), calcolate dalla logica
        for n in Logica.s.chiama("rank.notifiche").list {
            guard let id = n.id.str, let g = n.giorno.str, let o = n.ora.str else { continue }
            let quando = Tempo.istante(g, o)
            if quando <= adesso { continue }
            voci.append(Voce(id: id, quando: quando, titolo: n.titolo.t, corpo: n.corpo.t, apri: "modulo:rank"))
        }
        // Training: il personal trainer, come nel brief. Al massimo 3 al giorno, ognuna si spegne in
        // Training → Impostazioni. Si ricalcola spesso (anche ogni 10' in sottofondo): una seduta
        // fatta non suona più.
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
                let ora = x.ora.str ?? "17:30"
                let minuti = x.minuti.int.map { "\($0)" } ?? "45"
                let palestra = x.tipo.t == "palestra" || x.tipo.t == "mista"
                if feriale && palestra && attiva("mattina") {
                    training.append(Voce(id: "tr-m-\(id)", quando: Tempo.istante(g, "07:15"), titolo: "Training", corpo: "Oggi: \(x.titolo.t) alle \(ora). Borsa nello zaino.", apri: "seduta:\(id)"))
                }
                if feriale && attiva("aula") {
                    training.append(Voce(id: "tr-v-\(id)", quando: Tempo.istante(g, "16:45"), titolo: "Training", corpo: "Dall'aula dritto in palestra: \(x.titolo.t), \(minuti)'.", apri: "seduta:\(id)"))
                }
                if !feriale && x.tipo.t != "palestra" && attiva("weekend") {
                    training.append(Voce(id: "tr-w-\(id)", quando: Tempo.istante(g, "09:30"), titolo: "Training", corpo: "\(x.titolo.t) \(x.tapis.vero ? "sul tapis" : "fuori"), \(minuti)'. Allenamento già sul Garmin.", apri: "seduta:\(id)"))
                }
                if attiva("minima") {
                    let dopo = Tempo.istante(g, ora).addingTimeInterval(60 * 60)
                    let quando = max(Tempo.istante(g, "18:30"), dopo)
                    let m = x.versioneMinima
                    let minima = m.isNull ? "20' facile" : (m.descrizione.str ?? m.titolo.t)
                    if (m.minuti.int ?? 1) > 0 {
                        training.append(Voce(id: "tr-s-\(id)", quando: quando, titolo: "Training", corpo: "Non è partita. Versione minima: \(minima).", apri: "seduta:\(id)"))
                    }
                }
            }
            // La vigilia di un test
            if let t = delGiorno.first(where: { $0.tipo.t == "test" && $0.stato.t == "aperto" }), let id = t.id.str, attiva("test") {
                let ora = t.ora.str ?? "10:00"
                let colazione = Tempo.istante(g, ora).addingTimeInterval(-3 * 3600)
                let f = DateFormatter()
                f.dateFormat = "HH:mm"
                f.timeZone = TimeZone(identifier: "Europe/Rome")
                training.append(Voce(id: "tr-t-\(id)", quando: Tempo.istante(Tempo.piuGiorni(g, -1), "21:30"), titolo: "Training", corpo: "Domani \(t.titolo.t). A letto entro le 23:30, colazione \(f.string(from: colazione)).", apri: "seduta:\(id)"))
            }
            // Il riposo: 2' di collo
            if delGiorno.isEmpty, !sedute.isEmpty, attiva("collo") {
                training.append(Voce(id: "tr-r-\(g)", quando: Tempo.istante(g, "21:00"), titolo: "Training", corpo: "2' di collo.", apri: "modulo:allenamenti"))
            }
            // La domenica: il check-in
            if gs == 0, !sedute.isEmpty, attiva("checkin") {
                training.append(Voce(id: "tr-c-\(g)", quando: Tempo.istante(g, "20:00"), titolo: "Check-in", corpo: "Sonno, peso, vita, com'è andata. Un minuto: il coach lo legge.", apri: "modulo:allenamenti"))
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
        // Le note nuove del coach (Claude): subito
        if attiva("note") {
            let viste = Set(UserDefaults.standard.stringArray(forKey: "coach.noteViste") ?? [])
            let nuove = Logica.s.chiama("allenamenti.regole.noteCoach").list.filter { !viste.contains($0.id.t) }
            if !nuove.isEmpty {
                if viste.isEmpty {
                    // la prima volta non suona per le vecchie
                } else {
                    for n in nuove.prefix(3) {
                        voci.append(Voce(id: "tr-n-\(n.id.t)", quando: adesso.addingTimeInterval(5), titolo: "Il coach", corpo: n.testo.t, apri: "modulo:allenamenti"))
                    }
                }
                UserDefaults.standard.set(Array((Array(viste) + nuove.map { $0.id.t }).suffix(300)), forKey: "coach.noteViste")
            } else if viste.isEmpty {
                UserDefaults.standard.set(["-"], forKey: "coach.noteViste")
            }
        }
        DispatchQueue.main.async { GarminBridge.inviaAutomatico() }

        voci.sort { $0.quando < $1.quando }
        let scelte = voci.prefix(Self.massimo)
        let centro = UNUserNotificationCenter.current()
        centro.getPendingNotificationRequests { attesa in
            let giusti = Set(scelte.map { Self.prefisso + $0.id })
            let via = attesa.map(\.identifier).filter { $0.hasPrefix(Self.prefisso) && !giusti.contains($0) }
            centro.removePendingNotificationRequests(withIdentifiers: via)
            for v in scelte {
                let c = UNMutableNotificationContent()
                c.title = v.titolo
                c.body = v.corpo
                c.sound = .default
                c.userInfo = ["apri": v.apri]
                let d = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: v.quando)
                let q = UNNotificationRequest(identifier: Self.prefisso + v.id, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: d, repeats: false))
                centro.add(q)
            }
        }
    }

    // MARK: In primo piano e al tocco

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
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
        c.title = "Il PC ti ha mandato \(nuovi.count == 1 ? "un file" : "\(nuovi.count) file")"
        c.body = nuovi.count == 1 ? "\(primo.nome.t) · tocca per aprire il vassoio" : nuovi.prefix(3).map { $0.nome.t }.joined(separator: ", ")
        c.sound = .default
        c.userInfo = ["apri": "modulo:vassoio"]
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

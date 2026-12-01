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
                voci.append(Voce(id: id, quando: quando, titolo: evento.title.str ?? "Evento", corpo: inizio, apri: "evento:\(e)"))
            }
        }
        // Rank: «oggi per Rank» la mattina, il debito la sera (al massimo 2 al giorno), calcolate dalla logica
        for n in Logica.s.chiama("rank.notifiche").list {
            guard let id = n.id.str, let g = n.giorno.str, let o = n.ora.str else { continue }
            let quando = Tempo.istante(g, o)
            if quando <= adesso { continue }
            voci.append(Voce(id: id, quando: quando, titolo: n.titolo.t, corpo: n.corpo.t, apri: "modulo:rank"))
        }
        // Training: il personal trainer. La mattina cosa c'è e cosa preparare, 45' prima «vai dritto»,
        // la sera la versione minima se non è ancora fatta; il test, il check-in della domenica.
        // Si ricalcola spesso (anche ogni 10' in sottofondo): una seduta fatta non suona più.
        let oggi = Tempo.oggi()
        let sedute = Logica.s.chiama("allenamenti.coach.seduteVive").list
        let fatta: (J) -> Bool = { $0.stato.t == "fatto" || $0.stato.t == "minima" }
        let ieri = Tempo.piuGiorni(oggi, -1)
        let saltataIeri = sedute.contains { $0.data.t == ieri && !fatta($0) }
        // Fatta anche se registrata da altre parti (la corsa dall'orologio, la palestra da un'altra seduta)
        let corsaOggi = Logica.s.chiama("allenamenti.dati.corseVive").list.contains { $0.data.t == oggi }
        let palestraOggi = Logica.s.chiama("allenamenti.coach.palestraLogVivi").list.contains { $0.data.t == oggi }
        for x in sedute where x.data.t >= oggi && x.data.t <= Tempo.piuGiorni(oggi, 6) && x.stato.t == "aperto" {
            guard let id = x.id.str else { continue }
            if x.data.t == oggi, (x.tipo.t == "palestra" ? palestraOggi : corsaOggi) { continue }
            let g = x.data.t
            let ora = x.ora.str ?? "17:30"
            let palestra = x.tipo.t == "palestra"
            let test = x.tipo.t == "test"
            let quanto = [x.km.d > 0 ? String(format: "%.1f km", x.km.d).replacingOccurrences(of: ".", with: ",") : nil, x.minuti.d > 0 ? "\(Int(x.minuti.d))'" : nil].compactMap { $0 }.joined(separator: " · ")
            let borsa = palestra ? "borsa della palestra" : x.tapis.vero ? "borsa in macchina, si va sul tapis" : "scarpe e orologio carico"
            let mattina = Tempo.istante(g, "07:15")
            if mattina > adesso {
                let spinta = g == oggi && saltataIeri ? " Ieri è saltata: oggi anche la minima conta." : ""
                voci.append(Voce(id: "tr-m-\(id)", quando: mattina, titolo: "Oggi: \(x.titolo.t)", corpo: "Alle \(ora)\(quanto.isEmpty ? "" : " · \(quanto)") · \(borsa).\(spinta)", apri: "modulo:allenamenti"))
            }
            let vai = Tempo.istante(g, ora).addingTimeInterval(-45 * 60)
            if vai > adesso {
                voci.append(Voce(id: "tr-v-\(id)", quando: vai, titolo: "Tra 45': \(x.titolo.t)", corpo: "Vai dritto, non passare da casa. La seduta è pronta: parte con un tocco.", apri: "modulo:allenamenti"))
            }
            let sera = Tempo.istante(g, "20:30")
            if sera > adesso, sera > Tempo.istante(g, ora) {
                let minima = x.versioneMinima.minuti.int.map { "\($0)'" } ?? "20'"
                voci.append(Voce(id: "tr-s-\(id)", quando: sera, titolo: "Non è ancora fatta", corpo: "\(x.titolo.t): la versione minima (\(minima)) conta come fatta. Adesso, prima del divano.", apri: "modulo:allenamenti"))
            }
            if test {
                let vigilia = Tempo.istante(Tempo.piuGiorni(g, -1), "21:30")
                if vigilia > adesso {
                    voci.append(Voce(id: "tr-t-\(id)", quando: vigilia, titolo: "Domani: \(x.titolo.t)", corpo: "A letto entro le 23, cena leggera, niente schermi tardi. Domani alle \(ora).", apri: "modulo:allenamenti"))
                }
            }
        }
        // La domenica sera: il check-in della settimana (sonno, fatica, dolore, peso, vita)
        let giorniADomenica = (7 - Tempo.giornoSettimana(oggi)) % 7
        let domenica = Tempo.piuGiorni(oggi, giorniADomenica)
        let ultimoCheckin = Logica.s.chiama("allenamenti.coach.checkinsVivi").list.first?.data.str ?? ""
        let checkin = Tempo.istante(domenica, "20:00")
        if checkin > adesso, ultimoCheckin < Tempo.piuGiorni(domenica, -2), !sedute.isEmpty {
            voci.append(Voce(id: "tr-c-\(domenica)", quando: checkin, titolo: "Check-in della settimana", corpo: "Un minuto: sonno, fatica, dolore, peso e vita. Il coach lo legge per la settimana nuova.", apri: "modulo:allenamenti"))
        }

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

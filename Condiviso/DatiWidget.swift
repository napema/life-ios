import Foundation
import WidgetKit

/// Il contenitore che app e widget condividono. Chi firma l'app col proprio Apple ID aggiunge il suo
/// team all'identificativo, e così cambia anche il nome del gruppo: va ricavato, non scritto.
enum GruppoLife {
    private static var idApp: String {
        let id = Bundle.main.bundleIdentifier ?? "it.life.app"
        guard Bundle.main.bundleURL.pathExtension == "appex" else { return id }
        return id.split(separator: ".").dropLast().joined(separator: ".")
    }

    static let contenitore: URL? = {
        let dichiarati = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        for gruppo in dichiarati + ["group.\(idApp)"] {
            if let u = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: gruppo) { return u }
        }
        return nil
    }()

    static func file(_ nome: String) -> URL? { contenitore?.appendingPathComponent(nome) }
}

/// Dove porta ogni tocco su un widget.
enum LinkLife {
    private static func url(_ s: String) -> URL { URL(string: "life://\(s)")! }
    static let todo = url("todo")
    static let calendario = url("calendario")
    static let nuovoTask = url("nuovo-task")
    static let uscita = url("finanze/uscita")
    static let entrata = url("finanze/entrata")
    static func task(_ id: String?) -> URL { id.map { url("task/\($0)") } ?? todo }
    static func evento(_ e: DatiWidget.Evento, oggi: String) -> URL {
        guard let id = e.id else { return calendario }
        return url("evento/\(id)/\(e.data ?? oggi)")
    }

    // I pulsanti dei widget (ApriLifeIntent) consegnano qui il collegamento. L'app si registra come
    // gestore; se non è ancora pronta (avvio a freddo) il collegamento aspetta, anche su file: così
    // vale pure se l'intent gira nel processo del widget.
    @MainActor static var gestore: ((URL) -> Void)?
    @MainActor private static var inAttesa: URL?
    private static let fileAttesa = "collegamento.txt"

    @MainActor static func arrivato(_ u: URL) {
        if let gestore {
            gestore(u)
            return
        }
        inAttesa = u
        if let f = GruppoLife.file(fileAttesa) {
            try? "\(Date().timeIntervalSince1970)|\(u.absoluteString)".write(to: f, atomically: true, encoding: .utf8)
        }
    }

    /// Il collegamento rimasto in attesa (al massimo da 20 secondi), una volta sola.
    @MainActor static func prendiInAttesa() -> URL? {
        defer {
            inAttesa = nil
            if let f = GruppoLife.file(fileAttesa) { try? FileManager.default.removeItem(at: f) }
        }
        if let u = inAttesa { return u }
        guard let f = GruppoLife.file(fileAttesa), let s = try? String(contentsOf: f, encoding: .utf8) else { return nil }
        let parti = s.split(separator: "|", maxSplits: 1).map(String.init)
        guard parti.count == 2, let quando = Double(parti[0]), Date().timeIntervalSince1970 - quando < 20 else { return nil }
        return URL(string: parti[1])
    }
}

/// La stessa risposta che legge il widget di Scriptable (funzione `claude`, indirizzo personale).
struct DatiWidget: Codable {
    struct Evento: Codable, Hashable {
        var id: String?
        var titolo: String
        var inizio: String?
        var fine: String?
        var colore: String?
        var calendario: String?
        var luogo: String?
        var data: String?
        var giorno: String?
    }
    struct Task: Codable, Hashable {
        var id: String?
        var titolo: String
        var ora: String?
        var lista: String?
        var colore: String?
        var inRitardo: Bool?
        var sera: Bool?
        var completato: Bool?

        var idStabile: String { id ?? "\(titolo)|\(ora ?? "")" }
    }
    struct Mese: Codable {
        var nome: String
        var anno: Int
        var giorni: Int
        var primoGiornoSettimana: Int
        var conEventi: [Int]?
    }
    var oggi: String
    var titolo: String
    var mese: Mese
    var prossimi: [Evento]
    var eventi: [Evento]
    var domani: [Evento]?
    var task: [Task]

    static let esempio = DatiWidget(
        oggi: "2026-10-31",
        titolo: "Sabato 31 ottobre",
        mese: Mese(nome: "ottobre", anno: 2026, giorni: 31, primoGiornoSettimana: 3, conEventi: [2, 9, 16, 23, 28]),
        prossimi: [
            Evento(id: "e1", titolo: "Lezione", inizio: "09:00", fine: "10:30", colore: "#5E5CE6", luogo: "Aula 3", data: "2026-10-31", giorno: "Oggi"),
            Evento(id: "e2", titolo: "Palestra", inizio: "18:30", fine: "19:30", colore: "#FF453A", data: "2026-10-31", giorno: "Oggi"),
            Evento(id: "e3", titolo: "Cena", inizio: "20:30", fine: "22:00", colore: "#34C759", data: "2026-11-01", giorno: "Domani"),
        ],
        eventi: [
            Evento(id: "e1", titolo: "Lezione", inizio: "09:00", fine: "10:30", colore: "#5E5CE6", luogo: "Aula 3", data: "2026-10-31"),
            Evento(id: "e2", titolo: "Palestra", inizio: "18:30", fine: "19:30", colore: "#FF453A", data: "2026-10-31"),
        ],
        domani: [],
        task: [
            Task(id: "t1", titolo: "Chiamare il dentista", ora: "17:30", lista: "In entrata", colore: "#0A84FF", inRitardo: false),
            Task(id: "t2", titolo: "Comprare il pane", lista: "In entrata", colore: "#0A84FF", inRitardo: false),
            Task(id: "t3", titolo: "Preparare la borsa", lista: "Casa", colore: "#34C759", inRitardo: true),
            Task(id: "t4", titolo: "Rivedere gli appunti", lista: "In entrata", colore: "#0A84FF", sera: true),
        ]
    )
}

/// Legge e scrive per i widget: funziona anche ad app chiusa, perché parla direttamente col server.
enum ClienteWidget {
    private struct Collegamento: Codable { var indirizzo: String }
    private static let decodifica: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()
    private static let codifica: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        return e
    }()

    // L'app salva qui l'indirizzo personale dei dati, appena ha fatto l'accesso
    static func collega(indirizzo: String?) {
        guard let f = GruppoLife.file("collegamento.json") else { return }
        if let indirizzo, let d = try? JSONEncoder().encode(Collegamento(indirizzo: indirizzo)) {
            try? d.write(to: f, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: f)
            if let c = GruppoLife.file("dati.json") { try? FileManager.default.removeItem(at: c) }
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    static var indirizzo: URL? {
        guard let f = GruppoLife.file("collegamento.json"), let d = try? Data(contentsOf: f),
              let c = try? JSONDecoder().decode(Collegamento.self, from: d) else { return nil }
        return URL(string: c.indirizzo)
    }

    static var cache: DatiWidget? {
        guard let f = GruppoLife.file("dati.json"), let d = try? Data(contentsOf: f) else { return nil }
        return try? decodifica.decode(DatiWidget.self, from: d)
    }

    private static func salvaCache(_ dati: DatiWidget) {
        guard let f = GruppoLife.file("dati.json"), let d = try? codifica.encode(dati) else { return }
        try? d.write(to: f, options: .atomic)
    }

    private static var coda: [String] {
        get {
            guard let f = GruppoLife.file("coda.json"), let d = try? Data(contentsOf: f) else { return [] }
            return (try? JSONDecoder().decode([String].self, from: d)) ?? []
        }
        set {
            guard let f = GruppoLife.file("coda.json"), let d = try? JSONEncoder().encode(newValue) else { return }
            try? d.write(to: f, options: .atomic)
        }
    }

    /// Task spuntati dal widget di recente (id → timestamp): impedisce al server lento di farli riapparire
    /// e permette all'app di applicare subito la spunta all'apertura.
    private static var completatiRecenti: [String: TimeInterval] {
        get {
            guard let f = GruppoLife.file("completati.json"), let d = try? Data(contentsOf: f),
                  let m = try? JSONDecoder().decode([String: TimeInterval].self, from: d) else { return [:] }
            let ora = Date().timeIntervalSince1970
            return m.filter { ora - $0.value < 90 }
        }
        set {
            guard let f = GruppoLife.file("completati.json"), let d = try? JSONEncoder().encode(newValue) else { return }
            try? d.write(to: f, options: .atomic)
        }
    }

    /// Timestamp dell'ultima spunta fatta dal widget: per 4 secondi la timeline usa la cache istantanea
    /// senza bloccarsi su una GET lenta, rendendo l'animazione «fatto» immediata.
    private static var ultimaAzioneWidget: TimeInterval {
        get {
            guard let f = GruppoLife.file("azione.txt"), let s = try? String(contentsOf: f, encoding: .utf8) else { return 0 }
            return Double(s) ?? 0
        }
        set {
            guard let f = GruppoLife.file("azione.txt") else { return }
            try? String(newValue).write(to: f, atomically: true, encoding: .utf8)
        }
    }

    static var azioneRecente: Bool {
        Date().timeIntervalSince1970 - ultimaAzioneWidget < 4.0
    }

    /// Copia dei dati senza i task segnati `completato == true` (per il secondo frame dell'animazione).
    static func senzaCompletati(_ dati: DatiWidget) -> DatiWidget {
        var copia = dati
        copia.task.removeAll { $0.completato == true }
        return copia
    }

    /// Scrittura diretta dall'app Life (da Archivio locale): 0 ms, sempre identica all'app, anche offline.
    static func salvaDaApp(_ datiIn: DatiWidget) {
        var dati = datiIn
        let bloccati = Set(coda).union(completatiRecenti.keys)
        if !bloccati.isEmpty { dati.task.removeAll { $0.id.map(bloccati.contains) ?? false } }
        salvaCache(dati)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// ID dei task completati dal widget che l'app può applicare subito al rientro in primo piano.
    static func completatiDalWidget() -> [String] {
        Array(Set(coda).union(completatiRecenti.keys))
    }

    static func scarica() async -> DatiWidget? {
        await svuotaCoda()
        guard let base = indirizzo else { return nil }
        // `?solo=ios` chiede al server solo task ed eventi (salta le 11 query Android di Pasti/Abitudini/Training)
        var comp = URLComponents(url: base, resolvingAgainstBaseURL: false)
        var items = comp?.queryItems ?? []
        if !items.contains(where: { $0.name == "solo" }) { items.append(URLQueryItem(name: "solo", value: "ios")) }
        comp?.queryItems = items
        let url = comp?.url ?? base
        var q = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        q.httpMethod = "GET"
        guard let (d, resp) = try? await URLSession.shared.data(for: q),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              var dati = try? decodifica.decode(DatiWidget.self, from: d) else { return nil }
        let bloccati = Set(coda).union(completatiRecenti.keys)
        dati.task.removeAll { $0.id.map(bloccati.contains) ?? false }
        salvaCache(dati)
        return dati
    }

    /// La spunta dal widget: segna subito «completato» (per animazione fluida stile Promemoria),
    /// salva in cache e invia al server (con coda di riserva offline).
    static func completa(_ id: String) async {
        let ora = Date().timeIntervalSince1970
        var rec = completatiRecenti
        rec[id] = ora
        completatiRecenti = rec
        ultimaAzioneWidget = ora
        if var dati = cache {
            if let idx = dati.task.firstIndex(where: { $0.id == id }) {
                dati.task[idx].completato = true
            }
            salvaCache(dati)
        }
        // Invia al server; se fallisce o è offline resta in coda per il prossimo giro
        if await invia(id) == false {
            if !coda.contains(id) { coda = coda + [id] }
        }
    }

    private static func svuotaCoda() async {
        for id in coda where await invia(id) {
            coda = coda.filter { $0 != id }
        }
    }

    private static func invia(_ id: String) async -> Bool {
        guard let url = indirizzo, let corpo = try? JSONSerialization.data(withJSONObject: ["azione": "completa", "id": id]) else { return false }
        var q = URLRequest(url: url, timeoutInterval: 8)
        q.httpMethod = "POST"
        q.setValue("application/json", forHTTPHeaderField: "Content-Type")
        q.httpBody = corpo
        guard let (_, r) = try? await URLSession.shared.data(for: q) else { return false }
        return (r as? HTTPURLResponse)?.statusCode == 200
    }
}

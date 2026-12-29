import SwiftUI

// Il corpo, l'allenamento e i pasti stanno in Perf. Life ne tiene solo quello che serve a colpo d'occhio
// nella Home: come sto e che cosa conviene fare adesso, scritto da Claude sul server di casa.

/// Le pagine di Perf. Se Perf non si apre (non c'è, o la firma è scaduta) lo si dice: mai un tocco che non fa niente.
enum ApriPerf {
    enum Pagina: String {
        case oggi, fitness, pasti, biologia, chiedi, registra, sonno, recupero, energia, stress, carico, mobilita, settimana
    }

    static func apri(_ pagina: Pagina) { apri("perf://\(pagina.rawValue)") }
    static func seduta(_ id: String?) { apri(id.map { "perf://seduta/\($0)" } ?? "perf://fitness") }

    private static func apri(_ indirizzo: String) {
        guard let u = URL(string: indirizzo) else { return }
        UIApplication.shared.open(u, options: [:]) { aperta in
            if !aperta { DispatchQueue.main.async { avviso("Perf non si apre: va installata di nuovo.", errore: true) } }
        }
    }

    /// I moduli di Life che adesso vivono in Perf.
    static func modulo(_ id: String) { apri(id == "pasti" ? .pasti : id == "mobilita" ? .mobilita : .fitness) }
}

/// Quello che Perf e Claude scrivono per la giornata. Qui si legge e basta, senza ricalcolare.
/// L'ultima lettura resta sul telefono: la Home si apre già scritta.
@MainActor
final class StatoPerf: ObservableObject {
    static let s = StatoPerf()

    struct Momento: Equatable {
        var titolo: String
        var testo: String
        var fare: String
        var porta: String
    }

    @Published private(set) var oggi: J
    @Published private var giornata: J
    @Published private(set) var errore: String?
    @Published private(set) var ultimoAggiornamento: Date?
    private var ultimaLettura: Date?
    private static let chiavi = ("perf.oggi", "perf.momenti")

    private init() {
        func letto(_ k: String) -> J { UserDefaults.standard.string(forKey: k).map { J.parse($0) } ?? .null }
        oggi = letto(Self.chiavi.0)
        giornata = letto(Self.chiavi.1)
    }

    /// I numeri di oggi, o niente: quelli di ieri non servono.
    var valido: J { oggi.data.t == Tempo.oggi() ? oggi : .null }

    /// Che cosa dice Claude a quest'ora.
    func momento(_ ora: Date = Date()) -> Momento? {
        guard giornata.giorno.t == Tempo.oggi() else { return nil }
        let h = Tempo.calRoma.component(.hour, from: ora)
        let id = switch h {
        case 5..<11: "mattina"
        case 11..<15: "mezzogiorno"
        case 15..<19: "pomeriggio"
        case 19..<22: "sera"
        case 22...: "notte"
        default: ""
        }
        let v = giornata.momenti[id].vita
        guard !v.titolo.t.isEmpty, !v.testo.t.isEmpty else { return nil }
        return Momento(titolo: v.titolo.t, testo: v.testo.t, fare: v.fare.t, porta: v.porta.t)
    }

    /// Al massimo una lettura al minuto, se non serve davvero.
    func aggiorna(forza: Bool = false) async {
        if !forza, let u = ultimaLettura, Date().timeIntervalSince(u) < 60 { return }
        guard Rete.s.connesso else { return }
        let mio = Rete.s.sessioneCorrente.map { "&user_id=eq.\($0.userId)" } ?? ""
        var errori: [String] = []
        var riuscite = 0

        async let corpo = leggi("riepiloghi", "select=dati&modulo=eq.perf" + mio)
        async let detto = leggi("atlas_meta", "select=valore&modulo=eq.allenamenti&chiave=eq.perf_momenti" + mio)
        let (c, d) = await (corpo, detto)

        switch c {
        case .success(let riga):
            riuscite += 1
            if let n = riga?.dati.oggi, !n.isNull, n != oggi {
                oggi = n
                UserDefaults.standard.set(n.testoJSON, forKey: Self.chiavi.0)
            }
        case .failure(let e):
            errori.append(e.localizedDescription)
        }

        switch d {
        case .success(let riga):
            riuscite += 1
            if let n = riga?.valore, !n.isNull, n != giornata {
                giornata = n
                UserDefaults.standard.set(n.testoJSON, forKey: Self.chiavi.1)
            }
        case .failure(let e):
            errori.append(e.localizedDescription)
        }

        if riuscite > 0 {
            let adesso = Date()
            ultimaLettura = adesso
            ultimoAggiornamento = adesso
        }
        errore = errori.isEmpty ? nil : errori.first
    }

    private func leggi(_ tabella: String, _ query: String) async -> Result<J?, Error> {
        do {
            return .success(try await Rete.s.righe(tabella, query, da: 0, a: 0).first)
        } catch {
            return .failure(error)
        }
    }
}

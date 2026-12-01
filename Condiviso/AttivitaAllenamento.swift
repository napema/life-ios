import ActivityKit
import AppIntents
import Foundation

/// La Live Activity di un allenamento (palestra o corsa): sulla schermata di blocco e nella Dynamic Island.
/// La aggiorna l'app mentre ti alleni; niente server. I pulsanti (serie fatta, +15", salta il recupero)
/// sono App Intent che girano nell'app.
struct AttivitaAllenamento: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// L'esercizio o il blocco di adesso
        var titolo: String
        /// «Serie 2 di 4», «Blocco 3 di 9 · 14,6 km/h»
        var dettaglio: String
        /// Da quando conta il tempo (già spostato in avanti delle pause)
        var inizio: Date
        /// Con la pausa il tempo resta fermo su questo valore
        var fermoSu: TimeInterval?
        /// Fine del recupero (o del blocco di corsa)
        var recuperoFine: Date?
        var fatte: Int
        var totali: Int
        /// La serie da fare: «60 kg × 8»
        var obiettivo: String? = nil
        /// La volta scorsa: «Prima: 57,5 × 8»
        var prima: String? = nil
        /// L'esercizio che viene dopo (all'ultima serie)
        var prossimo: String? = nil
        /// Durata del recupero, per l'anello
        var recuperoTotale: Int = 0
        /// Mostra i pulsanti (palestra)
        var azioni: Bool = false
    }

    var nome: String
    /// "palestra" o "corsa"
    var tipo: String
}

/// Le azioni dei pulsanti: le esegue l'app (che registra qui chi le gestisce all'avvio).
enum AzioniAllenamento {
    static var gestore: ((String) -> Void)?

    static func esegui(_ azione: String) async {
        await MainActor.run { gestore?(azione) }
    }
}

struct SerieFattaIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Serie fatta"
    static var description = IntentDescription("Spunta la prossima serie e fa partire il recupero.")
    func perform() async throws -> some IntentResult {
        await AzioniAllenamento.esegui("serie")
        return .result()
    }
}

struct SaltaRecuperoIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Salta il recupero"
    func perform() async throws -> some IntentResult {
        await AzioniAllenamento.esegui("salta")
        return .result()
    }
}

struct PiuRecuperoIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Recupero +15 secondi"
    func perform() async throws -> some IntentResult {
        await AzioniAllenamento.esegui("piu15")
        return .result()
    }
}

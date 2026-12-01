import ActivityKit
import Foundation

/// La Live Activity di un allenamento (palestra o corsa): sulla schermata di blocco e nella Dynamic Island.
/// La aggiorna l'app mentre ti alleni; niente server.
struct AttivitaAllenamento: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// L'esercizio o il blocco di adesso
        var titolo: String
        /// «Serie 2 di 4 · 60 kg × 8», «4:05/km · 14,6 km/h»
        var dettaglio: String
        /// Da quando conta il tempo (già spostato in avanti delle pause)
        var inizio: Date
        /// Con la pausa il tempo resta fermo su questo valore
        var fermoSu: TimeInterval?
        /// Fine del recupero, se sta recuperando
        var recuperoFine: Date?
        var fatte: Int
        var totali: Int
    }

    var nome: String
    /// "palestra" o "corsa"
    var tipo: String
}

import ActivityKit
import Foundation

/// La Live Activity dell'allenamento in corso (schermata di blocco e Dynamic Island).

final class LiveAttivita {
    static let s = LiveAttivita()
    private var attuale: Activity<AttivitaAllenamento>?

    /// Riprende quella rimasta aperta (l'app si era chiusa) o ne apre una nuova.
    func avvia(nome: String, tipo: String, stato: AttivitaAllenamento.ContentState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if attuale == nil { attuale = Activity<AttivitaAllenamento>.activities.first { $0.attributes.tipo == tipo } }
        if attuale != nil {
            aggiorna(stato)
            return
        }
        attuale = try? Activity.request(attributes: AttivitaAllenamento(nome: nome, tipo: tipo), content: .init(state: stato, staleDate: nil), pushType: nil)
    }

    func aggiorna(_ stato: AttivitaAllenamento.ContentState) {
        guard let a = attuale else { return }
        Task { await a.update(.init(state: stato, staleDate: nil)) }
    }

    func termina() {
        let tutte = Activity<AttivitaAllenamento>.activities
        attuale = nil
        Task {
            for a in tutte { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }
}

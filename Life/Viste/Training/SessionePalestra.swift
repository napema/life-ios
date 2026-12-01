import AudioToolbox
import Foundation
import Observation
import UIKit
import UserNotifications

// Il modello della sessione di palestra. Ogni serie e ogni esercizio è un oggetto osservato a parte:
// scrivere un peso o spuntare una serie ridisegna solo quella riga, non l'intero allenamento
// (prima ogni tasto ridisegnava tutte le schede con tutte le serie: da qui il lag).
// La sessione si salva da sola (bozza) e risponde anche ai pulsanti della Live Activity.

@Observable
final class SerieM: Identifiable {
    let id: String
    var tipo: String
    var kg: String
    var rip: String
    var prec: String
    var fatta: Bool
    var pr: Bool

    init(_ s: SerieAttiva) {
        id = s.id
        tipo = s.tipo
        kg = s.kg
        rip = s.rip
        prec = s.prec
        fatta = s.fatta
        pr = s.pr
    }

    var struttura: SerieAttiva { SerieAttiva(id: id, tipo: tipo, kg: kg, rip: rip, prec: prec, fatta: fatta, pr: pr) }
    var kgNumero: Double { Double(kg.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    var ripNumero: Int { Int(rip) ?? 0 }
}

@Observable
final class EsercizioM: Identifiable {
    let id: String
    var nome: String
    var recuperoSec: Int
    var note: String
    var idMedia: String?
    var serie: [SerieM]
    /// Il record di peso (letto una volta: niente calcoli a ogni disegno)
    var recordKg: Double = 0

    init(_ e: EsercizioAttivo) {
        id = e.id
        nome = e.nome
        recuperoSec = e.recuperoSec
        note = e.note
        idMedia = e.idMedia
        serie = e.serie.map(SerieM.init)
    }

    var struttura: EsercizioAttivo {
        EsercizioAttivo(id: id, nome: nome, recuperoSec: recuperoSec, note: note, serie: serie.map(\.struttura), idMedia: idMedia)
    }
}

@Observable
final class SessionePalestra {
    /// La sessione aperta (per i pulsanti della Live Activity)
    static weak var attiva: SessionePalestra?
    /// Quella ripresa dalla bozza per un pulsante della Live Activity (resta viva per i timer)
    private static var daFuori: SessionePalestra?

    let sedutaId: String?
    var titolo: String
    let minima: Bool
    let mobilita: String?
    var inizioMs: Double
    var pausaTotaleMs: Double
    var pausaDaMs: Double?
    var esercizi: [EsercizioM]
    var recuperoFine: Date?
    var recuperoTotale = 90

    @ObservationIgnored private var fineRecupero: DispatchWorkItem?
    @ObservationIgnored private var salvataggio: DispatchWorkItem?

    static var adessoMs: Double { Date().timeIntervalSince1970 * 1000 }

    init(bozza b: BozzaPalestra) {
        sedutaId = b.sedutaId
        titolo = b.titolo
        minima = b.minima
        mobilita = b.mobilita
        inizioMs = b.inizioMs
        pausaTotaleMs = b.pausaTotaleMs ?? 0
        pausaDaMs = b.pausaDaMs
        esercizi = b.esercizi.map(EsercizioM.init)
        caricaRecord()
    }

    /// Una sessione nuova dalla seduta del piano (o da una routine, o vuota).
    convenience init(seduta: J?, titolo: String, minima: Bool) {
        self.init(bozza: BozzaPalestra(sedutaId: seduta?.id.str, titolo: titolo, minima: minima, inizioMs: SessionePalestra.adessoMs, esercizi: [], mobilita: seduta?.mobilita.tipo.str))
        let lista = seduta?.esercizi.list ?? []
        for e in minima ? Array(lista.prefix(2)) : lista {
            aggiungi(nome: e.nome.t, idMedia: e.idMedia.str, serie: minima ? min(3, e.serieTarget.int ?? 3) : (e.serieTarget.int ?? 3),
                     rip: e.ripTarget.str ?? "10", recupero: e.recuperoSec.int ?? 90, note: e.note.t, salva: false)
        }
        salva(subito: true)
    }

    var bozza: BozzaPalestra {
        BozzaPalestra(sedutaId: sedutaId, titolo: titolo, minima: minima, inizioMs: inizioMs, esercizi: esercizi.map(\.struttura), pausaTotaleMs: pausaTotaleMs, pausaDaMs: pausaDaMs, mobilita: mobilita)
    }

    // MARK: Conti

    var secondiAttivi: Double {
        let fermo = pausaDaMs.map { SessionePalestra.adessoMs - $0 } ?? 0
        return max(0, (SessionePalestra.adessoMs - inizioMs - pausaTotaleMs - fermo) / 1000)
    }
    var serieTotali: Int { esercizi.reduce(0) { $0 + $1.serie.filter { $0.tipo != "risc" }.count } }
    var serieFatte: Int { esercizi.reduce(0) { $0 + $1.serie.filter { $0.fatta && $0.tipo != "risc" }.count } }
    var volume: Int {
        Int(esercizi.reduce(0.0) { t, e in t + e.serie.filter { $0.fatta && $0.tipo != "risc" }.reduce(0.0) { $0 + $1.kgNumero * Double($1.ripNumero) } }.rounded())
    }

    // MARK: Salvataggio (a ogni modifica, raccolto ogni mezzo secondo)

    func salva(subito: Bool = false) {
        salvataggio?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            BozzaStore.salva(self.bozza)
        }
        salvataggio = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (subito ? 0 : 0.5), execute: w)
    }

    // MARK: Esercizi e serie

    func aggiungi(nome: String, idMedia: String?, serie n: Int, rip: String, recupero: Int, note: String, salva salvare: Bool = true) {
        let prec = tra("coach.precedenteEsercizio", .str(nome)).serie.list
        let ripBase = rip.components(separatedBy: CharacterSet.decimalDigits.inverted).first { !$0.isEmpty } ?? "10"
        let serie: [SerieAttiva] = (0..<max(1, n)).map { i in
            let p: J? = i < prec.count ? prec[i] : nil
            let kg = p?.kg.num.map { $0 > 0 ? Self.formatoKg($0) : "" } ?? ""
            let r = p?.rip.int.map { $0 > 0 ? "\($0)" : ripBase } ?? ripBase
            return SerieAttiva(kg: kg, rip: r, prec: p.map { "\(kg.isEmpty ? "0" : kg) × \($0.rip.int ?? 0)" } ?? "")
        }
        let e = EsercizioM(EsercizioAttivo(nome: nome, recuperoSec: recupero, note: note, serie: serie, idMedia: idMedia))
        e.recordKg = tra("coach.recordEsercizio", .str(nome)).maxKg.d
        esercizi.append(e)
        if e.idMedia == nil { cercaAnimazione(e) }
        if salvare {
            salva()
            aggiornaLive()
        }
    }

    private func caricaRecord() {
        for e in esercizi {
            e.recordKg = tra("coach.recordEsercizio", .str(e.nome)).maxKg.d
            if e.idMedia == nil { cercaAnimazione(e) }
        }
    }

    /// Gli esercizi scritti a mano: l'animazione dell'esercizio più simile del catalogo.
    private func cercaAnimazione(_ e: EsercizioM) {
        let nome = e.nome
        Task.detached(priority: .utility) {
            let id = IndiceEsercizi.s.id(perNome: nome)
            await MainActor.run { if e.idMedia == nil, let id { e.idMedia = id; self.salva() } }
        }
    }

    func spunta(_ s: SerieM, di e: EsercizioM) {
        s.fatta.toggle()
        if s.fatta {
            let pr = tra("coach.controllaPR", .str(e.nome), .num(s.kgNumero), .n(s.ripNumero))
            s.pr = pr.isPR.vero
            if s.pr {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                avviso("Nuovo record su \(e.nome)")
            }
            if s.tipo != "risc" { avviaRecupero(e.recuperoSec) }
        } else {
            s.pr = false
        }
        salva()
        aggiornaLive()
    }

    func cambiaTipo(_ s: SerieM) {
        let giro = ["normale", "risc", "drop", "cedimento"]
        s.tipo = giro[((giro.firstIndex(of: s.tipo) ?? 0) + 1) % giro.count]
        salva()
    }

    func aggiungiSerie(a e: EsercizioM) {
        let ultima = e.serie.last
        e.serie.append(SerieM(SerieAttiva(kg: ultima?.kg ?? "", rip: ultima?.rip ?? "")))
        salva()
        aggiornaLive()
    }

    func togliUltimaSerie(di e: EsercizioM) {
        guard e.serie.count > 1 else { return }
        e.serie.removeLast()
        salva()
        aggiornaLive()
    }

    func togli(_ e: EsercizioM) {
        esercizi.removeAll { $0.id == e.id }
        salva()
        aggiornaLive()
    }

    func riscaldamento(per e: EsercizioM) -> Bool {
        let top = e.serie.map(\.kgNumero).max() ?? 0
        let risc = tra("coach.generaRiscaldamento", .num(top), .num(20)).list
        guard !risc.isEmpty else { return false }
        e.serie.insert(contentsOf: risc.map { SerieM(SerieAttiva(tipo: "risc", kg: Self.formatoKg($0.kg.d), rip: "\($0.rip.int ?? 6)")) }, at: 0)
        salva()
        return true
    }

    // MARK: Recupero

    func avviaRecupero(_ secondi: Int) {
        recuperoTotale = secondi
        programmaFine(Date().addingTimeInterval(TimeInterval(secondi)))
    }

    func spostaRecupero(_ delta: Int) {
        guard let fine = recuperoFine else { return }
        let nuova = fine.addingTimeInterval(TimeInterval(delta))
        if nuova <= Date() {
            annullaRecupero()
            aggiornaLive()
            return
        }
        recuperoTotale = max(recuperoTotale, Int(nuova.timeIntervalSinceNow))
        programmaFine(nuova)
    }

    func annullaRecupero() {
        fineRecupero?.cancel()
        recuperoFine = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["life.recupero"])
    }

    private func programmaFine(_ fine: Date) {
        fineRecupero?.cancel()
        recuperoFine = fine
        let w = DispatchWorkItem { [weak self] in
            self?.recuperoFine = nil
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            AudioServicesPlaySystemSound(1005)
            self?.aggiornaLive()
        }
        fineRecupero = w
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, fine.timeIntervalSinceNow), execute: w)
        let c = UNMutableNotificationContent()
        c.title = "Recupero finito"
        c.body = prossimaSerie.map { "\($0.e.nome) · serie \($0.indice + 1)" } ?? "Prossima serie"
        c.sound = .default
        let centro = UNUserNotificationCenter.current()
        centro.removePendingNotificationRequests(withIdentifiers: ["life.recupero"])
        centro.add(UNNotificationRequest(identifier: "life.recupero", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, fine.timeIntervalSinceNow), repeats: false)))
        aggiornaLive()
    }

    // MARK: Pausa

    func alternaPausa() {
        if let da = pausaDaMs {
            pausaTotaleMs += SessionePalestra.adessoMs - da
            pausaDaMs = nil
        } else {
            pausaDaMs = SessionePalestra.adessoMs
            annullaRecupero()
        }
        salva(subito: true)
        aggiornaLive()
    }

    // MARK: Live Activity

    /// La prossima serie da fare (esercizio e posizione).
    var prossimaSerie: (e: EsercizioM, indice: Int)? {
        for e in esercizi {
            if let i = e.serie.firstIndex(where: { !$0.fatta }) { return (e, i) }
        }
        return nil
    }

    func aggiornaLive() {
        let p = prossimaSerie
        let e = p?.e ?? esercizi.last
        var dettaglio = "Allenamento finito: premi Fine"
        var obiettivo: String?
        var prima: String?
        var dopo: String?
        if let p {
            let s = p.e.serie[p.indice]
            dettaglio = "Serie \(p.indice + 1) di \(p.e.serie.count)\(s.tipo == "risc" ? " · riscaldamento" : "")"
            obiettivo = "\(s.kg.isEmpty ? "–" : s.kg) kg × \(s.rip.isEmpty ? "–" : s.rip)"
            prima = s.prec.isEmpty ? nil : "Prima: \(s.prec)"
            if let i = esercizi.firstIndex(where: { $0.id == p.e.id }), p.indice == p.e.serie.count - 1, i + 1 < esercizi.count {
                dopo = esercizi[i + 1].nome
            }
        }
        let stato = AttivitaAllenamento.ContentState(
            titolo: e?.nome ?? titolo,
            dettaglio: dettaglio,
            inizio: Date(timeIntervalSince1970: (inizioMs + pausaTotaleMs) / 1000),
            fermoSu: pausaDaMs != nil ? secondiAttivi : nil,
            recuperoFine: recuperoFine,
            fatte: serieFatte,
            totali: serieTotali,
            obiettivo: obiettivo,
            prima: prima,
            prossimo: dopo,
            recuperoTotale: recuperoTotale,
            azioni: true
        )
        LiveAttivita.s.avvia(nome: titolo, tipo: "palestra", stato: stato)
    }

    /// I pulsanti della Live Activity: «serie» (fatta), «salta» (recupero), «piu15» (recupero +15").
    func esegui(_ azione: String) {
        switch azione {
        case "serie":
            if let p = prossimaSerie { spunta(p.e.serie[p.indice], di: p.e) }
        case "salta":
            annullaRecupero()
            aggiornaLive()
        case "piu15":
            spostaRecupero(15)
        default:
            break
        }
    }

    /// Dalla Live Activity con il player chiuso (app in sottofondo): si lavora sulla bozza salvata.
    static func azioneDaFuori(_ azione: String) {
        if let s = attiva {
            s.esegui(azione)
            return
        }
        guard let b = BozzaStore.carica(), !b.esercizi.isEmpty else { return }
        let s = daFuori.flatMap { $0.inizioMs == b.inizioMs ? $0 : nil } ?? SessionePalestra(bozza: b)
        daFuori = s
        s.esegui(azione)
        BozzaStore.salva(s.bozza)
    }

    static func formatoKg(_ v: Double) -> String {
        String(format: "%.1f", v).replacingOccurrences(of: ".0", with: "").replacingOccurrences(of: ".", with: ",")
    }
}

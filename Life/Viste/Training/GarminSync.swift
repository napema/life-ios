import Foundation
import SwiftUI

// GarminSync.swift — Life e l'orologio passano da Intervals.icu (partner ufficiale Garmin, gratuito):
// le sedute vanno su (Intervals → Garmin Connect → orologio), le corse tornano giù (orologio → Garmin
// Connect → Intervals → Life), coi giri per il resoconto. Il .FIT resta come riserva senza rete.

enum GarminBridge {
    struct Esito {
        let ok: Bool
        let messaggio: String
    }

    private static func authHeader(apiKey: String) -> String {
        "Basic \(Data("API_KEY:\(apiKey)".utf8).base64EncodedString())"
    }

    /// Invia una seduta strutturata all'Instinct 2 via Intervals.icu. Upsert per external_id: reinviare
    /// la stessa seduta la aggiorna, non la duplica. Fuori: target di passo; tapis: step a tempo con la
    /// velocità nel nome (coach.testoIntervals). Lo stato (inviato / errore) resta sulla seduta.
    static func inviaSeduta(_ seduta: J) async -> Esito {
        let cred = tra("coach.credenzialiGarmin")
        let athleteId = cred.athleteId.t.trimmingCharacters(in: .whitespacesAndNewlines)
        let apiKey = cred.apiKey.t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !athleteId.isEmpty, !apiKey.isEmpty else {
            return Esito(ok: false, messaggio: "Configura Athlete ID e API Key di Intervals.icu nelle impostazioni Garmin.")
        }
        let descrizione = tra("coach.testoIntervals", seduta).t
        let nome = seduta.tapis.vero ? "\(seduta.titolo.t) (tapis)" : seduta.pista.vero ? "\(seduta.titolo.t) (pista)" : seduta.titolo.t
        let ora = seduta.ora.str ?? "08:00"
        guard let url = URL(string: "https://intervals.icu/api/v1/athlete/\(athleteId)/events/bulk?upsert=true") else {
            return Esito(ok: false, messaggio: "Athlete ID non valido.")
        }
        let payload: [[String: Any]] = [[
            "category": "WORKOUT",
            "start_date_local": "\(seduta.data.t)T\(ora):00",
            "type": "Run",
            "indoor": seduta.tapis.vero,
            "name": nome,
            "description": descrizione,
            "external_id": "life-\(seduta.id.t)",
        ]]
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(authHeader(apiKey: apiKey), forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        let esito: Esito
        var inCoda = false
        do {
            let (body, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                // Non mi fido del 200: rileggo da Intervals se l'evento c'è nel giorno giusto e se Garmin l'ha ricevuto
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if let letto = await leggiIntervals(athleteId: athleteId, apiKey: apiKey, da: seduta.data.t, a: seduta.data.t) {
                    let v = await MainActor.run { tra("regole.verificaInvioGarmin", seduta.id, letto.eventi, letto.atleta) }
                    esito = Esito(ok: v.ok.vero, messaggio: v.messaggio.t)
                    inCoda = v.inCoda.vero
                } else {
                    esito = Esito(ok: true, messaggio: "Inviata a Intervals.icu: controllo Garmin al prossimo giro.")
                    inCoda = true
                }
            } else {
                let codice = (resp as? HTTPURLResponse)?.statusCode ?? 0
                esito = Esito(ok: false, messaggio: "Intervals.icu (\(codice)): \((String(data: body, encoding: .utf8) ?? "").prefix(160))")
            }
        } catch {
            esito = Esito(ok: false, messaggio: "Errore rete: \(error.localizedDescription)")
        }
        await MainActor.run { tra("regole.segnaGarmin", seduta.id, ["ok": .bool(esito.ok), "inCoda": .bool(inCoda), "messaggio": .str(esito.messaggio)]) }
        return esito
    }

    /// Quello che Intervals.icu ha davvero: gli eventi tra due date e, dell'atleta, solo le due voci Garmin.
    private static func leggiIntervals(athleteId: String, apiKey: String, da: String, a: String) async -> (eventi: J, atleta: J)? {
        guard let uE = URL(string: "https://intervals.icu/api/v1/athlete/\(athleteId)/events?oldest=\(da)&newest=\(a)"),
              let uA = URL(string: "https://intervals.icu/api/v1/athlete/\(athleteId)") else { return nil }
        var rE = URLRequest(url: uE), rA = URLRequest(url: uA)
        rE.setValue(authHeader(apiKey: apiKey), forHTTPHeaderField: "Authorization")
        rA.setValue(authHeader(apiKey: apiKey), forHTTPHeaderField: "Authorization")
        do {
            async let pE = URLSession.shared.data(for: rE)
            async let pA = URLSession.shared.data(for: rA)
            let (dE, sE) = try await pE
            let (dA, sA) = try await pA
            guard (sE as? HTTPURLResponse)?.statusCode == 200, (sA as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            let at = J.parse(dA)
            return (J.parse(dE), .obj(["icu_garmin_upload_workouts": at.icu_garmin_upload_workouts, "icu_garmin_last_upload": at.icu_garmin_last_upload]))
        } catch { return nil }
    }

    /// Allinea Life a Intervals: icona verde solo per le sedute che Garmin ha ricevuto, da reinviare quelle
    /// sparite o spostate, e via da Intervals (quindi dall'orologio) le sedute che Life non ha più o i doppioni.
    static func riconcilia(giorni: Int = 14) async {
        let cred = await MainActor.run { tra("coach.credenzialiGarmin") }
        let athleteId = cred.athleteId.t.trimmingCharacters(in: .whitespacesAndNewlines)
        let apiKey = cred.apiKey.t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !athleteId.isEmpty, !apiKey.isEmpty else { return }
        let oggi = Tempo.oggi(), fino = Tempo.piuGiorni(oggi, giorni)
        guard let letto = await leggiIntervals(athleteId: athleteId, apiKey: apiKey, da: oggi, a: fino) else { return }
        let res = await MainActor.run { tra("regole.riconciliaGarmin", letto.eventi, letto.atleta, .str(oggi), .str(fino)) }
        for id in res.elimina.list {
            let n = id.int.map(String.init) ?? id.t
            guard !n.isEmpty, let u = URL(string: "https://intervals.icu/api/v1/athlete/\(athleteId)/events/\(n)") else { continue }
            var r = URLRequest(url: u)
            r.httpMethod = "DELETE"
            r.setValue(authHeader(apiKey: apiKey), forHTTPHeaderField: "Authorization")
            _ = try? await URLSession.shared.data(for: r)
        }
    }

    /// Il giro con l'orologio, da solo: all'apertura di Life, all'apertura di Training, ogni pochi minuti
    /// e in sottofondo. 1) scarica le corse nuove (coi giri) e le abbina alle sedute; 2) manda all'orologio
    /// le sedute dei prossimi 7 giorni mai inviate o cambiate; 3) rilegge da Intervals cosa c'è davvero
    /// (icona verde solo se Garmin l'ha ricevuta). Al massimo uno ogni 3 minuti, se non è forzato.
    private static var ultimoGiro = Date.distantPast
    private static var inCorso = false
    /// Quando è cominciata questa apertura (avvio, ritorno in primo piano, giro in sottofondo), in ms.
    private static var apertura = Date().timeIntervalSince1970 * 1000

    /// Una nuova apertura: le sedute vanno rilette prima del prossimo giro.
    @MainActor
    static func nuovaApertura() { apertura = Date().timeIntervalSince1970 * 1000 }

    /// Il giro scrive lo stato Garmin dentro le sedute: parte solo dopo che in questa apertura
    /// «allenamenti» è stato letto da Supabase. Prima la copia locale può essere vecchia, e
    /// confrontarla con Intervals la riscriverebbe sopra le modifiche di Claude o di Perf.
    private static func attendiLettura(secondi: Double = 30) async -> Bool {
        let da = await MainActor.run { apertura }
        let fine = Date().addingTimeInterval(secondi)
        var spinta = false
        while Date() < fine, !Task.isCancelled {
            if await MainActor.run(body: { Logica.s.lettoDopo("allenamenti", da) }) { return true }
            if !spinta {
                spinta = true
                await MainActor.run { Logica.s.sincronizza() }
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return false
    }
    @MainActor
    static func inviaAutomatico() { Task { await giro() } }

    @discardableResult
    static func giro(forza: Bool = false) async -> Esito? {
        let pronto = await MainActor.run { () -> Bool in
            guard !inCorso, forza || Date().timeIntervalSince(ultimoGiro) > 180 else { return false }
            let cred = tra("coach.credenzialiGarmin")
            guard !cred.athleteId.t.isEmpty, !cred.apiKey.t.isEmpty else { return false }
            inCorso = true
            ultimoGiro = Date()
            return true
        }
        guard pronto else { return nil }
        guard await attendiLettura() else {
            // Niente lettura (offline, Supabase lento): nessuno stato Garmin su dati vecchi, si riprova al prossimo giro
            await MainActor.run {
                inCorso = false
                ultimoGiro = .distantPast
            }
            return nil
        }
        let esito = await sincronizzaCorse(giorni: 14)
        let lista = await MainActor.run { tra("regole.daInviareGarmin", .str(Tempo.oggi())).list }
        for s in lista.prefix(10) { _ = await inviaSeduta(s) }
        await riconcilia()
        await MainActor.run { inCorso = false }
        return esito
    }

    /// Una seduta appena spostata (dal calendario): se è nei prossimi 7 giorni va subito sull'orologio.
    @MainActor
    static func inviaSubito(_ id: String) {
        let cred = tra("coach.credenzialiGarmin")
        guard !cred.athleteId.t.isEmpty, !cred.apiKey.t.isEmpty else { return }
        let s = tra("regole.seduta", .str(id))
        let oggi = Tempo.oggi()
        guard !s.isNull, s.tipo.t != "palestra", !s.passi.list.isEmpty, s.data.t >= oggi, s.data.t <= Tempo.piuGiorni(oggi, 7) else { return }
        Task { _ = await inviaSeduta(s) }
    }

    /// Scarica le corse da Intervals.icu (Garmin gliele manda da solo appena l'orologio sincronizza),
    /// con i giri di quelle che Life non ha ancora per intero: servono al resoconto fase per fase.
    static func sincronizzaCorse(giorni: Int = 21) async -> Esito {
        let cred = await MainActor.run { tra("coach.credenzialiGarmin") }
        let athleteId = cred.athleteId.t.trimmingCharacters(in: .whitespacesAndNewlines)
        let apiKey = cred.apiKey.t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !athleteId.isEmpty, !apiKey.isEmpty else {
            return Esito(ok: false, messaggio: "Configura Athlete ID e API Key di Intervals.icu.")
        }

        let oggi = Tempo.oggi()
        let da = Tempo.piuGiorni(oggi, -giorni)
        guard let url = URL(string: "https://intervals.icu/api/v1/athlete/\(athleteId)/activities?oldest=\(da)&newest=\(oggi)") else {
            return Esito(ok: false, messaggio: "URL non valido.")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(authHeader(apiKey: apiKey), forHTTPHeaderField: "Authorization")

        do {
            let (body, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return Esito(ok: false, messaggio: "Intervals.icu ha rifiutato la richiesta. Controlla chiavi.")
            }
            let json = J.parse(body)
            // i giri: solo per le corse che in Life non li hanno ancora
            let daChiedere = await MainActor.run { tra("coach.corseDaDettagliare", json).list.map(\.t) }
            var giri: [String: J] = [:]
            for id in daChiedere {
                guard let u = URL(string: "https://intervals.icu/api/v1/activity/\(id)/intervals") else { continue }
                var r = URLRequest(url: u)
                r.setValue(authHeader(apiKey: apiKey), forHTTPHeaderField: "Authorization")
                if let ris = try? await URLSession.shared.data(for: r), (ris.1 as? HTTPURLResponse)?.statusCode == 200 {
                    giri[id] = J.parse(ris.0)
                }
            }
            let res = await MainActor.run { tra("coach.importaCorseIntervals", json, .obj(giri)) }
            let nuove = res.nuove.int ?? 0
            let aggiornate = res.aggiornate.int ?? 0
            return Esito(ok: true, messaggio: nuove > 0 ? "Arrivate \(nuove) \(nuove == 1 ? "corsa nuova" : "corse nuove") da Garmin." : aggiornate > 0 && !giri.isEmpty ? "Corse aggiornate coi giri." : "Corse già aggiornate.")
        } catch {
            return Esito(ok: false, messaggio: "Errore rete: \(error.localizedDescription)")
        }
    }

    static func creaFileFIT(nome: String, passi: J) -> URL? {
        let b64 = tra("fitBase64", .str(nome), passi).t
        guard let data = Data(base64Encoded: b64) else { return nil }
        let pulito = nome.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "_", options: .regularExpression)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(pulito.isEmpty ? "allenamento" : pulito).fit")
        try? data.write(to: url)
        return url
    }
}

struct FoglioGarminSync: View {
    @Environment(\.dismiss) private var chiudi
    @State private var athleteId = ""
    @State private var apiKey = ""
    @State private var garminPersonalKey = ""
    @State private var inCorso = false
    @State private var statoMsg = ""
    @State private var errore = false

    var body: some View {
        NavigationStack {
            Pagina {
                Blocco(eti: "1 · Invio allenamenti all'orologio", etiDx: "Intervals.icu → Instinct 2") {
                    Text("Per mandare gli allenamenti strutturati sull'Instinct 2 Solar (e ricevere le corse): collega Garmin su intervals.icu (gratis) e inserisci Athlete ID + API Key.")
                        .font(.footnote).foregroundStyle(Color.secondarioLife)
                    TextField("Athlete ID (es. i123456)", text: $athleteId)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(11).background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                    SecureField("Intervals.icu API Key", text: $apiKey)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(11).background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                }

                Text("Le corse tornano da sole: quando l'orologio sincronizza con Garmin Connect, Garmin le passa a Intervals.icu e Life le prende appena la apri (e ogni pochi minuti), coi giri per il resoconto.")
                    .font(.footnote).foregroundStyle(Color.secondarioLife)

                HStack(spacing: 10) {
                    PulsantePieno(testo: "Salva chiavi", colore: Color(hex: "#0A84FF"), icona: "checkmark") {
                        tra("coach.salvaCredenzialiGarmin", .str(athleteId), .str(apiKey), .str(""))
                        statoMsg = "Chiavi salvate nel tuo account."
                        errore = false
                        avviso("Chiavi Garmin salvate.")
                    }
                    PulsantePieno(testo: inCorso ? "Sync…" : "Scarica corse", colore: Color(hex: "#30D158"), icona: "arrow.triangle.2.circlepath") {
                        tra("coach.salvaCredenzialiGarmin", .str(athleteId), .str(apiKey), .str(""))
                        sincronizza()
                    }
                    .disabled(inCorso || athleteId.isEmpty || apiKey.isEmpty)
                }

                if !statoMsg.isEmpty {
                    Text(statoMsg).font(.footnote).foregroundStyle(errore ? Color.pericoloLife : Color.successoLife)
                }
            }
            .navigationTitle("Sync Garmin")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { chiudi() } } }
            .onAppear {
                let c = tra("coach.credenzialiGarmin")
                athleteId = c.athleteId.t
                apiKey = c.apiKey.t
                garminPersonalKey = c.garminPersonalKey.t
            }
        }
    }

    private func sincronizza() {
        inCorso = true
        statoMsg = ""
        Task {
            let esito = await GarminBridge.giro(forza: true) ?? GarminBridge.Esito(ok: true, messaggio: "Sincronizzazione già in corso.")
            await MainActor.run {
                inCorso = false
                statoMsg = esito.messaggio
                errore = !esito.ok
                avviso(esito.messaggio, errore: !esito.ok)
            }
        }
    }
}

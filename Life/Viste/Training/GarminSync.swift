import Foundation
import SwiftUI

// GarminSync.swift — Doppio motore Garmin reale (da OpenAthlete):
// 1. Garmin Connect Personal API diretta (`personal.connectapi.garmin.com` da `garmin-personal-client.ts`)
//    per scaricare le corse direttamente dal tuo Garmin Connect con Personal API Key!
// 2. Intervals.icu (partner ufficiale Garmin, gratuito) per INVIARE allenamenti strutturati sull'Instinct 2 Solar
//    e scaricare corse.
// 3. Export .FIT nativo come backup offline.

enum GarminBridge {
    struct Esito {
        let ok: Bool
        let messaggio: String
    }

    private static func authHeader(apiKey: String) -> String {
        "Basic \(Data("API_KEY:\(apiKey)".utf8).base64EncodedString())"
    }

    /// Scarica le corse direttamente da Garmin Connect Personal API (portato da OpenAthlete `garmin-personal-client.ts`).
    static func sincronizzaGarminPersonal(giorni: Int = 30) async -> Esito {
        let cred = tra("coach.credenzialiGarmin")
        let key = cred.garminPersonalKey.t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            return Esito(ok: false, messaggio: "Inserisci la Garmin Personal API Key.")
        }
        guard let tokenURL = URL(string: "https://personal.connectapi.garmin.com/personalapitoken-service/personal-api/personal-api-key/token") else {
            return Esito(ok: false, messaggio: "URL Garmin non valido.")
        }
        var tReq = URLRequest(url: tokenURL)
        tReq.httpMethod = "POST"
        tReq.setValue("ApiKey \(key)", forHTTPHeaderField: "Authorization")
        tReq.setValue("*/*", forHTTPHeaderField: "Accept")
        do {
            let (tData, tResp) = try await URLSession.shared.data(for: tReq)
            guard let tHttp = tResp as? HTTPURLResponse, (200..<300).contains(tHttp.statusCode),
                  let jwt = String(data: tData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), !jwt.isEmpty else {
                return Esito(ok: false, messaggio: "Garmin Personal API Key rifiutata o scaduta.")
            }
            let oggi = Tempo.oggi()
            let da = Tempo.piuGiorni(oggi, -giorni)
            guard let listURL = URL(string: "https://personal.connectapi.garmin.com/activitylist-service/activities/search/activities?start=0&limit=50&startDate=\(da)&endDate=\(oggi)&sortOrder=desc&excludeChildren=true") else {
                return Esito(ok: false, messaggio: "URL attività non valido.")
            }
            var lReq = URLRequest(url: listURL)
            lReq.httpMethod = "GET"
            lReq.setValue("Bearer \(jwt)", forHTTPHeaderField: "Authorization")
            lReq.setValue("*/*", forHTTPHeaderField: "Accept")
            let (lData, lResp) = try await URLSession.shared.data(for: lReq)
            guard let lHttp = lResp as? HTTPURLResponse, (200..<300).contains(lHttp.statusCode) else {
                return Esito(ok: false, messaggio: "Errore download attività Garmin.")
            }
            let json = J.parse(lData)
            let res = await MainActor.run { tra("coach.importaCorseIntervals", json) }
            let nuove = res.nuove.int ?? 0
            return Esito(ok: true, messaggio: nuove > 0 ? "Scaricate \(nuove) corse direttamente da Garmin Connect!" : "Corse Garmin già aggiornate.")
        } catch {
            return Esito(ok: false, messaggio: "Errore rete Garmin: \(error.localizedDescription)")
        }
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
        let nome = seduta.tapis.vero ? "\(seduta.titolo.t) (tapis)" : seduta.titolo.t
        let ora = seduta.ora.str ?? "08:00"
        guard let url = URL(string: "https://intervals.icu/api/v1/athlete/\(athleteId)/events/bulk?upsert=true") else {
            return Esito(ok: false, messaggio: "Athlete ID non valido.")
        }
        let payload: [[String: Any]] = [[
            "category": "WORKOUT",
            "start_date_local": "\(seduta.data.t)T\(ora):00",
            "type": "Run",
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

    /// Le corse dei prossimi 7 giorni mai inviate (o cambiate dopo l'invio) vanno sull'orologio da sole.
    /// Una volta ogni 30 minuti al massimo, solo se Intervals.icu è configurato.
    private static var ultimoGiro = Date.distantPast
    @MainActor
    static func inviaAutomatico() {
        guard Date().timeIntervalSince(ultimoGiro) > 1800 else { return }
        let cred = tra("coach.credenzialiGarmin")
        guard !cred.athleteId.t.isEmpty, !cred.apiKey.t.isEmpty else { return }
        let lista = tra("regole.daInviareGarmin", .str(Tempo.oggi())).list
        ultimoGiro = Date()
        Task {
            for s in lista.prefix(10) { _ = await inviaSeduta(s) }
            await riconcilia()
        }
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

    /// Scarica le corse da Garmin (usa Garmin Personal API se configurata, altrimenti Intervals.icu).
    static func sincronizzaCorse(giorni: Int = 21) async -> Esito {
        let cred = tra("coach.credenzialiGarmin")
        if !cred.garminPersonalKey.t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return await sincronizzaGarminPersonal(giorni: giorni)
        }
        let athleteId = cred.athleteId.t.trimmingCharacters(in: .whitespacesAndNewlines)
        let apiKey = cred.apiKey.t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !athleteId.isEmpty, !apiKey.isEmpty else {
            return Esito(ok: false, messaggio: "Configura Garmin Personal API Key o Intervals.icu.")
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
            let res = await MainActor.run { tra("coach.importaCorseIntervals", json) }
            let nuove = res.nuove.int ?? 0
            return Esito(ok: true, messaggio: nuove > 0 ? "Sincronizzate \(nuove) nuove corse da Garmin." : "Corse già aggiornate.")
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

                Blocco(eti: "2 · Garmin Connect Personal API", etiDx: "Diretto · da OpenAthlete") {
                    Text("Opzionale: se hai una Personal API Key di Garmin Connect, Life scarica le attività direttamente da personal.connectapi.garmin.com senza intermediari.")
                        .font(.footnote).foregroundStyle(Color.secondarioLife)
                    SecureField("Garmin Personal API Key", text: $garminPersonalKey)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(11).background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                }

                HStack(spacing: 10) {
                    PulsantePieno(testo: "Salva chiavi", colore: Color(hex: "#0A84FF"), icona: "checkmark") {
                        tra("coach.salvaCredenzialiGarmin", .str(athleteId), .str(apiKey), .str(garminPersonalKey))
                        statoMsg = "Chiavi salvate nel tuo account."
                        errore = false
                        avviso("Chiavi Garmin salvate.")
                    }
                    PulsantePieno(testo: inCorso ? "Sync…" : "Scarica corse", colore: Color(hex: "#30D158"), icona: "arrow.triangle.2.circlepath") {
                        tra("coach.salvaCredenzialiGarmin", .str(athleteId), .str(apiKey), .str(garminPersonalKey))
                        sincronizza()
                    }
                    .disabled(inCorso || (garminPersonalKey.isEmpty && (athleteId.isEmpty || apiKey.isEmpty)))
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
            let esito = await GarminBridge.sincronizzaCorse(giorni: 21)
            await MainActor.run {
                inCorso = false
                statoMsg = esito.messaggio
                errore = !esito.ok
                avviso(esito.messaggio, errore: !esito.ok)
            }
        }
    }
}

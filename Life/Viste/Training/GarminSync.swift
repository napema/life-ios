import Foundation
import SwiftUI

// GarminSync.swift — Invio diretto degli allenamenti strutturati a Garmin (Instinct 2 Solar)
// e ricezione automatica delle corse fatte tramite Intervals.icu (partner ufficiale Garmin, gratuito),
// più export .FIT nativo e JSON Garmin Connect come backup.

enum GarminBridge {
    struct Esito {
        let ok: Bool
        let messaggio: String
    }

    private static func authHeader(apiKey: String) -> String {
        let token = Data("API_KEY:\(apiKey)".utf8).base64EncodedString()
        return "Basic \(token)"
    }

    /// Invia una seduta strutturata di corsa al calendario Intervals.icu (che la sincronizza sull'orologio Garmin).
    static func inviaSeduta(_ seduta: J) async -> Esito {
        let cred = tra("coach.credenzialiGarmin")
        let athleteId = cred.athleteId.t.trimmingCharacters(in: .whitespacesAndNewlines)
        let apiKey = cred.apiKey.t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !athleteId.isEmpty, !apiKey.isEmpty else {
            return Esito(ok: false, messaggio: "Configura Athlete ID e API Key di Intervals.icu nelle impostazioni Garmin.")
        }

        let descrizione = tra("coach.testoIntervals", seduta).t
        let data = seduta.data.t
        let nome = seduta.titolo.t
        guard let url = URL(string: "https://intervals.icu/api/v1/athlete/\(athleteId)/events") else {
            return Esito(ok: false, messaggio: "Athlete ID non valido.")
        }

        let payload: [String: Any] = [
            "category": "WORKOUT",
            "start_date_local": "\(data)T08:00:00",
            "type": "Run",
            "name": nome,
            "description": descrizione,
            "external_id": "life-\(seduta.id.t)",
        ]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(authHeader(apiKey: apiKey), forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        do {
            let (body, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                return Esito(ok: false, messaggio: "Risposta non valida da Intervals.icu.")
            }
            if (200..<300).contains(http.statusCode) {
                await MainActor.run {
                    tra("coach.aggiornaSeduta", seduta.id, ["garminInviatoIl": .str(Tempo.oggi())])
                }
                return Esito(ok: true, messaggio: "«\(nome)» inviato a Garmin via Intervals.icu.")
            }
            let err = String(data: body, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            return Esito(ok: false, messaggio: "Intervals.icu (\(http.statusCode)): \(err.prefix(160))")
        } catch {
            return Esito(ok: false, messaggio: "Errore rete: \(error.localizedDescription)")
        }
    }

    /// Scarica le corse degli ultimi `giorni` giorni da Intervals.icu (Garmin) e le importa in Life.
    static func sincronizzaCorse(giorni: Int = 21) async -> Esito {
        let cred = tra("coach.credenzialiGarmin")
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
            guard let http = resp as? HTTPURLResponse else {
                return Esito(ok: false, messaggio: "Risposta non valida.")
            }
            guard (200..<300).contains(http.statusCode) else {
                return Esito(ok: false, messaggio: "Intervals.icu ha risposto \(http.statusCode). Controlla ID e API Key.")
            }
            let json = J.parse(body)
            let res = await MainActor.run { tra("coach.importaCorseIntervals", json) }
            let nuove = res.nuove.int ?? 0
            let agg = res.aggiornate.int ?? 0
            return Esito(ok: true, messaggio: nuove > 0 ? "Sincronizzate \(nuove) nuove corse da Garmin." : agg > 0 ? "Corse già aggiornate (\(agg))." : "Nessuna nuova corsa negli ultimi \(giorni) giorni.")
        } catch {
            return Esito(ok: false, messaggio: "Errore rete: \(error.localizedDescription)")
        }
    }

    /// Genera un file .FIT locale temporaneo da condividere (AirDrop / File / Garmin).
    static func creaFileFIT(nome: String, passi: J) -> URL? {
        let b64 = tra("fitBase64", .str(nome), passi).t
        guard let data = Data(base64Encoded: b64) else { return nil }
        let pulito = nome.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "_", options: .regularExpression)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(pulito.isEmpty ? "allenamento" : pulito).fit")
        try? data.write(to: url)
        return url
    }
}

/// Foglio di configurazione e sincronizzazione Garmin / Intervals.icu.
struct FoglioGarminSync: View {
    @Environment(\.dismiss) private var chiudi
    @State private var athleteId = ""
    @State private var apiKey = ""
    @State private var inCorso = false
    @State private var statoMsg = ""
    @State private var errore = false

    var body: some View {
        NavigationStack {
            Pagina {
                Blocco(eti: "Garmin Instinct 2 Solar", etiDx: "Via Intervals.icu") {
                    Text("Intervals.icu è partner ufficiale gratuito di Garmin: collega lì il tuo account Garmin Connect una volta sola, poi Life spedisce gli allenamenti sull'orologio e scarica le corse in 1 tocco.")
                        .font(.footnote)
                        .foregroundStyle(Color.secondarioLife)
                    VStack(spacing: 10) {
                        TextField("Athlete ID (es. i123456)", text: $athleteId)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(11)
                            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        SecureField("API Key (da intervals.icu → Settings → Developer)", text: $apiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(11)
                            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    HStack(spacing: 10) {
                        PulsantePieno(testo: "Salva chiavi", colore: Color(hex: "#0A84FF"), icona: "checkmark") {
                            tra("coach.salvaCredenzialiGarmin", .str(athleteId), .str(apiKey))
                            statoMsg = "Credenziali salvate nel tuo account."
                            errore = false
                            avviso("Chiavi Garmin salvate.")
                        }
                        PulsantePieno(testo: inCorso ? "Sync…" : "Scarica corse", colore: Color(hex: "#30D158"), icona: "arrow.triangle.2.circlepath") {
                            tra("coach.salvaCredenzialiGarmin", .str(athleteId), .str(apiKey))
                            sincronizza()
                        }
                        .disabled(inCorso || athleteId.isEmpty || apiKey.isEmpty)
                    }
                    if !statoMsg.isEmpty {
                        Text(statoMsg)
                            .font(.footnote)
                            .foregroundStyle(errore ? Color.pericoloLife : Color.successoLife)
                    }
                }

                Sezione("Come collegare Garmin in 2 minuti") {
                    Carta(padding: 12) {
                        Text("1. Vai su intervals.icu (gratis) → Settings → Connections → Garmin Connect → abilita Upload Workouts e Download Activities.").font(.footnote)
                        Text("2. In Settings → Developer Settings genera la API Key e copia il tuo Athlete ID (es. i123456).").font(.footnote)
                        Text("3. Incollali qui sopra: da quel momento ogni corsa del piano ha il tasto «Invia a Garmin».").font(.footnote)
                    }
                }
            }
            .navigationTitle("Sync Garmin")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fine") { chiudi() } }
            }
            .onAppear {
                let c = tra("coach.credenzialiGarmin")
                athleteId = c.athleteId.t
                apiKey = c.apiKey.t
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

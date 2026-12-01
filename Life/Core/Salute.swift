import Foundation
import HealthKit
import SwiftUI

/// Apple Salute (HealthKit): Life salva gli allenamenti di palestra e mobilità (durata e calorie, come Hevy)
/// così Bevel e Apple Fitness li vedono, e può sincronizzare anche lo storico già registrato senza duplicati.
enum Salute {
    enum Stato: Equatable {
        case nonDisponibile
        case daAutorizzare
        case attivo
        case negato
        case errore(String)

        var etichetta: String {
            switch self {
            case .nonDisponibile: return "Non disponibile"
            case .daAutorizzare: return "Non collegata"
            case .attivo: return "Collegata"
            case .negato: return "Negata in iOS"
            case .errore: return "Permesso mancante"
            }
        }

        var colore: Color {
            switch self {
            case .attivo: return .successoLife
            case .daAutorizzare: return .secondarioLife
            default: return Color(hex: "#FF9500")
            }
        }
    }

    static let negozio = HKHealthStore()
    static var disponibile: Bool { HKHealthStore.isHealthDataAvailable() }

    private static var daScrivere: Set<HKSampleType> { [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned)] }
    private static var daLeggere: Set<HKObjectType> { [HKQuantityType(.bodyMass), HKQuantityType(.heartRate), HKObjectType.workoutType()] }

    static var statoAttuale: Stato {
        guard disponibile else { return .nonDisponibile }
        switch negozio.authorizationStatus(for: HKObjectType.workoutType()) {
        case .sharingAuthorized: return .attivo
        case .sharingDenied: return .negato
        case .notDetermined: return .daAutorizzare
        @unknown default: return .daAutorizzare
        }
    }

    /// Va chiesto una volta: iOS mostra il suo foglio dei permessi. Con l'IPA senza HealthKit
    /// (Apple ID gratuito) non si chiede più: la prima volta ha già risposto «manca il permesso».
    static var daChiedere: Bool {
        disponibile && !senzaHealthKit && negozio.authorizationStatus(for: HKObjectType.workoutType()) == .notDetermined
    }

    /// L'app è firmata senza HealthKit: Salute si raggiunge col Comando rapido.
    static var senzaHealthKit: Bool {
        get { UserDefaults.standard.bool(forKey: "salute.senzaHealthKit") }
        set { UserDefaults.standard.set(newValue, forKey: "salute.senzaHealthKit") }
    }

    // MARK: Il Comando rapido «Life in Salute»
    //
    // Con l'Apple ID gratuito Apple non dà certificati con HealthKit. L'azione «Registra allenamento»
    // dei Comandi invece scrive in Salute senza permessi speciali: a fine allenamento Life apre il
    // comando passandogli un dizionario {nome, inizio, minuti, kcal} e torna in Life.

    static let nomeComando = "Life in Salute"
    static var comandoAttivo: Bool {
        get { UserDefaults.standard.object(forKey: "salute.comando") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "salute.comando") }
    }

    @MainActor
    static func viaComando(nome: String, inizio: Date, secondiAttivi: Double, pesoKg: Double?) {
        let kg = pesoKg ?? 75
        let kcal = max(1, Int((5.0 * kg * secondiAttivi / 3600).rounded()))
        let minuti = max(1, Int((secondiAttivi / 60).rounded()))
        let f = DateFormatter()
        f.locale = Locale(identifier: "it_IT")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        let dati: [String: Any] = ["nome": nome, "inizio": f.string(from: inizio), "minuti": minuti, "kcal": kcal]
        guard let d = try? JSONSerialization.data(withJSONObject: dati), let testo = String(data: d, encoding: .utf8),
              var c = URLComponents(string: "shortcuts://x-callback-url/run-shortcut") else { return }
        c.queryItems = [
            URLQueryItem(name: "name", value: nomeComando),
            URLQueryItem(name: "input", value: "text"),
            URLQueryItem(name: "text", value: testo),
            URLQueryItem(name: "x-success", value: "life://modulo/allenamenti"),
        ]
        if let u = c.url { UIApplication.shared.open(u) }
    }

    @discardableResult
    static func chiediPermesso() async -> Bool {
        await chiediPermessoConEsito().ok
    }

    /// Richiede i permessi HealthKit restituendo un esito chiaro (anche se il profilo di firma non include HealthKit).
    static func chiediPermessoConEsito() async -> (ok: Bool, messaggio: String) {
        guard disponibile else {
            return (false, "Apple Salute non è disponibile su questo dispositivo.")
        }
        do {
            try await negozio.requestAuthorization(toShare: daScrivere, read: daLeggere)
            let s = negozio.authorizationStatus(for: HKObjectType.workoutType())
            if s == .sharingAuthorized {
                return (true, "Apple Salute collegata! Gli allenamenti verranno salvati automaticamente.")
            }
            return (false, "Permesso non concesso. Aprilo da Impostazioni iOS → Salute → Accesso dati → Life.")
        } catch {
            let msg = error.localizedDescription
            if msg.lowercased().contains("entitlement") || msg.lowercased().contains("com.apple.developer.healthkit") {
                senzaHealthKit = true
                return (false, "Con l'Apple ID gratuito HealthKit non si può usare: gli allenamenti vanno in Salute col Comando rapido «\(nomeComando)».")
            }
            return (false, "Errore Apple Salute: \(msg)")
        }
    }

    /// L'ultimo peso in Salute, o quello del check-in, o 75 kg.
    static func peso(riserva: Double?) async -> Double {
        if disponibile {
            let q = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.bodyMass))], sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
            if let s = try? await q.result(for: negozio).first {
                return s.quantity.doubleValue(for: .gramUnit(with: .kilo))
            }
        }
        return riserva ?? 75
    }

    /// Salva un allenamento con durata e calorie attive. Le calorie: MET × peso × ore
    /// (forza tradizionale 5,0 come le stime di Hevy; mobilità 2,5).
    @discardableResult
    static func salvaAllenamento(tipo: HKWorkoutActivityType, inizio: Date, fine: Date, secondiAttivi: Double, nome: String, pesoRiserva: Double?, volumeKg: Double? = nil) async -> Bool {
        guard disponibile, negozio.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized, fine > inizio else { return false }
        let kg = await peso(riserva: pesoRiserva)
        let met: Double = tipo == .flexibility ? 2.5 : 5.0
        let kcal = max(1, met * kg * secondiAttivi / 3600)
        let configurazione = HKWorkoutConfiguration()
        configurazione.activityType = tipo
        configurazione.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: negozio, configuration: configurazione, device: .local())
        do {
            try await builder.beginCollection(at: inizio)
            let energia = HKQuantitySample(type: HKQuantityType(.activeEnergyBurned), quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal), start: inizio, end: fine)
            try await builder.addSamples([energia])
            var meta: [String: Any] = [HKMetadataKeyIndoorWorkout: true, HKMetadataKeyWorkoutBrandName: nome]
            if let volumeKg { meta["LifeVolumeKg"] = volumeKg }
            try await builder.addMetadata(meta)
            try await builder.endCollection(at: fine)
            _ = try await builder.finishWorkout()
            return true
        } catch {
            return false
        }
    }

    /// Sincronizza verso Apple Salute gli ultimi allenamenti di palestra registrati in Life (evita duplicati tramite externalUUID).
    static func sincronizzaStoricoPalestra(_ logs: [J], pesoRiserva: Double?) async -> (salvati: Int, saltati: Int, errore: String?) {
        if daChiedere {
            let esito = await chiediPermessoConEsito()
            if !esito.ok { return (0, 0, esito.messaggio) }
        }
        guard disponibile else { return (0, 0, "Apple Salute non disponibile.") }
        guard negozio.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else {
            return (0, 0, "Concedi l'accesso a Life in Impostazioni iOS → Salute → Accesso dati.")
        }

        let chiaveSincronizzati = "life.salute.sincronizzati.v1"
        var giaFatti = Set(UserDefaults.standard.stringArray(forKey: chiaveSincronizzati) ?? [])
        var salvati = 0
        var saltati = 0

        for log in logs.prefix(30) {
            let id = log.id.t
            guard !id.isEmpty else { continue }
            if giaFatti.contains(id) {
                saltati += 1
                continue
            }
            let durataMin = max(10, log.durataMin.d > 0 ? log.durataMin.d : 45)
            let fine: Date
            if log.fineMs.d > 0 {
                fine = Date(timeIntervalSince1970: log.fineMs.d / 1000)
            } else {
                fine = Tempo.istante(log.data.t, "18:00")
            }
            let inizio = fine.addingTimeInterval(-durataMin * 60)
            let ok = await salvaAllenamento(
                tipo: .traditionalStrengthTraining,
                inizio: inizio,
                fine: fine,
                secondiAttivi: durataMin * 60,
                nome: "Life · \(log.titolo.str ?? "Palestra")",
                pesoRiserva: pesoRiserva,
                volumeKg: log.volumeTotaleKg.num
            )
            if ok {
                giaFatti.insert(id)
                salvati += 1
            }
        }
        UserDefaults.standard.set(Array(giaFatti), forKey: chiaveSincronizzati)
        return (salvati, saltati, nil)
    }
}

/// Sezione riutilizzabile di controllo Apple Salute (usata in Impostazioni generali e Impostazioni Training).
struct SezioneAppleSalute: View {
    @State private var stato: Salute.Stato = Salute.statoAttuale
    @State private var messaggio = ""
    @State private var errore = false
    @State private var inCorso = false

    var body: some View {
        Sezione("Apple Salute") {
            Carta(padding: 14) {
                HStack {
                    Label("Stato", systemImage: "heart.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(hex: "#FF2D55"))
                    Spacer()
                    Text(stato.etichetta)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(stato.colore)
                }

                Text("Salva in Apple Salute gli allenamenti di palestra e mobilità (durata e calorie) e legge il peso corporeo. Le corse arrivano già da Garmin.")
                    .font(.caption)
                    .foregroundStyle(Color.secondarioLife)

                if stato == .attivo {
                    PulsantePieno(testo: inCorso ? "Sincronizzo…" : "Sincronizza allenamenti ora", colore: Color(hex: "#FF2D55"), icona: "arrow.triangle.2.circlepath") {
                        sincronizzaOra()
                    }
                    .disabled(inCorso)
                } else {
                    HStack(spacing: 8) {
                        PulsantePieno(testo: inCorso ? "Attendo…" : "Collega Apple Salute", colore: Color(hex: "#FF2D55"), icona: "heart.text.square.fill") {
                            collega()
                        }
                        .disabled(inCorso)
                        if stato == .negato {
                            Button("Apri iOS") {
                                if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                            }
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12)
                            .frame(height: 44)
                            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .buttonStyle(.plain)
                        }
                    }
                }

                if stato != .attivo {
                    Divider()
                    Toggle("Usa il Comando rapido «\(Salute.nomeComando)»", isOn: Binding(get: { Salute.comandoAttivo }, set: { Salute.comandoAttivo = $0 }))
                        .font(.subheadline)
                    Text("Con l'Apple ID gratuito Salute si raggiunge così. Crea una volta il comando nell'app Comandi:\n1. Nuovo comando, chiamalo «\(Salute.nomeComando)».\n2. «Ottieni dizionario da» → Input comando.\n3. «Registra allenamento»: tipo Forza tradizionale; Data = valore «inizio»; Durata = valore «minuti» (minuti); Energia attiva = valore «kcal».\nA fine allenamento Life lo apre da solo e poi torna qui.")
                        .font(.caption).foregroundStyle(Color.secondarioLife)
                    Button("Prova il comando") {
                        Salute.viaComando(nome: "Life · prova", inizio: Date().addingTimeInterval(-1800), secondiAttivi: 1800, pesoKg: nil)
                    }
                    .font(.subheadline.weight(.semibold))
                }

                if !messaggio.isEmpty {
                    Text(messaggio)
                        .font(.caption)
                        .foregroundStyle(errore ? Color.pericoloLife : Color.successoLife)
                }
            }
            .onAppear { stato = Salute.statoAttuale }
        }
    }

    private func collega() {
        inCorso = true
        messaggio = ""
        Task {
            let esito = await Salute.chiediPermessoConEsito()
            await MainActor.run {
                inCorso = false
                stato = Salute.statoAttuale
                messaggio = esito.messaggio
                errore = !esito.ok
                avviso(esito.messaggio, errore: !esito.ok)
            }
        }
    }

    private func sincronizzaOra() {
        inCorso = true
        messaggio = ""
        let q = tra("coach.quadroV2", .str(Tempo.oggi()), .n(0))
        let logs = q.palestraLog.list
        let peso = q.ultimoCheckin.pesoKg.num
        Task {
            let res = await Salute.sincronizzaStoricoPalestra(logs, pesoRiserva: peso)
            await MainActor.run {
                inCorso = false
                stato = Salute.statoAttuale
                if let err = res.errore {
                    messaggio = err
                    errore = true
                    avviso(err, errore: true)
                } else if res.salvati > 0 {
                    messaggio = "Sincronizzati \(res.salvati) allenamenti in Apple Salute."
                    errore = false
                    avviso(messaggio)
                } else {
                    messaggio = "Tutti gli allenamenti recenti sono già in Apple Salute."
                    errore = false
                    avviso(messaggio)
                }
            }
        }
    }
}

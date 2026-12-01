import Foundation
import HealthKit

/// Apple Salute: Life scrive gli allenamenti (come faceva Hevy), così Bevel e le altre app li vedono.
/// Le corse no: le registra già l'orologio (Garmin → Salute) e verrebbero doppie.
enum Salute {
    static let negozio = HKHealthStore()
    static var disponibile: Bool { HKHealthStore.isHealthDataAvailable() }

    private static var daScrivere: Set<HKSampleType> { [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned)] }
    private static var daLeggere: Set<HKObjectType> { [HKQuantityType(.bodyMass), HKQuantityType(.heartRate)] }

    /// Va chiesto una volta: iOS mostra il suo foglio dei permessi.
    static var daChiedere: Bool {
        disponibile && negozio.authorizationStatus(for: HKObjectType.workoutType()) == .notDetermined
    }

    @discardableResult
    static func chiediPermesso() async -> Bool {
        guard disponibile else { return false }
        do {
            try await negozio.requestAuthorization(toShare: daScrivere, read: daLeggere)
            return negozio.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
        } catch {
            return false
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
}

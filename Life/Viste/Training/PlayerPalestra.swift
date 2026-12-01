import SwiftUI
import AudioToolbox

// PlayerPalestra.swift — Tracker palestra stile OpenGym / Hevy:
// - Carichi precedenti precompilati per ogni esercizio
// - Tipi di serie (Normale, Risc, Drop, Cedimento)
// - Timer recupero automatico Liquid Glass (-15s / +15s / Salta)
// - Rilevamento PR in tempo reale (Peso / 1RM)
// - Crash-safe offline (salva in UserDefaults a ogni tocco)
// - Filtro esercizi sicuro per limitazioni attive (es. spalla destra)
// - Mobilità 10 min attaccata subito alla chiusura della seduta!

struct SerieAttiva: Identifiable, Codable {
    var id = UUID().uuidString
    var tipo: String = "normale" // normale, risc, drop, cedimento
    var kg: String = ""
    var rip: String = ""
    var prec: String = ""
    var fatta: Bool = false
    var pr: Bool = false
}

struct EsercizioAttivo: Identifiable, Codable {
    var id = UUID().uuidString
    var nome: String
    var recuperoSec: Int = 90
    var note: String = ""
    var serie: [SerieAttiva]
}

struct BozzaPalestra: Codable {
    var sedutaId: String?
    var titolo: String
    var minima: Bool
    var inizioMs: Double
    var esercizi: [EsercizioAttivo]
}

enum BozzaStore {
    static let chiave = "life.palestra.bozza.v1"
    static func salva(_ b: BozzaPalestra?) {
        if let b, let d = try? JSONEncoder().encode(b) {
            UserDefaults.standard.set(d, forKey: chiave)
        } else {
            UserDefaults.standard.removeObject(forKey: chiave)
        }
    }
    static func carica() -> BozzaPalestra? {
        guard let d = UserDefaults.standard.data(forKey: chiave) else { return nil }
        return try? JSONDecoder().decode(BozzaPalestra.self, from: d)
    }
}

struct PlayerPalestra: View {
    let seduta: J?
    let titoloIniziale: String
    let minima: Bool
    var onApriMobilita: ((String) -> Void)? = nil

    @Environment(\.dismiss) private var chiudi
    @State private var esercizi: [EsercizioAttivo] = []
    @State private var inizioMs: Double = Date().timeIntervalSince1970 * 1000
    @State private var trascorsiSec = 0
    @State private var recuperoRimasti = 0
    @State private var recuperoTotale = 90
    @State private var mostraCatalogo = false
    @State private var riepilogoFine: J? = nil
    @State private var ticker: Timer?

    private let accento = Color(hex: "#FF453A")

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                if let fine = riepilogoFine {
                    vistaFine(fine)
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            // Riepilogo live in cima
                            HStack(spacing: 12) {
                                pillolaStat("Durata", fmtDurata(trascorsiSec))
                                pillolaStat("Serie", "\(serieFatte)/\(serieTotali)")
                                pillolaStat("Volume", "\(volumeTotale) kg")
                            }
                            .padding(.horizontal, 16)

                            ForEach($esercizi) { $ex in
                                schedaEsercizio($ex)
                            }

                            PulsantePieno(testo: "Aggiungi esercizio", colore: Color(hex: "#0A84FF"), icona: "plus") {
                                mostraCatalogo = true
                            }
                            .padding(.horizontal, 16)

                            Color.clear.frame(height: recuperoRimasti > 0 ? 110 : 40)
                        }
                        .padding(.top, 8)
                    }
                    .background(Color.sfondoLife)

                    // Timer recupero fluttuante in stile Liquid Glass
                    if recuperoRimasti > 0 {
                        barraRecupero
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
            .navigationTitle(minima ? "\(titoloIniziale) (Minima)" : titoloIniziale)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if riepilogoFine == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Chiudi") {
                            salvaBozza()
                            chiudi()
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Termina") {
                            terminaSeduta()
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.successoLife)
                    }
                }
            }
            .sheet(isPresented: $mostraCatalogo) {
                SelettoreEsercizio { nome, rec in
                    aggiungiEsercizio(nome: nome, serieTarget: 3, ripTarget: "10", recuperoSec: rec, note: "")
                }
            }
            .onAppear {
                UIApplication.shared.isIdleTimerDisabled = true
                inizializza()
                avviaTicker()
            }
            .onDisappear {
                UIApplication.shared.isIdleTimerDisabled = false
                ticker?.invalidate()
            }
        }
    }

    private func pillolaStat(_ eti: String, _ val: String) -> some View {
        VStack(spacing: 2) {
            Text(eti).font(.caption2).foregroundStyle(Color.secondarioLife)
            Text(val).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func schedaEsercizio(_ ex: Binding<EsercizioAttivo>) -> some View {
        let rec = tra("coach.recordEsercizio", .str(ex.wrappedValue.nome))
        return Carta(padding: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ex.wrappedValue.nome).font(.headline)
                    HStack(spacing: 8) {
                        Text("Rec \(ex.wrappedValue.recuperoSec)s").font(.caption).foregroundStyle(Color.secondarioLife)
                        if let maxKg = rec.maxKg.num, maxKg > 0 {
                            Text("PR \(String(format: "%.1f", maxKg).replacingOccurrences(of: ".0", with: "")) kg").font(.caption.weight(.semibold)).foregroundStyle(Color(hex: "#FFD60A"))
                        }
                    }
                }
                Spacer()
                Menu {
                    Button {
                        let maxKg = ex.wrappedValue.serie.compactMap { Double($0.kg.replacingOccurrences(of: ",", with: ".")) }.max() ?? 0
                        let risc = tra("coach.generaRiscaldamento", .num(maxKg), .num(20)).list
                        if risc.isEmpty {
                            avviso("Inserisci prima un peso di lavoro ≥ 25 kg.")
                        } else {
                            let nuove = risc.map { s in
                                SerieAttiva(tipo: "risc", kg: String(format: "%.1f", s.kg.d).replacingOccurrences(of: ".0", with: ""), rip: "\(s.rip.int ?? 6)")
                            }
                            ex.wrappedValue.serie.insert(contentsOf: nuove, at: 0)
                            salvaBozza()
                            avviso("Aggiunte \(nuove.count) serie di riscaldamento (OpenGym).")
                        }
                    } label: { Label("Genera rampa riscaldamento", systemImage: "flame") }
                    Button("Recupero 60s") { ex.wrappedValue.recuperoSec = 60; salvaBozza() }
                    Button("Recupero 90s") { ex.wrappedValue.recuperoSec = 90; salvaBozza() }
                    Button("Recupero 120s") { ex.wrappedValue.recuperoSec = 120; salvaBozza() }
                    Button("Recupero 180s") { ex.wrappedValue.recuperoSec = 180; salvaBozza() }
                    Divider()
                    Button("Rimuovi esercizio", role: .destructive) {
                        esercizi.removeAll { $0.id == ex.wrappedValue.id }
                        salvaBozza()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").foregroundStyle(Color.secondarioLife)
                }
            }

            if let pesoTop = ex.wrappedValue.serie.compactMap({ Double($0.kg.replacingOccurrences(of: ",", with: ".")) }).max(), pesoTop > 20 {
                let dischi = tra("coach.calcolaDischi", .num(pesoTop), .num(20))
                if !dischi.perLato.list.isEmpty {
                    Text("Bilanciere 20 kg: \(dischi.testo.t)")
                        .font(.caption2).foregroundStyle(Color(hex: "#0A84FF"))
                }
            }

            if !ex.wrappedValue.note.isEmpty {
                Text(ex.wrappedValue.note).font(.caption).foregroundStyle(Color.secondarioLife)
            }

            // Intestazione colonne
            HStack(spacing: 8) {
                Text("SERIE").frame(width: 34)
                Text("PREC.").frame(maxWidth: .infinity, alignment: .leading)
                Text("KG").frame(width: 64)
                Text("RIP").frame(width: 54)
                Text("").frame(width: 34)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Color.terziarioLife)

            ForEach(ex.serie.indices, id: \.self) { i in
                rigaSerie(ex: ex, idx: i)
            }

            Button {
                tocco()
                let ultima = ex.wrappedValue.serie.last
                ex.wrappedValue.serie.append(SerieAttiva(kg: ultima?.kg ?? "", rip: ultima?.rip ?? ""))
                salvaBozza()
            } label: {
                Label("Aggiungi serie", systemImage: "plus")
                    .font(.footnote.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
    }

    private func rigaSerie(ex: Binding<EsercizioAttivo>, idx: Int) -> some View {
        let s = ex.serie[idx]
        let fatta = s.wrappedValue.fatta
        return HStack(spacing: 8) {
            Menu {
                Button("Normale") { s.wrappedValue.tipo = "normale"; salvaBozza() }
                Button("Riscaldamento (W)") { s.wrappedValue.tipo = "risc"; salvaBozza() }
                Button("Drop set (D)") { s.wrappedValue.tipo = "drop"; salvaBozza() }
                Button("Cedimento (F)") { s.wrappedValue.tipo = "cedimento"; salvaBozza() }
                Divider()
                Button("Elimina serie", role: .destructive) {
                    if ex.wrappedValue.serie.count > 1 {
                        ex.wrappedValue.serie.remove(at: idx)
                        salvaBozza()
                    }
                }
            } label: {
                Text(etichettaTipo(s.wrappedValue.tipo, idx: idx))
                    .font(.footnote.weight(.bold)).monospacedDigit()
                    .frame(width: 34, height: 32)
                    .foregroundStyle(coloreTipo(s.wrappedValue.tipo))
                    .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            Text(s.wrappedValue.prec.isEmpty ? "—" : s.wrappedValue.prec)
                .font(.caption).monospacedDigit()
                .foregroundStyle(Color.secondarioLife)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(1)

            TextField("0", text: s.kg)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.center)
                .font(.subheadline.weight(.semibold)).monospacedDigit()
                .frame(width: 64, height: 34)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .onChange(of: s.wrappedValue.kg) { _, _ in salvaBozza() }

            TextField("0", text: s.rip)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .font(.subheadline.weight(.semibold)).monospacedDigit()
                .frame(width: 54, height: 34)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .onChange(of: s.wrappedValue.rip) { _, _ in salvaBozza() }

            Button {
                tocco()
                s.wrappedValue.fatta.toggle()
                if s.wrappedValue.fatta {
                    let k = Double(s.wrappedValue.kg.replacingOccurrences(of: ",", with: ".")) ?? 0
                    let r = Int(s.wrappedValue.rip) ?? 0
                    let prCheck = tra("coach.controllaPR", .str(ex.wrappedValue.nome), .num(k), .n(r))
                    s.wrappedValue.pr = prCheck.isPR.vero
                    if prCheck.isPR.vero {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        avviso("🏆 Nuovo PR su \(ex.wrappedValue.nome) (\(prCheck.motivo.t))!")
                    }
                    recuperoTotale = ex.wrappedValue.recuperoSec
                    recuperoRimasti = ex.wrappedValue.recuperoSec
                } else {
                    s.wrappedValue.pr = false
                }
                salvaBozza()
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(fatta ? Color.successoLife : Color(uiColor: .tertiarySystemFill))
                        .frame(width: 34, height: 34)
                    Image(systemName: s.wrappedValue.pr ? "trophy.fill" : "checkmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(fatta ? .white : Color.secondarioLife)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 2)
        .opacity(fatta ? 0.85 : 1)
    }

    private var barraRecupero: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("RECUPERO").font(.caption2.weight(.semibold)).foregroundStyle(Color.secondarioLife)
                Text(fmtDurata(recuperoRimasti)).font(.title2.weight(.bold)).monospacedDigit().foregroundStyle(Color(hex: "#0A84FF"))
            }
            Spacer()
            Button("-15s") { recuperoRimasti = max(0, recuperoRimasti - 15) }
                .font(.footnote.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 7)
                .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
            Button("+15s") { recuperoRimasti += 15; recuperoTotale = max(recuperoTotale, recuperoRimasti) }
                .font(.footnote.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 7)
                .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
            Button("Salta") { recuperoRimasti = 0 }
                .font(.footnote.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(accento, in: Capsule())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    private func vistaFine(_ log: J) -> some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 72))
                .foregroundStyle(Color.successoLife)
            Text("Seduta salvata!")
                .font(.largeTitle.weight(.bold))
            Text("\(log.volumeTotaleKg.int ?? 0) kg di volume · \(fmtDurata(trascorsiSec))\(log.prCount.int ?? 0 > 0 ? " · 🏆 \(log.prCount.int ?? 0) PR" : "")")
                .font(.headline)
                .foregroundStyle(Color.secondarioLife)

            VStack(spacing: 12) {
                PulsantePieno(testo: "Avvia 10 min Mobilità post-seduta", colore: Color(hex: "#30B0C7"), icona: "figure.flexibility") {
                    let tipoMob = seduta?.mobilita.tipo.str ?? "loaded"
                    chiudi()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        onApriMobilita?(tipoMob)
                    }
                }
                PulsantePieno(testo: "Fine", colore: Color.successoLife, icona: "checkmark") {
                    chiudi()
                }
            }
            .padding(.horizontal, 24)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.sfondoLife)
    }

    // MARK: Logica

    private var serieTotali: Int { esercizi.reduce(0) { $0 + $1.serie.count } }
    private var serieFatte: Int { esercizi.reduce(0) { $0 + $1.serie.filter(\.fatta).count } }
    private var volumeTotale: Int {
        var tot = 0.0
        for ex in esercizi {
            for x in ex.serie where x.fatta {
                let k = Double(x.kg.replacingOccurrences(of: ",", with: ".")) ?? 0
                let r = Double(x.rip) ?? 0
                tot += k * r
            }
        }
        return Int(tot.rounded())
    }

    private func etichettaTipo(_ t: String, idx: Int) -> String {
        switch t {
        case "risc": return "W"
        case "drop": return "D"
        case "cedimento": return "F"
        default: return "\(idx + 1)"
        }
    }

    private func coloreTipo(_ t: String) -> Color {
        switch t {
        case "risc": return Color(hex: "#FFD60A")
        case "drop": return Color(hex: "#BF5AF2")
        case "cedimento": return Color(hex: "#FF453A")
        default: return Color.primary
        }
    }

    private func fmtDurata(_ s: Int) -> String {
        let m = s / 60
        let r = s % 60
        return String(format: "%d:%02d", m, r)
    }

    private func inizializza() {
        // Ripristina bozza se l'app si era chiusa a metà seduta!
        if let bozza = BozzaStore.carica(), bozza.sedutaId == seduta?.id.str, !bozza.esercizi.isEmpty {
            esercizi = bozza.esercizi
            inizioMs = bozza.inizioMs
            trascorsiSec = max(0, Int((Date().timeIntervalSince1970 * 1000 - inizioMs) / 1000))
            return
        }
        let lista = seduta?.esercizi.list ?? []
        let presi = minima ? Array(lista.prefix(2)) : lista
        if !presi.isEmpty {
            for e in presi {
                aggiungiEsercizio(
                    nome: e.nome.t,
                    serieTarget: minima ? min(3, e.serieTarget.int ?? 3) : (e.serieTarget.int ?? 3),
                    ripTarget: e.ripTarget.str ?? "10",
                    recuperoSec: e.recuperoSec.int ?? 90,
                    note: e.note.t
                )
            }
        }
    }

    private func aggiungiEsercizio(nome: String, serieTarget: Int, ripTarget: String, recuperoSec: Int, note: String) {
        let prec = tra("coach.precedenteEsercizio", .str(nome))
        let precSerie = prec.serie.list
        let ripBase = ripTarget.components(separatedBy: CharacterSet.decimalDigits.inverted).first ?? "10"
        let n = max(1, serieTarget)
        var serie: [SerieAttiva] = []
        for i in 0..<n {
            let p: J? = i < precSerie.count ? precSerie[i] : nil
            let kgStr = p?.kg.num.map { $0 > 0 ? String(format: "%.1f", $0).replacingOccurrences(of: ".0", with: "") : "" } ?? ""
            let ripStr = p?.rip.int.map { $0 > 0 ? "\($0)" : ripBase } ?? ripBase
            let precTesto = p != nil ? "\(kgStr.isEmpty ? "0" : kgStr)×\(p?.rip.int ?? 0)" : ""
            serie.append(SerieAttiva(kg: kgStr, rip: ripStr, prec: precTesto))
        }
        esercizi.append(EsercizioAttivo(nome: nome, recuperoSec: recuperoSec, note: note, serie: serie))
        salvaBozza()
    }

    private func salvaBozza() {
        BozzaStore.salva(BozzaPalestra(sedutaId: seduta?.id.str, titolo: titoloIniziale, minima: minima, inizioMs: inizioMs, esercizi: esercizi))
    }

    private func avviaTicker() {
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            trascorsiSec += 1
            if recuperoRimasti > 0 {
                recuperoRimasti -= 1
                if recuperoRimasti == 0 {
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                    AudioServicesPlaySystemSound(1005)
                }
            }
        }
    }

    private func terminaSeduta() {
        ticker?.invalidate()
        let payload: J = [
            "sedutaId": seduta?.id ?? .null,
            "data": .str(Tempo.oggi()),
            "durataSec": .n(trascorsiSec),
            "titolo": .str(titoloIniziale),
            "minima": .bool(minima),
            "esercizi": .arr(esercizi.map { ex in
                [
                    "nome": .str(ex.nome),
                    "note": .str(ex.note),
                    "serie": .arr(ex.serie.map { s in
                        [
                            "tipo": .str(s.tipo),
                            "kg": .num(Double(s.kg.replacingOccurrences(of: ",", with: ".")) ?? 0),
                            "rip": .n(Int(s.rip) ?? 0),
                            "fatta": .bool(s.fatta),
                        ]
                    }),
                ]
            }),
        ]
        let salvato = tra("coach.salvaPalestraLog", payload)
        BozzaStore.salva(nil)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        riepilogoFine = salvato
    }
}

/// Selettore esercizi dalla libreria OpenGym con ricerca, filtro muscoli e protezione spalla.
struct SelettoreEsercizio: View {
    let onScegli: (String, Int) -> Void
    @Environment(\.dismiss) private var chiudi
    @State private var cerca = ""
    @State private var soloSicuri = true
    @State private var gruppo = "Tutti"

    private let gruppi = ["Tutti", "Gambe", "Polpacci", "Core", "Schiena", "Petto", "Spalle", "Braccia", "Cardio", "Full Body"]

    var body: some View {
        let filtrati = tra("coach.catalogoEsercizi", ["soloSicuri": .bool(soloSicuri), "gruppo": .str(gruppo), "cerca": .str(cerca)]).list
        NavigationStack {
            List {
                Section {
                    Toggle("Nascondi esercizi a rischio spalla", isOn: $soloSicuri)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(gruppi, id: \.self) { g in
                                Pillola(testo: g, attiva: gruppo == g, colore: Color(hex: "#FF453A")) { gruppo = g }
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }
                Section("Catalogo OpenGym (\(filtrati.count) esercizi)") {
                    ForEach(filtrati.prefix(100), id: \.id) { e in
                        Button {
                            tocco()
                            onScegli(e.nome.t, e.recuperoSec.int ?? 90)
                            chiudi()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(e.nome.t).font(.subheadline.weight(.medium)).foregroundStyle(Color.primary)
                                        if e.rischioSpalla.vero {
                                            Text("Spalla").font(.caption2.weight(.semibold)).foregroundStyle(Color(hex: "#FF9500"))
                                                .padding(.horizontal, 5).padding(.vertical, 1)
                                                .background(Color(hex: "#FF9500").opacity(0.16), in: Capsule())
                                        }
                                    }
                                    Text("\(e.gruppo.t) · \(e.attrezzo.t)").font(.caption).foregroundStyle(Color.secondarioLife)
                                }
                                Spacer()
                                Image(systemName: "plus.circle.fill").foregroundStyle(Color(hex: "#FF453A"))
                            }
                        }
                    }
                }
            }
            .searchable(text: $cerca, prompt: "Cerca esercizio o muscolo")
            .navigationTitle("Aggiungi esercizio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { chiudi() } }
            }
        }
    }
}

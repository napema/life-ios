import AudioToolbox
import HealthKit
import SwiftUI
import UserNotifications

// Il player della palestra, come Hevy / openGym:
// - carichi della volta scorsa già scritti, tipi di serie (W, D, F), record in diretta
// - recupero che parte da solo quando spunti una serie (suona anche col telefono bloccato)
// - animazione di ogni esercizio
// - pausa; se chiudi l'app riprendi da dove eri (si salva a ogni tocco)
// - Live Activity sulla schermata di blocco e nella Dynamic Island
// - alla fine l'allenamento va in Salute (durata e calorie), poi 10' di mobilità
//
// Il tempo che scorre si disegna da solo (TimelineView): la schermata non si ridisegna ogni secondo.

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
    /// Il codice dell'esercizio nel catalogo (per l'animazione)
    var idMedia: String? = nil
}

struct BozzaPalestra: Codable {
    var sedutaId: String?
    var titolo: String
    var minima: Bool
    var inizioMs: Double
    var esercizi: [EsercizioAttivo]
    var pausaTotaleMs: Double? = nil
    var pausaDaMs: Double? = nil
    var mobilita: String? = nil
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

private let adessoMs = { Date().timeIntervalSince1970 * 1000 }

struct PlayerPalestra: View {
    let seduta: J?
    let titoloIniziale: String
    let minima: Bool
    var riprendi: Bool = false
    var onApriMobilita: ((String) -> Void)? = nil

    @Environment(\.dismiss) private var chiudi
    @State private var esercizi: [EsercizioAttivo] = []
    @State private var titolo = ""
    @State private var inizioMs: Double = adessoMs()
    @State private var pausaTotaleMs: Double = 0
    @State private var pausaDaMs: Double?
    @State private var recuperoFine: Date?
    @State private var recuperoTotale = 90
    @State private var avvisoRecupero: DispatchWorkItem?
    @State private var mostraCatalogo = false
    @State private var animazione: VoceEsercizio?
    @State private var riepilogo: J?
    @State private var chiedoUscita = false
    @State private var record: [String: J] = [:]
    @State private var pronto = false

    private let viola = Disciplina.palestra

    private var secondiAttivi: Double {
        let fermo = pausaDaMs.map { adessoMs() - $0 } ?? 0
        return max(0, (adessoMs() - inizioMs - pausaTotaleMs - fermo) / 1000)
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                if let r = riepilogo {
                    vistaFine(r)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 14) {
                            intestazione
                            ForEach($esercizi) { $ex in schedaEsercizio($ex) }
                            PulsantePieno(testo: "Aggiungi esercizio", colore: viola, icona: "plus") { mostraCatalogo = true }
                                .padding(.horizontal, 16)
                            Color.clear.frame(height: recuperoFine == nil ? 30 : 110)
                        }
                        .padding(.top, 8)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .background(Color.sfondoLife)

                    if let fine = recuperoFine {
                        barraRecupero(fine).transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
            .animation(.snappy, value: recuperoFine)
            .navigationTitle(minima ? "\(titolo) · minima" : titolo)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if riepilogo == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { chiedoUscita = true } label: { Image(systemName: "chevron.down") }
                            .accessibilityLabel("Esci")
                    }
                    ToolbarItem(placement: .principal) {
                        Button { alternaPausa() } label: {
                            Label(pausaDaMs == nil ? "Pausa" : "Riprendi", systemImage: pausaDaMs == nil ? "pause.fill" : "play.fill")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(pausaDaMs == nil ? .secondary : viola)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fine") { termina() }.fontWeight(.semibold).tint(.successoLife)
                    }
                }
            }
            .confirmationDialog("Esci dall'allenamento", isPresented: $chiedoUscita, titleVisibility: .visible) {
                Button("Metti in pausa ed esci") {
                    if pausaDaMs == nil { alternaPausa() }
                    salvaBozza()
                    chiudi()
                }
                Button("Scarta l'allenamento", role: .destructive) {
                    BozzaStore.salva(nil)
                    annullaRecupero()
                    LiveAttivita.s.termina()
                    chiudi()
                }
                Button("Continua", role: .cancel) {}
            } message: {
                Text("In pausa lo ritrovi in Training, pronto da riprendere.")
            }
            .sheet(isPresented: $mostraCatalogo) {
                ElencoEsercizi { v in aggiungiEsercizio(nome: v.nome, idMedia: v.id, serieTarget: 3, ripTarget: "10", recuperoSec: v.gruppo == "Gambe" || v.gruppo == "Schiena" ? 120 : 90, note: "") }
            }
            .sheet(item: $animazione) { v in SchedaEsercizio(voce: v) }
            .onAppear {
                guard !pronto else { return }
                pronto = true
                UIApplication.shared.isIdleTimerDisabled = true
                inizializza()
                aggiornaLive()
                if Salute.daChiedere { Task { await Salute.chiediPermesso() } }
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        }
        .interactiveDismissDisabled()
    }

    // MARK: In cima: tempo, serie, volume

    private var intestazione: some View {
        HStack(spacing: 10) {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                cella("Durata", durata(secondiAttivi), colore: pausaDaMs == nil ? .primary : .secondarioLife)
            }
            cella("Serie", "\(serieFatte)/\(serieTotali)")
            cella("Volume", "\(volumeTotale) kg")
        }
        .padding(.horizontal, 16)
    }

    private func cella(_ eti: String, _ val: String, colore: Color = .primary) -> some View {
        VStack(spacing: 2) {
            Text(eti).font(.caption2).foregroundStyle(Color.secondarioLife)
            Text(val).font(.headline).monospacedDigit().foregroundStyle(colore).contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: Un esercizio

    private func schedaEsercizio(_ ex: Binding<EsercizioAttivo>) -> some View {
        let e = ex.wrappedValue
        let rec = record[e.nome] ?? .null
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Button {
                    if let id = e.idMedia, let v = IndiceEsercizi.s.voce(id) { animazione = v }
                } label: {
                    AnteprimaEsercizio(id: e.idMedia, lato: 52)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Vedi come si fa")
                VStack(alignment: .leading, spacing: 3) {
                    Text(e.nome).font(.headline).foregroundStyle(viola)
                    HStack(spacing: 8) {
                        Label("\(e.recuperoSec)s", systemImage: "timer").font(.caption).foregroundStyle(Color.secondarioLife)
                        if let maxKg = rec.maxKg.num, maxKg > 0 {
                            Label("\(formatoKg(maxKg)) kg", systemImage: "trophy.fill").font(.caption.weight(.semibold)).foregroundStyle(Color(hex: "#FFD60A"))
                        }
                    }
                }
                Spacer(minLength: 4)
                Menu {
                    Menu("Recupero") {
                        ForEach([45, 60, 90, 120, 150, 180, 240], id: \.self) { s in
                            Button("\(s) secondi") { ex.wrappedValue.recuperoSec = s; salvaBozza() }
                        }
                    }
                    Button {
                        let maxKg = e.serie.compactMap { Double($0.kg.replacingOccurrences(of: ",", with: ".")) }.max() ?? 0
                        let risc = tra("coach.generaRiscaldamento", .num(maxKg), .num(20)).list
                        if risc.isEmpty {
                            avviso("Scrivi prima un peso di lavoro di almeno 25 kg")
                        } else {
                            ex.wrappedValue.serie.insert(contentsOf: risc.map { SerieAttiva(tipo: "risc", kg: formatoKg($0.kg.d), rip: "\($0.rip.int ?? 6)") }, at: 0)
                            salvaBozza()
                        }
                    } label: { Label("Serie di riscaldamento", systemImage: "flame") }
                    if e.idMedia != nil {
                        Button { if let id = e.idMedia, let v = IndiceEsercizi.s.voce(id) { animazione = v } } label: { Label("Come si fa", systemImage: "play.rectangle") }
                    }
                    Divider()
                    Button("Togli l'esercizio", role: .destructive) {
                        esercizi.removeAll { $0.id == e.id }
                        salvaBozza()
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 36, height: 36).background(Color(uiColor: .tertiarySystemFill), in: Circle())
                }
            }

            if !e.note.isEmpty { Text(e.note).font(.caption).foregroundStyle(Color.secondarioLife) }
            if let top = e.serie.compactMap({ Double($0.kg.replacingOccurrences(of: ",", with: ".")) }).max(), top > 20, let testoDischi = Self.dischiPerLato(totaleKg: top, barra: 20) {
                Text("Bilanciere 20 kg + \(testoDischi) per lato").font(.caption2).foregroundStyle(Disciplina.corsa)
            }

            HStack(spacing: 8) {
                Text("SERIE").frame(width: 36)
                Text("PRIMA").frame(maxWidth: .infinity, alignment: .leading)
                Text("KG").frame(width: 66)
                Text("RIP").frame(width: 54)
                Image(systemName: "checkmark").frame(width: 38)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Color.terziarioLife)

            ForEach(ex.serie) { $s in
                if let i = e.serie.firstIndex(where: { $0.id == s.id }) {
                    rigaSerie(ex: ex, serie: $s, indice: i)
                }
            }

            Button {
                tocco()
                let ultima = e.serie.last
                ex.wrappedValue.serie.append(SerieAttiva(kg: ultima?.kg ?? "", rip: ultima?.rip ?? ""))
                salvaBozza()
            } label: {
                Label("Aggiungi serie", systemImage: "plus").font(.subheadline.weight(.medium)).frame(maxWidth: .infinity).frame(height: 36)
                    .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 16)
    }

    private func rigaSerie(ex: Binding<EsercizioAttivo>, serie s: Binding<SerieAttiva>, indice: Int) -> some View {
        let fatta = s.wrappedValue.fatta
        return HStack(spacing: 8) {
            Menu {
                Button("Normale") { s.wrappedValue.tipo = "normale"; salvaBozza() }
                Button("Riscaldamento (W)") { s.wrappedValue.tipo = "risc"; salvaBozza() }
                Button("Drop set (D)") { s.wrappedValue.tipo = "drop"; salvaBozza() }
                Button("A cedimento (F)") { s.wrappedValue.tipo = "cedimento"; salvaBozza() }
                Divider()
                Button("Togli la serie", role: .destructive) {
                    if ex.wrappedValue.serie.count > 1 {
                        ex.wrappedValue.serie.removeAll { $0.id == s.wrappedValue.id }
                        salvaBozza()
                    }
                }
            } label: {
                Text(etichetta(s.wrappedValue.tipo, indice))
                    .font(.subheadline.weight(.bold)).monospacedDigit()
                    .frame(width: 36, height: 34)
                    .foregroundStyle(coloreTipo(s.wrappedValue.tipo))
                    .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }

            Text(s.wrappedValue.prec.isEmpty ? "—" : s.wrappedValue.prec)
                .font(.caption).monospacedDigit().foregroundStyle(Color.secondarioLife)
                .frame(maxWidth: .infinity, alignment: .leading).lineLimit(1)

            TextField("0", text: s.kg)
                .keyboardType(.decimalPad).multilineTextAlignment(.center)
                .font(.subheadline.weight(.semibold)).monospacedDigit()
                .frame(width: 66, height: 34)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .onSubmit { salvaBozza() }

            TextField("0", text: s.rip)
                .keyboardType(.numberPad).multilineTextAlignment(.center)
                .font(.subheadline.weight(.semibold)).monospacedDigit()
                .frame(width: 54, height: 34)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .onSubmit { salvaBozza() }

            Button {
                tocco()
                s.wrappedValue.fatta.toggle()
                if s.wrappedValue.fatta {
                    let k = Double(s.wrappedValue.kg.replacingOccurrences(of: ",", with: ".")) ?? 0
                    let r = Int(s.wrappedValue.rip) ?? 0
                    let pr = tra("coach.controllaPR", .str(ex.wrappedValue.nome), .num(k), .n(r))
                    s.wrappedValue.pr = pr.isPR.vero
                    if pr.isPR.vero {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        avviso("Nuovo record su \(ex.wrappedValue.nome) (\(pr.motivo.t))")
                    }
                    if s.wrappedValue.tipo != "risc" { avviaRecupero(ex.wrappedValue.recuperoSec) }
                } else {
                    s.wrappedValue.pr = false
                }
                salvaBozza()
            } label: {
                Image(systemName: s.wrappedValue.pr ? "trophy.fill" : "checkmark")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(fatta ? .white : Color.secondarioLife)
                    .frame(width: 38, height: 34)
                    .background(fatta ? Color.successoLife : Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.success, trigger: fatta)
        }
        .padding(.vertical, 2)
        .background(fatta ? Color.successoLife.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: Recupero

    private func barraRecupero(_ fine: Date) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let resto = max(0, fine.timeIntervalSince(ctx.date))
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke(viola.opacity(0.2), lineWidth: 5)
                    Circle().trim(from: 0, to: CGFloat(resto / Double(max(1, recuperoTotale))))
                        .stroke(viola, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                }
                .frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Recupero").font(.caption2.weight(.semibold)).foregroundStyle(Color.secondarioLife)
                    Text(durata(resto)).font(.title2.weight(.bold)).monospacedDigit().foregroundStyle(viola)
                }
                Spacer()
                Button("−15") { spostaRecupero(-15) }.buttonStyle(.bordered)
                Button("+15") { spostaRecupero(15) }.buttonStyle(.bordered)
                Button("Salta") { annullaRecupero(); aggiornaLive() }.buttonStyle(.borderedProminent).tint(viola)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }

    private func avviaRecupero(_ secondi: Int) {
        recuperoTotale = secondi
        programmaFineRecupero(Date().addingTimeInterval(TimeInterval(secondi)))
    }

    private func spostaRecupero(_ delta: Int) {
        guard let fine = recuperoFine else { return }
        let nuova = fine.addingTimeInterval(TimeInterval(delta))
        if nuova <= Date() { annullaRecupero(); aggiornaLive(); return }
        recuperoTotale = max(recuperoTotale, Int(nuova.timeIntervalSinceNow))
        programmaFineRecupero(nuova)
    }

    /// Alla fine del recupero: vibrazione e suono, e una notifica se il telefono è bloccato.
    private func programmaFineRecupero(_ fine: Date) {
        avvisoRecupero?.cancel()
        recuperoFine = fine
        let w = DispatchWorkItem {
            recuperoFine = nil
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            AudioServicesPlaySystemSound(1005)
            aggiornaLive()
        }
        avvisoRecupero = w
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, fine.timeIntervalSinceNow), execute: w)
        let c = UNMutableNotificationContent()
        c.title = "Recupero finito"
        c.body = "Prossima serie"
        c.sound = .default
        let centro = UNUserNotificationCenter.current()
        centro.removePendingNotificationRequests(withIdentifiers: ["life.recupero"])
        centro.add(UNNotificationRequest(identifier: "life.recupero", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, fine.timeIntervalSinceNow), repeats: false)))
        aggiornaLive()
    }

    private func annullaRecupero() {
        avvisoRecupero?.cancel()
        recuperoFine = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["life.recupero"])
    }

    // MARK: Pausa

    private func alternaPausa() {
        tocco()
        if let da = pausaDaMs {
            pausaTotaleMs += adessoMs() - da
            pausaDaMs = nil
        } else {
            pausaDaMs = adessoMs()
            annullaRecupero()
        }
        salvaBozza()
        aggiornaLive()
    }

    // MARK: Fine

    private func vistaFine(_ log: J) -> some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "checkmark.seal.fill").font(.system(size: 72)).foregroundStyle(Color.successoLife)
            Text("Allenamento salvato").font(.largeTitle.weight(.bold)).multilineTextAlignment(.center)
            Text("\(log.volumeTotaleKg.int ?? 0) kg · \(durata(log.durataSec.d))\((log.prCount.int ?? 0) > 0 ? " · \(log.prCount.int ?? 0) record" : "")")
                .font(.headline).foregroundStyle(Color.secondarioLife)
            VStack(spacing: 12) {
                PulsantePieno(testo: "Ora 10' di mobilità", colore: Disciplina.mobilita, icona: "figure.flexibility") {
                    let tipo = seduta?.mobilita.tipo.str ?? "loaded"
                    chiudi()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onApriMobilita?(tipo) }
                }
                Button("Fine") { chiudi() }.font(.headline).frame(maxWidth: .infinity).frame(height: 48)
            }
            .padding(.horizontal, 24)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.sfondoLife)
    }

    private func termina() {
        annullaRecupero()
        if let da = pausaDaMs { pausaTotaleMs += adessoMs() - da; pausaDaMs = nil }
        let attivi = secondiAttivi
        let inizio = Date(timeIntervalSince1970: inizioMs / 1000)
        let payload: J = [
            "sedutaId": seduta?.id ?? .null,
            "data": .str(Tempo.oggi()),
            "durataSec": .n(Int(attivi)),
            "titolo": .str(titolo),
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
        LiveAttivita.s.termina()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        // In Salute, come faceva Hevy (Bevel lo legge da lì)
        let nome = titolo
        let volume = Double(volumeTotale)
        let peso = tra("coach.checkinsVivi").list.first { !$0.pesoKg.isNull }?.pesoKg.num
        Task {
            if Salute.daChiedere { await Salute.chiediPermesso() }
            let ok = await Salute.salvaAllenamento(tipo: .traditionalStrengthTraining, inizio: inizio, fine: Date(), secondiAttivi: attivi, nome: "Life · \(nome)", pesoRiserva: peso, volumeKg: volume)
            if ok {
                avviso("Salvato anche in Salute")
            } else if Salute.comandoAttivo {
                // Senza HealthKit (Apple ID gratuito): ci pensa il Comando rapido «Life in Salute»
                await MainActor.run { Salute.viaComando(nome: "Life · \(nome)", inizio: inizio, secondiAttivi: attivi, pesoKg: peso) }
            }
        }
        riepilogo = salvato
    }

    // MARK: Dati

    private var serieTotali: Int { esercizi.reduce(0) { $0 + $1.serie.filter { $0.tipo != "risc" }.count } }
    private var serieFatte: Int { esercizi.reduce(0) { $0 + $1.serie.filter { $0.fatta && $0.tipo != "risc" }.count } }
    private var volumeTotale: Int {
        var tot = 0.0
        for ex in esercizi {
            for x in ex.serie where x.fatta && x.tipo != "risc" {
                tot += (Double(x.kg.replacingOccurrences(of: ",", with: ".")) ?? 0) * (Double(x.rip) ?? 0)
            }
        }
        return Int(tot.rounded())
    }

    private func etichetta(_ t: String, _ i: Int) -> String {
        switch t {
        case "risc": return "W"
        case "drop": return "D"
        case "cedimento": return "F"
        default: return "\(i + 1)"
        }
    }

    private func coloreTipo(_ t: String) -> Color {
        switch t {
        case "risc": return Color(hex: "#FFD60A")
        case "drop": return Color(hex: "#5E5CE6")
        case "cedimento": return Color(hex: "#FF453A")
        default: return Color.primary
        }
    }

    private func durata(_ secondi: Double) -> String {
        let s = Int(secondi)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    private func formatoKg(_ v: Double) -> String {
        String(format: "%.1f", v).replacingOccurrences(of: ".0", with: "").replacingOccurrences(of: ".", with: ",")
    }

    private func inizializza() {
        titolo = titoloIniziale
        // Ripresa: l'allenamento lasciato in pausa (o l'app chiusa a metà)
        if let b = BozzaStore.carica(), !b.esercizi.isEmpty, riprendi || (b.sedutaId != nil && b.sedutaId == seduta?.id.str) {
            esercizi = b.esercizi
            titolo = b.titolo
            inizioMs = b.inizioMs
            pausaTotaleMs = b.pausaTotaleMs ?? 0
            pausaDaMs = b.pausaDaMs
            if pausaDaMs != nil { alternaPausa() } // si riparte: la pausa finisce qui
            caricaRecord()
            return
        }
        let lista = seduta?.esercizi.list ?? []
        for e in minima ? Array(lista.prefix(2)) : lista {
            aggiungiEsercizio(
                nome: e.nome.t,
                idMedia: e.idMedia.str,
                serieTarget: minima ? min(3, e.serieTarget.int ?? 3) : (e.serieTarget.int ?? 3),
                ripTarget: e.ripTarget.str ?? "10",
                recuperoSec: e.recuperoSec.int ?? 90,
                note: e.note.t
            )
        }
        salvaBozza()
    }

    private func caricaRecord() {
        for e in esercizi where record[e.nome] == nil {
            record[e.nome] = tra("coach.recordEsercizio", .str(e.nome))
        }
        // le animazioni degli esercizi scritti a mano: si cerca il più simile nel catalogo
        let senza = esercizi.enumerated().filter { $0.element.idMedia == nil }.map { ($0.offset, $0.element.nome) }
        guard !senza.isEmpty else { return }
        Task.detached(priority: .userInitiated) {
            let trovati = senza.map { ($0.0, IndiceEsercizi.s.id(perNome: $0.1)) }
            await MainActor.run {
                for (i, id) in trovati where esercizi.indices.contains(i) { esercizi[i].idMedia = id }
                salvaBozza()
            }
        }
    }

    private func aggiungiEsercizio(nome: String, idMedia: String?, serieTarget: Int, ripTarget: String, recuperoSec: Int, note: String) {
        let prec = tra("coach.precedenteEsercizio", .str(nome)).serie.list
        let ripBase = ripTarget.components(separatedBy: CharacterSet.decimalDigits.inverted).first { !$0.isEmpty } ?? "10"
        let serie: [SerieAttiva] = (0..<max(1, serieTarget)).map { i in
            let p: J? = i < prec.count ? prec[i] : nil
            let kg = p?.kg.num.map { $0 > 0 ? formatoKg($0) : "" } ?? ""
            let rip = p?.rip.int.map { $0 > 0 ? "\($0)" : ripBase } ?? ripBase
            return SerieAttiva(kg: kg, rip: rip, prec: p.map { "\(kg.isEmpty ? "0" : kg) × \($0.rip.int ?? 0)" } ?? "")
        }
        esercizi.append(EsercizioAttivo(nome: nome, recuperoSec: recuperoSec, note: note, serie: serie, idMedia: idMedia))
        caricaRecord()
        salvaBozza()
        aggiornaLive()
    }

    private func salvaBozza() {
        BozzaStore.salva(BozzaPalestra(sedutaId: seduta?.id.str, titolo: titolo, minima: minima, inizioMs: inizioMs, esercizi: esercizi, pausaTotaleMs: pausaTotaleMs, pausaDaMs: pausaDaMs, mobilita: seduta?.mobilita.tipo.str))
    }

    /// La Live Activity: l'esercizio di adesso e la prossima serie.
    private func aggiornaLive() {
        let attuale = esercizi.first { $0.serie.contains { !$0.fatta } } ?? esercizi.last
        var dettaglio = "Allenamento"
        if let ex = attuale, let i = ex.serie.firstIndex(where: { !$0.fatta }) {
            let s = ex.serie[i]
            dettaglio = "Serie \(i + 1) di \(ex.serie.count)\(s.kg.isEmpty ? "" : " · \(s.kg) kg") × \(s.rip.isEmpty ? "?" : s.rip)"
        } else if attuale != nil {
            dettaglio = "Esercizio finito"
        }
        let inizioNetto = Date(timeIntervalSince1970: (inizioMs + pausaTotaleMs) / 1000)
        let stato = AttivitaAllenamento.ContentState(
            titolo: attuale?.nome ?? titolo,
            dettaglio: dettaglio,
            inizio: inizioNetto,
            fermoSu: pausaDaMs != nil ? secondiAttivi : nil,
            recuperoFine: recuperoFine,
            fatte: serieFatte,
            totali: serieTotali
        )
        LiveAttivita.s.avvia(nome: titolo, tipo: "palestra", stato: stato)
    }

    private static func dischiPerLato(totaleKg: Double, barra: Double = 20) -> String? {
        var resto = (totaleKg - barra) / 2.0
        guard resto >= 1.25 else { return nil }
        let tagli: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25]
        var parti: [String] = []
        for t in tagli {
            let n = Int((resto + 0.001) / t)
            if n > 0 {
                resto -= Double(n) * t
                let s = t.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(t))" : String(format: "%.2g", t).replacingOccurrences(of: ".", with: ",")
                parti.append(n > 1 ? "\(n)×\(s)" : s)
            }
        }
        return parti.isEmpty ? nil : parti.joined(separator: " + ") + " kg"
    }
}

/// Il vecchio selettore: ora è l'elenco completo con le animazioni.
struct SelettoreEsercizio: View {
    let onScegli: (String, Int) -> Void
    var body: some View {
        ElencoEsercizi { v in onScegli(v.nome, v.gruppo == "Gambe" || v.gruppo == "Schiena" ? 120 : 90) }
    }
}

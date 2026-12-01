import HealthKit
import SwiftUI
import UserNotifications

// Il player della palestra, come Hevy / openGym: carichi della volta scorsa già scritti, tipi di serie
// (tocchi il numero: W riscaldamento, D drop, F cedimento), recupero che parte da solo, record in
// diretta, animazione di ogni esercizio, pausa e ripresa, Live Activity coi pulsanti, Salute alla fine.
//
// Fluidità: il modello è SessionePalestra (serie ed esercizi osservati uno per uno). Ogni riga e ogni
// scheda sono viste a sé: scrivere un peso ridisegna solo quella riga; il tempo che scorre solo il suo
// riquadro (TimelineView).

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

struct PlayerPalestra: View {
    let seduta: J?
    let titoloIniziale: String
    let minima: Bool
    var riprendi: Bool = false
    var onApriMobilita: ((String) -> Void)? = nil

    @Environment(\.dismiss) private var chiudi
    @State private var sessione: SessionePalestra?
    @State private var mostraCatalogo = false
    @State private var animazione: VoceEsercizio?
    @State private var riepilogo: J?
    @State private var chiedoUscita = false

    private let accento = Disciplina.palestra

    var body: some View {
        NavigationStack {
            Group {
                if let r = riepilogo {
                    vistaFine(r)
                } else if let s = sessione {
                    contenuto(s)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.sfondoLife)
                }
            }
            .navigationTitle(sessione.map { minima ? "\($0.titolo) · minima" : $0.titolo } ?? titoloIniziale)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if riepilogo == nil, let s = sessione {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { chiedoUscita = true } label: { Image(systemName: "chevron.down") }
                            .accessibilityLabel("Esci")
                    }
                    ToolbarItem(placement: .principal) { PulsantePausa(sessione: s) }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fine") { termina(s) }.fontWeight(.semibold)
                    }
                }
            }
            .confirmationDialog("Esci dall'allenamento", isPresented: $chiedoUscita, titleVisibility: .visible) {
                Button("Metti in pausa ed esci") {
                    if let s = sessione {
                        if s.pausaDaMs == nil { s.alternaPausa() }
                        BozzaStore.salva(s.bozza)
                    }
                    chiudi()
                }
                Button("Scarta l'allenamento", role: .destructive) {
                    sessione?.annullaRecupero()
                    BozzaStore.salva(nil)
                    SessionePalestra.attiva = nil
                    LiveAttivita.s.termina()
                    chiudi()
                }
                Button("Continua", role: .cancel) {}
            } message: {
                Text("In pausa lo ritrovi in Training, pronto da riprendere.")
            }
            .sheet(isPresented: $mostraCatalogo) {
                ElencoEsercizi { v in
                    sessione?.aggiungi(nome: v.nome, idMedia: v.id, serie: 3, rip: "10", recupero: v.gruppo == "Gambe" || v.gruppo == "Schiena" ? 120 : 90, note: "")
                }
            }
            .sheet(item: $animazione) { v in SchedaEsercizio(voce: v) }
            .onAppear(perform: prepara)
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        }
        .interactiveDismissDisabled()
    }

    private func contenuto(_ s: SessionePalestra) -> some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                LazyVStack(spacing: 14) {
                    Intestazione(sessione: s)
                    ForEach(s.esercizi) { e in
                        SchedaEsercizioPlayer(esercizio: e, sessione: s) { v in animazione = v }
                    }
                    PulsantePieno(testo: "Aggiungi esercizio", colore: accento, icona: "plus") { mostraCatalogo = true }
                        .padding(.horizontal, 16)
                    Color.clear.frame(height: 110)
                }
                .padding(.top, 8)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.sfondoLife)
            BarraRecupero(sessione: s)
        }
    }

    private func prepara() {
        guard sessione == nil else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        let s: SessionePalestra
        if let b = BozzaStore.carica(), !b.esercizi.isEmpty, riprendi || (b.sedutaId != nil && b.sedutaId == seduta?.id.str) {
            s = SessionePalestra(bozza: b)
            if s.pausaDaMs != nil { s.alternaPausa() } // si riparte: la pausa finisce qui
        } else {
            s = SessionePalestra(seduta: seduta, titolo: titoloIniziale, minima: minima)
        }
        SessionePalestra.attiva = s
        sessione = s
        s.aggiornaLive()
        if Salute.daChiedere { Task { await Salute.chiediPermesso() } }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // MARK: Fine

    private func vistaFine(_ log: J) -> some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "checkmark.seal.fill").font(.system(size: 72)).foregroundStyle(accento)
            Text("Allenamento salvato").font(.largeTitle.weight(.bold)).multilineTextAlignment(.center)
            Text("\(log.volumeTotaleKg.int ?? 0) kg · \(Self.durata(log.durataSec.d))\((log.prCount.int ?? 0) > 0 ? " · \(log.prCount.int ?? 0) record" : "")")
                .font(.headline).foregroundStyle(Color.secondarioLife)
            VStack(spacing: 12) {
                PulsantePieno(testo: "Ora 10' di mobilità", colore: accento, icona: "figure.flexibility") {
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

    private func termina(_ s: SessionePalestra) {
        s.annullaRecupero()
        if s.pausaDaMs != nil { s.alternaPausa() }
        let attivi = s.secondiAttivi
        let inizio = Date(timeIntervalSince1970: s.inizioMs / 1000)
        let payload: J = [
            "sedutaId": .opz(s.sedutaId),
            "data": .str(Tempo.oggi()),
            "durataSec": .n(Int(attivi)),
            "titolo": .str(s.titolo),
            "minima": .bool(s.minima),
            "esercizi": .arr(s.esercizi.map { e in
                [
                    "nome": .str(e.nome),
                    "note": .str(e.note),
                    "serie": .arr(e.serie.map { x in
                        ["tipo": .str(x.tipo), "kg": .num(x.kgNumero), "rip": .n(x.ripNumero), "fatta": .bool(x.fatta)]
                    }),
                ]
            }),
        ]
        let salvato = tra("coach.salvaPalestraLog", payload)
        Notifiche.s.riprogramma()
        BozzaStore.salva(nil)
        SessionePalestra.attiva = nil
        LiveAttivita.s.termina()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        // In Salute, come Hevy (Bevel lo legge da lì)
        let nome = s.titolo
        let volume = Double(s.volume)
        let peso = tra("coach.checkinsVivi").list.first { !$0.pesoKg.isNull }?.pesoKg.num
        Task {
            if Salute.daChiedere { await Salute.chiediPermesso() }
            let ok = await Salute.salvaAllenamento(tipo: .traditionalStrengthTraining, inizio: inizio, fine: Date(), secondiAttivi: attivi, nome: "Life · \(nome)", pesoRiserva: peso, volumeKg: volume)
            if ok {
                avviso("Salvato anche in Salute")
            } else if Salute.comandoAttivo {
                await MainActor.run { Salute.viaComando(nome: "Life · \(nome)", inizio: inizio, secondiAttivi: attivi, pesoKg: peso) }
            }
        }
        riepilogo = salvato
    }

    static func durata(_ secondi: Double) -> String {
        let s = Int(secondi)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - I pezzi del player (ognuno osserva solo quello che mostra)

private struct PulsantePausa: View {
    let sessione: SessionePalestra
    var body: some View {
        Button { tocco(); sessione.alternaPausa() } label: {
            Label(sessione.pausaDaMs == nil ? "Pausa" : "Riprendi", systemImage: sessione.pausaDaMs == nil ? "pause.fill" : "play.fill")
                .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .tint(sessione.pausaDaMs == nil ? .secondary : Disciplina.palestra)
    }
}

private struct Intestazione: View {
    let sessione: SessionePalestra
    var body: some View {
        HStack(spacing: 10) {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                cella("Durata", PlayerPalestra.durata(sessione.secondiAttivi), colore: sessione.pausaDaMs == nil ? .primary : .secondarioLife)
            }
            cella("Serie", "\(sessione.serieFatte)/\(sessione.serieTotali)")
            cella("Volume", "\(sessione.volume) kg")
        }
        .padding(.horizontal, 16)
    }

    private func cella(_ eti: String, _ val: String, colore: Color = .primary) -> some View {
        VStack(spacing: 2) {
            Text(eti).font(.caption2).foregroundStyle(Color.secondarioLife)
            Text(val).font(.headline).monospacedDigit().foregroundStyle(colore)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct SchedaEsercizioPlayer: View {
    let esercizio: EsercizioM
    let sessione: SessionePalestra
    let apriAnimazione: (VoceEsercizio) -> Void

    var body: some View {
        let e = esercizio
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    if let id = e.idMedia, let v = IndiceEsercizi.s.voce(id) { apriAnimazione(v) }
                } label: {
                    AnteprimaEsercizio(id: e.idMedia, lato: 52)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Vedi come si fa")
                VStack(alignment: .leading, spacing: 3) {
                    Text(e.nome).font(.headline).foregroundStyle(Disciplina.palestra).lineLimit(2)
                    HStack(spacing: 10) {
                        Label("\(e.recuperoSec)s", systemImage: "timer").font(.caption).foregroundStyle(Color.secondarioLife)
                        if e.recordKg > 0 {
                            Label("\(SessionePalestra.formatoKg(e.recordKg)) kg", systemImage: "trophy.fill").font(.caption).foregroundStyle(Color.secondarioLife)
                        }
                    }
                }
                Spacer(minLength: 4)
                Menu {
                    Menu("Recupero") {
                        ForEach([45, 60, 90, 120, 150, 180, 240], id: \.self) { s in
                            Button("\(s) secondi") { e.recuperoSec = s; sessione.salva() }
                        }
                    }
                    Button { if !sessione.riscaldamento(per: e) { avviso("Scrivi prima un peso di lavoro di almeno 25 kg") } } label: {
                        Label("Serie di riscaldamento", systemImage: "flame")
                    }
                    if e.idMedia != nil {
                        Button { if let id = e.idMedia, let v = IndiceEsercizi.s.voce(id) { apriAnimazione(v) } } label: { Label("Come si fa", systemImage: "play.rectangle") }
                    }
                    if e.serie.count > 1 {
                        Button("Togli l'ultima serie", role: .destructive) { sessione.togliUltimaSerie(di: e) }
                    }
                    Divider()
                    Button("Togli l'esercizio", role: .destructive) { sessione.togli(e) }
                } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 36, height: 36)
                        .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                }
            }

            if !e.note.isEmpty { Text(e.note).font(.caption).foregroundStyle(Color.secondarioLife) }

            HStack(spacing: 8) {
                Text("SERIE").frame(width: 36)
                Text("PRIMA").frame(maxWidth: .infinity, alignment: .leading)
                Text("KG").frame(width: 66)
                Text("RIP").frame(width: 54)
                Image(systemName: "checkmark").frame(width: 38)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Color.terziarioLife)

            ForEach(Array(e.serie.enumerated()), id: \.element.id) { i, s in
                RigaSeriePlayer(serie: s, indice: i, esercizio: e, sessione: sessione)
            }

            Button {
                tocco()
                sessione.aggiungiSerie(a: e)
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
}

private struct RigaSeriePlayer: View {
    @Bindable var serie: SerieM
    let indice: Int
    let esercizio: EsercizioM
    let sessione: SessionePalestra

    var body: some View {
        let fatta = serie.fatta
        HStack(spacing: 8) {
            // Tocchi il numero: normale → W (riscaldamento) → D (drop) → F (cedimento)
            Button {
                tocco()
                sessione.cambiaTipo(serie)
            } label: {
                Text(etichetta)
                    .font(.subheadline.weight(.bold)).monospacedDigit()
                    .frame(width: 36, height: 34)
                    .foregroundStyle(serie.tipo == "normale" ? Color.primary : Color.secondarioLife)
                    .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)

            Text(serie.prec.isEmpty ? "—" : serie.prec)
                .font(.caption).monospacedDigit().foregroundStyle(Color.secondarioLife)
                .frame(maxWidth: .infinity, alignment: .leading).lineLimit(1)

            TextField("0", text: $serie.kg)
                .keyboardType(.decimalPad).multilineTextAlignment(.center)
                .font(.subheadline.weight(.semibold)).monospacedDigit()
                .frame(width: 66, height: 34)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .onChange(of: serie.kg) { _, _ in sessione.salva() }

            TextField("0", text: $serie.rip)
                .keyboardType(.numberPad).multilineTextAlignment(.center)
                .font(.subheadline.weight(.semibold)).monospacedDigit()
                .frame(width: 54, height: 34)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .onChange(of: serie.rip) { _, _ in sessione.salva() }

            Button {
                tocco()
                sessione.spunta(serie, di: esercizio)
            } label: {
                Image(systemName: serie.pr ? "trophy.fill" : "checkmark")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(fatta ? .white : Color.secondarioLife)
                    .frame(width: 38, height: 34)
                    .background(fatta ? Disciplina.palestra : Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 2)
        .background(fatta ? Disciplina.palestra.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var etichetta: String {
        switch serie.tipo {
        case "risc": return "W"
        case "drop": return "D"
        case "cedimento": return "F"
        default: return "\(indice + 1)"
        }
    }
}

private struct BarraRecupero: View {
    let sessione: SessionePalestra
    var body: some View {
        if let fine = sessione.recuperoFine {
            TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                let resto = max(0, fine.timeIntervalSince(ctx.date))
                HStack(spacing: 12) {
                    ZStack {
                        Circle().stroke(Disciplina.palestra.opacity(0.2), lineWidth: 5)
                        Circle().trim(from: 0, to: CGFloat(resto / Double(max(1, sessione.recuperoTotale))))
                            .stroke(Disciplina.palestra, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                    }
                    .frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Recupero").font(.caption2.weight(.semibold)).foregroundStyle(Color.secondarioLife)
                        Text(PlayerPalestra.durata(resto)).font(.title2.weight(.bold)).monospacedDigit()
                    }
                    Spacer()
                    Button("−15") { sessione.spostaRecupero(-15) }.buttonStyle(.bordered)
                    Button("+15") { sessione.spostaRecupero(15) }.buttonStyle(.bordered)
                    Button("Salta") { sessione.annullaRecupero(); sessione.aggiornaLive() }.buttonStyle(.borderedProminent).tint(Disciplina.palestra)
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// Il vecchio selettore: ora è l'elenco completo con le animazioni.
struct SelettoreEsercizio: View {
    let onScegli: (String, Int) -> Void
    var body: some View {
        ElencoEsercizi { v in onScegli(v.nome, v.gruppo == "Gambe" || v.gruppo == "Schiena" ? 120 : 90) }
    }
}

import SwiftUI

// La settimana del coach (la schermata di partenza di Training) e la scheda di una seduta, come nel
// brief: in alto blocco, km, sedute, giorni alla gara; sotto 7 righe lun→dom col colore della
// categoria, lo stato e gli impegni del calendario che toccano l'allenamento. Il motore è regole.js.

func coloreCategoria(_ c: J) -> Color { Color(hex: c.colore.str ?? "#8E8E93") }

/// Dal calendario si apre la scheda della seduta; quello che parte (player, modifica, .FIT) lo fa il Training.
final class RichiestaTraining: ObservableObject {
    static let s = RichiestaTraining()
    enum Azione: Equatable { case avvia(String, Bool), modifica(String), fit(String) }
    @Published var azione: Azione?

    @MainActor
    func chiedi(_ a: Azione) {
        // Inizia, Modifica, .FIT: servono le pagine complete di Training in Life
        Instradatore.s.apriAllenamentoLife()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { self.azione = a }
    }
}

/// La scheda di una seduta aperta da fuori dal Training (calendario, ricerca).
struct SchedaSedutaDaFuori: View {
    let id: String
    @Environment(\.dismiss) private var chiudi
    var body: some View {
        SchedaSedutaCoach(id: id,
                          avvia: { s, m in chiudi(); RichiestaTraining.s.chiedi(.avvia(s.id.t, m)) },
                          avviaPalestra: { s, m in chiudi(); RichiestaTraining.s.chiedi(.avvia(s.id.t, m)) },
                          modifica: { s in chiudi(); RichiestaTraining.s.chiedi(.modifica(s.id.t)) },
                          esportaFIT: { s in chiudi(); RichiestaTraining.s.chiedi(.fit(s.id.t)) })
    }
}


private func kmTesto(_ v: Double) -> String { String(format: "%.1f km", v).replacingOccurrences(of: ".", with: ",") }
private func minTesto(_ m: Double) -> String {
    let n = Int(m.rounded())
    return n >= 60 ? "\(n / 60) h\(n % 60 > 0 ? " \(n % 60)'" : "")" : "\(n)'"
}
private func kmhTesto(_ v: Double) -> String { String(format: "%.1f km/h", v).replacingOccurrences(of: ".", with: ",") }

/// Lo stato in parole e il suo colore.
private func statoVista(_ s: J) -> (testo: String, colore: Color) {
    switch s.statoLeggibile.t {
    case "fatta": return ("fatta", Color(hex: s.conformita.colore.str ?? "#30D158"))
    case "minima": return ("minima", Color(hex: "#FFD60A"))
    case "saltata": return ("saltata", Color(hex: "#FF453A"))
    default: return ("da fare", Color.secondarioLife)
    }
}

/// Gli impegni che toccano l'allenamento: conferenze, esami, Ed. Fis., viaggi, eventi dopo le 17,
/// giornate intere. Le lezioni no; il calendario Fitness no (è l'allenamento stesso).
func eventiRilevanti(_ giorno: String) -> [J] {
    let (da, a) = Tempo.intervallo(giorno)
    let fitness = Set(Azioni.calendariPropri.filter { $0.name.t.lowercased() == "fitness" }.map(\.id.t))
    let chiave = ["conferen", "esam", "ed. fis", "ed.fis", "educazione fisica", "viagg", "trasfert", "volo", "treno", "partenz", "gara", "visita", "accertament", "prova"]
    var visti = Set<String>()
    var out: [J] = []
    for e in Azioni.eventi(da: da, a: a) {
        if fitness.contains(e.subscription_id.t) || !e.seduta_id.isNull { continue }
        let titolo = e.summary.str ?? ""
        let t = "\(titolo) \(e.description.str ?? "")".lowercased()
        let ora = Tempo.oraRoma(e.start_at.str) ?? ""
        let fine = Tempo.oraRoma(e.end_at.str) ?? ""
        let rilevante = chiave.contains { t.contains($0) }
            || (!t.contains("lezion") && (e.all_day.vero || ora >= "17:00" || fine > "17:00"))
        if !rilevante { continue }
        // le ore consecutive della stessa cosa (Ed. Fis. su 3 ore) una volta sola
        if visti.contains(titolo) { continue }
        visti.insert(titolo)
        out.append(e)
    }
    return out
}

// MARK: - La settimana

struct VistaSettimanaCoach: View {
    @Binding var offset: Int
    let apri: (J) -> Void
    let foglio: (String) -> Void
    @ObservedObject private var logica = Logica.s

    var body: some View {
        let _ = logica.versione
        let w = tra("regole.settimana", .str(Tempo.oggi()), .n(offset))
        VStack(alignment: .leading, spacing: 14) {
            navigazione(w)
            intestazione(w)
            VStack(spacing: 0) {
                ForEach(Array(w.giorni.list.enumerated()), id: \.offset) { i, g in
                    if i > 0 { Divider().padding(.leading, 58) }
                    rigaGiorno(g)
                }
            }
            .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private func navigazione(_ w: J) -> some View {
        HStack {
            Button { offset -= 1 } label: { Image(systemName: "chevron.left").frame(width: 36, height: 36) }
            Spacer()
            VStack(spacing: 1) {
                Text(offset == 0 ? "Questa settimana" : offset == 1 ? "Prossima settimana" : offset == -1 ? "Settimana scorsa" : "Settimana").font(.headline)
                Text("\(giorno(w.dal.t)) – \(giorno(w.al.t))").font(.caption).foregroundStyle(Color.secondarioLife)
            }
            .onTapGesture { offset = 0 }
            Spacer()
            Button { offset += 1 } label: { Image(systemName: "chevron.right").frame(width: 36, height: 36) }
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
    }

    private func intestazione(_ w: J) -> some View {
        Carta {
            HStack(alignment: .firstTextBaseline) {
                Text(w.blocco.t == "—" ? "Fuori blocco" : w.blocco.t).font(.title2.weight(.bold))
                Spacer()
                Text("gara tra \(w.giorniGara.int ?? 0) giorni").font(.subheadline.weight(.semibold)).foregroundStyle(Color(hex: "#FF453A"))
            }
            HStack(spacing: 0) {
                cifra("\(w.fatte.int ?? 0)/\(w.previste.int ?? 0)", "sedute")
                cifra("\(String(format: "%.1f", w.kmFatti.d).replacingOccurrences(of: ".", with: ","))/\(String(format: "%.1f", w.kmPrevisti.d).replacingOccurrences(of: ".", with: ","))", "km")
            }
            if let n = w.nota_coach.str, !n.isEmpty {
                Label(n, systemImage: "quote.bubble.fill").font(.subheadline).foregroundStyle(Color.primary)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(hex: "#0A84FF").opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func cifra(_ v: String, _ e: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(v).font(.title3.weight(.bold)).monospacedDigit()
            Text(e).font(.caption).foregroundStyle(Color.secondarioLife)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// La riga di oggi del coach interno, gli avvisi e le proposte (con un tocco).
    @ViewBuilder
    private func oggi() -> some View {
        let r = tra("regole.regoleOggi", .str(Tempo.oggi()))
        VStack(alignment: .leading, spacing: 8) {
            Label(r.riga.t, systemImage: "bolt.fill").font(.subheadline.weight(.semibold))
            ForEach(Array(r.avvisi.list.enumerated()), id: \.offset) { _, a in
                Label(a.t, systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(Color(hex: "#FF9500"))
            }
            ForEach(Array(r.proposte.list.enumerated()), id: \.offset) { _, p in
                Button {
                    tocco()
                    if p.tipo.t == "scambia" { tra("regole.scambiaSedute", p.a, p.b) } else { tra("regole.inCyclette", p.a) }
                    avviso("Fatto.")
                    Notifiche.s.riprogramma()
                } label: {
                    Text(p.testo.t).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).frame(height: 40)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: "#FF9500"))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func rigaGiorno(_ g: J) -> some View {
        let sedute = g.sedute.list
        let eventi = eventiRilevanti(g.data.t)
        let ogg = g.oggi.vero
        return HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 1) {
                Text(Tempo.settimanaBreve[Tempo.giornoSettimana(g.data.t)].uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(ogg ? Color(hex: "#FF453A") : Color.secondarioLife)
                Text("\(Tempo.parti(g.data.t).2)").font(.title3.weight(ogg ? .bold : .regular)).monospacedDigit().foregroundStyle(ogg ? Color(hex: "#FF453A") : Color.primary)
            }
            .frame(width: 36)
            VStack(alignment: .leading, spacing: 6) {
                if sedute.isEmpty {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 2).fill(Color(hex: "#8E8E93").opacity(0.5)).frame(width: 4, height: 22)
                        Text("Riposo").font(.subheadline).foregroundStyle(Color.secondarioLife)
                    }
                    .padding(.vertical, 4)
                }
                ForEach(sedute, id: \.id) { s in
                    Button { apri(s) } label: { cartaSeduta(s) }.buttonStyle(.plain)
                }
                ForEach(Array(eventi.enumerated()), id: \.offset) { _, e in
                    HStack(spacing: 5) {
                        Image(systemName: "calendar").font(.system(size: 10))
                        Text("\(e.all_day.vero ? "" : "\(Tempo.oraRoma(e.start_at.str) ?? "") ")\(e.summary.str ?? "")").lineLimit(1)
                    }
                    .font(.caption2)
                    .foregroundStyle(Color.secondarioLife)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func cartaSeduta(_ s: J) -> some View {
        let col = coloreCategoria(s.categoria)
        let st = statoVista(s)
        return HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(col).frame(width: 4).padding(.vertical, 6).padding(.leading, 5)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(s.titolo.t).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(st.testo).font(.caption.weight(.semibold)).foregroundStyle(st.colore)
                }
                HStack(spacing: 6) {
                    Text(s.categoria.nome.t).foregroundStyle(col)
                    if s.minuti.d > 0 { Text(minTesto(s.minuti.d)) }
                    if s.km.d > 0 { Text(kmTesto(s.km.d)) }
                    if s.tipo.t != "palestra" {
                        Image(systemName: s.tapis.vero ? "figure.run.treadmill" : "sun.max.fill")
                    }
                    Spacer(minLength: 0)
                    if s.tipo.t != "palestra" && s.statoLeggibile.t == "da fare" { iconaGarmin(s) }
                    if !s.nota_coach.isNull { Image(systemName: "quote.bubble.fill").foregroundStyle(Color(hex: "#0A84FF")) }
                }
                .font(.caption)
                .foregroundStyle(Color.secondarioLife)
            }
            .padding(10)
        }
        .background(col.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var legenda: some View {
        let cat = tra("regole.CATEGORIE")
        let chiavi = ["qualita", "gara_passo", "facile", "lunga", "gambe", "test", "riposo", "gara"]
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), alignment: .leading, spacing: 6) {
            ForEach(chiavi, id: \.self) { k in
                HStack(spacing: 4) {
                    Circle().fill(coloreCategoria(cat[k])).frame(width: 7, height: 7)
                    Text(cat[k].nome.t).font(.caption2).foregroundStyle(Color.secondarioLife)
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private func giorno(_ iso: String) -> String { "\(Tempo.settimanaBreve[Tempo.giornoSettimana(iso)]) \(Tempo.parti(iso).2)" }
}

/// Lo stato dell'invio all'orologio, piccolo: inviato, in coda, errore.
@ViewBuilder
func iconaGarmin(_ s: J) -> some View {
    switch s.garminStato.str {
    case "inviato" where !s.garminDaInviare.vero:
        Image(systemName: "applewatch.radiowaves.left.and.right").foregroundStyle(Color(hex: "#30D158"))
    case "in coda" where !s.garminDaInviare.vero:
        Image(systemName: "applewatch").foregroundStyle(Color(hex: "#FF9F0A"))
    case "errore":
        Image(systemName: "applewatch.slash").foregroundStyle(Color(hex: "#FF453A"))
    default:
        Image(systemName: "applewatch").foregroundStyle(Color.terziarioLife)
    }
}

// MARK: - La scheda di una seduta

struct SchedaSedutaCoach: View {
    let id: String
    let avvia: (J, Bool) -> Void
    var avviaPalestra: ((J, Bool) -> Void)? = nil
    let modifica: (J) -> Void
    let esportaFIT: (J) -> Void
    @Environment(\.dismiss) private var chiudi
    @ObservedObject private var logica = Logica.s
    @State private var superficie: String?
    @State private var invio = false
    @State private var esitoInvio: (ok: Bool, testo: String)?
    @State private var feedback = false

    var body: some View {
        let _ = logica.versione
        let s = tra("regole.seduta", .str(id), .str(Tempo.oggi()))
        NavigationStack {
            Group {
                if s.isNull {
                    Text("La seduta non c'è più.").foregroundStyle(Color.secondarioLife).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    contenuto(s)
                }
            }
            .navigationTitle(s.categoria.nome.str ?? "Seduta")
            .navigationBarTitleDisplayMode(.inline)
            .buttonBorderShape(.capsule)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fine") { chiudi() } }
                if !s.isNull {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            if s.tipo.t != "palestra" {
                                Button { modifica(s) } label: { Label("Modifica", systemImage: "slider.horizontal.3") }
                                Button { esportaFIT(s) } label: { Label("Esporta il file .FIT", systemImage: "square.and.arrow.up") }
                                Button { invia(s) } label: { Label("Invia di nuovo al Garmin", systemImage: "applewatch.radiowaves.left.and.right") }
                            }
                            Button {
                                let n = tra("coach.spostaPiano", s.data, .n(1)).int ?? 0
                                avviso("Piano spostato di un giorno (\(n) sedute)")
                                chiudi()
                            } label: { Label("Sposta il piano di un giorno", systemImage: "arrow.right.circle") }
                            Button { tra("coach.segnaSeduta", s.id, "fatto"); feedback = true } label: { Label("Segna come fatta", systemImage: "checkmark.circle") }
                            Button(role: .destructive) { tra("coach.eliminaSeduta", s.id); chiudi() } label: { Label("Elimina dal piano", systemImage: "trash") }
                        } label: { Image(systemName: "ellipsis.circle") }
                    }
                }
            }
            .sheet(isPresented: $feedback) { FoglioFeedback(id: id, titolo: s.titolo.t) }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder
    private func contenuto(_ s: J) -> some View {
        let col = coloreCategoria(s.categoria)
        let modoAttuale = superficie ?? (s.tapis.vero ? "tapis" : s.pista.vero ? "pista" : "fuori")
        let suTapis = modoAttuale == "tapis"
        let suPista = modoAttuale == "pista"
        let corsa = s.tipo.t != "palestra"
        let daFare = s.statoLeggibile.t == "da fare"
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Titolo, quando, quanto
                let haPal = !s.esercizi.list.isEmpty
                let mista = corsa && haPal
                VStack(alignment: .leading, spacing: 6) {
                    if mista {
                        HStack(spacing: 6) {
                            Label("CORSA", systemImage: "figure.run")
                                .font(.caption2.weight(.bold)).foregroundStyle(Color(hex: "#0A84FF"))
                                .padding(.horizontal, 8).frame(height: 22)
                                .background(Color(hex: "#0A84FF").opacity(0.15), in: Capsule())
                            Label("PALESTRA · \(s.esercizi.list.count) ES.", systemImage: "dumbbell.fill")
                                .font(.caption2.weight(.bold)).foregroundStyle(Color(hex: "#BF5AF2"))
                                .padding(.horizontal, 8).frame(height: 22)
                                .background(Color(hex: "#BF5AF2").opacity(0.15), in: Capsule())
                        }
                    }
                    Text(s.titolo.t).font(.largeTitle.weight(.bold)).lineLimit(3).minimumScaleFactor(0.7)
                    Text([giornoLungo(s.data.t), s.ora.str, s.minuti.d > 0 ? minTesto(s.minuti.d) : nil, s.km.d > 0 ? kmTesto(s.km.d) : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(Color.secondarioLife)
                    let st = statoVista(s)
                    HStack(spacing: 8) {
                        Text(st.testo.uppercased()).font(.caption.weight(.bold)).foregroundStyle(st.colore)
                        if let m = s.motivoSalto.str { Text("· \(m)").font(.caption).foregroundStyle(Color.secondarioLife) }
                        if corsa { iconaGarmin(s).font(.caption) }
                    }
                }
                // Fatta: prima di tutto com'è andata, contro quello che chiedeva il coach
                if corsa && !daFare && s.statoLeggibile.t != "saltata" {
                    ResocontoCorsaVista(r: tra("resoconto.resocontoSeduta", s.id))
                }
                // Il perché, in una frase
                if let p = (s.perche.str ?? s.sottotitolo.str), !p.isEmpty {
                    Text(p).font(.body).foregroundStyle(Color.primary)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(col.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if let n = s.nota_coach.str {
                    Label(n, systemImage: "quote.bubble.fill").font(.subheadline)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(hex: "#0A84FF").opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if !s.profilo.isNull { ProfileChartView(profilo: s.profilo, altezza: 54) }

                // Tapis / Fuori / Pista 400m: cambia tipo su Garmin (indoor vs outdoor + giri pista 400m)
                if corsa && !s.passiEspansi.list.isEmpty {
                    Picker("Dove", selection: Binding(get: { modoAttuale }, set: { v in
                        guard v != modoAttuale else { return }
                        superficie = v
                        let eTapis = v == "tapis"
                        let ePista = v == "pista"
                        tra("coach.aggiornaSeduta", s.id, [
                            "tapis": .bool(eTapis),
                            "pista": .bool(ePista),
                            "lapMetri": ePista ? .n(400) : .null,
                            "garminDaInviare": .bool(true),
                        ])
                        GarminBridge.inviaSubito(s.id.t)
                    })) {
                        Label("Tapis", systemImage: "figure.run.treadmill").tag("tapis")
                        Label("Fuori", systemImage: "sun.max.fill").tag("fuori")
                        Label("Pista", systemImage: "oval").tag("pista")
                    }
                    .pickerStyle(.segmented)
                    passi(s, tapis: suTapis, pista: suPista)
                    if !suTapis {
                        let splits = tra("coach.splitPista", s).list
                        if !splits.isEmpty { bloccoGiriPista(splits) }
                    }
                }
                if !s.esercizi.list.isEmpty { esercizi(s) }
                if let note = s.note.str, !note.isEmpty { blocco("Note") { Text(note).font(.subheadline) } }
                if !s.versioneMinima.isNull {
                    blocco("Versione minima") {
                        Text(s.versioneMinima.descrizione.str ?? s.versioneMinima.titolo.t).font(.subheadline)
                    }
                }
                if !s.mobilita.isNull {
                    blocco("Mobilità attaccata") {
                        Text("\(s.mobilita.titolo.str ?? "Mobilità") · \(s.mobilita.minuti.int ?? 10)'").font(.subheadline)
                    }
                }
                if !s.feedback.isNull {
                    blocco("Com'è andata") {
                        Text("Sforzo \(s.feedback.sforzo.int.map(String.init) ?? "—")/10 · dolore spalla \(s.feedback.doloreSpalla.int ?? 0), gambe \(s.feedback.doloreGambe.int ?? 0)\(s.feedback.nota.t.isEmpty ? "" : " · \(s.feedback.nota.t)")").font(.subheadline)
                    }
                } else if !daFare && s.statoLeggibile.t != "saltata" {
                    Button { feedback = true } label: { Label("Com'è andata? Sforzo e dolore", systemImage: "heart.text.square").frame(maxWidth: .infinity).frame(height: 44) }
                        .buttonStyle(.bordered)
                }

                // I pulsanti grandi
                if daFare || s.statoLeggibile.t == "saltata" {
                    VStack(spacing: 10) {
                        if mista {
                            HStack(spacing: 10) {
                                PulsantePieno(testo: "Avvia Corsa", colore: Color(hex: "#0A84FF"), icona: "figure.run") {
                                    chiudi()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { avvia(s, false) }
                                }
                                PulsantePieno(testo: "Avvia Palestra", colore: Color(hex: "#BF5AF2"), icona: "dumbbell.fill") {
                                    chiudi()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { (avviaPalestra ?? avvia)(s, false) }
                                }
                            }
                        } else {
                            PulsantePieno(testo: "Inizia", colore: col == Color(hex: "#FFD60A") ? Color(hex: "#FF9500") : col, icona: "play.fill") {
                                chiudi()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { avvia(s, false) }
                            }
                        }
                        if corsa { pulsanteGarmin(s) }
                        HStack(spacing: 10) {
                            Button {
                                tocco()
                                tra("regole.fattaMinima", s.id)
                                Notifiche.s.riprogramma()
                                feedback = true
                            } label: {
                                Text("Fatta minima").font(.headline).frame(maxWidth: .infinity).frame(height: 48)
                            }
                            .buttonStyle(.bordered)
                            .tint(Color(hex: "#FFD60A"))
                            Menu {
                                ForEach(tra("regole.MOTIVI_SALTO").list.map(\.t), id: \.self) { m in
                                    Button(m) {
                                        tra("regole.saltaSeduta", s.id, .str(m))
                                        Notifiche.s.riprogramma()
                                        avviso("Saltata: \(m.lowercased()). Non si recupera.")
                                    }
                                }
                            } label: {
                                Text("Saltata").font(.headline).frame(maxWidth: .infinity).frame(height: 48)
                                    .background(Color(hex: "#FF453A").opacity(0.15), in: Capsule())
                                    .foregroundStyle(Color(hex: "#FF453A"))
                            }
                        }
                        if !s.versioneMinima.isNull && (s.versioneMinima.minuti.int ?? 1) > 0 {
                            Button {
                                chiudi()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { avvia(s, true) }
                            } label: { Text("Inizia la versione minima").font(.subheadline.weight(.medium)) }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private func passi(_ s: J, tapis: Bool, pista: Bool) -> some View {
        blocco("Step") {
            ForEach(Array(s.passiEspansi.list.enumerated()), id: \.offset) { _, p in
                let lapM = p.lapMetri.int ?? (pista ? (s.lapMetri.int ?? 400) : 0)
                let lapS: Int? = p.lapSec.int ?? (lapM > 0 && p.passoSec.d > 0 ? Int((p.passoSec.d * Double(lapM) / 1000.0).rounded()) : nil)
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 2).fill(colorePasso(p.intensita.t)).frame(width: 4, height: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.nome.str ?? "Blocco").font(.subheadline.weight(.medium))
                        HStack(spacing: 6) {
                            Text(p.tipo.t == "distanza" ? "\(p.metri.int ?? 0) m" : tra("coach.mmss", p.secondi).t)
                            if let fcMax = p.fcMax.int, fcMax > 0 {
                                Label("≤\(fcMax)", systemImage: "heart.fill")
                                    .foregroundStyle(Color(hex: "#FF453A"))
                            } else if let z = p.zonaFC.str, !z.isEmpty {
                                Text(z)
                            }
                        }
                        .font(.caption).foregroundStyle(Color.secondarioLife)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        if tapis {
                            if p.kmh.vero { Text(kmhTesto(p.kmh.d)).font(.subheadline.weight(.semibold)).monospacedDigit() }
                        } else if p.passoSec.vero {
                            Text("\(tra("coach.mmss", p.passoSec).t)/km").font(.subheadline.weight(.semibold)).monospacedDigit()
                        }
                        if !tapis, let ls = lapS, lapM > 0 {
                            Text("\(tra("coach.mmss", .n(ls)).t) / \(lapM)m")
                                .font(.caption2.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(Color(hex: "#FF9500"))
                        }
                    }
                }
            }
        }
    }

    private func bloccoGiriPista(_ splits: [J]) -> some View {
        blocco("Giri pista sul Garmin (400 m)") {
            ForEach(Array(splits.enumerated()), id: \.offset) { _, x in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("\(x.nome.t): \(x.giri.int ?? 0) × \(x.lapMetri.int ?? 400) m\(x.restoMetri.int ?? 0 > 0 ? " + \(x.restoMetri.int ?? 0) m" : "")")
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                        Spacer()
                        if let ls = x.lapSec.int {
                            Text("\(tra("coach.mmss", .n(ls)).t)/lap")
                                .font(.caption.weight(.bold)).monospacedDigit()
                                .foregroundStyle(Color(hex: "#FF9500"))
                        }
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(x.splits.list.enumerated()), id: \.offset) { _, g in
                                VStack(spacing: 1) {
                                    Text("\(g.metri.int ?? 0)m").font(.caption2).foregroundStyle(Color.secondarioLife)
                                    Text(g.cumulSec.int != nil ? tra("coach.mmss", g.cumulSec).t : "—")
                                        .font(.caption.weight(.semibold)).monospacedDigit()
                                }
                                .padding(.horizontal, 9).padding(.vertical, 6)
                                .background(Color.sfondoLife, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                }
            }
        }
    }

    private func esercizi(_ s: J) -> some View {
        blocco("Esercizi") {
            ForEach(Array(s.esercizi.list.enumerated()), id: \.offset) { _, e in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(e.nome.t).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("\(e.serieTarget.int ?? 3) × \(e.ripTarget.t)").font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                    HStack(spacing: 8) {
                        if let r = e.recuperoSec.int { Label("\(r)\"", systemImage: "timer") }
                        if !e.precedente.isNull {
                            Text("ultima: " + e.precedente.serie.list.prefix(4).map { "\(fmtKg($0.kg.d))×\($0.rip.int ?? 0)" }.joined(separator: ", "))
                        }
                    }
                    .font(.caption).foregroundStyle(Color.secondarioLife)
                    if let n = e.note.str, !n.isEmpty { Text(n).font(.caption).foregroundStyle(Color(hex: "#FF9500")) }
                }
                .padding(.vertical, 3)
            }
        }
    }

    private func fmtKg(_ v: Double) -> String { v == v.rounded() ? "\(Int(v))" : String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",") }

    private func blocco<C: View>(_ titolo: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(titolo.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(Color.secondarioLife)
            c()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func colorePasso(_ i: String) -> Color {
        switch i {
        case "warmup": return Color(hex: "#30B0C7")
        case "cooldown": return Color(hex: "#0A84FF")
        case "recovery": return Color(hex: "#30D158")
        case "rest": return Color(hex: "#8E8E93")
        case "interval": return Color(hex: "#FF453A")
        default: return Color(hex: "#FF9500")
        }
    }

    private func giornoLungo(_ iso: String) -> String {
        "\(Tempo.settimanaBreve[Tempo.giornoSettimana(iso)]) \(Tempo.parti(iso).2)"
    }

    /// Già su Garmin: una riga verde, niente pulsante (si reinvia dal menu ⋯). Altrimenti il pulsante,
    /// e l'esito dell'invio resta scritto qui sotto, dentro la scheda.
    @ViewBuilder
    private func pulsanteGarmin(_ s: J) -> some View {
        let stato = s.garminDaInviare.vero ? "da inviare" : (s.garminStato.str ?? "da inviare")
        VStack(spacing: 6) {
            if invio {
                HStack(spacing: 8) { ProgressView(); Text("Invio a Garmin…") }
                    .font(.headline).frame(maxWidth: .infinity).frame(height: 48)
            } else if stato == "inviato" {
                Label("Già su Garmin", systemImage: "checkmark.circle.fill")
                    .font(.headline).foregroundStyle(Color(hex: "#30D158"))
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(Color(hex: "#30D158").opacity(0.14), in: Capsule())
            } else if stato == "in coda" {
                Label("In arrivo su Garmin", systemImage: "clock.fill")
                    .font(.headline).foregroundStyle(Color(hex: "#FF9F0A"))
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(Color(hex: "#FF9F0A").opacity(0.14), in: Capsule())
            } else {
                Button { invia(s) } label: {
                    Label(stato == "errore" ? "Riprova l'invio al Garmin" : "Invia al Garmin", systemImage: "applewatch.radiowaves.left.and.right")
                        .font(.headline).frame(maxWidth: .infinity).frame(height: 48)
                }
                .buttonStyle(.bordered)
            }
            if let e = esitoInvio {
                Text(e.testo).font(.footnote).foregroundStyle(e.ok ? Color.secondarioLife : Color(hex: "#FF453A"))
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity)
            } else if stato == "errore", let e = s.garminErrore.str {
                Text(e).font(.footnote).foregroundStyle(Color(hex: "#FF453A")).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
        }
        .animation(.snappy, value: stato)
        .animation(.snappy, value: invio)
    }

    private func invia(_ s: J) {
        invio = true
        esitoInvio = nil
        Task {
            let e = await GarminBridge.inviaSeduta(s)
            await MainActor.run {
                invio = false
                esitoInvio = (e.ok, e.messaggio)
                UINotificationFeedbackGenerator().notificationOccurred(e.ok ? .success : .error)
            }
        }
    }
}

// MARK: - Dopo la seduta: 10 secondi

struct FoglioFeedback: View {
    let id: String
    let titolo: String
    @Environment(\.dismiss) private var chiudi
    @State private var sforzo = 6
    @State private var spalla = 0
    @State private var gambe = 0
    @State private var nota = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(titolo).font(.title3.weight(.bold))
                    scala("Sforzo", valore: $sforzo, range: 1...10, colore: Color(hex: "#FF9500"))
                    scala("Dolore spalla", valore: $spalla, range: 0...10, colore: Color(hex: "#FF453A"))
                    scala("Dolore gambe", valore: $gambe, range: 0...10, colore: Color(hex: "#FF453A"))
                    TextField("Nota (facoltativa)", text: $nota, axis: .vertical)
                        .lineLimit(1...3)
                        .padding(10)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                    PulsantePieno(testo: "Salva", colore: Color(hex: "#30D158"), icona: "checkmark") {
                        tra("regole.feedbackSeduta", .str(id), ["sforzo": .n(sforzo), "doloreSpalla": .n(spalla), "doloreGambe": .n(gambe), "nota": .str(nota)])
                        if max(spalla, gambe) > 3 { avviso("Dolore \(max(spalla, gambe))/10: domani te lo richiedo.") }
                        chiudi()
                    }
                }
                .padding(16)
            }
            .navigationTitle("Com'è andata")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Dopo") { chiudi() } } }
        }
        .presentationDetents([.large])
    }

    private func scala(_ eti: String, valore: Binding<Int>, range: ClosedRange<Int>, colore: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(eti).font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(valore.wrappedValue)").font(.headline).monospacedDigit().foregroundStyle(colore)
            }
            HStack(spacing: 4) {
                ForEach(Array(range), id: \.self) { n in
                    Button("\(n)") {
                        tocco()
                        valore.wrappedValue = n
                    }
                    .font(.subheadline.weight(valore.wrappedValue == n ? .bold : .regular))
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .foregroundStyle(valore.wrappedValue == n ? .white : Color.primary)
                    .background(valore.wrappedValue == n ? colore : Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Il registro delle modifiche (Claude e regole), annullabili

struct FoglioRegistroCoach: View {
    @Environment(\.dismiss) private var chiudi
    @ObservedObject private var logica = Logica.s

    var body: some View {
        let _ = logica.versione
        let righe = tra("regole.registroCoach").list
        let note = tra("regole.noteCoach").list
        NavigationStack {
            List {
                if !note.isEmpty {
                    Section("Note del coach") {
                        ForEach(Array(note.prefix(15).enumerated()), id: \.offset) { _, n in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(n.testo.t).font(.subheadline)
                                Text(quando(n.quando.d)).font(.caption2).foregroundStyle(Color.secondarioLife)
                            }
                        }
                    }
                }
                Section("Modifiche") {
                    if righe.isEmpty { Text("Nessuna modifica.").foregroundStyle(Color.secondarioLife) }
                    ForEach(Array(righe.prefix(60).enumerated()), id: \.offset) { _, r in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(r.da.t == "claude" ? "Claude" : "Life") · \(r.azione.t)\(r.prima.titolo.str.map { " · \($0)" } ?? "")").font(.subheadline.weight(.medium))
                                if !r.perche.t.isEmpty { Text(r.perche.t).font(.caption).foregroundStyle(Color.secondarioLife) }
                                Text(quando(r.quando.d)).font(.caption2).foregroundStyle(Color.terziarioLife)
                            }
                            Spacer()
                            if r.annullata.vero {
                                Text("annullata").font(.caption).foregroundStyle(Color.secondarioLife)
                            } else if !r.sedutaId.isNull && ["modifica", "nuova", "elimina", "sposta", "cyclette", "scambia"].contains(r.azione.t) {
                                Button("Annulla") {
                                    let e = tra("regole.annullaModifica", r.id)
                                    avviso(e.ok.vero ? "Annullata." : e.errore.t, errore: !e.ok.vero)
                                }
                                .buttonStyle(.bordered)
                                .font(.caption)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { chiudi() } } }
        }
    }

    private func quando(_ ms: Double) -> String {
        let d = Date(timeIntervalSince1970: ms / 1000)
        return "\(Tempo.dataRoma(d)) \(Tempo.oraRoma(d))"
    }
}

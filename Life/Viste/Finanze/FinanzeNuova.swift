import Charts
import SwiftUI

// Finanze v3.4 su iPhone, come su Windows.
// Il Riepilogo mostra, in ordine: quanto puoi spendere oggi, il ciclo, un consiglio, gli scaduti,
// le cose da fare, quelle da controllare, i prossimi giorni e i soldi.
// L'Analisi mostra quattro numeri, la spesa del ciclo, i giorni della settimana, gli ultimi cicli,
// dove vanno i soldi e cosa ho notato.
// Tutti i conti vengono dalla logica JS (consigliere.js, notato.js), come sul PC.

let viola = Color(hex: "#BF5AF2")
private let grigioScuro = Color(hex: "#48484A")

/// «🛡️ Cassa·riserva» → «Cassa·riserva»
private func pulito(_ s: String) -> String {
    String(s.drop { !$0.isLetter && !$0.isNumber }).trimmingCharacters(in: .whitespaces)
}

private func eTondo(_ c: Double) -> String { euro(c, tondo: Int(c.rounded()) % 100 == 0) }

private let aCosa: [String: String] = [
    "P0": "subito: c’è un addebito fra pochi giorni",
    "P1": "restituisce il prestito interno",
    "P2": "per le spese fisse fino allo stipendio",
    "P3": "per le scadenze della riserva",
    "P4": "per questa settimana",
    "P5": "per le prossime settimane",
    "P6": "per la riserva",
    "P7": "quello che avanza",
]

func titoloMossa(_ m: J, _ nomi: J) -> String {
    m.resta.vero
        ? "Lascia \(eTondo(m.cent.d)) sul \(pulito(nomi[m.a.t].t))"
        : "Sposta \(eTondo(m.cent.d)) da \(pulito(nomi[m.da.t].t)) a \(pulito(nomi[m.a.t].t))"
}

// MARK: - Pezzi

/// Il titolo di un gruppo, fuori dalle carte.
struct Titoletto: View {
    let testo: String
    var coda: String? = nil
    var codaColore: Color = .secondarioLife
    var icona: String? = nil
    var coloreIcona: Color = .primary
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let icona { Image(systemName: icona).font(.subheadline.weight(.semibold)).foregroundStyle(coloreIcona) }
            Text(testo).font(.title3.weight(.semibold))
            Spacer()
            if let coda { Text(coda).font(.footnote).monospacedDigit().foregroundStyle(codaColore) }
        }
        .padding(.horizontal, 4)
    }
}

/// Una cifra grande con i centesimi piccoli: si legge prima quello che conta.
struct CifraGrande: View {
    let centesimi: Double
    var misura: CGFloat = 64
    var colore: Color = .primary
    var body: some View {
        let intera = euro(centesimi)
        let parti = intera.split(separator: ",", maxSplits: 1).map(String.init)
        (Text(parti.first ?? intera).font(.system(size: misura, weight: .bold))
            + Text(parti.count > 1 ? ",\(parti[1])" : "").font(.system(size: misura * 0.42, weight: .semibold)).foregroundColor(colore.opacity(0.6)))
            .monospacedDigit()
            .foregroundStyle(colore)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .contentTransition(.numericText())
            .accessibilityLabel(intera)
    }
}

/// Un numero con la sua etichetta.
struct Kpi: View {
    let eti: String
    let valore: String
    var nota: String? = nil
    var tono: Color? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(eti).font(.footnote).foregroundStyle(Color.secondarioLife).lineLimit(1)
            Spacer(minLength: 2)
            Text(valore).font(.system(size: 26, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
            Text(nota ?? " ").font(.footnote).monospacedDigit().foregroundStyle(tono ?? Color.secondarioLife).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 102, maxHeight: 102, alignment: .topLeading)
        .vetroLife()
    }
}

/// Una riga d'azione: icona tonda, titolo e sotto, poi i bottoni.
struct RigaAzione<Bottoni: View>: View {
    let icona: String
    let colore: Color
    let titolo: String
    let sotto: Text
    var bordo = false
    var smorzata = false
    var tocca: (() -> Void)? = nil
    @ViewBuilder var bottoni: () -> Bottoni
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icona).font(.subheadline.weight(.bold)).foregroundStyle(colore)
                .frame(width: 34, height: 34).background(colore.opacity(0.16), in: Circle())
            Button { tocca?() } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(titolo).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary).multilineTextAlignment(.leading)
                    sotto.font(.caption).foregroundStyle(Color.secondarioLife).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(tocca == nil)
            bottoni()
        }
        .padding(.leading, 14).padding(.trailing, 10).padding(.vertical, 12)
        .vetroLife()
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(bordo ? colore.opacity(0.5) : .clear, lineWidth: 1))
        .opacity(smorzata ? 0.45 : 1)
    }
}

private struct BottonePillola: View {
    let testo: String
    var pieno = false
    var colore: Color = accentoFinanze
    let azione: () -> Void
    var body: some View {
        Button { tocco(); azione() } label: {
            Text(testo).font(.footnote.weight(.semibold))
                .padding(.horizontal, 12).frame(height: 32)
                .foregroundStyle(pieno ? Color.white : Color.primary)
                .background(pieno ? colore : Color(uiColor: .tertiarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct BottoneX: View {
    let azione: () -> Void
    var body: some View {
        Button { tocco(); azione() } label: {
            Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(Color.secondarioLife).frame(width: 28, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ignora")
    }
}

/// La spesa cumulata del ciclo contro il piano (tratteggio) e il ciclo scorso (grigio), con la stima a puntini.
/// In modalità piena supporta scrubbing col dito stile Apple Stocks con feedback aptico.
struct LineaCiclo: View {
    let q: J
    let da: String
    var mini = false
    @State private var giornoToccato: Int?

    var body: some View {
        let cum = q.cum.list.map { $0.d / 100 }
        let prima = q.cumPrima.list.map { $0.d / 100 }
        let giorni = max(2, q.giorni.int ?? 30)
        let budget = q.budget.d / 100
        let stima = q.stima.d / 100
        let oggi = cum.count
        let piano = StrokeStyle(lineWidth: 1.2, dash: [5, 5])
        let ticks = ([1] + [8, 15, 22, 29].filter { $0 < giorni - 3 } + [giorni])
        let attivo = (!mini) ? giornoToccato : nil

        return VStack(alignment: .leading, spacing: 6) {
            if let gSel = attivo {
                let iso = Tempo.piuGiorni(da, gSel - 1)
                let pianoG = budget > 0 ? budget * Double(gSel) / Double(giorni) : 0
                let valoreG: Double? = (gSel >= 1 && gSel <= cum.count) ? cum[gSel - 1] : (gSel > oggi && oggi > 0 && giorni > oggi ? cum[oggi - 1] + (stima - cum[oggi - 1]) * Double(gSel - oggi) / Double(giorni - oggi) : nil)
                HStack(spacing: 6) {
                    Text(gm(iso))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.primary)
                    if let v = valoreG {
                        Text("· \(gSel > oggi ? "stima" : "spesi") \(euro(v * 100, tondo: true))")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(accentoFinanze)
                            .contentTransition(.numericText())
                    }
                    if pianoG > 0 {
                        Text("(piano \(euro(pianoG * 100, tondo: true)))")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(Color.secondarioLife)
                    }
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(accentoFinanze.opacity(0.12), in: Capsule())
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            Chart {
                if budget > 0 {
                    LineMark(x: .value("Giorno", 1), y: .value("€", 0.0), series: .value("s", "piano")).foregroundStyle(Color.secondary).lineStyle(piano)
                    LineMark(x: .value("Giorno", giorni), y: .value("€", budget), series: .value("s", "piano")).foregroundStyle(Color.secondary).lineStyle(piano)
                }
                ForEach(Array(prima.prefix(giorni).enumerated()), id: \.offset) { i, v in
                    LineMark(x: .value("Giorno", i + 1), y: .value("€", v), series: .value("s", "scorso")).foregroundStyle(grigioScuro).lineStyle(StrokeStyle(lineWidth: 2))
                }
                ForEach(Array(cum.enumerated()), id: \.offset) { i, v in
                    AreaMark(x: .value("Giorno", i + 1), y: .value("€", v)).foregroundStyle(accentoFinanze.opacity(0.14))
                    LineMark(x: .value("Giorno", i + 1), y: .value("€", v), series: .value("s", "speso")).foregroundStyle(accentoFinanze).lineStyle(StrokeStyle(lineWidth: 2.5))
                }
                if oggi > 0, oggi < giorni {
                    LineMark(x: .value("Giorno", oggi), y: .value("€", cum[oggi - 1]), series: .value("s", "stima")).foregroundStyle(accentoFinanze).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 5]))
                    LineMark(x: .value("Giorno", giorni), y: .value("€", stima), series: .value("s", "stima")).foregroundStyle(accentoFinanze).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 5]))
                }
                if oggi > 0 {
                    PointMark(x: .value("Giorno", oggi), y: .value("€", cum[oggi - 1])).foregroundStyle(accentoFinanze).symbolSize(mini ? 50 : 60)
                }
                if let gSel = attivo {
                    RuleMark(x: .value("Selezione", gSel))
                        .foregroundStyle(Color.primary.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    if gSel >= 1, gSel <= cum.count {
                        PointMark(x: .value("Selezione", gSel), y: .value("€", cum[gSel - 1]))
                            .foregroundStyle(accentoFinanze)
                            .symbolSize(95)
                    }
                }
            }
            .chartXScale(domain: 1...giorni)
            .chartLegend(.hidden)
            .chartXAxis {
                AxisMarks(values: mini ? [Int]() : ticks) { v in
                    AxisValueLabel {
                        if let d = v.as(Int.self) { Text(etichettaGiorno(d, primo: d == 1 || d == giorni)).font(.caption2) }
                    }
                }
            }
            .chartYAxis(mini ? .hidden : .automatic)
            .chartOverlay { proxy in
                if !mini {
                    GeometryReader { geo in
                        Rectangle()
                            .fill(.clear)
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        guard let plot = proxy.plotFrame else { return }
                                        let frame = geo[plot]
                                        let x = value.location.x - frame.origin.x
                                        guard x >= 0, x <= frame.width,
                                              let d = proxy.value(atX: x, as: Int.self) else { return }
                                        let clamped = min(giorni, max(1, d))
                                        if giornoToccato != clamped {
                                            toccoSelezione()
                                            giornoToccato = clamped
                                        }
                                    }
                                    .onEnded { _ in
                                        withAnimation(.easeOut(duration: 0.2)) { giornoToccato = nil }
                                    }
                            )
                    }
                }
            }
            .frame(height: mini ? 90 : 200)
        }
        .animation(.snappy(duration: 0.18), value: attivo)
    }

    private func etichettaGiorno(_ d: Int, primo: Bool) -> String {
        let iso = Tempo.piuGiorni(da, d - 1)
        guard iso.count >= 10 else { return "\(d)" }
        let g = Int(iso.dropFirst(8).prefix(2)) ?? d
        return primo || g == 1 ? gm(iso) : "\(g)"
    }
}

/// La legenda delle tre linee.
struct LegendaCiclo: View {
    var body: some View {
        HStack(spacing: 14) {
            voce(accentoFinanze, "questo ciclo")
            voce(grigioScuro, "ciclo scorso")
            voce(.secondary, "piano", tratteggio: true)
        }
        .font(.caption)
        .foregroundStyle(Color.secondarioLife)
    }
    private func voce(_ c: Color, _ t: String, tratteggio: Bool = false) -> some View {
        HStack(spacing: 5) {
            Capsule().fill(c).frame(width: 14, height: 3).opacity(tratteggio ? 0.7 : 1)
            Text(t)
        }
    }
}

/// Colonne su una scala sola; toccabili e scorrevoli col dito con feedback aptico.
struct Colonne: View {
    let valori: [Double]
    let etichette: [String]
    var evidenzia: [Int] = []
    var retta: Double? = nil
    var stima: Int = -1
    @State private var indiceToccato: Int?

    var body: some View {
        Chart {
            ForEach(valori.indices, id: \.self) { i in
                let toccato = indiceToccato == i
                let ev = toccato || evidenzia.contains(i) || i == stima
                let dimmed = indiceToccato != nil && !toccato
                BarMark(x: .value("x", "\(i)·\(etichette.indices.contains(i) ? etichette[i] : "")"), y: .value("€", valori[i] / 100), width: .ratio(0.56))
                    .foregroundStyle(toccato ? accentoFinanze : i == stima ? accentoFinanze.opacity(0.4) : ev ? accentoFinanze : grigioScuro)
                    .opacity(dimmed ? 0.45 : 1)
                    .cornerRadius(4)
                    .annotation(position: .top, spacing: 3) {
                        if toccato || (indiceToccato == nil && ev) {
                            Text(euro(valori[i], tondo: true))
                                .font(.caption2.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(toccato ? accentoFinanze : Color.primary)
                        }
                    }
            }
            if let retta, retta > 0 {
                RuleMark(y: .value("Piano", retta / 100)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4])).foregroundStyle(Color.secondary)
            }
        }
        .chartXAxis {
            AxisMarks { v in
                AxisValueLabel {
                    if let s = v.as(String.self) { Text(s.split(separator: "·").last.map(String.init) ?? "").font(.caption2) }
                }
            }
        }
        .chartYAxis(.hidden)
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard !valori.isEmpty, let plot = proxy.plotFrame else { return }
                                let frame = geo[plot]
                                let x = value.location.x - frame.origin.x
                                guard x >= 0, x <= frame.width else { return }
                                let idx = min(valori.count - 1, max(0, Int((x / max(1, frame.width)) * CGFloat(valori.count))))
                                if indiceToccato != idx {
                                    toccoSelezione()
                                    indiceToccato = idx
                                }
                            }
                            .onEnded { _ in
                                withAnimation(.easeOut(duration: 0.2)) { indiceToccato = nil }
                            }
                    )
            }
        }
        .frame(height: 150)
    }
}

/// Una carta col titolo dentro.
private struct CartaTitolo<Contenuto: View>: View {
    let titolo: String
    var coda: String? = nil
    @ViewBuilder var contenuto: () -> Contenuto
    var body: some View {
        Carta {
            HStack(alignment: .firstTextBaseline) {
                Text(titolo).font(.subheadline.weight(.semibold))
                Spacer()
                if let coda { Text(coda).font(.caption).foregroundStyle(Color.secondarioLife) }
            }
            contenuto()
        }
    }
}

/// Una cosa notata: un titolo che si legge da solo, una riga coi numeri, al massimo un'azione.
struct CartaNotato: View {
    let n: J
    private var icona: String {
        switch n.icona.t {
        case "tendenza": return "chart.line.uptrend.xyaxis"
        case "calendario": return "calendar"
        case "fiamma": return "flame.fill"
        case "orologio": return "clock.fill"
        case "spunta": return "checkmark"
        default: return "sparkles"
        }
    }
    var body: some View {
        let colore = Color(hex: n.colore.str ?? "#BF5AF2")
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icona).font(.subheadline.weight(.semibold)).foregroundStyle(colore)
                .frame(width: 34, height: 34).background(colore.opacity(0.18), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(n.titolo.t).font(.headline).fixedSize(horizontal: false, vertical: true)
                Text(n.riga.t).font(.subheadline).foregroundStyle(Color.secondarioLife).fixedSize(horizontal: false, vertical: true)
                if !n.azione.isNull {
                    let f = n.azione.foglio
                    BottonePillola(testo: n.azione.testo.t) {
                        if f.tipo.t == "categoria" { Fogli.s.apri(.categoria(f.catId.t, f.mese.t)) }
                    }
                    .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vetroLife()
    }
}

// MARK: - Riepilogo

private let notaFissa: [String: String] = ["principale": "da spendere", "contanti": "in tasca"]

struct Riepilogo: View {
    private var fogli: Fogli { .s }

    var body: some View {
        let oggi = J.str(Tempo.oggi())
        let ciclo = fin("calcolo.cicloDi", oggi)
        let pk = fin("calcolo.pocketConSaldi").list
        let q = fin("piano.quotaDi", oggi)
        let configurato = pk.contains { $0.ancoraDa.vero || $0.saldo.vero }
        let quadro = fin("notato.quadroCiclo", ciclo, oggi)
        let consiglio = fin("notato.consiglio", ciclo, oggi)
        let dati = fin("consigliere.pianoAdesso", oggi)
        let avvisi = fin("consigliere.avvisiQualita", oggi).list
        let arrivo = fin("piano.inArrivoDiviso", 14, oggi)
        let stipendio = fin("stipendio.stipendioAtteso", oggi)
        let totale = pk.reduce(0) { $0 + $1.saldoVero.d }
        let statoDati = fin("dati.stato")
        let nLista = statoDati.lista.list.filter { !$0.del.vero && ($0.stato.t == "attesa" || $0.stato.isNull) }.count
        let pacAttivo: Bool? = statoDati.ricorrenti.list
            .first { !$0.del.vero && ($0.id.t == "pac-vwce" || $0.nome.t.contains("PAC")) }
            .map { $0.attivo.isNull || $0.attivo.vero }

        Group {
            oggiVista(q, configurato: configurato)
            if configurato {
                cicloVista(quadro, da: ciclo["da"].t)
                if !consiglio.isNull { consiglioVista(consiglio) }
            }
            scaduti(arrivo, oggi: oggi.t)
            if configurato { daFare(dati) }
            if !avvisi.isEmpty { daControllare(avvisi) }
            Prossimi(arrivo: arrivo, stipendio: stipendio, oggi: oggi.t)
            soldi(pk, totale: totale, piano: dati.piano, oggi: oggi, pacAttivo: pacAttivo)
            Carta {
                RigaFin(titolo: "Lista d'attesa", valore: nLista > 0 ? "\(nLista)" : nil, freccia: true) { fogli.apri(.lista) }
            }
        }
    }

    // Il numero di oggi, al centro, senza carta.
    @ViewBuilder private func oggiVista(_ q: J, configurato: Bool) -> some View {
        if !configurato {
            Carta {
                Text("—").font(.largeTitle).foregroundStyle(Color.secondarioLife)
                PulsantePieno(testo: "Imposta i saldi", colore: accentoFinanze) { fogli.apri(.pocket) }
            }
        } else {
            let oltre = q.resta.d < 0
            let quota = q.quota.d > 0 ? min(1, q.speso.d / q.quota.d) : 1
            VStack(spacing: 6) {
                Text(oltre ? "Sei oltre la quota di oggi" : "Oggi puoi spendere")
                    .font(.body)
                    .foregroundStyle(oltre ? Color.pericoloLife : Color.secondarioLife)
                CifraGrande(centesimi: q.resta.d, colore: oltre ? .pericoloLife : .primary)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.1))
                        Capsule().fill(oltre ? Color.pericoloLife : accentoFinanze)
                            .frame(width: max(8, g.size.width * quota))
                            .animation(.spring(response: 0.45, dampingFraction: 0.85), value: quota)
                    }
                }
                .frame(height: 8)
                .padding(.horizontal, 24)
                .padding(.top, 4)
                Text("Spesi \(euro(q.speso)) di \(euro(q.quota))")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Color.secondarioLife)
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 10)
            .padding(.bottom, 8)
        }
    }

    private func cicloVista(_ q: J, da: String) -> some View {
        let sopra = q.attendibile.vero && q.stima.d > q.budget.d
        return Button { NotificationCenter.default.post(name: .finanzeVaiAnalisi, object: nil) } label: {
            Carta {
                HStack(alignment: .firstTextBaseline) {
                    Text("Il ciclo").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("giorno \(q.giorno.int ?? 0) di \(q.giorni.int ?? 0)").font(.caption).foregroundStyle(Color.secondarioLife)
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(euro(q.speso, tondo: true)).font(.system(size: 32, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
                    if q.budget.d > 0 { Text("di \(euro(q.budget, tondo: true))").font(.subheadline).monospacedDigit().foregroundStyle(Color.secondarioLife) }
                    Spacer()
                    if q.attendibile.vero {
                        Text("stima \(euro(q.stima, tondo: true))").font(.footnote).monospacedDigit().foregroundStyle(sopra ? arancioneAvviso : Color.successoLife)
                    }
                }
                LineaCiclo(q: q, da: da, mini: true)
            }
            .foregroundStyle(Color.primary)
        }
        .buttonStyle(StilePremuto())
    }

    private func consiglioVista(_ c: J) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Consiglio", systemImage: "sparkles").font(.footnote.weight(.medium)).foregroundStyle(viola)
            Text(c.titolo.t).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            Text(c.riga.t).font(.subheadline).foregroundStyle(Color.secondarioLife).fixedSize(horizontal: false, vertical: true)
            if !c.azione.isNull {
                BottonePillola(testo: "Dove sto spendendo", colore: viola) { NotificationCenter.default.post(name: .finanzeVaiAnalisi, object: nil) }
                    .padding(.top, 2)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vetroLife()
    }

    // Le uscite scadute e non segnate: rosse, in cima, con Pagato in un tocco.
    @ViewBuilder private func scaduti(_ arrivo: J, oggi: String) -> some View {
        let voci = arrivo.prima.voci.list.filter { $0.quando.t < oggi && !$0.entrata.vero }
        if !voci.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Titoletto(testo: "Scaduti", coda: euro(voci.reduce(0) { $0 + $1.importo.d }, tondo: true), codaColore: .pericoloLife)
                ForEach(voci, id: \.self) { v in
                    let n = -(v.fra.int ?? -1)
                    RigaAzione(icona: "exclamationmark.triangle.fill", colore: .pericoloLife, titolo: "\(v.nome.t) · \(euro(v.importo))",
                               sotto: Text("scaduto \(n == 1 ? "ieri" : "\(n) giorni fa")").foregroundColor(.pericoloLife) + Text(" · \(nomePocket(v.pocket.str))"),
                               bordo: true, tocca: { fogli.apri(.arrivo(v)) }) {
                        BottonePillola(testo: "Pagato", pieno: true) {
                            fin("consigliere.pagaVoce", v)
                            celebra("Pagato")
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func daFare(_ dati: J) -> some View {
        let piano = dati.piano
        let stipendio = dati.stipendio
        let mosse = piano.mosse.list
        let daFare = mosse.filter { !$0.fatta.vero }
        let primaDaFare = mosse.firstIndex { !$0.fatta.vero }
        if !mosse.isEmpty || !piano.manca.isNull {
            VStack(alignment: .leading, spacing: 8) {
                Titoletto(testo: stipendio.isNull ? "Da fare" : "Stipendio del \(gm(stipendio.data.t)): \(euro(stipendio.cent)) da dividere",
                          coda: daFare.isEmpty ? "fatto" : daFare.count == 1 ? "1 da fare" : "\(daFare.count) da fare")
                if !piano.manca.isNull {
                    Text(piano.manca.testo.t).font(.subheadline.weight(.semibold)).foregroundStyle(Color.pericoloLife)
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .vetroLife()
                }
                ForEach(Array(mosse.enumerated()), id: \.offset) { i, m in
                    let colore: Color = m.fuoriPiano.vero ? .pericoloLife : accentoFinanze
                    RigaAzione(icona: m.fatta.vero ? "checkmark" : "arrow.right", colore: colore, titolo: titoloMossa(m, piano.nomi),
                               sotto: Text(aCosa[m.priorita.t] ?? "") + (m.fuoriPiano.vero ? Text(" · fuori piano").foregroundColor(.pericoloLife) : Text("")),
                               bordo: i == primaDaFare, smorzata: m.fatta.vero, tocca: { fogli.apri(.perche(m, piano, stipendio.id)) }) {
                        if !m.fatta.vero {
                            BottonePillola(testo: "Fatto", pieno: true, colore: colore) {
                                fin("consigliere.faiMossa", m, ["stipendioId": stipendio.isNull ? nil : stipendio.id])
                                celebra(m.resta.vero ? "Segnato" : "Giro registrato")
                            }
                            BottoneX { fin("consigliere.ignoraMossa", m) }
                        }
                    }
                }
                Text("Tocca una mossa per vedere il perché.").font(.caption).foregroundStyle(Color.terziarioLife).padding(.horizontal, 4)
                if !stipendio.isNull, daFare.isEmpty {
                    BottonePillola(testo: "Chiudi il giorno di paga") { fin("consigliere.chiudiGiornoDiPaga", stipendio.id) }
                }
            }
        }
    }

    private func daControllare(_ avvisi: [J]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Titoletto(testo: "Da controllare", coda: "\(avvisi.count)")
            ForEach(avvisi, id: \.self) { a in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "info").font(.subheadline.weight(.bold)).foregroundStyle(Color.accentoLife)
                            .frame(width: 34, height: 34).background(Color.accentoLife.opacity(0.16), in: Circle())
                        Text(a.testo.t).font(.subheadline).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        BottoneX { fin("consigliere.ignoraAvviso", a) }
                    }
                    if a.tipo.t == "scaduto" {
                        HStack(spacing: 8) {
                            BottonePillola(testo: "Segna pagato", pieno: true) { fin("consigliere.segnaPagato", a.id, a.scadenza) }
                            BottonePillola(testo: "Disattiva") { fin("consigliere.disattiva", a.id) }
                        }
                        .padding(.leading, 46)
                    } else if a.tipo.t == "abbonamento" {
                        BottonePillola(testo: "Crea ricorrente", pieno: true) { fin("consigliere.creaRicorrenteDa", a.mov) }
                            .padding(.leading, 46)
                    }
                }
                .padding(.leading, 14).padding(.trailing, 10).padding(.vertical, 12)
                .vetroLife()
            }
        }
    }

    private func notaPocket(_ p: J, piano: J, pacAttivo: Bool?) -> String {
        let id = p.id.t
        let tasso = p.tasso.isNull ? (id == "cassa" ? 2.75 : 0) : p.tasso.d
        let conTasso = { (t: String) in tasso > 0 ? "\(t) · \(String(format: "%g", tasso).replacingOccurrences(of: ".", with: ","))%" : t }
        if let n = notaFissa[id] { return n }
        if id == "fisse" { return piano.fisse.copertoFinoA.isNull ? "addebiti automatici" : "ok fino al \(gm(piano.fisse.copertoFinoA.t))" }
        if id == "invest" {
            return pacAttivo.map { $0 ? "PAC acceso" : "PAC spento" } ?? "investiti"
        }
        if p.ruolo.t == "vita" || (id == "cassa" && p.ruolo.t.isEmpty) { return conTasso("le prossime settimane") }
        if p.ruolo.t == "riserva" || p.tipo.t == "riserva" { return conTasso("riserva") }
        if p.ruolo.t == "desideri" { return conTasso("desideri") }
        return conTasso("da parte")
    }

    private static let tinteSoldi = [Color(hex: "#FF9500"), Color(hex: "#4EA3FF"), Color(hex: "#43D06A"), Color(hex: "#8E8CFF"), Color(hex: "#35B9B0"), Color(hex: "#D3B173"), Color(hex: "#FF6A8B"), Color(hex: "#8E8E93")]

    /// Una barra sola: quanto pesa ogni posto sul totale.
    @ViewBuilder private func divisione(_ pk: [J]) -> some View {
        let somma = pk.reduce(0) { $0 + max(0, $1.saldoVero.d) }
        if somma > 0 {
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(Array(pk.enumerated()), id: \.element.id) { i, p in
                        let parte = max(0, p.saldoVero.d) / somma
                        if parte > 0.004 {
                            Rectangle()
                                .fill(Self.tinteSoldi[i % Self.tinteSoldi.count])
                                .frame(width: max(3, (g.size.width - CGFloat(pk.count - 1) * 2) * parte))
                        }
                    }
                }
            }
            .frame(height: 10)
            .clipShape(Capsule())
            .accessibilityHidden(true)
            .padding(.bottom, 4)
        }
    }

    private func soldi(_ pk: [J], totale: Double, piano: J, oggi: J, pacAttivo: Bool?) -> some View {
        let all = fin("chiusura.allineamento", oggi)
        return VStack(alignment: .leading, spacing: 8) {
            Titoletto(testo: "I soldi", coda: euro(totale, tondo: true))
            divisione(pk)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(Array(pk.enumerated()), id: \.element.id) { i, p in
                    Button {
                        tocco()
                        fogli.apri(.pocket)
                    } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 7) {
                                Circle().fill(Self.tinteSoldi[i % Self.tinteSoldi.count]).frame(width: 8, height: 8)
                                Text(p.nome.t).font(.subheadline).foregroundStyle(Color.secondarioLife).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(euro(p.saldoVero, tondo: true))
                                    .font(.title3.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(p.saldoVero.d < 0 ? Color.pericoloLife : Color.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .contentTransition(.numericText())
                                Text(notaPocket(p, piano: piano, pacAttivo: pacAttivo))
                                    .font(.caption)
                                    .foregroundStyle(Color.secondarioLife)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, minHeight: 96, maxHeight: 96, alignment: .topLeading)
                        .vetroLife()
                    }
                    .buttonStyle(StilePremuto())
                }
            }
            Button { fogli.apri(.chiusura) } label: {
                Text(all.quando.str.map { "Allineato all'estratto il \(gm($0))" } ?? "Mai allineato all’estratto conto").font(.caption).foregroundStyle(all.vecchio.vero ? arancioneAvviso : Color.secondarioLife)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 4)
        }
    }
}

/// I prossimi giorni fino allo stipendio: si colora solo quello che non è coperto.
private struct Prossimi: View {
    let arrivo: J
    let stipendio: J
    let oggi: String
    @State private var tutti = false
    var body: some View {
        let paga = arrivo.paga.t
        let tutte = (arrivo.prima.voci.list.filter { !($0.quando.t < oggi) } + arrivo.entrate.list.filter { $0.quando.t < paga }).sorted { $0.quando.t < $1.quando.t }
        let voci = tutti ? tutte : Array(tutte.prefix(5))
        let scoperto = arrivo.prima.perPocket.dict.values.filter { !$0.isNull && !$0.coperto.vero }.reduce(0.0) { $0 + $1.scoperto.d }
        VStack(alignment: .leading, spacing: 8) {
            Titoletto(testo: "Prossimi giorni", coda: scoperto > 0 ? "manca \(euro(scoperto, tondo: true))" : "tutto coperto", codaColore: scoperto > 0 ? .pericoloLife : .secondarioLife)
            Carta(padding: 14) {
                if stipendio.dovuto.vero { rigaStipendio }
                ForEach(voci, id: \.self) { v in
                    if v.entrata.vero {
                        riga(v.quando.t, v.nome.t, "su \(nomePocket(v.pocket.str))", male: false, "+\(euro(v.importo))", verdeEntrata) { Fogli.s.apri(.arrivo(v)) }
                    } else {
                        let cop = arrivo.prima.perPocket[v.tasca.str ?? v.pocket.str ?? "principale"]
                        let male = !cop.isNull && !cop.coperto.vero
                        riga(v.quando.t, v.nome.t, male ? "\(nomePocket(v.pocket.str)), manca \(euro(cop.scoperto, tondo: true))" : nomePocket(v.pocket.str), male: male, euro(v.importo)) { Fogli.s.apri(.arrivo(v)) }
                    }
                }
                if tutte.count > voci.count {
                    Button { tutti = true } label: {
                        Text("Altre \(tutte.count - voci.count) fino al \(gm(tutte.last!.quando.t))").font(.footnote).foregroundStyle(Color.secondarioLife)
                    }
                    .buttonStyle(.plain)
                }
                if !stipendio.dovuto.vero { rigaStipendio }
            }
        }
    }

    /// Il giorno a sinistra come sul calendario: numero grande, giorno della settimana sotto.
    private func data(_ g: String, _ colore: Color = .primary) -> some View {
        VStack(spacing: 0) {
            Text("\(Tempo.parti(g).2)").font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(colore)
            Text(g == oggi ? "oggi" : Tempo.settimanaBreve[Tempo.giornoSettimana(g)]).font(.caption2.weight(.medium)).foregroundStyle(Color.secondarioLife)
        }
        .frame(width: 36)
    }

    private func riga(_ g: String, _ nome: String, _ nota: String, male: Bool, _ cifra: String, _ colore: Color = .primary, _ azione: @escaping () -> Void) -> some View {
        Button {
            tocco()
            azione()
        } label: {
            HStack(spacing: 12) {
                data(g)
                VStack(alignment: .leading, spacing: 1) {
                    Text(nome).font(.body).lineLimit(1)
                    Text(nota).font(.footnote).foregroundStyle(male ? Color.pericoloLife : Color.secondarioLife).lineLimit(1)
                }
                Spacer(minLength: 6)
                Text(cifra).font(.body.weight(.medium)).monospacedDigit().foregroundStyle(colore)
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var rigaStipendio: some View {
        riga(stipendio.data.t, "Stipendio", stipendio.dovuto.vero ? "tocca per registrarlo" : "fra \(plurale(stipendio.fra, "giorno", "giorni"))", male: false, "+\(euro(stipendio.importo, tondo: true))", verdeEntrata) { Fogli.s.apri(.stipendio) }
    }
}

extension Notification.Name {
    /// Il Riepilogo chiede alla vista di Finanze di passare all'Analisi.
    static let finanzeVaiAnalisi = Notification.Name("finanzeVaiAnalisi")
}

// MARK: - Il perché di una mossa

struct FoglioPerche: View {
    let m: J
    let piano: J
    let stipendioId: J
    @State private var tutte = false

    var body: some View {
        let colore: Color = m.fuoriPiano.vero ? .pericoloLife : accentoFinanze
        let tasche = m.resta.vero ? [m.a.t] : [m.da.t, m.a.t]
        Foglio(titolo: titoloMossa(m, piano.nomi), fatto: "Fatto", azione: m.fatta.vero ? nil : {
            fin("consigliere.faiMossa", m, ["stipendioId": stipendioId])
            celebra(m.resta.vero ? "Segnato" : "Giro registrato")
        }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    let c = m.conto
                    if c.isNull {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(m.perche.list, id: \.self) { Text($0.t).font(.body) }
                        }
                    } else {
                        let manca = c.servono.d - c.hai.d
                        VStack(alignment: .leading, spacing: 12) {
                            Text(c.titolo.t).font(.footnote).foregroundStyle(Color.secondarioLife)
                            HStack(alignment: .top) {
                                cifra("Servono", c.servono.d)
                                cifra("Hai", c.hai.d)
                                cifra(manca > 0 ? "Mancano" : "Avanzano", abs(manca), manca > 0 ? arancioneAvviso : .successoLife)
                            }
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color(uiColor: .tertiarySystemFill))
                                    Capsule().fill(accentoFinanze).frame(width: g.size.width * (c.servono.d > 0 ? max(0, min(1, c.hai.d / c.servono.d)) : 1))
                                }
                            }
                            .frame(height: 6)
                            let voci = c.voci.list
                            if !voci.isEmpty {
                                VStack(spacing: 0) {
                                    ForEach(Array((tutte ? voci : Array(voci.prefix(6))).enumerated()), id: \.offset) { _, v in
                                        HStack(spacing: 10) {
                                            if !v.data.isNull { Text(gm(v.data.t)).font(.footnote).monospacedDigit().foregroundStyle(Color.secondarioLife).frame(width: 52, alignment: .leading) }
                                            Text(v.nome.t).font(.subheadline).lineLimit(1)
                                            Spacer()
                                            Text(euro(v.cent)).font(.subheadline).monospacedDigit()
                                        }
                                        .padding(.vertical, 7)
                                    }
                                    if voci.count > 6, !tutte {
                                        Button("Altre \(voci.count - 6)") { tutte = true }.font(.footnote).foregroundStyle(Color.secondarioLife).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
                                    }
                                }
                                .padding(.horizontal, 14).padding(.vertical, 4)
                                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Dopo la mossa").font(.footnote).foregroundStyle(Color.secondarioLife)
                        HStack(spacing: 10) {
                            ForEach(tasche, id: \.self) { t in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pulito(piano.nomi[t].t)).font(.footnote).foregroundStyle(Color.secondarioLife).lineLimit(1)
                                    Text(eTondo(piano.saldi.dopo[t].d)).font(.title3.weight(.semibold)).monospacedDigit()
                                    Text("era \(eTondo(piano.saldi.prima[t].d))").font(.caption).monospacedDigit().foregroundStyle(Color.secondarioLife)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }
                    }

                    if m.prestito.vero || m.fuoriPiano.vero {
                        Text((m.fuoriPiano.vero ? "Fuori piano · sotto il minimo della riserva" : "Prestito interno") + (piano.prossimoStipendio.isNull ? "" : " · lo restituisce lo stipendio del \(gm(piano.prossimoStipendio.t))"))
                            .font(.footnote)
                            .foregroundStyle(colore)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(colore.opacity(0.14), in: Capsule())
                    }
                }
                .padding(20)
            }
            .background { SfondoLife() }
        }
    }

    private func cifra(_ eti: String, _ v: Double, _ c: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(eti).font(.caption).foregroundStyle(Color.secondarioLife)
            Text(eTondo(max(0, v))).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(c).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Analisi

struct AnalisiFinanze: View {
    let indice: String
    private let giorniBrevi = ["lun", "mar", "mer", "gio", "ven", "sab", "dom"]

    var body: some View {
        let oggi = J.str(Tempo.oggi())
        let ciclo = fin("analisi.cicloPerIndice", .str(indice), oggi)
        let iso = oggi.t > ciclo["a"].t ? J.str(Tempo.piuGiorni(ciclo["a"].t, 1)) : oggi
        let q = fin("notato.quadroCiclo", ciclo, oggi)

        if q.speso.d == 0, q.fuoriPiano.n.d == 0, oggi.t > ciclo["a"].t {
            Text("In questo ciclo non ci sono uscite. Registrale e qui trovi quanto spendi, dove e quando.")
                .font(.subheadline).foregroundStyle(Color.secondarioLife).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 40)
        } else {
            let sett = fin("notato.perGiornoSettimana", iso)
            let media = sett.media.list.map { $0.d }
            let top2 = media.enumerated().sorted { $0.element > $1.element }.prefix(2).filter { $0.element > 0 }.map(\.offset)
            let storico = fin("gruppi.storicoGruppi", ciclo, 6, fin("analisi.primoCiclo")).list
            let corrente = q.corrente.vero
            let colonne = storico.map { $0.ciclo.indice == ciclo.indice && corrente ? q.stima.d : $0.quotidiano.d }
            let cats = Array(fin("notato.categorieConfronto", ciclo, oggi).list.prefix(6))
            let note = fin("notato.notato", ciclo, oggi).list
            let scarto = q.stima.d - q.budget.d
            let diffGiorno = q.alGiorno.d - q.pianoAlGiorno.d

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                Kpi(eti: corrente ? "Speso nel ciclo" : "Speso", valore: euro(q.speso, tondo: true), nota: q.budget.d > 0 ? "di \(euro(q.budget, tondo: true))" : nil)
                Kpi(eti: "Al giorno", valore: euro(q.alGiorno), nota: q.pianoAlGiorno.d > 0 ? "\(diffGiorno > 0 ? "▲" : "▼") \(euro(abs(diffGiorno))) sul piano" : nil,
                    tono: q.pianoAlGiorno.d > 0 ? (diffGiorno > 0 ? .pericoloLife : .successoLife) : nil)
                Kpi(eti: corrente ? "A fine ciclo" : "Rispetto al piano",
                    valore: corrente ? euro(q.stima, tondo: true) : "\(scarto > 0 ? "+" : "−")\(euro(abs(scarto), tondo: true))",
                    nota: !q.attendibile.vero ? "presto per dirlo" : corrente ? "\(scarto > 0 ? "+" : "−")\(euro(abs(scarto), tondo: true)) \(scarto > 0 ? "sopra" : "sotto") il piano" : scarto > 0 ? "sopra il piano" : "avanzati",
                    tono: !q.attendibile.vero ? nil : scarto > 0 ? .pericoloLife : .successoLife)
                Kpi(eti: "Fuori piano", valore: euro(q.fuoriPiano.totale, tondo: true), nota: q.fuoriPiano.n.vero ? plurale(q.fuoriPiano.n, "spesa", "spese") : "nessuna", tono: q.fuoriPiano.n.vero ? nil : .successoLife)
            }

            CartaTitolo(titolo: corrente ? "Come sta andando il ciclo" : "Com’è andato il ciclo") {
                LineaCiclo(q: q, da: ciclo["da"].t)
                HStack {
                    LegendaCiclo()
                    Spacer()
                }
                if corrente, q.attendibile.vero {
                    Text("A questo ritmo arrivi a \(euro(q.stima, tondo: true)) su \(euro(q.budget, tondo: true)) di piano.").font(.footnote).foregroundStyle(Color.secondarioLife)
                }
            }

            CartaTitolo(titolo: "Per giorno della settimana", coda: sett.settimane.d > 0 ? "media di \(plurale(sett.settimane, "settimana", "settimane"))" : "ancora pochi giorni") {
                Colonne(valori: media, etichette: giorniBrevi, evidenzia: Array(top2))
            }

            if storico.count > 1 {
                CartaTitolo(titolo: "Ultimi cicli", coda: corrente ? "tratteggio: piano · chiaro: stima" : "tratteggio: piano") {
                    Colonne(valori: colonne, etichette: storico.map { $0.etichetta.t }, evidenzia: corrente ? [] : [storico.count - 1], retta: q.budget.d, stima: corrente ? storico.count - 1 : -1)
                }
            }

            if !cats.isEmpty {
                let massimo = max(1, cats.map { $0.totale.d }.max() ?? 1)
                CartaTitolo(titolo: "Dove vanno", coda: "sul ciclo scorso") {
                    ForEach(cats, id: \.self) { c in
                        Button { Fogli.s.apri(.categoria(c.catId.t, ciclo.indice.t)) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(c.nome.t).font(.subheadline).lineLimit(1)
                                    Spacer()
                                    Text(euro(c.totale, tondo: true)).font(.subheadline.weight(.medium)).monospacedDigit()
                                    Text(delta(c.delta)).font(.caption).monospacedDigit().foregroundStyle(coloreDelta(c.delta)).frame(width: 52, alignment: .trailing)
                                }
                                GeometryReader { g in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color(uiColor: .tertiarySystemFill))
                                        Capsule().fill(!c.delta.isNull && c.delta.d >= 25 ? accentoFinanze : Color.secondary).frame(width: g.size.width * c.totale.d / massimo)
                                    }
                                }
                                .frame(height: 6)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !note.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Titoletto(testo: "Cosa ho notato", icona: "sparkles", coloreIcona: viola)
                    ForEach(note, id: \.self) { CartaNotato(n: $0) }
                }
            }
        }
    }

    private func delta(_ d: J) -> String {
        if d.isNull { return "nuova" }
        let v = d.int ?? 0
        return v > 0 ? "▲ \(v)%" : v < 0 ? "▼ \(-v)%" : "="
    }
    private func coloreDelta(_ d: J) -> Color {
        if d.isNull { return .secondarioLife }
        return d.d > 0 ? arancioneAvviso : d.d < 0 ? .successoLife : .secondarioLife
    }
}

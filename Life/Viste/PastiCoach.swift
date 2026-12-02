import SwiftUI

// Il coach dell'alimentazione per il 5000, in cima a Pasti: il bersaglio di oggi (dalla seduta del
// Training), cosa fare e quando, com'è andata in un tocco, il peso a medie e la correzione proposta.
// Tutta la logica è in pasti/coach.js (la stessa di Windows).

@discardableResult
private func coach(_ f: String, _ a: J...) -> J { Logica.s.chiama("pasti.coach.\(f)", argomenti: a) }
private func virgola(_ v: Double, _ dec: Int = 1) -> String { String(format: "%.\(dec)f", v).replacingOccurrences(of: ".", with: ",") }
private func migliaia(_ v: Double) -> String { Logica.s.chiama("ui.numero", .num(v.rounded())).t }

private let iconaConsiglio = ["pesata": "⚖️", "vita": "📏", "test": "⏱️", "carbo": "🍝", "sera": "🌙", "alcol": "🚫", "riposo": "🥗", "colazione": "🥣", "gara": "🏁"]
private let macroCoach: [(k: String, nome: String, colore: Color)] = [
    ("p", "Proteine", Color(hex: "#FF6B6B")),
    ("c", "Carboidrati", Color(hex: "#FFD60A")),
    ("g", "Grassi", Color(hex: "#64D2FF")),
]

struct CoachPasti: View {
    let iso: String
    @ObservedObject private var logica = Logica.s
    @State private var peso = ""
    @FocusState private var pesoAttivo: Bool

    var body: some View {
        let _ = logica.versione
        let o = coach("oggi", .str(iso))
        let b = o.bersagli
        let tipo = coach("TIPI")[b.tipo.t]
        let a = coach("andamento", .str(iso))
        VStack(spacing: 12) {
            oggi(o: o, b: b, tipo: tipo)
            esiti
            pesoCarta(a: a, proposta: o.proposta)
        }
    }

    // MARK: Oggi

    private func oggi(o: J, b: J, tipo: J) -> some View {
        let colore = Color(hex: tipo.colore.str ?? "#8E8E93")
        let totale = max(1, b.p.d * 4 + b.c.d * 4 + b.g.d * 9)
        let adesso = String(Date().formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
        return Carta {
            HStack {
                Text(tipo.nome.t.uppercased()).font(.caption.weight(.bold)).foregroundStyle(colore)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(colore.opacity(0.18), in: Capsule())
                Spacer()
                Text(b.fase.nome.t).font(.caption).foregroundStyle(Color.secondarioLife)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(migliaia(b.kcal.d)).font(.system(size: 40, weight: .bold)).monospacedDigit()
                Text("kcal").font(.subheadline).foregroundStyle(Color.secondarioLife)
                Spacer()
                Text("media \(migliaia(b.base.d))").font(.caption).foregroundStyle(Color.secondarioLife).monospacedDigit()
            }
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(macroCoach, id: \.k) { m in
                        let k = m.k == "g" ? 9.0 : 4.0
                        Rectangle().fill(m.colore).frame(width: max(0, (g.size.width - 4) * b[m.k].d * k / totale))
                    }
                }
            }
            .frame(height: 8)
            .clipShape(Capsule())
            HStack {
                ForEach(macroCoach, id: \.k) { m in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.nome).font(.caption2).foregroundStyle(Color.secondarioLife)
                        Text("\(b[m.k].int ?? 0) g").font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            ForEach(Array(o.sedute.list.enumerated()), id: \.offset) { _, s in
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 2).fill(Color(hex: s.colore.str ?? "#8E8E93")).frame(width: 4, height: 18)
                    Text(s.titolo.t).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer()
                    Text(s.ora.t).font(.footnote).foregroundStyle(Color.secondarioLife).monospacedDigit()
                }
            }
            Text(tipo.perche.t).font(.footnote).foregroundStyle(Color.secondarioLife)
            let consigli = o.consigli.list
            if !consigli.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(consigli.enumerated()), id: \.offset) { i, c in
                        if i > 0 { Divider() }
                        HStack(alignment: .top, spacing: 10) {
                            Text(c.ora.t).font(.footnote).foregroundStyle(Color.secondarioLife).monospacedDigit().frame(width: 42, alignment: .leading)
                            Text(iconaConsiglio[c.tipo.t] ?? "•")
                            Text(c.testo.t).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 7)
                        .opacity(c.ora.t < adesso ? 0.5 : 1)
                    }
                }
            }
        }
    }

    // MARK: Com'è andata

    private var esiti: some View {
        Carta {
            Text("COM'È ANDATA").font(.caption.weight(.semibold)).foregroundStyle(Color.secondarioLife)
            riga(Tempo.piuGiorni(iso, -1), "Ieri")
            Divider()
            riga(iso, "Oggi")
            Text("Un tocco basta: il coach usa questi segni e il peso per le correzioni.").font(.caption).foregroundStyle(Color.terziarioLife)
        }
    }

    private func riga(_ g: String, _ nome: String) -> some View {
        let r = coach("giorno", .str(g))
        let esito = r.esito.str
        return VStack(alignment: .leading, spacing: 8) {
            Text(nome).font(.subheadline.weight(.semibold))
            HStack(spacing: 6) {
                ForEach([("linea", "In linea", "#30D158"), ("sopra", "Sopra", "#FF9500"), ("sotto", "Sotto", "#0A84FF")], id: \.0) { e in
                    chip(e.1, attivo: esito == e.0, colore: Color(hex: e.2)) {
                        coach("segnaGiorno", .str(g), ["esito": esito == e.0 ? J.null : J.str(e.0)])
                    }
                }
            }
            HStack(spacing: 6) {
                let col = r.colazione
                chip(col.isNull ? "Colazione" : col.vero ? "Colazione ✓" : "Colazione saltata", attivo: !col.isNull, colore: col.isNull || col.vero ? Color(hex: "#30D158") : Color(hex: "#FF453A")) {
                    let nuovo: J = col.isNull ? J.bool(true) : col.vero ? J.bool(false) : J.null
                    coach("segnaGiorno", .str(g), ["colazione": nuovo])
                }
                chip("Alcol", attivo: r.alcol.vero, colore: Color(hex: "#FF9500")) {
                    coach("segnaGiorno", .str(g), ["alcol": J.bool(!r.alcol.vero)])
                }
            }
        }
    }

    private func chip(_ testo: String, attivo: Bool, colore: Color, azione: @escaping () -> Void) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            azione()
        } label: {
            Text(testo).font(.footnote.weight(.medium))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .foregroundStyle(attivo ? Color.black : Color.primary)
                .background(attivo ? colore : Color(uiColor: .tertiarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: Peso

    private func pesoCarta(a: J, proposta: J) -> some View {
        let scarto = a.scarto.num
        return Carta {
            Text("PESO").font(.caption.weight(.semibold)).foregroundStyle(Color.secondarioLife)
            HStack(alignment: .top) {
                numero("Media settimana", a.ultima.isNull ? "—" : "\(virgola(a.ultima.media.d)) kg", nota: a.ultima.isNull ? "pesati lun e gio" : "\(a.ultima.pesate.int ?? 0) pesate")
                numero("Rispetto al piano", scarto.map { "\($0 > 0 ? "+" : "")\(virgola($0)) kg" } ?? "—", nota: a.previsto.isNull ? "" : "previsto \(virgola(a.previsto.d))",
                       colore: scarto.map { $0 <= 0.3 ? Color(hex: "#30D158") : $0 <= 0.8 ? Color(hex: "#FFD60A") : Color(hex: "#FF9500") })
            }
            HStack(alignment: .top) {
                numero("Velocità", a.velocita.num.map { "\($0 > 0 ? "+" : "")\(virgola($0, 2)) kg/sett" } ?? "—", nota: "buona: −0,2/−0,4")
                numero("A fine deficit", a.proiezione.num.map { "\(virgola($0)) kg" } ?? "—", nota: "obiettivo \(virgola(a.obiettivo.d, 0)) kg")
            }
            HStack(spacing: 8) {
                TextField("Pesata di oggi (kg)", text: $peso)
                    .keyboardType(.decimalPad)
                    .focused($pesoAttivo)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Button("Salva") {
                    let r = coach("segnaPeso", .str(peso), .str(iso))
                    if !r.isNull {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        peso = ""
                        pesoAttivo = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(peso.isEmpty)
            }
            if !proposta.isNull {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(proposta.delta.d > 0 ? "+" : "")\(proposta.delta.int ?? 0) kcal al giorno. ").font(.subheadline.weight(.semibold)) + Text(proposta.perche.t).font(.subheadline)
                    Button("Applica") { coach("applicaCorrezione", proposta.delta, proposta.perche) }
                        .buttonStyle(.borderedProminent)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background((proposta.delta.d < 0 ? Color(hex: "#FF9500") : Color(hex: "#0A84FF")).opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func numero(_ eti: String, _ valore: String, nota: String, colore: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(eti).font(.caption).foregroundStyle(Color.secondarioLife)
            Text(valore).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(colore ?? Color.primary)
            if !nota.isEmpty { Text(nota).font(.caption2).foregroundStyle(Color.terziarioLife) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

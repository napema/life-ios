import SwiftUI

/// Com'è andata una corsa, in parole: il verdetto, chiesto contro fatto, le fasi, l'andamento,
/// cosa non è andato e cosa fare la prossima volta. I numeri di Garmin stanno in fondo, chiusi.
/// Il contenuto lo prepara la logica (allenamenti/resoconto.js), qui si disegna soltanto.
struct ResocontoCorsaVista: View {
    let r: J
    var conNumeri = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            verdetto
            if r.corsa.isNull {
                EmptyView()
            } else {
                if conNumeri && !r.numeri.list.isEmpty { numeri }
                if !r.confronti.list.isEmpty { confronti }
                if !r.fasi.list.isEmpty { fasi }
                elenco("Com'è andata", r.andamento.list, icona: "text.alignleft", colore: Color.secondarioLife)
                elenco("Cosa è andato bene", r.bene.list, icona: "checkmark.circle.fill", colore: Color(hex: "#30D158"))
                elenco("Cosa non è andato", r.nonVa.list, icona: "exclamationmark.triangle.fill", colore: Color(hex: "#FF9F0A"))
                elenco("Per la prossima volta", r.consigli.list, icona: "lightbulb.fill", colore: Color(hex: "#0A84FF"))
                if !r.conGiri.vero && !r.seduta.isNull {
                    Text("Senza i giri dell'orologio il confronto è sulla corsa intera. Avviando la seduta mandata da Life, l'orologio fa un giro per ogni step e qui vedi ogni fase.")
                        .font(.caption).foregroundStyle(Color.secondarioLife)
                }
            }
        }
    }

    private var verdetto: some View {
        let col = Color(hex: r.verdetto.colore.str ?? "#8E8E93")
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: icona(r.verdetto.titolo.t)).foregroundStyle(col)
                Text(r.verdetto.titolo.t).font(.title3.weight(.bold))
            }
            Text(r.verdetto.frase.t).font(.subheadline)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(col.opacity(0.15), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var numeri: some View {
        HStack(spacing: 0) {
            ForEach(Array(r.numeri.list.enumerated()), id: \.offset) { _, n in
                VStack(spacing: 2) {
                    Text(n.valore.t).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    Text(n.nome.t).font(.caption2).foregroundStyle(Color.secondarioLife).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 12)
        .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var confronti: some View {
        scatola("Chiesto dal coach · fatto") {
            HStack {
                Text("").frame(width: 22)
                Text("").frame(maxWidth: .infinity, alignment: .leading)
                Text("CHIESTO").frame(width: 92, alignment: .trailing)
                Text("FATTO").frame(width: 100, alignment: .trailing)
            }
            .font(.caption2.weight(.semibold)).foregroundStyle(Color.secondarioLife)
            ForEach(Array(r.confronti.list.enumerated()), id: \.offset) { _, c in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        segno(c.esito.t).frame(width: 22)
                        Text(c.voce.t).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
                        Text(c.chiesto.t).font(.footnote).foregroundStyle(Color.secondarioLife).monospacedDigit()
                            .frame(width: 92, alignment: .trailing).lineLimit(1).minimumScaleFactor(0.7)
                        Text(c.fatto.t).font(.footnote.weight(.semibold)).monospacedDigit()
                            .frame(width: 100, alignment: .trailing).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    if let n = c.nota.str, !n.isEmpty {
                        Text(n).font(.caption2).foregroundStyle(Color.secondarioLife).padding(.leading, 30)
                    }
                }
            }
        }
    }

    private var fasi: some View {
        scatola("Fase per fase") {
            ForEach(Array(r.fasi.list.enumerated()), id: \.offset) { _, f in
                VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(f.nome.t).font(.subheadline.weight(.semibold))
                            Spacer()
                            segno(f.esito.t)
                        }
                        if !f.chiesto.t.isEmpty {
                            Text("Chiesto: \(f.chiesto.t)").font(.caption).foregroundStyle(Color.secondarioLife)
                        }
                        if !f.fatto.t.isEmpty {
                            Text("Fatto: \(f.fatto.t)").font(.caption).monospacedDigit()
                        }
                        if let n = f.nota.str, !n.isEmpty {
                            Text(n).font(.caption).foregroundStyle(coloreEsito(f.esito.t))
                        }
                }
                .padding(.leading, 14)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2).fill(coloreFase(f.intensita.t)).frame(width: 4)
                }
            }
        }
    }

    @ViewBuilder
    private func elenco(_ titolo: String, _ righe: [J], icona: String, colore: Color) -> some View {
        if !righe.isEmpty {
            scatola(titolo) {
                ForEach(Array(righe.enumerated()), id: \.offset) { _, t in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: icona).font(.caption).foregroundStyle(colore)
                        Text(t.t).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func scatola<C: View>(_ titolo: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(titolo.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(Color.secondarioLife)
            c()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func segno(_ esito: String) -> some View {
        let nome: String
        switch esito {
        case "ok": nome = "checkmark.circle.fill"
        case "attenzione": nome = "exclamationmark.circle.fill"
        case "fuori": nome = "xmark.circle.fill"
        default: nome = "info.circle"
        }
        return Image(systemName: nome).font(.footnote).foregroundStyle(coloreEsito(esito))
    }

    private func coloreEsito(_ e: String) -> Color {
        switch e {
        case "ok": return Color(hex: "#30D158")
        case "attenzione": return Color(hex: "#FFD60A")
        case "fuori": return Color(hex: "#FF453A")
        default: return Color.secondarioLife
        }
    }

    private func coloreFase(_ i: String) -> Color {
        switch i {
        case "warmup": return Color(hex: "#30B0C7")
        case "cooldown": return Color(hex: "#5E5CE6")
        case "interval": return Color(hex: "#FF453A")
        case "recovery", "rest": return Color(hex: "#8E8E93")
        default: return Color(hex: "#30D158")
        }
    }

    private func icona(_ titolo: String) -> String {
        switch titolo {
        case "Fatta come chiesto": return "checkmark.seal.fill"
        case "Corsa libera": return "figure.run"
        case "Nessuna corsa abbinata": return "clock.arrow.circlepath"
        case "Fuori dai parametri": return "xmark.octagon.fill"
        default: return "exclamationmark.triangle.fill"
        }
    }
}

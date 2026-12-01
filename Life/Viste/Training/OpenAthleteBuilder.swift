import SwiftUI

// OpenAthleteBuilder.swift — Porting nativo Liquid Glass del Session Builder e del ProfileChart di OpenAthlete.
// Mostra il profilo a barre di intensità/durata (con rampe per riscaldamento e defaticamento) e permette
// di costruire o modificare qualsiasi seduta strutturata (testo rapido o blocchi visivi) e inviarla a Garmin.

/// Grafico profilo intensità/durata stile OpenAthlete (`profile-chart.tsx`).
struct ProfileChartView: View {
    let profilo: J
    var altezza: CGFloat = 54

    /// I blocchi letti una volta sola (prima si rileggevano dal JSON a ogni disegno).
    private struct Blocco { let inizio: Double; let durata: Double; let livello: Double; let colore: Color; let forma: Int }

    var body: some View {
        let tot = max(1.0, profilo.totaleSec.d)
        let blocchi: [Blocco] = profilo.segmenti.list.map { s in
            let i = s.intensita.t
            return Blocco(inizio: s.startSec.d / tot, durata: s.durataSec.d / tot, livello: max(0.18, min(1.0, s.livello.d / 5.0)),
                          colore: Color(hex: s.colore.str ?? "#FF9500"), forma: i == "warmup" ? 1 : i == "cooldown" ? 2 : 0)
        }
        if blocchi.isEmpty {
            EmptyView()
        } else {
            // Un solo Canvas: si disegna in un colpo, niente viste per ogni blocco (era la causa degli scatti)
            Canvas { ctx, dim in
                let w = dim.width, h = dim.height
                for b in blocchi {
                    let x = CGFloat(b.inizio) * w
                    let sw = max(2, CGFloat(b.durata) * w - 1.5)
                    let bh = CGFloat(b.livello) * (h - 2)
                    var p = Path()
                    switch b.forma {
                    case 1:
                        p.move(to: CGPoint(x: x, y: h)); p.addLine(to: CGPoint(x: x, y: h - bh * 0.45))
                        p.addLine(to: CGPoint(x: x + sw, y: h - bh)); p.addLine(to: CGPoint(x: x + sw, y: h)); p.closeSubpath()
                    case 2:
                        p.move(to: CGPoint(x: x, y: h)); p.addLine(to: CGPoint(x: x, y: h - bh))
                        p.addLine(to: CGPoint(x: x + sw, y: h - bh * 0.45)); p.addLine(to: CGPoint(x: x + sw, y: h)); p.closeSubpath()
                    default:
                        p.addRoundedRect(in: CGRect(x: x, y: h - bh, width: sw, height: bh), cornerSize: CGSize(width: 3, height: 3))
                    }
                    ctx.fill(p, with: .color(b.colore))
                }
            }
            .frame(height: altezza)
        }
    }
}

/// Session Builder completo stile OpenAthlete: editor rapido + blocchi strutturati + stima km/durata/TSS.
struct FoglioSessionBuilder: View {
    let sedutaEsistente: J?
    let dataIniziale: String

    @Environment(\.dismiss) private var chiudi
    @State private var titolo: String
    @State private var testoRapido: String
    @State private var data: Date
    @State private var ora: String
    @State private var tapis: Bool
    @State private var inviaSubitoGarmin = false
    @State private var salvando = false

    init(seduta: J? = nil, dataIniziale: String = Tempo.oggi()) {
        self.sedutaEsistente = seduta
        self.dataIniziale = dataIniziale
        _titolo = State(initialValue: seduta?.titolo.t ?? "")
        _testoRapido = State(initialValue: seduta?.sottotitolo.t ?? "12' risc · 5x800m @ 4:15/km rec 2' · 8' defat")
        _data = State(initialValue: Tempo.istante(seduta?.data.str ?? dataIniziale, "12:00"))
        _ora = State(initialValue: seduta?.ora.str ?? "17:30")
        _tapis = State(initialValue: seduta?.tapis.vero ?? true)
    }

    private var passiLetti: J {
        tra("passi.leggiAllenamento", .str(testoRapido)).passi
    }

    private var profiloLive: J {
        tra("coach.profiloPassi", passiLetti)
    }

    var body: some View {
        let prof = profiloLive
        NavigationStack {
            Pagina {
                // Anteprima visiva live del ProfileChart di OpenAthlete!
                Blocco(eti: "Profilo seduta", etiDx: "\(prof.totaleMin.int ?? 0) min · \(String(format: "%.1f", prof.totaleKm.d).replacingOccurrences(of: ".", with: ",")) km · TSS ~\(prof.tssStimato.int ?? 0)") {
                    ProfileChartView(profilo: prof, altezza: 84)
                    if !prof.segmenti.list.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(Array(prof.segmenti.list.prefix(12).enumerated()), id: \.offset) { _, s in
                                    Text("\(s.nome.t)\(s.kmh.num != nil ? " · \(String(format: "%.1f", s.kmh.d).replacingOccurrences(of: ".", with: ",")) km/h" : "")")
                                        .font(.caption2.weight(.medium))
                                        .padding(.horizontal, 8).padding(.vertical, 4)
                                        .foregroundStyle(Color(hex: s.colore.str ?? "#FF9500"))
                                        .background(Color(hex: s.colore.str ?? "#FF9500").opacity(0.14), in: Capsule())
                                }
                            }
                        }
                    }
                }

                // Dettagli seduta
                Blocco(eti: "Dettagli") {
                    TextField("Titolo (es. Intervalli 5×800 m)", text: $titolo)
                        .font(.headline)
                        .padding(10)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                    DatePicker("Giorno", selection: $data, displayedComponents: .date)
                    Toggle("Sul tapis Precor (mostra km/h)", isOn: $tapis)
                }

                // Editor rapido testo (stile OpenAthlete Quick-Add)
                Blocco(eti: "Struttura blocchi", etiDx: "Sintassi rapida") {
                    TextEditor(text: $testoRapido)
                        .font(.system(.subheadline, design: .monospaced))
                        .frame(minHeight: 82)
                        .padding(8)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))

                    // Preset rapidi 1 tocco
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            presetBtn("Facile 35'", "35' Z2 @ 5:45/km + 4 allunghi da 20\"")
                            presetBtn("5×800 VO2", "12' risc · 5x800m @ 4:15/km rec 2' · 8' defat")
                            presetBtn("3×8' Soglia", "12' risc · 3x8' @ 4:35/km rec 2' · 8' defat")
                            presetBtn("Lungo 10 km", "10 km @ 5:35/km")
                            presetBtn("Test 3000m", "15' risc · 3 km @ 4:10/km · 10' defat")
                        }
                    }
                }

                Toggle("Invia subito a Garmin (Intervals.icu)", isOn: $inviaSubitoGarmin)
                    .padding(14)
                    .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                PulsantePieno(testo: salvando ? "Salvataggio…" : "Salva nel piano", colore: Color(hex: "#FF453A"), icona: "checkmark") {
                    salva()
                }
                .disabled(salvando || testoRapido.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .navigationTitle(sedutaEsistente != nil ? "Modifica seduta" : "Session Builder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { chiudi() } }
            }
        }
    }

    private func presetBtn(_ label: String, _ testo: String) -> some View {
        Button(label) {
            tocco()
            testoRapido = testo
            if titolo.isEmpty { titolo = label }
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
        .buttonStyle(.plain)
    }

    private func salva() {
        salvando = true
        let nome = titolo.trimmingCharacters(in: .whitespaces).isEmpty ? "Corsa strutturata" : titolo.trimmingCharacters(in: .whitespaces)
        let dataISO = Tempo.dataRoma(data)
        let prof = profiloLive
        var payload: [String: J] = [
            "data": .str(dataISO),
            "ora": .str(ora),
            "tipo": .str("corsa"),
            "titolo": .str(nome),
            "sottotitolo": .str(testoRapido),
            "km": .num(prof.totaleKm.d),
            "minuti": .n(prof.totaleMin.int ?? 45),
            "tapis": .bool(tapis),
            "passi": passiLetti,
            "mobilita": ["titolo": "Anche, caviglie e collo", "minuti": 10, "tipo": "post-corsa"],
        ]
        if let id = sedutaEsistente?.id.str { payload["id"] = .str(id) }
        let nuovoId = tra("coach.salvaSeduta", J.obj(payload)).t
        payload["id"] = .str(nuovoId)

        if inviaSubitoGarmin {
            let sedJ = J.obj(payload)
            Task {
                let esito = await GarminBridge.inviaSeduta(sedJ)
                await MainActor.run {
                    salvando = false
                    avviso(esito.messaggio, errore: !esito.ok)
                    chiudi()
                }
            }
        } else {
            salvando = false
            avviso("«\(nome)» salvata nel piano.")
            chiudi()
        }
    }
}

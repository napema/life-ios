import SwiftUI

// CoachFogli.swift — Import piano da Claude Chat (JSON), Check-in domenicale (1 minuto) + Report per Claude,
// e registrazione Test corsa (3000m / 5000m) che ricalcola tutti i ritmi e le velocità tapis Precor.

struct FoglioCoachImport: View {
    @Environment(\.dismiss) private var chiudi
    @State private var testo = ""

    var body: some View {
        NavigationStack {
            Pagina {
                Blocco(eti: "Dal coach (Claude Chat)") {
                    Text("Copia il prompt qui sotto e incollalo nella chat con Claude: ti darà il piano della settimana in JSON pronto da incollare qui. Aggiorna corse, passi tapis km/h, palestra, versioni minime e mobilità.")
                        .font(.footnote)
                        .foregroundStyle(Color.secondarioLife)
                    PulsantePieno(testo: "Copia prompt per Claude", colore: Color(hex: "#0A84FF"), icona: "doc.on.doc") {
                        UIPasteboard.general.string = tra("coach.PROMPT_COACH").t
                        avviso("Prompt copiato! Incollalo nella chat con Claude.")
                    }
                }

                Sezione("Incolla il JSON di Claude") {
                    TextEditor(text: $testo)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 170)
                        .padding(10)
                        .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                PulsantePieno(testo: "Importa piano", colore: Color(hex: "#FF453A"), icona: "square.and.arrow.down") {
                    let res = tra("coach.importaDaCoach", .str(testo))
                    if res.ok.vero {
                        avviso("Importate \(res.importate.int ?? 0) sedute nel piano.")
                        chiudi()
                    } else {
                        avviso(res.errore.str ?? "Errore nell'import.", errore: true)
                    }
                }
                .disabled(testo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    tocco()
                    let res = tra("coach.creaSettimanaEsempio")
                    if res.ok.vero {
                        avviso("Caricata settimana tipo Sub-20 (spalla-safe).")
                        chiudi()
                    }
                } label: {
                    Text("Oppure carica subito la settimana tipo Sub-20")
                        .font(.footnote.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
            }
            .navigationTitle("Importa da Claude")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { chiudi() } }
            }
        }
    }
}

struct FoglioCheckin: View {
    @Environment(\.dismiss) private var chiudi
    @State private var peso = ""
    @State private var vita = ""
    @State private var sonnoOre = ""
    @State private var sonno = 3
    @State private var fatica = 3
    @State private var dolore = 0
    @State private var zonaDolore = ""
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Pagina {
                Blocco(eti: "Misure (a digiuno)") {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Peso (kg)").font(.caption).foregroundStyle(Color.secondarioLife)
                            TextField("es. 76,5", text: $peso)
                                .keyboardType(.decimalPad)
                                .font(.title3.weight(.semibold)).monospacedDigit()
                                .padding(10)
                                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Vita (cm)").font(.caption).foregroundStyle(Color.secondarioLife)
                            TextField("es. 84", text: $vita)
                                .keyboardType(.decimalPad)
                                .font(.title3.weight(.semibold)).monospacedDigit()
                                .padding(10)
                                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }

                Blocco(eti: "Sonno di stanotte") {
                    TextField("Ore dormite, es. 7,5", text: $sonnoOre)
                        .keyboardType(.decimalPad)
                        .font(.title3.weight(.semibold)).monospacedDigit()
                        .padding(10)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                    Text("Sotto le 6 ore la qualità di oggi diventa facile.").font(.caption).foregroundStyle(Color.secondarioLife)
                }

                Blocco(eti: "Come stai questa settimana?") {
                    scala("Sonno (1 pessimo · 5 ottimo)", valore: $sonno, range: 1...5)
                    scala("Fatica (1 fresco · 5 distrutto)", valore: $fatica, range: 1...5)
                    scala("Dolore (0 nessuno · 5 forte)", valore: $dolore, range: 0...5)
                    if dolore > 0 {
                        TextField("Dove? (es. spalla destra, polpaccio)", text: $zonaDolore)
                            .padding(10)
                            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                    }
                    TextField("Note per Claude (es. settimana pesante, freddo…)", text: $note, axis: .vertical)
                        .lineLimit(2...4)
                        .padding(10)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                }

                PulsantePieno(testo: "Salva e copia report per Claude", colore: Color(hex: "#30D158"), icona: "doc.on.doc") {
                    salva()
                    UIPasteboard.general.string = tra("coach.esportaRiepilogoCoach").t
                    avviso("Check-in salvato e report copiato per Claude!")
                    chiudi()
                }
            }
            .navigationTitle("Check-in domenicale")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { chiudi() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") {
                        salva()
                        avviso("Check-in salvato.")
                        chiudi()
                    }
                }
            }
        }
    }

    private func scala(_ eti: String, valore: Binding<Int>, range: ClosedRange<Int>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(eti).font(.caption).foregroundStyle(Color.secondarioLife)
            HStack(spacing: 6) {
                ForEach(Array(range), id: \.self) { n in
                    Button("\(n)") {
                        tocco()
                        valore.wrappedValue = n
                    }
                    .font(.subheadline.weight(valore.wrappedValue == n ? .bold : .regular))
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .foregroundStyle(valore.wrappedValue == n ? .white : Color.primary)
                    .background(valore.wrappedValue == n ? Color(hex: "#FF453A") : Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func salva() {
        tra("coach.salvaCheckin", [
            "pesoKg": .str(peso),
            "vitaCm": .str(vita),
            "sonnoOre": .str(sonnoOre),
            "sonno": .n(sonno),
            "fatica": .n(fatica),
            "dolore": .n(dolore),
            "zonaDolore": .str(zonaDolore),
            "note": .str(note),
        ])
    }
}

struct FoglioTestCorsa: View {
    @Environment(\.dismiss) private var chiudi
    @State private var distanza = 3000
    @State private var test = "T0"
    @State private var minuti = "12"
    @State private var secondi = "30"

    var body: some View {
        NavigationStack {
            Pagina {
                Blocco(eti: "Registra risultato test") {
                    Text("Dal risultato del test sui 3000 m o 5000 m Life ricalcola automaticamente la tua previsione sui 5 km e aggiorna tutti i ritmi (passo/km e velocità km/h del tapis Precor).")
                        .font(.footnote).foregroundStyle(Color.secondarioLife)
                    Picker("Test", selection: $test) {
                        ForEach(["T0", "T1", "T2", "T3"], id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: test) { _, t in distanza = t == "T3" ? 5000 : 3000 }
                    Text(test == "T3" ? "5000 m · semaforo ≤ 20:25" : "3000 m · semaforo ≤ \(["T0": "12:30", "T1": "12:15", "T2": "12:05"][test] ?? "")").font(.caption).foregroundStyle(Color.secondarioLife)

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Minuti").font(.caption).foregroundStyle(Color.secondarioLife)
                            TextField("12", text: $minuti).keyboardType(.numberPad)
                                .font(.title2.weight(.bold)).monospacedDigit()
                                .padding(10)
                                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Secondi").font(.caption).foregroundStyle(Color.secondarioLife)
                            TextField("30", text: $secondi).keyboardType(.numberPad)
                                .font(.title2.weight(.bold)).monospacedDigit()
                                .padding(10)
                                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }

                    PulsantePieno(testo: "Aggiorna ritmi e proiezione 5K", colore: Color(hex: "#FF453A"), icona: "stopwatch") {
                        let tot = (Int(minuti) ?? 0) * 60 + (Int(secondi) ?? 0)
                        guard tot >= 300 else { return avviso("Inserisci un tempo valido.", errore: true) }
                        let res = tra("regole.registraTestV2", ["metri": .n(distanza), "secondi": .n(tot), "data": .str(Tempo.oggi()), "test": .str(test)])
                        let sem = res.semaforo
                        let colore = ["verde": "🟢", "giallo": "🟡", "rosso": "🔴"][sem.colore.t] ?? ""
                        avviso("VDOT \(res.vdot.t) · 5000 previsto \(res.previsione5k.t) · \(colore) \(sem.isNull ? "" : "soglia \(sem.soglia.t)") · \(res.aggiornate.int ?? 0) sedute ricalcolate")
                        Notifiche.s.riprogramma()
                        chiudi()
                    }
                }
            }
            .navigationTitle("Nuovo Test")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { chiudi() } }
            }
        }
        .presentationDetents([.medium])
    }
}

import SwiftUI
import Charts

// OpenGymScreens.swift — Porting completo in stile Liquid Glass dei moduli chiave di OpenGym:
// 1. Mappa Recupero Muscolare (recovery.js: decadimento esponenziale 24h/30h/48h da palestra + corsa)
// 2. Editor Routine (Plan.jsx / RoutineEdit.jsx: crea, modifica, assegna giorni, scegli esercizi)
// 3. Libreria 478 Esercizi in Italiano (Library.jsx: ricerca, filtri, istruzioni, grafico 1RM)
// 4. Strumenti Palestra (Tools.jsx: Calcolatore Dischi Bilanciere, 1RM Epley, Rampa Riscaldamento)

/// Mappa visiva del recupero muscolare stile OpenGym (`recovery.js`).
struct CartaRecuperoMuscoli: View {
    let recupero: [J]

    var body: some View {
        Blocco(eti: "Recupero muscolare", etiDx: "Palestra + Corsa") {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(recupero, id: \.id) { m in
                    let col = Color(hex: m.colore.str ?? "#30D158")
                    let perc = m.percPronto.int ?? 100
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(m.id.t).font(.caption.weight(.semibold)).lineLimit(1)
                            Spacer()
                            Text("\(perc)%").font(.caption2.weight(.bold)).monospacedDigit().foregroundStyle(col)
                        }
                        Barra(valore: Double(perc) / 100.0, colore: col, altezza: 5)
                    }
                    .padding(10)
                    .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
            }
        }
    }
}

/// Libreria completa 478 esercizi OpenGym in italiano con ricerca, filtri, istruzioni e grafico 1RM.
struct VistaLibreriaEsercizi: View {
    @Environment(\.dismiss) private var chiudi
    @State private var cerca = ""
    @State private var gruppo = "Tutti"
    @State private var soloSicuri = true
    @State private var dettaglio: J? = nil

    private let gruppi = ["Tutti", "Gambe", "Polpacci", "Core", "Schiena", "Petto", "Spalle", "Braccia", "Cardio", "Full Body"]

    var body: some View {
        let lista = tra("coach.catalogoEsercizi", ["soloSicuri": .bool(soloSicuri), "gruppo": .str(gruppo), "cerca": .str(cerca)]).list
        NavigationStack {
            List {
                Section {
                    Toggle("Protezione spalla destra", isOn: $soloSicuri)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(gruppi, id: \.self) { g in
                                Pillola(testo: g, attiva: gruppo == g, colore: Color(hex: "#FF453A")) { gruppo = g }
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }
                Section("Catalogo OpenGym (\(lista.count) esercizi)") {
                    ForEach(lista.prefix(120), id: \.id) { e in
                        Button {
                            dettaglio = e
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(e.nome.t).font(.subheadline.weight(.medium)).foregroundStyle(Color.primary)
                                        if e.isometrico.vero {
                                            Text("Tempo").font(.caption2.weight(.semibold)).foregroundStyle(Color(hex: "#0A84FF"))
                                                .padding(.horizontal, 5).padding(.vertical, 1)
                                                .background(Color(hex: "#0A84FF").opacity(0.14), in: Capsule())
                                        }
                                        if e.rischioSpalla.vero {
                                            Text("Spalla").font(.caption2.weight(.semibold)).foregroundStyle(Color(hex: "#FF9500"))
                                                .padding(.horizontal, 5).padding(.vertical, 1)
                                                .background(Color(hex: "#FF9500").opacity(0.16), in: Capsule())
                                        }
                                    }
                                    Text("\(e.gruppo.t) · \(e.attrezzo.t)").font(.caption).foregroundStyle(Color.secondarioLife)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Color.terziarioLife)
                            }
                        }
                    }
                }
            }
            .fondoLife()
            .searchable(text: $cerca, prompt: "Cerca fra 478 esercizi in italiano")
            .navigationTitle("Libreria esercizi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { chiudi() } } }
            .sheet(item: Binding(get: { dettaglio.map { IdJ(j: $0) } }, set: { dettaglio = $0?.j })) { item in
                DettaglioEsercizio(e: item.j)
            }
        }
    }
}

private struct IdJ: Identifiable {
    let j: J
    var id: String { j.id.t }
}

struct DettaglioEsercizio: View {
    let e: J
    @Environment(\.dismiss) private var chiudi

    var body: some View {
        let rec = tra("coach.recordEsercizio", e.nome)
        let storia = rec.storico.list
        NavigationStack {
            Pagina {
                Blocco(eti: e.gruppo.t, etiDx: e.attrezzo.t) {
                    Text(e.nome.t).font(.title3.weight(.bold))
                    if !e.istruzioni.t.isEmpty {
                        Text(e.istruzioni.t).font(.subheadline).foregroundStyle(Color.secondarioLife)
                    }
                    HStack(spacing: 12) {
                        Dato(etichetta: "Max peso", valore: rec.maxKg.d > 0 ? "\(String(format: "%.1f", rec.maxKg.d).replacingOccurrences(of: ".0", with: "")) kg" : "—")
                        Dato(etichetta: "1RM stimato", valore: rec.max1RM.d > 0 ? "\(String(format: "%.1f", rec.max1RM.d).replacingOccurrences(of: ".0", with: "")) kg" : "—")
                        Dato(etichetta: "Sedute", valore: "\(rec.sedute.int ?? 0)")
                    }
                }

                if storia.count >= 2 {
                    Sezione("Progressione 1RM") {
                        Carta {
                            Chart {
                                ForEach(Array(storia.enumerated()), id: \.offset) { idx, pt in
                                    LineMark(x: .value("Seduta", idx), y: .value("1RM", pt.best1RM.d))
                                        .foregroundStyle(Color(hex: "#FF453A"))
                                    PointMark(x: .value("Seduta", idx), y: .value("1RM", pt.best1RM.d))
                                        .foregroundStyle(Color(hex: "#FF453A"))
                                }
                            }
                            .chartXAxis(.hidden)
                            .frame(height: 150)
                        }
                    }
                }
            }
            .navigationTitle("Esercizio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Chiudi") { chiudi() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Editor Routine stile OpenGym (`RoutineEdit.jsx`).
struct FoglioRoutineEdit: View {
    let routine: J?
    @Environment(\.dismiss) private var chiudi
    @State private var nome: String
    @State private var giorni: Set<Int>
    @State private var esercizi: [(nome: String, serie: Int, rip: String, rec: Int)]
    @State private var mostraSelettore = false

    init(routine: J? = nil) {
        self.routine = routine
        _nome = State(initialValue: routine?.nome.t ?? "")
        _giorni = State(initialValue: Set(routine?.giorni.list.compactMap(\.int) ?? []))
        _esercizi = State(initialValue: (routine?.esercizi.list ?? []).map {
            (nome: $0.nome.t, serie: $0.serieTarget.int ?? 3, rip: $0.ripTarget.str ?? "10", rec: $0.recuperoSec.int ?? 90)
        })
    }

    var body: some View {
        NavigationStack {
            Pagina {
                Blocco(eti: "Routine") {
                    TextField("Nome (es. Gambe & Core)", text: $nome)
                        .font(.headline)
                        .padding(10)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                    Text("Giorni della settimana").font(.caption).foregroundStyle(Color.secondarioLife)
                    HStack(spacing: 6) {
                        ForEach(1...7, id: \.self) { g in
                            let on = giorni.contains(g)
                            Button(["L", "M", "M", "G", "V", "S", "D"][g - 1]) {
                                tocco()
                                if on { giorni.remove(g) } else { giorni.insert(g) }
                            }
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .foregroundStyle(on ? .white : Color.secondarioLife)
                            .background(on ? Color(hex: "#FF453A") : Color(uiColor: .tertiarySystemFill), in: Circle())
                            .buttonStyle(.plain)
                        }
                    }
                }

                Sezione("Esercizi (\(esercizi.count))") {
                    Carta(padding: 10) {
                        if esercizi.isEmpty {
                            Text("Aggiungi esercizi dal catalogo OpenGym.").font(.footnote).foregroundStyle(Color.secondarioLife)
                        }
                        ForEach(esercizi.indices, id: \.self) { i in
                            if i > 0 { Divider() }
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(esercizi[i].nome).font(.subheadline.weight(.medium))
                                    Text("\(esercizi[i].serie) serie × \(esercizi[i].rip) · rec \(esercizi[i].rec)s").font(.caption).foregroundStyle(Color.secondarioLife)
                                }
                                Spacer()
                                Stepper("", value: $esercizi[i].serie, in: 1...8).labelsHidden()
                                Button { esercizi.remove(at: i) } label: { Image(systemName: "trash").foregroundStyle(Color.pericoloLife) }.buttonStyle(.plain)
                            }
                        }
                        PulsantePieno(testo: "Aggiungi esercizio", colore: Disciplina.accento, icona: "plus") { mostraSelettore = true }
                    }
                }

                if let id = routine?.id.str {
                    Button("Elimina routine", role: .destructive) {
                        tra("coach.eliminaRoutine", .str(id))
                        chiudi()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle(routine != nil ? "Modifica routine" : "Nuova routine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { chiudi() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") {
                        var rec: [String: J] = [
                            "nome": .str(nome.trimmingCharacters(in: .whitespaces).isEmpty ? "Routine" : nome.trimmingCharacters(in: .whitespaces)),
                            "giorni": .arr(giorni.sorted().map { .n($0) }),
                            "esercizi": .arr(esercizi.map { ["nome": .str($0.nome), "serieTarget": .n($0.serie), "ripTarget": .str($0.rip), "recuperoSec": .n($0.rec)] }),
                        ]
                        if let id = routine?.id.str { rec["id"] = .str(id) }
                        tra("coach.salvaRoutine", J.obj(rec))
                        avviso("Routine salvata.")
                        chiudi()
                    }
                    .disabled(esercizi.isEmpty)
                }
            }
            .sheet(isPresented: $mostraSelettore) {
                SelettoreEsercizio { n, rec in esercizi.append((nome: n, serie: 3, rip: "10", rec: rec)) }
            }
        }
    }
}

/// Strumenti OpenGym (`Tools.jsx`): Calcolatore Dischi Bilanciere, 1RM Epley e Rampa di Riscaldamento.
struct FoglioStrumentiPalestra: View {
    @Environment(\.dismiss) private var chiudi
    @State private var pesoDischi = "80"
    @State private var bilanciere = 20.0
    @State private var peso1RM = "70"
    @State private var rip1RM = "8"

    var body: some View {
        let kgD = Double(pesoDischi.replacingOccurrences(of: ",", with: ".")) ?? 0
        let dischi = tra("coach.calcolaDischi", .num(kgD), .num(bilanciere))
        let risc = tra("coach.generaRiscaldamento", .num(kgD), .num(bilanciere)).list
        let k1 = Double(peso1RM.replacingOccurrences(of: ",", with: ".")) ?? 0
        let r1 = Int(rip1RM) ?? 0
        let rm = tra("coach.epley1RM", .num(k1), .n(r1)).d

        NavigationStack {
            Pagina {
                // Calcolatore Dischi + Rampa Riscaldamento
                Blocco(eti: "Calcolatore dischi & riscaldamento") {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Peso totale (kg)").font(.caption).foregroundStyle(Color.secondarioLife)
                            TextField("80", text: $pesoDischi).keyboardType(.decimalPad)
                                .font(.title2.weight(.bold)).monospacedDigit()
                                .padding(10)
                                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Bilanciere").font(.caption).foregroundStyle(Color.secondarioLife)
                            Picker("Barra", selection: $bilanciere) {
                                Text("20 kg").tag(20.0)
                                Text("15 kg").tag(15.0)
                                Text("10 kg").tag(10.0)
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    Text(dischi.testo.t).font(.headline).foregroundStyle(Disciplina.accento)

                    if !dischi.perLato.list.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(Array(dischi.perLato.list.enumerated()), id: \.offset) { _, p in
                                ForEach(0..<(p.n.int ?? 1), id: \.self) { _ in
                                    Text(String(format: "%.1f", p.kg.d).replacingOccurrences(of: ".0", with: ""))
                                        .font(.caption.weight(.bold)).monospacedDigit()
                                        .foregroundStyle(.white)
                                        .frame(width: 34, height: max(30, CGFloat(24 + p.kg.d * 1.4)))
                                        .background(coloreDisco(p.kg.d), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    if !risc.isEmpty {
                        Divider()
                        Text("Rampa di riscaldamento suggerita").font(.caption.weight(.semibold)).foregroundStyle(Color.secondarioLife)
                        HStack(spacing: 6) {
                            ForEach(Array(risc.enumerated()), id: \.offset) { _, s in
                                VStack(spacing: 2) {
                                    Text("\(String(format: "%.1f", s.kg.d).replacingOccurrences(of: ".0", with: "")) kg").font(.caption.weight(.bold)).monospacedDigit()
                                    Text("× \(s.rip.int ?? 0)").font(.caption2).foregroundStyle(Color.secondarioLife)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }

                // Calcolatore 1RM Epley
                Blocco(eti: "Calcolatore 1RM (Epley)") {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Peso (kg)").font(.caption).foregroundStyle(Color.secondarioLife)
                            TextField("70", text: $peso1RM).keyboardType(.decimalPad)
                                .font(.title3.weight(.bold)).monospacedDigit()
                                .padding(10)
                                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Ripetizioni").font(.caption).foregroundStyle(Color.secondarioLife)
                            TextField("8", text: $rip1RM).keyboardType(.numberPad)
                                .font(.title3.weight(.bold)).monospacedDigit()
                                .padding(10)
                                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    if rm > 0 {
                        Text("1RM stimato: \(String(format: "%.1f", rm).replacingOccurrences(of: ".", with: ",")) kg")
                            .font(.title3.weight(.bold)).foregroundStyle(Color(hex: "#FF453A"))
                        HStack(spacing: 6) {
                            ForEach([90, 85, 80, 75, 70], id: \.self) { pct in
                                VStack(spacing: 2) {
                                    Text("\(pct)%").font(.caption2).foregroundStyle(Color.secondarioLife)
                                    Text("\(Int((rm * Double(pct) / 100.0).rounded()))").font(.caption.weight(.bold)).monospacedDigit()
                                }
                                .frame(maxWidth: .infinity).padding(.vertical, 6)
                                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }
            }
            .navigationTitle("Strumenti Palestra")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { chiudi() } } }
        }
    }

    private func coloreDisco(_ kg: Double) -> Color {
        if kg >= 25 { return Color(hex: "#FF453A") }
        if kg >= 20 { return Color(hex: "#0A84FF") }
        if kg >= 15 { return Color(hex: "#FFD60A") }
        if kg >= 10 { return Color(hex: "#30D158") }
        return Color(uiColor: .systemGray)
    }
}

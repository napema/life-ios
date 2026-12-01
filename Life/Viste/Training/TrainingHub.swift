import SwiftUI
import Charts

// TrainingHub.swift — Unione completa di OpenAthlete (corsa, Session Builder, ProfileChart, PMC CTL/ATL/TSB,
// conformità TrainingPeaks, sync Garmin Personal API + Intervals.icu) + OpenGym (libreria 478 esercizi IT,
// recupero muscolare esponenziale, routine editor, player palestra crash-safe con dischi/warmup/PR/timer) +
// Mobilità 10 min integrata nel flusso, tutto in stile nativo iOS 26/27 Liquid Glass.

struct SedutaAperta: Identifiable {
    let s: J
    let minima: Bool
    var id: String { "\(s.id.t)-\(minima)" }
}

struct PalestraAperta: Identifiable {
    let s: J?
    let titolo: String
    let minima: Bool
    var id = UUID().uuidString
}

struct BuilderAperto: Identifiable {
    let s: J?
    let data: String
    var id = UUID().uuidString
}

struct RoutineAperta: Identifiable {
    let r: J?
    var id = UUID().uuidString
}

struct FileFITCondiviso: Identifiable {
    let url: URL
    var id: String { url.path }
}

struct TrainingHubView: View {
    let scheda: String

    @ObservedObject private var logica = Logica.s
    @State private var offsetSettimana = 0
    @State private var playerCorsa: SedutaAperta?
    @State private var playerPalestra: PalestraAperta?
    @State private var playerMobilita: IdTesto?
    @State private var builderAperto: BuilderAperto?
    @State private var routineAperta: RoutineAperta?
    @State private var mostraLibreria = false
    @State private var mostraStrumenti = false
    @State private var mostraImportCoach = false
    @State private var mostraCheckin = false
    @State private var mostraGarmin = false
    @State private var mostraTest = false
    @State private var mostraImpostazioni = false
    @State private var corsaAperta: IdTesto?
    @State private var fitFile: FileFITCondiviso?
    @State private var invioGarminId: String? = nil
    @State private var syncCorseInCorso = false

    private let accento = Color(hex: "#FF453A")
    private let cianoMob = Color(hex: "#30B0C7")
    private let verde = Color(hex: "#30D158")
    private let giallo = Color(hex: "#FFD60A")
    private let arancio = Color(hex: "#FF9500")
    private let blu = Color(hex: "#0A84FF")

    private var titoloNav: String {
        switch scheda {
        case "piano": return "Piano"
        case "palestra": return "Palestra"
        case "andamento": return "Andamento"
        default: return "Training"
        }
    }

    var body: some View {
        let _ = logica.versione
        let q = tra("coach.quadroV2", .str(Tempo.oggi()), .n(offsetSettimana))
        return Pagina {
            switch scheda {
            case "piano": vistaPiano(q)
            case "palestra": vistaPalestra(q)
            case "andamento": vistaAndamento(q)
            default: vistaOggi(q)
            }
        }
        .navigationTitle(titoloNav)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    tocco()
                    mostraGarmin = true
                } label: {
                    Image(systemName: "applewatch.radiowaves.left.and.right")
                }
                .accessibilityLabel("Sync Garmin")

                Menu {
                    Button { builderAperto = BuilderAperto(s: nil, data: Tempo.oggi()) } label: { Label("Nuova corsa (Session Builder)", systemImage: "slider.horizontal.below.rectangle") }
                    Button { mostraImportCoach = true } label: { Label("Importa piano da Claude", systemImage: "sparkles") }
                    Button { mostraCheckin = true } label: { Label("Check-in domenicale", systemImage: "heart.text.square") }
                    Button {
                        UIPasteboard.general.string = tra("coach.esportaRiepilogoCoach").t
                        avviso("Report settimanale copiato per Claude.")
                    } label: { Label("Copia report per Claude", systemImage: "doc.on.doc") }
                    Divider()
                    Button { mostraLibreria = true } label: { Label("Libreria 478 esercizi", systemImage: "books.vertical") }
                    Button { mostraStrumenti = true } label: { Label("Dischi, 1RM & Riscaldamento", systemImage: "wrench.and.screwdriver") }
                    Button { mostraTest = true } label: { Label("Registra test 3000m / 5000m", systemImage: "stopwatch") }
                    Button { mostraImpostazioni = true } label: { Label("Impostazioni e zone FC", systemImage: "gearshape") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .fullScreenCover(item: $playerCorsa) { p in
            PlayerCorsa(seduta: p.s, minima: p.minima) { tipoMob in
                playerMobilita = IdTesto(id: tipoMob)
            }
        }
        .fullScreenCover(item: $playerPalestra) { p in
            PlayerPalestra(seduta: p.s, titoloIniziale: p.titolo, minima: p.minima) { tipoMob in
                playerMobilita = IdTesto(id: tipoMob)
            }
        }
        .fullScreenCover(item: $playerMobilita) { m in
            PlayerMobilita(tipo: m.id)
        }
        .sheet(item: $builderAperto) { b in FoglioSessionBuilder(seduta: b.s, dataIniziale: b.data) }
        .sheet(item: $routineAperta) { r in FoglioRoutineEdit(routine: r.r) }
        .sheet(isPresented: $mostraLibreria) { VistaLibreriaEsercizi() }
        .sheet(isPresented: $mostraStrumenti) { FoglioStrumentiPalestra() }
        .sheet(isPresented: $mostraImportCoach) { FoglioCoachImport() }
        .sheet(isPresented: $mostraCheckin) { FoglioCheckin() }
        .sheet(isPresented: $mostraGarmin) { FoglioGarminSync() }
        .sheet(isPresented: $mostraTest) { FoglioTestCorsa() }
        .sheet(isPresented: $mostraImpostazioni) {
            NavigationStack {
                Pagina {
                    sezioneLimitazioni(q)
                    ImpostazioniTraining()
                }
                .navigationTitle("Impostazioni")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { mostraImpostazioni = false } } }
            }
        }
        .sheet(item: $corsaAperta) { c in FoglioCorsa(id: c.id) }
        .sheet(item: $fitFile) { f in CondividiFile(url: f.url) }
    }

    // MARK: - Tab 1: OGGI

    @ViewBuilder
    private func vistaOggi(_ q: J) -> some View {
        let seduteOggi = q.seduteOggi.list
        let bozza = BozzaStore.carica()

        if let bozza, !bozza.esercizi.isEmpty {
            Blocco(eti: "Seduta in corso", etiDx: "Riprendi", tono: accento) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(bozza.titolo).font(.headline)
                        Text("\(bozza.esercizi.count) esercizi salvati offline").font(.caption).foregroundStyle(Color.secondarioLife)
                    }
                    Spacer()
                    Button("Riprendi") {
                        playerPalestra = PalestraAperta(s: nil, titolo: bozza.titolo, minima: bozza.minima)
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(accento, in: Capsule())
                }
            }
        }

        if !seduteOggi.isEmpty {
            ForEach(seduteOggi, id: \.id) { s in
                cardSedutaOggi(s)
            }
        } else if q.settimana.giorni.list.flatMap(\.sedute.list).isEmpty {
            Carta {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Piano TrainingPeaks / OpenAthlete", systemImage: "sparkles").font(.headline).foregroundStyle(accento)
                    Text("Importa il piano JSON da Claude Chat, crea una corsa col Session Builder, oppure carica la settimana tipo Sub-20 spalla-safe.")
                        .font(.subheadline).foregroundStyle(Color.secondarioLife)
                    PulsantePieno(testo: "Importa piano da Claude", colore: accento, icona: "square.and.arrow.down") { mostraImportCoach = true }
                    HStack(spacing: 8) {
                        PulsantePieno(testo: "Settimana Sub-20", colore: blu, icona: "bolt.fill") {
                            _ = tra("coach.creaSettimanaEsempio")
                            avviso("Settimana Sub-20 caricata!")
                        }
                        PulsantePieno(testo: "Session Builder", colore: Color(uiColor: .systemGray), icona: "slider.horizontal.below.rectangle") {
                            builderAperto = BuilderAperto(s: nil, data: Tempo.oggi())
                        }
                    }
                }
            }
        } else {
            Blocco(eti: "Oggi", etiDx: "Recupero") {
                Text("Giorno di recupero. Puoi fare 10 minuti di mobilità o anticipare la prossima seduta.")
                    .font(.subheadline).foregroundStyle(Color.secondarioLife)
                if !q.prossima.isNull {
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("PROSSIMA · \(Tempo.breve(q.prossima.data.t).uppercased())").font(.caption2.weight(.semibold)).foregroundStyle(Color.secondarioLife)
                            Text(q.prossima.titolo.t).font(.subheadline.weight(.semibold))
                        }
                        Spacer()
                        Button("Anticipa") { avviaSeduta(q.prossima, minima: false) }
                            .font(.caption.weight(.semibold)).foregroundStyle(accento)
                    }
                }
            }
        }

        // Mobilità 10 min integrata
        Blocco(eti: "Mobilità post-seduta", etiDx: "10 min · Anche, caviglie, collo") {
            HStack(spacing: 12) {
                Image(systemName: "figure.flexibility")
                    .font(.title2.weight(.semibold)).foregroundStyle(cianoMob)
                    .frame(width: 44, height: 44)
                    .background(cianoMob.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mobilità guidata").font(.subheadline.weight(.semibold))
                    Text("Attaccata alla seduta, senza cambiare modulo.").font(.caption).foregroundStyle(Color.secondarioLife)
                }
                Spacer()
                Button("Avvia") {
                    tocco()
                    playerMobilita = IdTesto(id: seduteOggi.first?.mobilita.tipo.str ?? "post-corsa")
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(cianoMob, in: Capsule())
            }
        }

        barraAderenza(q)

        // Stato forma rapido (PMC OpenAthlete)
        let p = q.pmc
        Blocco(eti: "Forma fisica (PMC)", etiDx: p.zonaForma.t) {
            HStack(spacing: 10) {
                Dato(etichetta: "Fitness (CTL)", valore: String(format: "%.0f", p.ctl.d))
                Dato(etichetta: "Fatica (ATL)", valore: String(format: "%.0f", p.atl.d))
                Dato(etichetta: "Forma (TSB)", valore: String(format: "%+.0f", p.tsb.d), colore: Color(hex: p.coloreForma.str ?? "#30D158"))
            }
        }

        HStack(spacing: 10) {
            Button { tocco(); mostraCheckin = true } label: {
                Carta(padding: 12) {
                    Image(systemName: "heart.text.square.fill").font(.title3).foregroundStyle(verde)
                    Text("Check-in").font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                    Text("1 min · domenica").font(.caption2).foregroundStyle(Color.secondarioLife)
                }
            }.buttonStyle(.plain)

            Button { tocco(); sincronizzaGarminRapido() } label: {
                Carta(padding: 12) {
                    Image(systemName: "applewatch.radiowaves.left.and.right").font(.title3).foregroundStyle(blu)
                    Text(syncCorseInCorso ? "Sync…" : "Sync Garmin").font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                    Text("Scarica corse").font(.caption2).foregroundStyle(Color.secondarioLife)
                }
            }.buttonStyle(.plain).disabled(syncCorseInCorso)
        }
    }

    private func cardSedutaOggi(_ s: J) -> some View {
        let conf = s.conformita
        let colStato = Color(hex: conf.colore.str ?? "#8E8E93")
        let eCorsa = s.tipo.t == "corsa" || s.tipo.t == "test"
        let fatta = ["verde", "giallo", "arancione"].contains(conf.stato.t)
        return Carta {
            HStack(spacing: 8) {
                Text(s.tapis.vero ? "TAPIS PRECOR" : eCorsa ? "CORSA OUTDOOR" : "PALESTRA")
                    .font(.caption2.weight(.bold)).foregroundStyle(accento)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(accento.opacity(0.14), in: Capsule())
                Spacer()
                Text(conf.etichetta.str ?? "Oggi")
                    .font(.caption2.weight(.semibold)).foregroundStyle(colStato)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(colStato.opacity(0.16), in: Capsule())
            }

            Text(s.titolo.t).font(.title2.weight(.bold))
            if !s.sottotitolo.t.isEmpty {
                Text(s.sottotitolo.t).font(.subheadline).foregroundStyle(Color.secondarioLife)
            }

            // ProfileChart di OpenAthlete direttamente nella card!
            if !s.profilo.isNull {
                ProfileChartView(profilo: s.profilo, altezza: 56)
            }

            HStack(spacing: 12) {
                if s.km.d > 0 { Label("\(String(format: "%.1f", s.km.d).replacingOccurrences(of: ".", with: ",")) km", systemImage: "figure.run") }
                if s.minuti.int ?? 0 > 0 { Label("\(s.minuti.int ?? 0) min", systemImage: "clock") }
                if !s.profilo.isNull, let tss = s.profilo.tssStimato.int, tss > 0 { Label("TSS ~\(tss)", systemImage: "bolt") }
            }
            .font(.caption).foregroundStyle(Color.secondarioLife)

            PulsantePieno(testo: fatta ? "Ripeti seduta" : "Inizia seduta", colore: fatta ? verde : accento, icona: "play.fill") {
                avviaSeduta(s, minima: false)
            }

            HStack(spacing: 8) {
                if !fatta {
                    Button { tocco(); avviaSeduta(s, minima: true) } label: {
                        Label("Minima (\(s.versioneMinima.minuti.int ?? 20)')", systemImage: "bolt.shield")
                            .font(.footnote.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 38)
                            .foregroundStyle(Color.primary)
                            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }.buttonStyle(.plain)
                }
                if eCorsa {
                    Button { inviaAGarmin(s) } label: {
                        Label(invioGarminId == s.id.t ? "Invio…" : s.garminInviatoIl.vero ? "Su Garmin ✓" : "Invia a Garmin", systemImage: "applewatch.radiowaves.left.and.right")
                            .font(.footnote.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 38)
                            .foregroundStyle(blu)
                            .background(blu.opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }.buttonStyle(.plain).disabled(invioGarminId == s.id.t)
                }
            }
        }
    }

    // MARK: - Tab 2: PIANO (OpenAthlete / TrainingPeaks)

    @ViewBuilder
    private func vistaPiano(_ q: J) -> some View {
        HStack {
            Button { tocco(); offsetSettimana -= 1 } label: { Image(systemName: "chevron.left").frame(width: 34, height: 34).background(Color.cartaLife, in: Circle()) }
            Spacer()
            VStack(spacing: 1) {
                Text(offsetSettimana == 0 ? "Questa settimana" : offsetSettimana == 1 ? "Prossima settimana" : offsetSettimana == -1 ? "Settimana scorsa" : "Settimana \(offsetSettimana > 0 ? "+\(offsetSettimana)" : "\(offsetSettimana)")")
                    .font(.subheadline.weight(.semibold))
                Text("\(Tempo.breve(q.settimana.dal.t)) – \(Tempo.breve(q.settimana.al.t))").font(.caption).foregroundStyle(Color.secondarioLife)
            }
            Spacer()
            Button { tocco(); offsetSettimana += 1 } label: { Image(systemName: "chevron.right").frame(width: 34, height: 34).background(Color.cartaLife, in: Circle()) }
        }.buttonStyle(.plain)

        barraAderenza(q)

        if q.aderenza.avvisoRamp.vero {
            Carta(padding: 12) {
                Label("Progressione alta: +\(Int(((q.aderenza.kmPrevisti.d / max(1, q.aderenza.kmPrima.d)) - 1) * 100))% km vs settimana scorsa (tetto +10%).", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(arancio)
            }
        }

        // Giorni Lun → Dom con ProfileChart e menu completo OpenAthlete
        ForEach(q.settimana.giorni.list, id: \.data) { g in
            let dataISO = g.data.t
            let nomeG = Tempo.settimanaLunga[Tempo.giornoSettimana(dataISO)].capitalized
            Sezione("\(nomeG) \(Tempo.parti(dataISO).2)", coda: {
                HStack(spacing: 8) {
                    if g.oggi.vero { Text("OGGI").fontWeight(.bold).foregroundStyle(accento) }
                    Button { builderAperto = BuilderAperto(s: nil, data: dataISO) } label: {
                        Image(systemName: "plus.circle.fill").foregroundStyle(accento)
                    }
                }
            }) {
                if g.sedute.list.isEmpty {
                    Carta(padding: 12) {
                        Text("Riposo o mobilità libera").font(.caption).foregroundStyle(Color.terziarioLife)
                    }
                } else {
                    VStack(spacing: 8) {
                        ForEach(g.sedute.list, id: \.id) { s in rigaSedutaPiano(s) }
                    }
                }
            }
        }

        HStack(spacing: 10) {
            PulsantePieno(testo: "Importa da Claude", colore: accento, icona: "sparkles") { mostraImportCoach = true }
            PulsantePieno(testo: "Sposta +1g", colore: Color(uiColor: .systemGray), icona: "calendar.badge.clock") {
                let n = tra("coach.spostaPiano", .str(Tempo.oggi()), .n(1)).int ?? 0
                avviso(n > 0 ? "Spostate \(n) sedute di 1 giorno." : "Nessuna seduta aperta.")
            }
        }
    }

    private func barraAderenza(_ q: J) -> some View {
        let ad = q.aderenza
        let perc = ad.perc.int ?? 0
        let colAd = perc >= 85 ? verde : perc >= 60 ? giallo : accento
        return Blocco(eti: "Settimana", etiDx: "\(ad.fatte.int ?? 0)/\(ad.totali.int ?? 0) · \(String(format: "%.1f", ad.kmFatti.d).replacingOccurrences(of: ".", with: ","))/\(String(format: "%.1f", ad.kmPrevisti.d).replacingOccurrences(of: ".", with: ",")) km") {
            HStack(spacing: 6) {
                ForEach(Array(q.settimana.giorni.list.enumerated()), id: \.offset) { idx, g in
                    VStack(spacing: 4) {
                        Text(["L", "M", "M", "G", "V", "S", "D"][idx]).font(.caption2).foregroundStyle(Color.secondarioLife)
                        Circle()
                            .fill(Color(hex: g.colore.str ?? "#8E8E93"))
                            .frame(width: 12, height: 12)
                            .overlay(Circle().stroke(g.oggi.vero ? Color.primary : .clear, lineWidth: 2).frame(width: 18, height: 18))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            HStack {
                Text("Aderenza \(perc)%").font(.caption.weight(.semibold)).foregroundStyle(colAd)
                Spacer()
                Text("Target ≥ \(q.obiettivo.aderenzaTarget.int ?? 85)%").font(.caption).foregroundStyle(Color.secondarioLife)
            }
            Barra(valore: Double(perc) / 100.0, colore: colAd, altezza: 6)
        }
    }

    private func rigaSedutaPiano(_ s: J) -> some View {
        let col = Color(hex: s.conformita.colore.str ?? "#8E8E93")
        let eCorsa = s.tipo.t == "corsa" || s.tipo.t == "test"
        return Carta(padding: 12) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 3).fill(col).frame(width: 5, height: 42)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(s.titolo.t).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if s.tapis.vero {
                            Text("Tapis").font(.caption2).foregroundStyle(Color.secondarioLife)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                        }
                    }
                    Text(s.sottotitolo.t.isEmpty ? "\(s.minuti.int ?? 45) min" : s.sottotitolo.t)
                        .font(.caption).foregroundStyle(Color.secondarioLife).lineLimit(2)
                }
                Spacer()
                Menu {
                    Button { avviaSeduta(s, minima: false) } label: { Label("Avvia seduta", systemImage: "play.fill") }
                    Button { avviaSeduta(s, minima: true) } label: { Label("Avvia versione minima", systemImage: "bolt.shield") }
                    if eCorsa {
                        Button { builderAperto = BuilderAperto(s: s, data: s.data.t) } label: { Label("Modifica nel Session Builder", systemImage: "slider.horizontal.below.rectangle") }
                        Button { inviaAGarmin(s) } label: { Label("Invia a Garmin (Intervals.icu)", systemImage: "applewatch.radiowaves.left.and.right") }
                        Button { esportaFIT(s) } label: { Label("Esporta file .FIT", systemImage: "square.and.arrow.up") }
                    }
                    Divider()
                    Button { tra("coach.segnaSeduta", s.id, .str("fatto")) } label: { Label("Segna come fatta", systemImage: "checkmark.circle") }
                    Button { tra("coach.segnaSeduta", s.id, .str("saltato")) } label: { Label("Segna come saltata", systemImage: "xmark.circle") }
                    Button("Elimina", role: .destructive) { tra("coach.eliminaSeduta", s.id) }
                } label: {
                    Image(systemName: "ellipsis.circle.fill").font(.title3).foregroundStyle(Color.secondarioLife)
                }
            }
            if !s.profilo.isNull {
                ProfileChartView(profilo: s.profilo, altezza: 36)
            }
        }
    }

    // MARK: - Tab 3: PALESTRA (OpenGym completo!)

    @ViewBuilder
    private func vistaPalestra(_ q: J) -> some View {
        let limAttive = q.limitazioni.list.filter(\.attiva.vero)
        if !limAttive.isEmpty {
            Carta(padding: 12) {
                ForEach(limAttive, id: \.id) { l in
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.shield.fill").foregroundStyle(arancio)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(l.nome.t).font(.subheadline.weight(.semibold))
                            Text(l.note.t).font(.caption).foregroundStyle(Color.secondarioLife)
                        }
                    }
                }
            }
        }

        // Mappa Recupero Muscolare (OpenGym recovery.js)
        CartaRecuperoMuscoli(recupero: q.recupero.list)

        // Routine OpenGym (crea, modifica, avvia!)
        Sezione("Le tue routine", coda: {
            Button { routineAperta = RoutineAperta(r: nil) } label: { Label("Nuova", systemImage: "plus") }.foregroundStyle(accento)
        }) {
            VStack(spacing: 10) {
                ForEach(q.routines.list, id: \.id) { r in
                    Carta(padding: 14) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(r.nome.t).font(.headline)
                                Text(r.esercizi.list.map(\.nome.t).prefix(4).joined(separator: " · "))
                                    .font(.caption).foregroundStyle(Color.secondarioLife).lineLimit(2)
                            }
                            Spacer()
                            Button { routineAperta = RoutineAperta(r: r) } label: {
                                Image(systemName: "pencil.circle.fill").font(.title3).foregroundStyle(Color.secondarioLife)
                            }.buttonStyle(.plain)
                        }
                        HStack(spacing: 8) {
                            PulsantePieno(testo: "Inizia routine", colore: accento, icona: "play.fill") {
                                playerPalestra = PalestraAperta(s: r, titolo: r.nome.t, minima: false)
                            }
                            Button {
                                playerPalestra = PalestraAperta(s: r, titolo: r.nome.t, minima: true)
                            } label: {
                                Text("Minima")
                                    .font(.footnote.weight(.semibold))
                                    .padding(.horizontal, 14).frame(height: 44)
                                    .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }

        // Accesso rapido Libreria 478 esercizi + Strumenti (Dischi / 1RM / Risc.) + Seduta libera
        HStack(spacing: 10) {
            Button { tocco(); mostraLibreria = true } label: {
                Carta(padding: 12) {
                    Image(systemName: "books.vertical.fill").font(.title3).foregroundStyle(blu)
                    Text("Libreria").font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                    Text("478 esercizi IT").font(.caption2).foregroundStyle(Color.secondarioLife)
                }
            }.buttonStyle(.plain)

            Button { tocco(); mostraStrumenti = true } label: {
                Carta(padding: 12) {
                    Image(systemName: "wrench.and.screwdriver.fill").font(.title3).foregroundStyle(giallo)
                    Text("Strumenti").font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                    Text("Dischi · 1RM · Risc.").font(.caption2).foregroundStyle(Color.secondarioLife)
                }
            }.buttonStyle(.plain)

            Button { tocco(); playerPalestra = PalestraAperta(s: nil, titolo: "Palestra libera", minima: false) } label: {
                Carta(padding: 12) {
                    Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(accento)
                    Text("Libera").font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                    Text("Seduta vuota").font(.caption2).foregroundStyle(Color.secondarioLife)
                }
            }.buttonStyle(.plain)
        }

        // Storico palestra con volume totale storico
        let logs = q.palestraLog.list
        Sezione("Storico palestra", coda: { Text("\(q.volumeTotaleStorico.int ?? 0) kg totali") }) {
            if logs.isEmpty {
                Carta {
                    Text("Nessuna seduta registrata ancora. Avvia una routine qui sopra: carichi precedenti, dischi, recupero automatico e PR si salvano offline.").font(.footnote).foregroundStyle(Color.secondarioLife)
                }
            } else {
                Carta(padding: 8) {
                    ForEach(Array(logs.enumerated()), id: \.element.id) { idx, l in
                        if idx > 0 { Divider() }
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.titolo.t).font(.subheadline.weight(.semibold))
                                Text("\(Tempo.breve(l.data.t)) · \(l.esercizi.list.count) esercizi · \(l.volumeTotaleKg.int ?? 0) kg").font(.caption).foregroundStyle(Color.secondarioLife)
                            }
                            Spacer()
                            if (l.prCount.int ?? 0) > 0 {
                                Text("🏆 \(l.prCount.int ?? 0) PR")
                                    .font(.caption2.weight(.bold)).foregroundStyle(giallo)
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(giallo.opacity(0.16), in: Capsule())
                            }
                        }
                        .padding(6)
                    }
                }
            }
        }
    }

    // MARK: - Tab 4: ANDAMENTO (OpenAthlete Analytics + PMC + Primati + Ritmi Precor)

    @ViewBuilder
    private func vistaAndamento(_ q: J) -> some View {
        let ob = q.obiettivo
        let stima = ob.stima5k.d
        let target = ob.tempoTargetSec.d
        let scarto = stima - target
        let giorniAlTarget = Tempo.giorniTra(Tempo.oggi(), ob.dataTarget.t)

        // Hero Sub-20
        Blocco(eti: ob.nome.t, etiDx: giorniAlTarget > 0 ? "tra \(giorniAlTarget) giorni" : nil) {
            HStack(spacing: 16) {
                ZStack {
                    Anello(valore: max(0.08, min(1, target / max(1, stima))), misura: 78, spessore: 8, colore: scarto <= 0 ? verde : accento)
                    VStack(spacing: 0) {
                        Text(tra("coach.mmss", .num(stima)).t).font(.headline.weight(.bold)).monospacedDigit()
                        Text("stima 5K").font(.caption2).foregroundStyle(Color.secondarioLife)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(scarto <= 0 ? "Sei già sotto obiettivo!" : "Mancano \(tra("coach.mmss", .num(scarto)).t) al sotto-20")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(scarto <= 0 ? verde : Color.primary)
                    Text("Passo target: 4:00/km · Tapis 15,0 km/h").font(.caption).foregroundStyle(Color.secondarioLife)
                    Button("Registra test 3000m / 5000m →") { mostraTest = true }
                        .font(.caption.weight(.semibold)).foregroundStyle(accento).buttonStyle(.plain)
                }
            }
        }

        // Performance Management Chart (PMC di OpenAthlete: CTL / ATL / TSB)
        let p = q.pmc
        let serie = p.serie.list
        Sezione("Carico & Forma (PMC)", coda: { Text(p.zonaForma.t).foregroundStyle(Color(hex: p.coloreForma.str ?? "#30D158")) }) {
            Carta {
                HStack(spacing: 10) {
                    Dato(etichetta: "Fitness CTL", valore: String(format: "%.1f", p.ctl.d), colore: blu)
                    Dato(etichetta: "Fatica ATL", valore: String(format: "%.1f", p.atl.d), colore: arancio)
                    Dato(etichetta: "Forma TSB", valore: String(format: "%+.1f", p.tsb.d), colore: Color(hex: p.coloreForma.str ?? "#30D158"))
                }
                if serie.count >= 5 {
                    Chart {
                        ForEach(Array(serie.enumerated()), id: \.offset) { idx, pt in
                            LineMark(x: .value("Giorno", idx), y: .value("Valore", pt.ctl.d), series: .value("Serie", "CTL"))
                                .foregroundStyle(blu)
                            LineMark(x: .value("Giorno", idx), y: .value("Valore", pt.atl.d), series: .value("Serie", "ATL"))
                                .foregroundStyle(arancio)
                                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        }
                    }
                    .chartXAxis(.hidden)
                    .frame(height: 150)
                    HStack(spacing: 12) {
                        Label("Fitness (42g)", systemImage: "circle.fill").font(.caption2).foregroundStyle(blu)
                        Label("Fatica (7g)", systemImage: "circle.fill").font(.caption2).foregroundStyle(arancio)
                        Spacer()
                        Text("Ramp \(String(format: "%+.1f", p.rampRate.d))/sett").font(.caption2).foregroundStyle(Color.secondarioLife)
                    }
                }
            }
        }

        // Primati Corsa (Records View di OpenAthlete)
        let pr = q.primati
        Sezione("Primati & stime distanze") {
            Carta(padding: 12) {
                HStack(spacing: 8) {
                    cellaPrimato("1 km", tra("coach.mmss", pr.stima1k).t)
                    cellaPrimato("3 km", tra("coach.mmss", pr.stima3k).t)
                    cellaPrimato("5 km", tra("coach.mmss", pr.stima5k).t)
                    cellaPrimato("10 km", tra("coach.mmss", pr.stima10k).t)
                }
                Divider()
                HStack {
                    Dato(etichetta: "Corsa più lunga", valore: pr.corsaPiuLungaKm.d > 0 ? "\(String(format: "%.1f", pr.corsaPiuLungaKm.d).replacingOccurrences(of: ".", with: ",")) km" : "—")
                    Dato(etichetta: "Km registrati", valore: "\(String(format: "%.0f", pr.totaleKm.d)) km")
                    Dato(etichetta: "Corse", valore: "\(pr.totaleCorse.int ?? 0)")
                }
            }
        }

        // Tabella Ritmi + Velocità Tapis Precor
        Sezione("Ritmi e Tapis Precor", coda: { Text("da test / stima 5K") }) {
            Carta(padding: 10) {
                ForEach(Array(q.ritmi.list.enumerated()), id: \.element.id) { idx, r in
                    if idx > 0 { Divider() }
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.nome.t).font(.subheadline.weight(.semibold))
                            Text(r.nota.t).font(.caption2).foregroundStyle(Color.secondarioLife)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            Text("\(String(format: "%.1f", r.kmh.d).replacingOccurrences(of: ".", with: ",")) km/h")
                                .font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(Color(hex: r.colore.str ?? "#FF453A"))
                            Text("\(r.passo.t) · \(r.zonaFC.t)").font(.caption2).monospacedDigit().foregroundStyle(Color.secondarioLife)
                        }
                    }.padding(.vertical, 4)
                }
            }
        }

        // Ultime corse con accesso completo a SchedaCorsa (giri, zone FC, cadenza, potenza)
        let corse = tra("dati.corseVive").list.reversed().prefix(12)
        Sezione("Ultime corse", coda: {
            Button(syncCorseInCorso ? "Sync…" : "Sync Garmin") { sincronizzaGarminRapido() }
                .foregroundStyle(blu).disabled(syncCorseInCorso)
        }) {
            if corse.isEmpty {
                Carta { Text("Nessuna corsa ancora. Collega Garmin Personal API o Intervals.icu.").font(.footnote).foregroundStyle(Color.secondarioLife) }
            } else {
                Carta(padding: 8) {
                    ForEach(Array(corse.enumerated()), id: \.element.id) { idx, c in
                        if idx > 0 { Divider() }
                        Button { corsaAperta = IdTesto(id: c.id.t) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.titolo.str ?? "Corsa").font(.subheadline.weight(.medium)).foregroundStyle(Color.primary)
                                    Text("\(Tempo.breve(c.data.t)) · \(String(format: "%.2f", c.km.d).replacingOccurrences(of: ".", with: ",")) km\(c.fc.vero ? " · \(Int(c.fc.d)) bpm" : "")")
                                        .font(.caption).foregroundStyle(Color.secondarioLife)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Color.terziarioLife)
                            }.padding(6).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func cellaPrimato(_ eti: String, _ val: String) -> some View {
        VStack(spacing: 2) {
            Text(eti).font(.caption2).foregroundStyle(Color.secondarioLife)
            Text(val).font(.subheadline.weight(.bold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private func sezioneLimitazioni(_ q: J) -> some View {
        Sezione("Limitazioni fisiche") {
            Carta(padding: 12) {
                ForEach(q.limitazioni.list, id: \.id) { l in
                    Toggle(isOn: Binding(get: { l.attiva.vero }, set: { _ in tra("coach.alternaLimitazione", l.id) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.nome.t).font(.subheadline.weight(.medium))
                            Text(l.note.t).font(.caption).foregroundStyle(Color.secondarioLife)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Azioni

    private func avviaSeduta(_ s: J, minima: Bool) {
        tocco()
        if s.tipo.t == "palestra" {
            playerPalestra = PalestraAperta(s: s, titolo: s.titolo.t, minima: minima)
        } else {
            playerCorsa = SedutaAperta(s: s, minima: minima)
        }
    }

    private func inviaAGarmin(_ s: J) {
        invioGarminId = s.id.t
        Task {
            let esito = await GarminBridge.inviaSeduta(s)
            await MainActor.run {
                invioGarminId = nil
                avviso(esito.messaggio, errore: !esito.ok)
                if !esito.ok && esito.messaggio.contains("Configura") { mostraGarmin = true }
            }
        }
    }

    private func esportaFIT(_ s: J) {
        let passi = s.passi.list.isEmpty ? tra("passi.leggiAllenamento", s.sottotitolo).passi : s.passi
        if let url = GarminBridge.creaFileFIT(nome: s.titolo.t, passi: passi) {
            fitFile = FileFITCondiviso(url: url)
        } else {
            avviso("Impossibile generare il file .FIT.", errore: true)
        }
    }

    private func sincronizzaGarminRapido() {
        syncCorseInCorso = true
        Task {
            let esito = await GarminBridge.sincronizzaCorse(giorni: 21)
            await MainActor.run {
                syncCorseInCorso = false
                avviso(esito.messaggio, errore: !esito.ok)
                if !esito.ok && esito.messaggio.contains("Configura") { mostraGarmin = true }
            }
        }
    }
}

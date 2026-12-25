import SwiftUI

// Training: il sistema che collega coach (Claude), telefono, orologio e palestra.
// Cinque schede, una per cosa: Oggi (la seduta di oggi, parte con un tocco), Corsa (il piano alla
// TrainingPeaks / OpenAthlete, con i colori di conformità), Palestra (come Hevy / openGym), Mobilità
// (il modulo guidato) e Progressi (sono in linea per il sotto 20?). Il motore è coach.js.

struct SedutaAperta: Identifiable {
    let id = UUID()
    let s: J
    let minima: Bool
}

struct PalestraAperta: Identifiable {
    let id = UUID()
    let s: J?
    let titolo: String
    let minima: Bool
    var riprendi = false
}

struct BuilderAperto: Identifiable {
    let id = UUID()
    let s: J?
    let data: String
}

struct RoutineAperta: Identifiable {
    let id = UUID()
    let r: J?
}

struct FileFITCondiviso: Identifiable {
    let id = UUID()
    let url: URL
}

private struct SedutaDettaglio: Identifiable {
    let id = UUID()
    let s: J
}

// MARK: - Le discipline: ognuna il suo colore e il suo simbolo, sempre uguali

enum Disciplina {
    /// Un solo colore per tutto Training (quello della sua icona), come fa Apple con le sue app:
    /// le discipline si riconoscono dal simbolo. Gli altri colori solo dove dicono qualcosa
    /// (com'è andata una seduta, i record, l'intensità di un blocco di corsa).
    static let accento = Color(hex: "#FF453A")
    static let corsa = accento
    static let palestra = accento
    static let mobilita = accento
    static let test = accento

    static func di(_ tipo: String) -> (nome: String, icona: String, colore: Color) {
        switch tipo {
        case "palestra": return ("Palestra", "dumbbell.fill", palestra)
        case "test": return ("Test", "stopwatch.fill", test)
        case "mobilita": return ("Mobilità", "figure.flexibility", mobilita)
        case "mista": return ("Corsa + palestra", "figure.run", corsa)
        default: return ("Corsa", "figure.run", corsa)
        }
    }
}

/// Il bollino di conformità alla TrainingPeaks: verde 80–120%, giallo 50–79 / 121–150, arancione oltre,
/// rosso se saltata, grigio se ancora da fare.
private struct BollinoConformita: View {
    let c: J
    var body: some View {
        let colore = Color(hex: c.colore.str ?? "#8E8E93")
        HStack(spacing: 5) {
            Circle().fill(colore).frame(width: 8, height: 8)
            Text(c.etichetta.str ?? "Da fare").font(.caption.weight(.semibold)).foregroundStyle(c.stato.t == "grigio" ? Color.secondarioLife : colore)
        }
        .padding(.horizontal, 9)
        .frame(height: 24)
        .background(colore.opacity(0.14), in: Capsule())
    }
}

private func giornoBreve(_ iso: String) -> String {
    "\(Tempo.settimanaBreve[Tempo.giornoSettimana(iso)]) \(Tempo.parti(iso).2)"
}

private func durataBreve(_ min: Double) -> String {
    let m = Int(min.rounded())
    return m >= 60 ? "\(m / 60) h \(m % 60 > 0 ? "\(m % 60)'" : "")" : "\(m)'"
}

private func km(_ v: Double) -> String {
    String(format: "%.1f km", v).replacingOccurrences(of: ".", with: ",")
}

// MARK: - La vista

struct TrainingHubView: View {
    let scheda: String

    @ObservedObject private var logica = Logica.s
    @State private var offsetSettimana = 0
    @State private var playerCorsa: SedutaAperta?
    @State private var playerPalestra: PalestraAperta?
    @State private var playerMobilita: IdTesto?
    @State private var builder: BuilderAperto?
    @State private var routine: RoutineAperta?
    @State private var dettaglio: SedutaDettaglio?
    @State private var corsaAperta: IdTesto?
    @State private var fitFile: FileFITCondiviso?
    @State private var foglio: String?
    @State private var sincronizzo = false
    @State private var invioGarmin: String?
    @State private var avviata: String?
    @AppStorage("training.piano") private var vistaPiano = "settimana"
    /// Forma, fitness, fatica, previsioni della corsa e mappa dei muscoli ora stanno in Perf: qui non si mostrano.
    private let mostraProgressi = false
    @State private var feedbackPer: IdTesto?

    private var titolo: String {
        switch scheda {
        case "piano", "corsa", "settimana": return mostraProgressi && vistaPiano == "progressi" ? "Progressi" : "Settimana"
        case "palestra": return "Palestra"
        case "progressi": return "Progressi"
        default: return "Oggi"
        }
    }

    var body: some View {
        let _ = logica.versione
        let q = tra("coach.quadroV2", .str(Tempo.oggi()), .n(offsetSettimana))
        return Pagina {
            switch scheda {
            case "piano", "corsa", "settimana":
                if mostraProgressi && vistaPiano == "progressi" {
                    vistaProgressi(q)
                } else {
                    VistaSettimanaCoach(offset: $offsetSettimana, apri: { s in dettaglio = SedutaDettaglio(s: s) }, foglio: { foglio = $0 })
                }
            case "palestra": vistaPalestra(q)
            case "progressi": if mostraProgressi { vistaProgressi(q) } else { vistaOggi(q) }
            default: vistaOggi(q)
            }
        }
        .navigationTitle(titolo)
        .buttonBorderShape(.capsule)
        .modifier(MenuTitoloPiano(attivo: mostraProgressi && ["piano", "corsa", "settimana"].contains(scheda), scelta: $vistaPiano))
        .animation(.snappy, value: vistaPiano)
        .toolbar { barra }
        // Aperto Training: le corse appena fatte arrivano da sole (e ogni 3 minuti finché resti qui)
        .task {
            while !Task.isCancelled {
                await GarminBridge.giro()
                try? await Task.sleep(nanoseconds: 180 * 1_000_000_000)
            }
        }
        .onReceive(RichiestaTraining.s.$azione) { a in
            // Dal calendario: Inizia, Modifica, file .FIT di una seduta
            guard let a else { return }
            RichiestaTraining.s.azione = nil
            switch a {
            case .avvia(let id, let minima):
                let s = tra("regole.seduta", .str(id))
                if !s.isNull { avvia(s, minima: minima) }
            case .modifica(let id):
                let s = tra("regole.seduta", .str(id))
                if !s.isNull { builder = BuilderAperto(s: s, data: s.data.t) }
            case .fit(let id):
                let s = tra("regole.seduta", .str(id))
                if !s.isNull { esportaFIT(s) }
            }
        }
        .fullScreenCover(item: $playerCorsa, onDismiss: chiediFeedback) { p in
            PlayerCorsa(seduta: p.s, minima: p.minima) { tipo in playerMobilita = IdTesto(id: tipo) }
        }
        .fullScreenCover(item: $playerPalestra, onDismiss: chiediFeedback) { p in
            PlayerPalestra(seduta: p.s, titoloIniziale: p.titolo, minima: p.minima, riprendi: p.riprendi) { tipo in playerMobilita = IdTesto(id: tipo) }
        }
        .fullScreenCover(item: $playerMobilita) { m in PlayerMobilita(tipo: m.id) }
        .sheet(item: $builder) { b in FoglioSessionBuilder(seduta: b.s, dataIniziale: b.data) }
        .sheet(item: $routine) { r in FoglioRoutineEdit(routine: r.r) }
        .sheet(item: $dettaglio) { d in
            SchedaSedutaCoach(id: d.s.id.t, avvia: { s, m in avvia(s, minima: m) }, avviaPalestra: { s, m in avvia(s, minima: m, forza: "palestra") }, modifica: { s in
                dettaglio = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { builder = BuilderAperto(s: s, data: s.data.t) }
            }, esportaFIT: { s in esportaFIT(s) })
        }
        // Da una notifica: la scheda di quella seduta
        .onReceive(Instradatore.s.$seduta) { id in
            guard let id else { return }
            Instradatore.s.seduta = nil
            let s = tra("regole.seduta", .str(id), .str(Tempo.oggi()))
            guard !s.isNull else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { dettaglio = SedutaDettaglio(s: s) }
        }
        .sheet(item: $feedbackPer) { f in FoglioFeedback(id: f.id, titolo: tra("regole.seduta", .str(f.id)).titolo.t) }
        .sheet(item: $corsaAperta) { c in FoglioCorsa(id: c.id) }
        .sheet(item: $fitFile) { f in CondividiFile(url: f.url) }
        .sheet(item: Binding(get: { foglio.map { IdTesto(id: $0) } }, set: { foglio = $0?.id })) { f in
            switch f.id {
            case "importa": FoglioCoachImport()
            case "checkin": FoglioCheckin()
            case "garmin": FoglioGarminSync()
            case "test": FoglioTestCorsa()
            case "libreria": ElencoEsercizi()
            case "strumenti": FoglioStrumentiPalestra()
            case "registro": FoglioRegistroCoach()
            default:
                NavigationStack {
                    Pagina {
                        ImpostazioniTraining()
                    }
                    .navigationTitle("Impostazioni")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { foglio = nil } } }
                }
            }
        }
    }

    // MARK: La barra in alto: il coach sempre nello stesso posto, + dove serve

    @ToolbarContentBuilder
    private var barra: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if scheda == "palestra" {
                Menu {
                    Button { playerPalestra = PalestraAperta(s: nil, titolo: "Allenamento", minima: false) } label: { Label("Allenamento libero", systemImage: "play") }
                    Button { routine = RoutineAperta(r: nil) } label: { Label("Nuova routine", systemImage: "list.bullet.rectangle") }
                    Divider()
                    Button { foglio = "libreria" } label: { Label("Esercizi", systemImage: "books.vertical") }
                    Button { foglio = "strumenti" } label: { Label("Dischi, 1RM e riscaldamento", systemImage: "scalemass") }
                } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Nuovo")
            }
            Menu {
                Section {
                    Button { foglio = "checkin" } label: { Label("Check-in", systemImage: "heart.text.square") }
                    Button { foglio = "test" } label: { Label("Registra un test", systemImage: "stopwatch") }
                }
                Section {
                    Menu {
                        Button { foglio = "registro" } label: { Label("Note e modifiche", systemImage: "clock.arrow.circlepath") }
                        Button { foglio = "importa" } label: { Label("Importa un piano", systemImage: "square.and.arrow.down") }
                        Button {
                            UIPasteboard.general.string = tra("coach.esportaRiepilogoCoach").t
                            avviso("Report copiato: incollalo a Claude")
                        } label: { Label("Copia il report", systemImage: "doc.on.doc") }
                    } label: { Label("Coach", systemImage: "sparkles") }
                    Menu {
                        Button { sincronizza() } label: { Label("Scarica le corse", systemImage: "arrow.down.circle") }
                        Button { builder = BuilderAperto(s: nil, data: Tempo.oggi()) } label: { Label("Nuova corsa nel piano", systemImage: "plus") }
                        Button { foglio = "garmin" } label: { Label("Garmin e Intervals.icu", systemImage: "gearshape") }
                    } label: { Label("Orologio", systemImage: "applewatch") }
                }
                Button { foglio = "impostazioni" } label: { Label("Impostazioni", systemImage: "gearshape") }
            } label: { Image(systemName: "ellipsis") }
                .accessibilityLabel("Altro")
        }
    }

    // MARK: - OGGI: una scheda sola, parte con un tocco

    @ViewBuilder
    private func vistaOggi(_ q: J) -> some View {
        let sedute = q.seduteOggi.list
        if let b = BozzaStore.carica(), !b.esercizi.isEmpty { cartaRipresa(b) }
        if tra("coach.seduteVive").list.isEmpty {
            senzaPiano
        } else if sedute.isEmpty {
            riposo(q)
        } else {
            ForEach(sedute, id: \.id) { s in schedaSeduta(s) }
        }
        coachDiOggi()
        if !sedute.isEmpty, !q.prossima.isNull { prossima(q.prossima) }
        let ultimo = q.ultimoCheckin.data.str ?? ""
        if Tempo.giornoSettimana(Tempo.oggi()) == 0, ultimo < Tempo.piuGiorni(Tempo.oggi(), -2) {
            riga(icona: "heart.text.square.fill", colore: Disciplina.accento, titolo: "Check-in", sotto: "Sonno, peso, vita: un minuto") { foglio = "checkin" }
        }
    }

    /// Il coach parla solo quando serve: ieri saltata, sonno corto, dolore. Con le proposte a un tocco.
    @ViewBuilder
    private func coachDiOggi() -> some View {
        let r = tra("regole.regoleOggi", .str(Tempo.oggi()))
        let avvisi = r.avvisi.list
        if !avvisi.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(avvisi.enumerated()), id: \.offset) { _, a in
                    Label(a.t, systemImage: "exclamationmark.bubble.fill").font(.subheadline.weight(.medium))
                }
                ForEach(Array(r.proposte.list.enumerated()), id: \.offset) { _, p in
                    Button {
                        tocco()
                        if p.tipo.t == "scambia" { tra("regole.scambiaSedute", p.a, p.b) } else { tra("regole.inCyclette", p.a) }
                        Notifiche.s.riprogramma()
                    } label: {
                        Text(p.testo.t).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).frame(height: 40)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Color(hex: "#FF9500"))
                }
            }
            .foregroundStyle(Color.primary)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: "#FF9500").opacity(0.14), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    /// La prossima seduta, in una riga.
    private func prossima(_ p: J) -> some View {
        let cat = tra("regole.categoria", p)
        let quando = p.data.t == Tempo.piuGiorni(Tempo.oggi(), 1) ? "Domani" : giornoBreve(p.data.t).capitalized
        return Button { dettaglio = SedutaDettaglio(s: p) } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 2, style: .continuous).fill(coloreCategoria(cat)).frame(width: 4, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(quando).font(.caption.weight(.semibold)).foregroundStyle(Color.secondarioLife)
                    Text(p.titolo.t).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary).lineLimit(1)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.terziarioLife)
            }
            .padding(14)
            .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    /// L'allenamento lasciato a metà (in pausa, o l'app si era chiusa): si riprende da dove eri.
    private func cartaRipresa(_ b: BozzaPalestra) -> some View {
        let fatte = b.esercizi.reduce(0) { $0 + $1.serie.filter(\.fatta).count }
        let totali = b.esercizi.reduce(0) { $0 + $1.serie.count }
        return HStack(spacing: 12) {
            Image(systemName: "pause.circle.fill").font(.system(size: 34)).foregroundStyle(Disciplina.palestra)
            VStack(alignment: .leading, spacing: 2) {
                Text("Allenamento in pausa").font(.caption.weight(.semibold)).foregroundStyle(Disciplina.palestra)
                Text(b.titolo).font(.headline).lineLimit(1)
                Text("\(fatte) di \(totali) serie fatte").font(.caption).foregroundStyle(Color.secondarioLife)
            }
            Spacer(minLength: 6)
            Button("Riprendi") {
                tocco()
                let s: J? = b.sedutaId.map { ["id": .str($0), "tipo": "palestra", "mobilita": ["tipo": .opz(b.mobilita)]] }
                playerPalestra = PalestraAperta(s: s, titolo: b.titolo, minima: b.minima, riprendi: true)
            }
            .buttonStyle(.borderedProminent)
            .tint(Disciplina.palestra)
        }
        .padding(14)
        .background(Disciplina.palestra.opacity(0.12), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var senzaPiano: some View {
        Carta {
            Image(systemName: "sparkles").font(.title2).foregroundStyle(Disciplina.corsa)
            Text("Nessun piano").font(.title3.weight(.semibold))
            Text("Chiedi il piano a Claude e incollalo qui: le sedute finiscono in Oggi, in Corsa e in Palestra.").font(.subheadline).foregroundStyle(Color.secondarioLife)
            PulsantePieno(testo: "Importa il piano da Claude", colore: Disciplina.corsa, icona: "square.and.arrow.down") { foglio = "importa" }
            Button("Oppure crea una settimana d'esempio") {
                tra("coach.creaSettimanaEsempio", .str(Tempo.oggi()))
                avviso("Settimana d'esempio creata")
            }
            .font(.subheadline.weight(.medium))
            .frame(maxWidth: .infinity)
        }
    }

    private func riposo(_ q: J) -> some View {
        Carta {
            Label("Riposo", systemImage: "moon.zzz.fill").font(.title3.weight(.semibold)).foregroundStyle(Color.primary)
            if !q.prossima.isNull {
                let d = Disciplina.di(q.prossima.tipo.t)
                Text("Prossima: \(q.prossima.titolo.t), \(giornoBreve(q.prossima.data.t).lowercased())").font(.subheadline).foregroundStyle(Color.secondarioLife)
                Label(d.nome, systemImage: d.icona).font(.caption.weight(.semibold)).foregroundStyle(d.colore)
            }
            Button { playerMobilita = IdTesto(id: "quotidiano") } label: {
                Label("Mobilità 10'", systemImage: "figure.flexibility").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).frame(height: 42)
            }
            .buttonStyle(.bordered)
            .tint(Disciplina.mobilita)
        }
    }

    private func haCorsa(_ s: J) -> Bool {
        s.tipo.t == "corsa" || s.tipo.t == "test" || s.tipo.t == "mista" || !s.passi.list.isEmpty || s.km.d > 0
    }

    private func haPalestra(_ s: J) -> Bool {
        s.tipo.t == "palestra" || s.tipo.t == "mista" || !s.esercizi.list.isEmpty
    }

    private func eMista(_ s: J) -> Bool {
        haCorsa(s) && haPalestra(s)
    }

    private func pillolaParte(_ testo: String, icona: String, colore: Color, fatta: Bool = false) -> some View {
        HStack(spacing: 4) {
            Image(systemName: fatta ? "checkmark.circle.fill" : icona)
            Text(testo)
        }
        .font(.caption2.weight(.bold))
        .foregroundStyle(fatta ? Color.successoLife : colore)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background((fatta ? Color.successoLife : colore).opacity(0.15), in: Capsule())
    }

    /// La seduta di oggi: cosa, quanto, e il pulsante grande per partire (con pulsanti separati Corsa + Palestra se mista).
    private func schedaSeduta(_ s: J) -> some View {
        let cat = tra("regole.categoria", s)
        let d = (nome: cat.nome.t, icona: Disciplina.di(s.tipo.t).icona, colore: coloreCategoria(cat) == Color(hex: "#FFD60A") ? Color(hex: "#FF9F0A") : coloreCategoria(cat))
        let c = s.conformita
        let mista = eMista(s)
        let fattaCorsa = c.corsaFatta.vero
        let fattaPalestra = c.palestraFatta.vero
        let fatta = mista ? (fattaCorsa && fattaPalestra) || s.stato.t == "fatto" || s.stato.t == "minima" : (["verde", "giallo", "arancione"].contains(c.stato.t) || s.stato.t == "fatto" || s.stato.t == "minima")
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                if mista {
                    pillolaParte("CORSA", icona: "figure.run", colore: Disciplina.corsa, fatta: fattaCorsa)
                    pillolaParte("PALESTRA", icona: "dumbbell.fill", colore: Disciplina.palestra, fatta: fattaPalestra)
                } else {
                    Label(d.nome, systemImage: d.icona).font(.subheadline.weight(.semibold)).foregroundStyle(d.colore)
                }
                if let o = s.ora.str { Text("· \(o)").font(.subheadline).foregroundStyle(Color.secondarioLife) }
                Spacer()
                if fatta || c.stato.t == "rosso" || (mista && (fattaCorsa || fattaPalestra)) { BollinoConformita(c: c) }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(s.titolo.t).font(.title2.weight(.bold))
                if let st = (s.perche.str ?? s.sottotitolo.str), !st.isEmpty { Text(st).font(.subheadline).foregroundStyle(Color.secondarioLife).lineLimit(2) }
            }
            HStack(spacing: 18) {
                if s.km.d > 0 { dato(km(s.km.d), "distanza") }
                if s.minuti.d > 0 { dato(durataBreve(s.minuti.d), "durata") }
                if s.tapis.vero { dato("Tapis", "km/h") }
                if !s.esercizi.list.isEmpty { dato("\(s.esercizi.list.count)", "esercizi") }
            }
            if !s.profilo.isNull { ProfileChartView(profilo: s.profilo, altezza: 44) }

            if fatta {
                Button { dettaglio = SedutaDettaglio(s: s) } label: {
                    Label("Vedi com'è andata", systemImage: "chevron.right").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).frame(height: 44)
                }
                .buttonStyle(.bordered)
            } else if mista {
                HStack(spacing: 10) {
                    PulsantePieno(testo: fattaCorsa ? "Corsa ✓" : "Avvia Corsa", colore: fattaCorsa ? .successoLife : Disciplina.corsa, icona: fattaCorsa ? "checkmark" : "figure.run") {
                        avvia(s, minima: false, forza: "corsa")
                    }
                    PulsantePieno(testo: fattaPalestra ? "Palestra ✓" : "Avvia Palestra", colore: fattaPalestra ? .successoLife : Disciplina.palestra, icona: fattaPalestra ? "checkmark" : "dumbbell.fill") {
                        avvia(s, minima: false, forza: "palestra")
                    }
                }
                HStack(spacing: 10) {
                    if !s.versioneMinima.isNull {
                        Button { avvia(s, minima: true, forza: fattaCorsa ? "palestra" : "corsa") } label: {
                            VStack(spacing: 1) {
                                Text("Versione minima").font(.subheadline.weight(.semibold))
                                Text(s.versioneMinima.minuti.int.map { "\($0)' · conta come fatta" } ?? "conta come fatta").font(.caption2).foregroundStyle(Color.secondarioLife)
                            }
                            .frame(maxWidth: .infinity).frame(height: 48)
                        }
                        .buttonStyle(.bordered)
                    }
                    Button { dettaglio = SedutaDettaglio(s: s) } label: {
                        Image(systemName: "ellipsis").frame(width: 48, height: 48)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Dettagli e altre azioni")
                }
            } else {
                PulsantePieno(testo: "Inizia", colore: d.colore, icona: "play.fill") { avvia(s, minima: false) }
                HStack(spacing: 10) {
                    if !s.versioneMinima.isNull {
                        Button { avvia(s, minima: true) } label: {
                            VStack(spacing: 1) {
                                Text("Versione minima").font(.subheadline.weight(.semibold))
                                Text(s.versioneMinima.minuti.int.map { "\($0)' · conta come fatta" } ?? "conta come fatta").font(.caption2).foregroundStyle(Color.secondarioLife)
                            }
                            .frame(maxWidth: .infinity).frame(height: 48)
                        }
                        .buttonStyle(.bordered)
                    }
                    Button { dettaglio = SedutaDettaglio(s: s) } label: {
                        Image(systemName: "ellipsis").frame(width: 48, height: 48)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Dettagli e altre azioni")
                }
            }
            if !s.mobilita.isNull {
                Divider()
                Button { playerMobilita = IdTesto(id: s.mobilita.tipo.str ?? "post-corsa") } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "figure.flexibility").foregroundStyle(Disciplina.mobilita)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Poi: \(s.mobilita.titolo.str ?? "Mobilità")").font(.subheadline.weight(.medium))
                            Text("\(s.mobilita.minuti.int ?? 10) minuti guidati, subito dopo").font(.caption).foregroundStyle(Color.secondarioLife)
                        }
                        Spacer()
                        Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Disciplina.mobilita)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [d.colore.opacity(0.18), Color.cartaLife], startPoint: .top, endPoint: .center),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
    }

    private func dato(_ valore: String, _ etichetta: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(valore).font(.headline).monospacedDigit()
            Text(etichetta).font(.caption2).foregroundStyle(Color.secondarioLife)
        }
    }

    /// I 7 giorni a pallini colorati e la percentuale di sedute fatte (l'obiettivo è l'85%).
    private func settimanaCompatta(_ q: J) -> some View {
        let a = q.aderenza
        let perc = a.perc.int ?? 0
        let colore: Color = a.totali.d == 0 ? .secondarioLife : perc >= 85 ? Color(hex: "#30D158") : perc >= 60 ? Color(hex: "#FFD60A") : Color(hex: "#FF9500")
        return Carta {
            HStack(alignment: .firstTextBaseline) {
                Text("Questa settimana").font(.headline)
                Spacer()
                Text(a.totali.d == 0 ? "—" : "\(perc)%").font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(colore)
            }
            HStack(spacing: 0) {
                ForEach(Array(q.settimana.giorni.list.enumerated()), id: \.offset) { i, g in
                    VStack(spacing: 6) {
                        Text(["L", "M", "M", "G", "V", "S", "D"][i]).font(.caption2.weight(g.oggi.vero ? .bold : .regular)).foregroundStyle(g.oggi.vero ? Color.primary : Color.secondarioLife)
                        let vuoto = g.sedute.list.isEmpty && g.corse.list.isEmpty && g.gym.list.isEmpty
                        ZStack {
                            Circle().fill(vuoto ? Color.clear : Color(hex: g.colore.str ?? "#8E8E93").opacity(g.colore.str == "#8E8E93" ? 0.25 : 1))
                            Circle().strokeBorder(g.oggi.vero ? Color.primary : Color.lineaLife, lineWidth: g.oggi.vero ? 2 : 1)
                            if let t = g.sedute.list.first?.tipo.str {
                                Image(systemName: Disciplina.di(t).icona).font(.system(size: 11, weight: .semibold)).foregroundStyle(g.colore.str == "#8E8E93" ? Color.secondarioLife : .white)
                            }
                        }
                        .frame(width: 32, height: 32)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text("\(a.fatte.int ?? 0) di \(a.totali.int ?? 0) sedute · \(km(a.kmFatti.d)) di \(km(a.kmPrevisti.d)) · obiettivo 85%").font(.caption).foregroundStyle(Color.secondarioLife)
            if a.avvisoRamp.vero {
                Label("Stai salendo di più del 15% rispetto alla settimana scorsa (\(km(a.kmPrima.d))).", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(Color(hex: "#FF9500"))
            }
        }
    }

    private func prossimoTest() -> J? {
        tra("coach.seduteVive").list.first { $0.tipo.t == "test" && $0.data.t >= Tempo.oggi() && $0.stato.t != "fatto" }
    }

    private func riga(icona: String, colore: Color, titolo: String, sotto: String, azione: @escaping () -> Void) -> some View {
        Button(action: azione) {
            HStack(spacing: 12) {
                Image(systemName: icona).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 34, height: 34).background(colore.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(titolo).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                    Text(sotto).font(.caption).foregroundStyle(Color.secondarioLife).lineLimit(2)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.terziarioLife)
            }
            .padding(14)
            .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - CORSA: il piano alla TrainingPeaks

    @ViewBuilder
    private func vistaCorsa(_ q: J) -> some View {
        ritmi(q)

        let corse = Array(tra("dati.corseVive").list.suffix(6).reversed())
        if !corse.isEmpty {
            Sezione("Corse registrate") {
                VStack(spacing: 0) {
                    ForEach(Array(corse.enumerated()), id: \.offset) { i, c in
                        if i > 0 { Divider().padding(.leading, 16) }
                        Button { corsaAperta = IdTesto(id: c.id.t) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.titolo.str ?? c.nome.str ?? "Corsa").font(.subheadline.weight(.medium)).lineLimit(1)
                                    Text(giornoBreve(c.data.t)).font(.caption).foregroundStyle(Color.secondarioLife)
                                }
                                Spacer()
                                Text(km(c.km.d)).font(.subheadline).monospacedDigit()
                                Text(tra("coach.mmss", .num(c.secondi.d)).t).font(.subheadline).monospacedDigit().foregroundStyle(Color.secondarioLife).frame(width: 64, alignment: .trailing)
                            }
                            .padding(.horizontal, 16).padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
    }

    private func obiettivo5000(_ q: J) -> some View {
        let ob = q.obiettivo
        let stima = ob.stima5k.d
        let target = ob.tempoTargetSec.d > 0 ? ob.tempoTargetSec.d : 1200
        let manca = stima - target
        let settimane = max(0, Tempo.giorniTra(Tempo.oggi(), ob.dataTarget.str ?? Tempo.oggi()) / 7)
        return Carta {
            HStack(alignment: .firstTextBaseline) {
                Text(ob.nome.str ?? "5000 m sotto 20:00").font(.subheadline.weight(.semibold)).foregroundStyle(Color.secondarioLife)
                Spacer()
                Text("\(settimane) settimane").font(.caption).foregroundStyle(Color.secondarioLife)
            }
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text(tra("coach.mmss", .num(stima)).t).font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                Text("stima di oggi").font(.subheadline).foregroundStyle(Color.secondarioLife)
            }
            Text(manca <= 0 ? "Sei sotto l'obiettivo" : "Mancano \(tra("coach.mmss", .num(manca)).t) per scendere a \(tra("coach.mmss", .num(target)).t)")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(manca <= 0 ? Color(hex: "#30D158") : Color.primary)
            if let t = ob.ultimoTest.data.str {
                Text("Dal test sui \(ob.ultimoTest.metri.int ?? 0) m del \(giornoBreve(t).lowercased())").font(.caption).foregroundStyle(Color.secondarioLife)
            } else {
                Text("Stima dalle corse recenti: il dato vero arriva dal test.").font(.caption).foregroundStyle(Color.secondarioLife)
            }
        }
    }

    private func giornoCorsa(_ g: J) -> some View {
        let sedute = g.sedute.list
        let libere = g.corse.list.filter { c in !sedute.contains { $0.conformita.corsa.id.t == c.id.t } }
        return HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 1) {
                Text(Tempo.settimanaBreve[Tempo.giornoSettimana(g.data.t)].uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(g.oggi.vero ? Disciplina.corsa : Color.secondarioLife)
                Text("\(Tempo.parti(g.data.t).2)").font(.title3.weight(g.oggi.vero ? .bold : .regular)).monospacedDigit().foregroundStyle(g.oggi.vero ? Disciplina.corsa : Color.primary)
            }
            .frame(width: 38)
            VStack(alignment: .leading, spacing: 8) {
                if sedute.isEmpty && libere.isEmpty {
                    Text("Riposo").font(.subheadline).foregroundStyle(Color.terziarioLife).padding(.vertical, 6)
                }
                ForEach(sedute, id: \.id) { s in
                    Button { dettaglio = SedutaDettaglio(s: s) } label: { cartaSeduta(s) }.buttonStyle(.plain)
                }
                ForEach(libere, id: \.id) { c in
                    Button { corsaAperta = IdTesto(id: c.id.t) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "figure.run").foregroundStyle(Color.secondarioLife)
                            Text("Corsa non prevista · \(km(c.km.d))").font(.subheadline)
                            Spacer()
                        }
                        .padding(10)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    /// Una seduta nel piano: striscia del colore di conformità a sinistra, come le card di TrainingPeaks.
    private func cartaSeduta(_ s: J) -> some View {
        let d = Disciplina.di(s.tipo.t)
        let c = s.conformita
        let striscia = c.stato.t == "grigio" ? d.colore.opacity(0.35) : Color(hex: c.colore.str ?? "#8E8E93")
        return HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(striscia).frame(width: 4).padding(.vertical, 6).padding(.leading, 5)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: d.icona).font(.caption.weight(.semibold)).foregroundStyle(d.colore)
                    Text(s.titolo.t).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    if c.stato.t != "grigio" { Text(c.etichetta.str ?? "").font(.caption.weight(.semibold)).foregroundStyle(striscia) }
                }
                Text([s.km.d > 0 ? km(s.km.d) : nil, s.minuti.d > 0 ? durataBreve(s.minuti.d) : nil, s.garminStato.str == "inviato" && !s.garminDaInviare.vero ? "sull'orologio" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(Color.secondarioLife)
                if !s.profilo.isNull { ProfileChartView(profilo: s.profilo, altezza: 18) }
            }
            .padding(10)
        }
        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func ritmi(_ q: J) -> some View {
        Sezione("I tuoi ritmi") {
            VStack(spacing: 0) {
                ForEach(Array(q.ritmi.list.enumerated()), id: \.offset) { i, r in
                    if i > 0 { Divider().padding(.leading, 30) }
                    HStack(spacing: 10) {
                        Circle().fill(Color(hex: r.colore.str ?? "#8E8E93")).frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.nome.t).font(.subheadline.weight(.medium))
                            Text(r.nota.t).font(.caption2).foregroundStyle(Color.secondarioLife).lineLimit(1)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(r.passo.t).font(.subheadline.weight(.semibold)).monospacedDigit()
                            Text(String(format: "%.1f km/h", r.kmh.d).replacingOccurrences(of: ".", with: ",")).font(.caption2).monospacedDigit().foregroundStyle(Color.secondarioLife)
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 9)
                }
            }
            .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    // MARK: - PALESTRA: come Hevy / openGym

    @ViewBuilder
    private func vistaPalestra(_ q: J) -> some View {
        let oggi = q.seduteOggi.list.first { haPalestra($0) && !$0.conformita.palestraFatta.vero && $0.stato.t != "fatto" }
        let spalla = q.limitazioni.list.contains { $0.attiva.vero && $0.zona.t == "spalla" }
        if let b = BozzaStore.carica(), !b.esercizi.isEmpty { cartaRipresa(b) }

        if let s = oggi {
            if eMista(s) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 6) {
                        pillolaParte("PALESTRA", icona: "dumbbell.fill", colore: Disciplina.palestra)
                        Text("Dalla seduta di oggi").font(.caption.weight(.semibold)).foregroundStyle(Color.secondarioLife)
                        Spacer()
                        Text("\(s.esercizi.list.count) esercizi").font(.caption.weight(.semibold)).foregroundStyle(Disciplina.palestra)
                    }
                    Text(s.titolo.t).font(.title3.weight(.bold))
                    Text(s.esercizi.list.prefix(5).map { "\($0.nome.t) (\($0.serieTarget.int ?? 3)×\($0.ripTarget.str ?? "10"))" }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(Color.secondarioLife).lineLimit(3)
                    PulsantePieno(testo: "Inizia parte Palestra", colore: Disciplina.palestra, icona: "play.fill") {
                        avvia(s, minima: false, forza: "palestra")
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    LinearGradient(colors: [Disciplina.palestra.opacity(0.18), Color.cartaLife], startPoint: .top, endPoint: .center),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                )
            } else {
                schedaSeduta(s)
            }
        } else {
            Button { playerPalestra = PalestraAperta(s: nil, titolo: "Allenamento", minima: false) } label: {
                Label("Inizia un allenamento vuoto", systemImage: "plus").font(.headline).frame(maxWidth: .infinity).frame(height: 52)
            }
            .buttonStyle(.borderedProminent)
            .tint(Disciplina.palestra)
        }
        if spalla {
            Label("Spalla destra a riposo: gli esercizi a rischio restano fuori.", systemImage: "bandage.fill").font(.caption).foregroundStyle(Color(hex: "#FF9500"))
        }

        Sezione("Routine") {
            VStack(spacing: 0) {
                let rs = q.routines.list
                ForEach(Array(rs.enumerated()), id: \.offset) { i, r in
                    if i > 0 { Divider().padding(.leading, 16) }
                    HStack(spacing: 12) {
                        Button { routine = RoutineAperta(r: r) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(r.nome.t).font(.body.weight(.semibold)).lineLimit(1)
                                Text(r.esercizi.list.prefix(4).map { $0.nome.t }.joined(separator: " · ")).font(.caption).foregroundStyle(Color.secondarioLife).lineLimit(2)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Button {
                            tocco()
                            let s: J = ["tipo": "palestra", "titolo": r.nome, "esercizi": r.esercizi]
                            playerPalestra = PalestraAperta(s: s, titolo: r.nome.t, minima: false)
                        } label: {
                            Image(systemName: "play.fill").font(.subheadline.weight(.bold)).foregroundStyle(.white).frame(width: 38, height: 38).background(Disciplina.palestra, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Inizia \(r.nome.t)")
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                }
            }
            .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }

        let log = q.palestraLog.list
        Sezione("Storico") {
            VStack(spacing: 0) {
                if log.isEmpty {
                    Text("Ancora nessun allenamento. Lo storico di Hevy si importa da Impostazioni.").font(.subheadline).foregroundStyle(Color.secondarioLife).frame(maxWidth: .infinity, alignment: .leading).padding(16)
                }
                ForEach(Array(log.prefix(5).enumerated()), id: \.offset) { i, l in
                    if i > 0 { Divider().padding(.leading, 16) }
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.titolo.t).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text("\(giornoBreve(l.data.t)) · \(durataBreve(l.durataSec.d / 60)) · \(l.esercizi.list.count) esercizi").font(.caption).foregroundStyle(Color.secondarioLife)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(Int(l.volumeTotaleKg.d)) kg").font(.subheadline).monospacedDigit()
                            if (l.prCount.int ?? 0) > 0 { Label("\(l.prCount.int ?? 0) PR", systemImage: "trophy.fill").font(.caption2.weight(.semibold)).foregroundStyle(Color(hex: "#FFD60A")) }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 11)
                }
            }
            .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }

        if mostraProgressi { CartaRecuperoMuscoli(recupero: q.recupero.list) }
    }

    // MARK: - PROGRESSI: sono in linea per il sotto 20?

    @ViewBuilder
    private func vistaProgressi(_ q: J) -> some View {
        obiettivo5000(q)

        // Le ultime 6 settimane: percentuale di sedute fatte (verde da 85%)
        let settimane: [(String, Int, Int)] = (-5...0).map { o in
            let w = tra("coach.quadroV2", .str(Tempo.oggi()), .n(o)).aderenza
            return (giornoBreve(Tempo.piuGiorni(q.settimana.dal.t, o * 7)), w.perc.int ?? 0, w.totali.int ?? 0)
        }
        Blocco(eti: "Costanza", etiDx: "obiettivo 85%") {
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(settimane.enumerated()), id: \.offset) { _, s in
                    VStack(spacing: 4) {
                        Text(s.2 == 0 ? "—" : "\(s.1)").font(.caption2.weight(.semibold)).monospacedDigit()
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(s.2 == 0 ? Color(uiColor: .tertiarySystemFill) : s.1 >= 85 ? Color(hex: "#30D158") : s.1 >= 60 ? Color(hex: "#FFD60A") : Color(hex: "#FF9500"))
                            .frame(height: max(6, CGFloat(s.1) * 0.9))
                        Text(s.0).font(.system(size: 9)).foregroundStyle(Color.secondarioLife).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 120, alignment: .bottom)
        }

        let p = q.pmc
        Blocco(eti: "Forma", etiDx: p.zonaForma.str) {
            HStack(spacing: 0) {
                cifra("Forma", String(format: "%+.0f", p.tsb.d), Color(hex: p.coloreForma.str ?? "#30D158"))
                cifra("Fitness", String(format: "%.0f", p.ctl.d), Disciplina.corsa)
                cifra("Fatica", String(format: "%.0f", p.atl.d), Color.secondarioLife)
            }
            let serie = p.serie.list
            if serie.count > 3 {
                GraficoLinee(serie: [(serie.map { $0.atl.d }, Color.secondarioLife.opacity(0.6)), (serie.map { $0.ctl.d }, Disciplina.accento)])
                    .frame(height: 110)
            }
            Text("Fitness = carico degli ultimi 42 giorni, fatica = ultimi 7. Forma sotto −20: troppa fatica.").font(.caption2).foregroundStyle(Color.secondarioLife)
        }

        let ck = q.checkins.list.reversed().filter { !$0.pesoKg.isNull || !$0.vitaCm.isNull }
        Blocco(eti: "Corpo", etiDx: "obiettivo −3 kg entro fine febbraio") {
            if ck.isEmpty {
                Text("Pesati a digiuno e misura la vita nel check-in della domenica.").font(.subheadline).foregroundStyle(Color.secondarioLife)
                Button("Fai il check-in") { foglio = "checkin" }.font(.subheadline.weight(.semibold))
            } else {
                let pesi = ck.filter { !$0.pesoKg.isNull }
                let vite = ck.filter { !$0.vitaCm.isNull }
                HStack(spacing: 0) {
                    if let ultimo = pesi.last {
                        cifra("Peso", String(format: "%.1f kg", ultimo.pesoKg.d).replacingOccurrences(of: ".", with: ","), .primary, sotto: pesi.count > 1 ? String(format: "%+.1f", ultimo.pesoKg.d - pesi[0].pesoKg.d).replacingOccurrences(of: ".", with: ",") : nil)
                    }
                    if let ultima = vite.last {
                        cifra("Vita", String(format: "%.0f cm", ultima.vitaCm.d), .primary, sotto: vite.count > 1 ? String(format: "%+.0f", ultima.vitaCm.d - vite[0].vitaCm.d) : nil)
                    }
                }
                if pesi.count > 1 {
                    GraficoLinee(serie: [(pesi.map { $0.pesoKg.d }, Disciplina.accento)], punti: true)
                        .frame(height: 90)
                }
            }
        }

        let pr = q.primati
        Blocco(eti: "Previsioni e record") {
            HStack(spacing: 0) {
                cifra("1 km", tra("coach.mmss", pr.stima1k).t, .primary)
                cifra("3 km", tra("coach.mmss", pr.stima3k).t, .primary)
                cifra("5 km", tra("coach.mmss", pr.stima5k).t, Disciplina.corsa)
                cifra("10 km", tra("coach.mmss", pr.stima10k).t, .primary)
            }
            RigaValore(etichetta: "Corsa più lunga", valore: km(pr.corsaPiuLungaKm.d))
            RigaValore(etichetta: "Totale", valore: "\(km(pr.totaleKm.d)) in \(pr.totaleCorse.int ?? 0) corse")
            RigaValore(etichetta: "Volume palestra", valore: "\(Int(q.volumeTotaleStorico.d)) kg")
        }

        vistaCorsa(q)
    }

    private func cifra(_ etichetta: String, _ valore: String, _ colore: Color, sotto: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(etichetta).font(.caption).foregroundStyle(Color.secondarioLife)
            Text(valore).font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(colore).lineLimit(1).minimumScaleFactor(0.6)
            if let sotto { Text(sotto).font(.caption2).monospacedDigit().foregroundStyle(Color.secondarioLife) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Il dettaglio di una seduta (passi, azioni)

    private func dettaglioSeduta(_ s: J) -> some View {
        let d = Disciplina.di(s.tipo.t)
        let passi = s.passiEspansi.list
        return NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(d.nome, systemImage: d.icona).font(.subheadline.weight(.semibold)).foregroundStyle(d.colore)
                        Text(s.titolo.t).font(.title2.weight(.bold))
                        Text("\(giornoBreve(s.data.t))\(s.ora.str.map { " · \($0)" } ?? "")\(s.km.d > 0 ? " · \(km(s.km.d))" : "")\(s.minuti.d > 0 ? " · \(durataBreve(s.minuti.d))" : "")").font(.subheadline).foregroundStyle(Color.secondarioLife)
                        if !s.conformita.isNull, s.conformita.stato.t != "grigio" { BollinoConformita(c: s.conformita) }
                        if !s.profilo.isNull { ProfileChartView(profilo: s.profilo, altezza: 54).padding(.top, 4) }
                    }
                    .padding(.vertical, 4)
                }
                if !passi.isEmpty {
                    Section("Passi") {
                        ForEach(Array(passi.enumerated()), id: \.offset) { _, p in
                            HStack(spacing: 10) {
                                RoundedRectangle(cornerRadius: 2).fill(colorePasso(p.intensita.t)).frame(width: 4, height: 30)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(p.nome.str ?? "Blocco").font(.subheadline.weight(.medium))
                                    Text(p.tipo.t == "distanza" ? "\(p.metri.int ?? 0) m" : tra("coach.mmss", p.secondi).t).font(.caption).foregroundStyle(Color.secondarioLife)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 1) {
                                    if p.passoSec.vero { Text("\(tra("coach.mmss", p.passoSec).t)/km").font(.subheadline.weight(.semibold)).monospacedDigit() }
                                    if p.kmh.vero { Text(String(format: "%.1f km/h", p.kmh.d).replacingOccurrences(of: ".", with: ",")).font(.caption).monospacedDigit().foregroundStyle(Color.secondarioLife) }
                                }
                            }
                        }
                    }
                }
                if !s.esercizi.list.isEmpty {
                    Section("Esercizi") {
                        ForEach(Array(s.esercizi.list.enumerated()), id: \.offset) { _, e in
                            HStack {
                                Text(e.nome.t).font(.subheadline)
                                Spacer()
                                Text("\(e.serieTarget.int ?? 3) × \(e.ripTarget.t)").font(.subheadline).monospacedDigit().foregroundStyle(Color.secondarioLife)
                            }
                        }
                    }
                }
                if !s.versioneMinima.isNull {
                    Section("Versione minima") {
                        Text(s.versioneMinima.descrizione.str ?? s.versioneMinima.titolo.t).font(.subheadline)
                    }
                }
                Section {
                    Button { dettaglio = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { avvia(s, minima: false) } } label: { Label("Inizia", systemImage: "play.fill") }
                    if !s.versioneMinima.isNull {
                        Button { dettaglio = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { avvia(s, minima: true) } } label: { Label("Inizia la versione minima", systemImage: "play") }
                    }
                    if s.tipo.t != "palestra" {
                        if s.garminStato.str == "inviato" && !s.garminDaInviare.vero && invioGarmin != s.id.t {
                            Label("Già su Garmin", systemImage: "checkmark.circle.fill").foregroundStyle(Color(hex: "#30D158"))
                        } else {
                            Button { inviaGarmin(s) } label: {
                                Label(invioGarmin == s.id.t ? "Invio a Garmin…" : "Invia al Garmin", systemImage: "applewatch.radiowaves.left.and.right")
                            }
                            .disabled(invioGarmin == s.id.t)
                        }
                        Button { esportaFIT(s) } label: { Label("Esporta il file .FIT", systemImage: "square.and.arrow.up") }
                        Button { dettaglio = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { builder = BuilderAperto(s: s, data: s.data.t) } } label: { Label("Modifica", systemImage: "slider.horizontal.3") }
                    }
                }
                Section {
                    Button {
                        let n = tra("coach.spostaPiano", s.data, .n(1)).int ?? 0
                        avviso("Piano spostato di un giorno (\(n) sedute)")
                        dettaglio = nil
                    } label: { Label("Non riesco: sposta il piano di un giorno", systemImage: "arrow.right.circle") }
                    Button { tra("coach.segnaSeduta", s.id, "fatto"); dettaglio = nil } label: { Label("Segna come fatta", systemImage: "checkmark.circle") }
                    Button(role: .destructive) { tra("coach.segnaSeduta", s.id, "saltato"); dettaglio = nil } label: { Label("Segna come saltata", systemImage: "xmark.circle") }
                    Button(role: .destructive) { tra("coach.eliminaSeduta", s.id); dettaglio = nil } label: { Label("Elimina dal piano", systemImage: "trash") }
                }
            }
            .navigationTitle("Seduta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { dettaglio = nil } } }
        }
        .presentationDetents([.large])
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

    // MARK: - Azioni

    /// Chiusi i player: se la seduta risulta fatta e non ha il feedback, 10 secondi di sforzo e dolore.
    private func chiediFeedback() {
        guard let id = avviata else { return }
        avviata = nil
        Notifiche.s.riprogramma()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if tra("regole.senzaFeedback", .str(id)).vero { feedbackPer = IdTesto(id: id) }
        }
    }

    private func avvia(_ s: J, minima: Bool, forza: String? = nil) {
        tocco()
        avviata = s.id.str
        let apriPalestra = forza == "palestra" || (forza != "corsa" && s.tipo.t == "palestra")
        if apriPalestra {
            playerPalestra = PalestraAperta(s: s, titolo: s.titolo.t, minima: minima)
        } else {
            playerCorsa = SedutaAperta(s: s, minima: minima)
        }
    }

    private func inviaGarmin(_ s: J) {
        invioGarmin = s.id.t
        Task {
            let esito = await GarminBridge.inviaSeduta(s)
            await MainActor.run {
                invioGarmin = nil
                avviso(esito.messaggio, errore: !esito.ok)
                if !esito.ok, esito.messaggio.contains("Configura") {
                    dettaglio = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { foglio = "garmin" }
                }
            }
        }
    }

    private func esportaFIT(_ s: J) {
        let passi = s.passi.list.isEmpty ? tra("passi.leggiAllenamento", s.sottotitolo).passi : s.passi
        guard let url = GarminBridge.creaFileFIT(nome: s.titolo.t, passi: passi) else {
            avviso("Non riesco a creare il file .FIT", errore: true)
            return
        }
        dettaglio = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { fitFile = FileFITCondiviso(url: url) }
    }

    private func sincronizza() {
        sincronizzo = true
        Task {
            let esito = await GarminBridge.giro(forza: true) ?? GarminBridge.Esito(ok: true, messaggio: "Sincronizzazione già in corso.")
            await MainActor.run {
                sincronizzo = false
                avviso(esito.messaggio, errore: !esito.ok)
                if !esito.ok, esito.messaggio.contains("Configura") { foglio = "garmin" }
            }
        }
    }
}

/// Grafico a linee leggero (un solo Canvas): Swift Charts ricalcolava tutto a ogni movimento della
/// barra in basso e faceva scattare lo scorrimento.
struct GraficoLinee: View {
    let serie: [([Double], Color)]
    var punti = false

    var body: some View {
        let tutti = serie.flatMap { $0.0 }
        let minimo = tutti.min() ?? 0
        let massimo = tutti.max() ?? 1
        let ampiezza = max(0.0001, massimo - minimo)
        Canvas { ctx, dim in
            for (valori, colore) in serie where valori.count > 1 {
                let passo = dim.width / CGFloat(valori.count - 1)
                var linea = Path()
                for (i, v) in valori.enumerated() {
                    let pt = CGPoint(x: CGFloat(i) * passo, y: dim.height - 4 - CGFloat((v - minimo) / ampiezza) * (dim.height - 8))
                    if i == 0 { linea.move(to: pt) } else { linea.addLine(to: pt) }
                    if punti { ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 3, y: pt.y - 3, width: 6, height: 6)), with: .color(colore)) }
                }
                ctx.stroke(linea, with: .color(colore), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

/// Settimana o Progressi: si sceglie toccando il titolo, come nelle app di Apple.
private struct MenuTitoloPiano: ViewModifier {
    let attivo: Bool
    @Binding var scelta: String
    func body(content: Content) -> some View {
        if attivo {
            content.toolbarTitleMenu {
                Picker("Vista", selection: $scelta) {
                    Label("Settimana", systemImage: "calendar").tag("settimana")
                    Label("Progressi", systemImage: "chart.line.uptrend.xyaxis").tag("progressi")
                }
            }
        } else {
            content
        }
    }
}

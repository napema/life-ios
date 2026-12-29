import SwiftUI

/// Home: quello che serve a colpo d'occhio, ogni volta che si apre Life.
/// 1. Adesso: la cosa che conta a quest'ora, scritta da Claude mettendo insieme corpo e giornata.
/// 2. Da fare: impegni, sedute, task e abitudini in un elenco solo.
/// 3. Come sei messo: corpo, soldi, prove e domani, quattro riquadri.
struct Home: View {
    @ObservedObject private var archivio = Archivio.s
    @ObservedObject private var statoArchivio = StatoArchivio.s
    @ObservedObject private var logica = Logica.s
    @ObservedObject private var perf = StatoPerf.s
    @ObservedObject private var rete = Rete.s
    @State private var ora = Date()
    @State private var taskAperto: TaskAperto?
    @State private var tutto = false
    @State private var impostazioni = false

    private struct Voce: Identifiable {
        let id: String
        /// Minuti dalla mezzanotte; -1 per tutto il giorno.
        let quando: Int
        let etichetta: String
        var fine: Int?
        let nome: String
        let sotto: String
        let colore: Color
        var task: J?
        var inPerf = false
        let apri: () -> Void
    }

    // MARK: - La giornata

    private func minuti(_ hhmm: String) -> Int {
        let p = hhmm.split(separator: ":").map { Int($0) ?? 0 }
        return (p.first ?? 0) * 60 + (p.count > 1 ? p[1] : 0)
    }

    private func voceEvento(_ e: J, sorgenti: [Sorgente]) -> Voce {
        let lezione = e.own_event_id.isNull ? Lezione.di(e) : nil
        let inizio = Tempo.oraRoma(e.start_at.str) ?? "00:00", fine = Tempo.oraRoma(e.end_at.str) ?? "00:00"
        let tutto = e.all_day.vero
        let dove = lezione?.dove ?? e.location.t
        return Voce(
            id: "e:\(e.id.t)", quando: tutto ? -1 : minuti(inizio), etichetta: tutto ? "oggi" : inizio, fine: tutto ? nil : minuti(fine),
            nome: lezione?.titolo ?? (e.summary.t.isEmpty ? "(senza titolo)" : e.summary.t),
            sotto: [tutto ? "Tutto il giorno" : "fino alle \(fine)", dove].filter { !$0.isEmpty }.joined(separator: ", "),
            colore: Color.life(sorgenti.first { $0.id == e.subscription_id.t }?.colore)
        ) { Instradatore.s.apri(.calendario) }
    }

    private func prova(_ e: J, _ sorgenti: [Sorgente]) -> Bool {
        let t = e.summary.t.lowercased() + " " + (sorgenti.first { $0.id == e.subscription_id.t }?.nome ?? "").lowercased()
        return ["accertament", "esame", "valutazion"].contains { t.contains($0) }
    }

    /// Le lezioni di fila dello stesso calendario stanno in una riga sola: sei righe uguali nascondono il resto.
    private func impegni(_ eventi: [J], sorgenti: [Sorgente], oraMin: Int) -> [Voce] {
        var fuori: [Voce] = []
        var catena: [J] = []
        func chiudi() {
            defer { catena = [] }
            guard catena.count > 1 else {
                if let e = catena.first { fuori.append(voceEvento(e, sorgenti: sorgenti)) }
                return
            }
            let righe = catena.map { voceEvento($0, sorgenti: sorgenti) }
            let fine = righe.compactMap(\.fine).max() ?? 0
            let adesso = righe.first { $0.quando <= oraMin && ($0.fine ?? 0) > oraMin } ?? righe.first { $0.quando > oraMin }
            let s = sorgenti.first { $0.id == catena[0].subscription_id.t }
            fuori.append(Voce(
                id: "b:\(catena[0].id.t)", quando: righe[0].quando, etichetta: righe[0].etichetta, fine: fine, nome: s?.nome ?? "Calendario",
                sotto: "\(catena.count) di fila fino alle \(testo(fine))" + (adesso.map { ", \($0.quando <= oraMin ? "ora" : "poi") \($0.nome)" } ?? ""),
                colore: Color.life(s?.colore)
            ) { Instradatore.s.apri(.calendario) })
        }
        for (_, gruppo) in Dictionary(grouping: eventi, by: { $0.subscription_id.t }) {
            for e in gruppo.sorted(by: { $0.start_at.t < $1.start_at.t }) {
                if e.all_day.vero || prova(e, sorgenti) || !e.own_event_id.isNull {
                    fuori.append(voceEvento(e, sorgenti: sorgenti))
                    continue
                }
                if let u = catena.last, minuti(Tempo.oraRoma(e.start_at.str) ?? "00:00") - minuti(Tempo.oraRoma(u.end_at.str) ?? "00:00") > 15 { chiudi() }
                catena.append(e)
            }
            chiudi()
        }
        return fuori
    }

    private func testo(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }

    private func fatta(_ s: J) -> Bool {
        ["verde", "giallo", "arancione"].contains(s.conformita.stato.t) || s.stato.t == "fatto" || s.stato.t == "minima"
    }

    // MARK: - Pagina

    var body: some View {
        let _ = archivio.versione
        let _ = logica.versione
        let oggi = Tempo.oggi()
        let oraMin = minuti(Tempo.oraRoma(ora))
        let (da, a) = Tempo.intervallo(oggi)
        let sorgenti = Azioni.sorgenti
        let tasks = Azioni.tasks.filter { Azioni.inOggi($0, oggi) }.sorted(by: Azioni.ordina)
        let carte = logica.chiama("home.oggi")
        let sedute = logica.chiama("allenamenti.coach.quadroV2", .str(oggi), .n(0)).seduteOggi.list
        let voci = daFare(eventi: Azioni.eventi(da: da, a: a).filter { $0.seduta_id.isNull }, sorgenti: sorgenti, tasks: tasks, sedute: sedute, oraMin: oraMin)
        let abitudini = (carte.abitudini.gettoni.isNull ? carte.abitudini.giornata : carte.abitudini.gettoni).list.sorted { ($0.ora.str ?? "99") < ($1.ora.str ?? "99") }

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                avvisoStato
                adesso(voci: voci, tasks: tasks, oraMin: oraMin)
                elenco(voci, tasks: tasks, abitudini: abitudini, oraMin: oraMin)
                Sezione("Come sei messo") { riquadri(carte: carte, oggi: oggi, sorgenti: sorgenti) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .background { SfondoLife() }
        .navigationTitle(saluto)
        .navigationSubtitle(dataLunga(oggi))
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar { BottoneImpostazioni() }
        .sheet(item: $taskAperto) { a in SchedaTask(idTask: a.task.id.t) }
        .sheet(isPresented: $impostazioni) { NavigationStack { VistaImpostazioni() } }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) {
            ora = $0
            Task { await perf.aggiorna() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            ora = Date()
            Task { await perf.aggiorna() }
        }
        .task { await perf.aggiorna(forza: true) }
        .refreshable {
            Logica.s.sincronizza()
            await Archivio.s.sincronizza()
            await perf.aggiorna(forza: true)
        }
    }

    private var saluto: String {
        switch Tempo.calRoma.component(.hour, from: ora) {
        case 5..<13: "Buongiorno"
        case 13..<18: "Buon pomeriggio"
        case 18..<22: "Buonasera"
        default: "Buonanotte"
        }
    }

    /// Avviso compatto solo quando la sincronizzazione o il collegamento con Perf non rispondono davvero.
    @ViewBuilder
    private var avvisoStato: some View {
        if rete.daRifare {
            Button {
                tocco()
                impostazioni = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.pericoloLife)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Accesso scaduto")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.primary)
                        Text("Tocca per rientrare e riprendere aggiornamenti e Perf.")
                            .font(.caption)
                            .foregroundStyle(Color.secondarioLife)
                    }
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.terziarioLife)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .vetroLife(20)
            }
            .buttonStyle(.plain)
        } else if case .errore(let msg) = statoArchivio.stato {
            Button {
                tocco()
                impostazioni = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                        .foregroundStyle(Color(hex: "#FF9500"))
                    Text("Sincronizzazione bloccata: \(msg)")
                        .font(.caption)
                        .foregroundStyle(Color.secondarioLife)
                        .lineLimit(2)
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.terziarioLife)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .vetroLife(18)
            }
            .buttonStyle(.plain)
        } else if let err = perf.errore, perf.valido.isNull {
            Button {
                tocco()
                Task { await perf.aggiorna(forza: true) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "heart.slash.fill")
                        .foregroundStyle(Color(hex: "#FF9500"))
                    Text("Perf non aggiornato: \(err). Tocca per riprovare.")
                        .font(.caption)
                        .foregroundStyle(Color.secondarioLife)
                        .lineLimit(2)
                    Spacer(minLength: 6)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .vetroLife(18)
            }
            .buttonStyle(.plain)
        }
    }

    private func dataLunga(_ g: String) -> String {
        let (_, m, d) = Tempo.parti(g)
        return "\(Tempo.settimanaLunga[Tempo.giornoSettimana(g)].maiuscola) \(d) \(Tempo.mesiLunghi[m - 1].lowercased())"
    }

    /// Quello che resta di oggi, in ordine di orologio.
    private func daFare(eventi: [J], sorgenti: [Sorgente], tasks: [J], sedute: [J], oraMin: Int) -> [Voce] {
        var v = impegni(eventi, sorgenti: sorgenti, oraMin: oraMin).filter { ($0.fine ?? 24 * 60) > oraMin }
        for s in sedute where !fatta(s) {
            let quanto = [s.minuti.d > 0 ? "\(Int(s.minuti.d)) minuti" : nil, s.km.d > 0 ? String(format: "%.1f km", s.km.d).replacingOccurrences(of: ".", with: ",") : nil].compactMap { $0 }
            v.append(Voce(id: "s:\(s.id.t)", quando: s.ora.str.map(minuti) ?? 18 * 60, etichetta: s.ora.str ?? "oggi", nome: s.titolo.str ?? "Allenamento",
                          sotto: quanto.isEmpty ? "Allenamento" : quanto.joined(separator: ", "), colore: Color(hex: "#FF8B3D"), inPerf: true) { ApriPerf.seduta(s.id.str) })
        }
        for t in tasks {
            guard let o = Azioni.ora(t) else { continue }
            v.append(voceTask(t, quando: minuti(o), etichetta: o))
        }
        return v.sorted { $0.quando < $1.quando }
    }

    private func voceTask(_ t: J, quando: Int, etichetta: String) -> Voce {
        Voce(id: "t:\(t.id.t)", quando: quando, etichetta: etichetta, nome: t.title.t.isEmpty ? "Senza titolo" : t.title.t, sotto: "", colore: .successoLife, task: t) { taskAperto = TaskAperto(task: t) }
    }

    // MARK: - 1. Adesso

    /// Le parole di Claude; se il server tace, quelle che si ricavano dalla giornata.
    private func parole(voci: [Voce], tasks: [J], oraMin: Int) -> StatoPerf.Momento {
        if let m = perf.momento(ora) { return m }
        let prossima = voci.first { $0.quando >= 0 }
        let senzaOra = tasks.filter { Azioni.ora($0) == nil }.count
        if let p = prossima {
            let fra = p.quando - oraMin
            let quando = fra <= 0 ? "è adesso" : fra < 60 ? "tra \(fra) minuti" : "alle \(p.etichetta)"
            return .init(titolo: p.nome, testo: "\(p.nome) \(quando)." + (senzaOra > 0 ? " Poi restano \(senzaOra == 1 ? "un task" : "\(senzaOra) task")." : ""), fare: "", porta: p.inPerf ? "seduta" : "calendario")
        }
        if senzaOra > 0 { return .init(titolo: senzaOra == 1 ? "Un task da chiudere" : "\(senzaOra) task da chiudere", testo: "Nessun impegno con un orario: scegli da dove cominciare.", fare: "", porta: "compiti") }
        return .init(titolo: "Niente in sospeso", testo: "Per oggi hai chiuso tutto.", fare: "", porta: "")
    }

    private func adesso(voci: [Voce], tasks: [J], oraMin: Int) -> some View {
        let p = parole(voci: voci, tasks: tasks, oraMin: oraMin)
        let suo = perf.momento(ora) != nil
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: suo ? "sparkles" : "clock")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(suo ? Color(hex: "#BF5AF2") : Color.secondarioLife)
                    .frame(width: 22, height: 22)
                    .background((suo ? Color(hex: "#BF5AF2") : Color.primary).opacity(suo ? 0.16 : 0.08), in: Circle())
                Text("Adesso").font(.footnote.weight(.semibold))
                Spacer()
            }
            .foregroundStyle(Color.secondarioLife)
            VStack(alignment: .leading, spacing: 4) {
                Text(p.titolo).font(.title2.weight(.semibold)).lineLimit(2)
                Text(p.testo).font(.subheadline).foregroundStyle(Color.secondarioLife).fixedSize(horizontal: false, vertical: true)
            }
            if let meta = destinazione(p.porta) {
                Button {
                    tocco()
                    meta.apri()
                } label: {
                    HStack(spacing: 6) {
                        Text(p.fare.isEmpty ? meta.nome : p.fare).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Image(systemName: "chevron.right").font(.caption.weight(.bold))
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 40)
                    .background(Color.primary.opacity(0.1), in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(StilePremuto())
            } else if !p.fare.isEmpty {
                Text(p.fare).font(.subheadline.weight(.semibold))
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vetroLife(26)
        .animation(.snappy, value: p)
    }

    private func destinazione(_ porta: String) -> (nome: String, apri: () -> Void)? {
        switch porta {
        case "": nil
        case "calendario": ("Calendario", { Instradatore.s.apri(.calendario) })
        case "compiti": ("To do", { Instradatore.s.apri(.todo) })
        case "seduta": ("Apri la seduta", { ApriPerf.seduta(logica.chiama("allenamenti.coach.quadroV2", .str(Tempo.oggi()), .n(0)).seduteOggi.list.first { !fatta($0) }?.id.str) })
        default: ApriPerf.Pagina(rawValue: porta).map { p in ("Apri in Perf", { ApriPerf.apri(p) }) }
        }
    }

    // MARK: - 2. Da fare

    private func elenco(_ voci: [Voce], tasks: [J], abitudini: [J], oraMin: Int) -> some View {
        let righe = voci + tasks.filter { Azioni.ora($0) == nil }.map { voceTask($0, quando: 24 * 60, etichetta: "") }
        let viste = tutto ? righe : Array(righe.prefix(5))
        let restano = abitudini.filter { !$0.fatta.vero && !$0.saltata.vero }
        let prossimaId = voci.first { ($0.quando >= 0 && $0.quando <= oraMin && ($0.fine ?? 0) > oraMin) || ($0.quando > oraMin && $0.quando - oraMin <= 90) }?.id
        return Sezione("Da fare", coda: { Text(righe.isEmpty ? "" : "\(righe.count)").monospacedDigit() }) {
            VStack(spacing: 0) {
                if righe.isEmpty {
                    Text("Niente in lista per il resto di oggi.")
                        .font(.subheadline).foregroundStyle(Color.secondarioLife)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
                ForEach(Array(viste.enumerated()), id: \.element.id) { i, v in
                    if i > 0 { Divider().padding(.leading, 62) }
                    riga(v, oraMin: oraMin, evidenziaCountdown: v.id == prossimaId)
                }
                if righe.count > 5 {
                    Divider().padding(.leading, 62)
                    Button {
                        tocco()
                        withAnimation(.snappy) { tutto.toggle() }
                    } label: {
                        Text(tutto ? "Mostra meno" : "Altre \(righe.count - 5)")
                            .font(.footnote.weight(.semibold)).foregroundStyle(Color.secondarioLife)
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if !restano.isEmpty {
                    Divider()
                    rigaAbitudini(restano)
                }
            }
            .vetroLife()
            .animation(.snappy(duration: 0.28), value: tutto)
        }
    }

    private func riga(_ v: Voce, oraMin: Int, evidenziaCountdown: Bool) -> some View {
        let inCorso = evidenziaCountdown && v.quando >= 0 && v.quando <= oraMin && (v.fine ?? 0) > oraMin
        let fraMin = (evidenziaCountdown && !inCorso && v.quando > oraMin) ? (v.quando - oraMin) : nil
        return HStack(spacing: 12) {
            if let t = v.task {
                Casella(task: t, lato: 22).frame(width: 34)
            } else {
                Capsule().fill(v.colore).frame(width: 4, height: 30).frame(width: 34)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(v.nome).font(.subheadline.weight(.medium)).lineLimit(1)
                if !v.sotto.isEmpty { Text(v.sotto).font(.caption).foregroundStyle(Color.secondarioLife).lineLimit(1) }
            }
            Spacer(minLength: 8)
            if inCorso {
                Text("Ora")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.pericoloLife)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.pericoloLife.opacity(0.14), in: Capsule())
            } else if let fraMin {
                Text("Tra \(fraMin)m")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color(hex: "#FF9500"))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(hex: "#FF9500").opacity(0.14), in: Capsule())
            }
            Text(v.etichetta).font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(Color.secondarioLife)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
        .onTapGesture {
            tocco()
            v.apri()
        }
        .accessibilityAddTraits(.isButton)
    }

    /// Le abitudini che mancano, da segnare con un tocco senza lasciare la Home.
    private func rigaAbitudini(_ restano: [J]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(restano.enumerated()), id: \.offset) { _, r in
                    Button {
                        toccoForte()
                        var v = r
                        v["modulo"] = "abitudini"
                        withAnimation(.snappy) {
                            logica.chiama("home.fai", v)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(r.emoji.str ?? "⭐️")
                            Text(r.nome.t).font(.footnote.weight(.medium)).lineLimit(1)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.6))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(StilePremuto())
                    .accessibilityLabel("Segna \(r.nome.t)")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }

    // MARK: - 3. Come sei messo

    private func riquadri(carte: J, oggi: String, sorgenti: [Sorgente]) -> some View {
        let corpo = perf.valido, fin = carte.finanze, rank = carte.rank
        let esame = rank.ontrack.list.first
        let domani = Tempo.piuGiorni(oggi, 1)
        let (da, a) = Tempo.intervallo(domani)
        let primo = Azioni.eventi(da: da, a: a).filter { !$0.all_day.vero }.min { $0.start_at.t < $1.start_at.t }
        let recupero: Int? = corpo.recupero.num.map { Int($0.rounded()) }
        var dettagli: [String] = []
        if let x = corpo.sonno.num { dettagli.append("sonno \(Int(x.rounded()))") }
        if let x = corpo.sforzo.num { dettagli.append("sforzo \(Int(x.rounded()))") }
        let soldi: String = fin.isNull ? "Da impostare" : (fin.oggiPuoi.str ?? fin.valore.str ?? "")
        let studio: String = esame?.quando.str ?? rank.valore.str ?? "In pari"
        let materia: String = esame?.titolo.str ?? rank.prova.str ?? rank.dettaglio.str ?? ""
        let alle: String = primo.flatMap { Tempo.oraRoma($0.start_at.str) } ?? "Libero"
        let chi: String = primo.map { Lezione.di($0)?.titolo ?? $0.summary.t } ?? "Nessun impegno con un orario"
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            riquadro("Corpo", "heart.fill", "#FF8B3D", valore: recupero.map { "\($0)" } ?? "Senza dati", sotto: recupero == nil ? "manca la notte" : dettagli.joined(separator: ", "), colore: recupero.map(tinta)) { ApriPerf.apri(.oggi) }
            riquadro("Budget", "eurosign", "#FF9500", valore: soldi, sotto: fin.oggiMale.vero ? "oltre la soglia" : "per oggi", colore: fin.oggiMale.vero ? .pericoloLife : nil) { apri("finanze") }
            riquadro("Rank", "graduationcap.fill", "#FFD60A", valore: studio, sotto: materia, colore: rank.urgente.vero ? .pericoloLife : nil) { apri("rank") }
            riquadro("Domani", "sunrise.fill", "#5AC8FA", valore: alle, sotto: chi) {
                StatoCalendario.s.ancora = domani
                Instradatore.s.apri(.calendario)
            }
        }
    }

    private func apri(_ id: String) { if let m = Modulo.di(id) { Instradatore.s.apri(m) } }

    private func tinta(_ recupero: Int) -> Color { recupero >= 67 ? .successoLife : recupero >= 34 ? Color(hex: "#FFCC00") : .pericoloLife }

    private func riquadro(_ nome: String, _ icona: String, _ tinta: String, valore: String, sotto: String, colore: Color? = nil, apri: @escaping () -> Void) -> some View {
        Button {
            tocco()
            apri()
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 7) {
                    Image(systemName: icona)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color(hex: tinta))
                        .frame(width: 26, height: 26)
                        .background(Color(hex: tinta).opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Text(nome).font(.footnote.weight(.semibold)).foregroundStyle(Color.secondarioLife).lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.terziarioLife)
                }
                Spacer(minLength: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(valore)
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(colore ?? Color.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText())
                        .frame(height: 28, alignment: .leading)
                    Text(sotto.isEmpty ? " " : sotto)
                        .font(.caption)
                        .foregroundStyle(Color.secondarioLife)
                        .lineLimit(1)
                        .frame(height: 15, alignment: .leading)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 112, maxHeight: 112, alignment: .topLeading)
            .vetroLife()
        }
        .buttonStyle(StilePremuto())
    }
}

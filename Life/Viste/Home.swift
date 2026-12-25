import SwiftUI

/// Home — Life Coach in stile iOS 27 Liquid Glass ("Domus").
/// Calma, ariosa, zero sovraccarico:
/// 1. Briefing del Coach (una frase chiara + anello unico della giornata)
/// 2. Unica Focus Card «Adesso» (una sola cosa alla volta, con azione diretta)
/// 3. Pulse di oggi (griglia 2×2 pulita: Budget, Pasti, Abitudini, Training + pillola Rank se rilevante)
/// 4. Prossimi passi (un solo contenitore compatto con selettore Prossimi · To do · Abitudini)
struct Home: View {
    private func apriModulo(_ m: Modulo) { Instradatore.s.apri(m) }
    private func cambiaScheda(_ s: String) { Instradatore.s.apri(s == "calendario" ? .calendario : .todo) }

    @ObservedObject private var archivio = Archivio.s
    @ObservedObject private var logica = Logica.s
    @State private var ora = Date()
    @State private var taskAperto: TaskAperto?
    @State private var filtroPassi: FiltroPassi = .prossimi

    private enum FiltroPassi: String, CaseIterable {
        case prossimi = "Prossimi"
        case todo = "To do"
        case abitudini = "Abitudini"
    }

    private struct VoceAgenda: Identifiable {
        let id: String
        let quando: Int
        let etichetta: String
        let fine: String?
        let nome: String
        let sotto: String?
        let colore: Color
        let fatta: Bool
        let apre: () -> Void
    }

    // MARK: - Compattazione agenda (invariata, zero duplicati)

    private func voceEvento(_ e: J, sorgenti: [Sorgente], adessoIso: String) -> VoceAgenda {
        let l = e.own_event_id.isNull ? Lezione.di(e) : nil
        let inizio = Tempo.oraRoma(e.start_at.str) ?? "00:00"
        let fine = Tempo.oraRoma(e.end_at.str) ?? "00:00"
        let orario = e.all_day.vero ? "Tutto il giorno" : "\(inizio) – \(fine)"
        let colore = Color.life(sorgenti.first { $0.id == e.subscription_id.t }?.colore)
        let nome = l?.titolo ?? (e.summary.t.isEmpty ? "(senza titolo)" : e.summary.t)
        let sotto = [orario, l?.dove ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        let fatta = !e.all_day.vero && e.end_at.t < adessoIso
        return VoceAgenda(
            id: "e:\(e.id.t)",
            quando: e.all_day.vero ? -1 : min(inizio),
            etichetta: e.all_day.vero ? "tutto" : inizio,
            fine: e.all_day.vero ? nil : fine,
            nome: nome,
            sotto: sotto,
            colore: colore,
            fatta: fatta
        ) { cambiaScheda("calendario") }
    }

    private func eProva(_ e: J, sorgenti: [Sorgente]) -> Bool {
        let titolo = e.summary.t.lowercased()
        let cal = (sorgenti.first { $0.id == e.subscription_id.t }?.nome ?? "").lowercased()
        return titolo.contains("accertament") || titolo.contains("esame") || titolo.contains("valutazion") || cal.contains("valutazion") || cal.contains("accertament")
    }

    private func compatta(_ eventi: [J], sorgenti: [Sorgente], adessoIso: String, oraMin: Int) -> [VoceAgenda] {
        var fuori: [VoceAgenda] = []
        var perCal: [String: [J]] = [:]
        var ordine: [String] = []
        for e in eventi {
            if e.all_day.vero || eProva(e, sorgenti: sorgenti) {
                fuori.append(voceEvento(e, sorgenti: sorgenti, adessoIso: adessoIso))
                continue
            }
            let c = e.subscription_id.t
            if perCal[c] == nil { ordine.append(c) }
            perCal[c, default: []].append(e)
        }
        for c in ordine {
            let lista = (perCal[c] ?? []).sorted { $0.start_at.t < $1.start_at.t }
            var catene: [[J]] = []
            var catena: [J] = []
            for e in lista {
                if let ultima = catena.last {
                    let pausa = min(Tempo.oraRoma(e.start_at.str) ?? "00:00") - min(Tempo.oraRoma(ultima.end_at.str) ?? "00:00")
                    if pausa > 15 {
                        catene.append(catena)
                        catena = []
                    }
                }
                catena.append(e)
            }
            if !catena.isEmpty { catene.append(catena) }
            for gruppo in catene {
                if gruppo.count == 1 {
                    fuori.append(voceEvento(gruppo[0], sorgenti: sorgenti, adessoIso: adessoIso))
                    continue
                }
                let figli = gruppo.map { voceEvento($0, sorgenti: sorgenti, adessoIso: adessoIso) }
                let da = Tempo.oraRoma(gruppo[0].start_at.str) ?? "00:00"
                let fineIso = gruppo.map { $0.end_at.t }.max() ?? gruppo[0].end_at.t
                let a = Tempo.oraRoma(fineIso) ?? "00:00"
                let nomeCal = sorgenti.first { $0.id == c }?.nome ?? "Calendario"
                let inCorso = figli.first { !$0.fatta && $0.quando <= oraMin }
                let coda = inCorso.map { " · ora: \($0.nome)" } ?? ""
                let sotto = "\(da) – \(a) · \(gruppo.count) periodi" + coda
                fuori.append(VoceAgenda(
                    id: "b:\(c):\(gruppo[0].id.t)",
                    quando: min(da),
                    etichetta: da,
                    fine: a,
                    nome: nomeCal,
                    sotto: sotto,
                    colore: Color.life(sorgenti.first { $0.id == c }?.colore),
                    fatta: fineIso < adessoIso
                ) { cambiaScheda("calendario") })
            }
        }
        return fuori
    }

    private func min(_ hhmm: String) -> Int {
        let p = hhmm.split(separator: ":").map { Int($0) ?? 0 }
        return (p.first ?? 0) * 60 + (p.count > 1 ? p[1] : 0)
    }

    private func dataLunga(_ g: String) -> String {
        let (_, m, d) = Tempo.parti(g)
        return "\(Tempo.settimanaLunga[Tempo.giornoSettimana(g)].maiuscola) \(d) \(Tempo.mesiLunghi[m - 1].lowercased())"
    }

    // MARK: - Body

    var body: some View {
        let _ = archivio.versione
        let _ = logica.versione
        let oggi = Tempo.oggi()
        let tasks = Azioni.tasks.filter { Azioni.inOggi($0, oggi) }.sorted(by: Azioni.ordina)
        let (da, a) = Tempo.intervallo(oggi)
        let eventi = Azioni.eventi(da: da, a: a).filter { $0.seduta_id.isNull }
        let sorgenti = Azioni.sorgenti

        let carte = logica.chiama("home.oggi")
        let q = logica.chiama("home.quadro")
        let tr = logica.chiama("allenamenti.coach.quadroV2", .str(oggi), .n(0))
        let regoleTr = logica.chiama("allenamenti.regole.regoleOggi", .str(oggi))
        let pastoB = logica.chiama("pasti.calcolo.bersagli")
        let pastoG = logica.chiama("pasti.calcolo.giornata", .str(oggi))

        let oraMin = min(Tempo.oraRoma(ora))
        let adessoIso = Tempo.iso(ora)
        let fasce: [String: (Int, String)] = ["mattina": (7, "mattina"), "pomeriggio": (13, "pom."), "preWorkout": (17, "pre"), "sera": (20, "sera"), "qualsiasi": (23, "")]

        var agenda: [VoceAgenda] = compatta(eventi, sorgenti: sorgenti, adessoIso: adessoIso, oraMin: oraMin)
        agenda += tasks.filter { $0.due_has_time.vero && !$0.due_at.isNull }.map { t in
            let o = Azioni.ora(t) ?? "00:00"
            return VoceAgenda(id: "t:\(t.id.t)", quando: min(o), etichetta: o, fine: nil, nome: t.title.t.isEmpty ? "Senza titolo" : t.title.t, sotto: "Task", colore: .successoLife, fatta: false) { taskAperto = TaskAperto(task: t) }
        }
        for v in q.giornata.list where v.chiave.t != "oggi:lavoro" {
            if v.modulo.t == "allenamenti", eventi.contains(where: { $0.summary.t.trimmingCharacters(in: .whitespaces).lowercased() == v.nome.t.trimmingCharacters(in: .whitespaces).lowercased() }) { continue }
            let m = Modulo.di(v.modulo.t)
            let f = fasce[v.fascia.str ?? "qualsiasi"]
            agenda.append(VoceAgenda(
                id: "m:\(v.chiave.t)",
                quando: v.ora.str.map(min) ?? (f?.0 ?? 23) * 60,
                etichetta: v.ora.str ?? f?.1 ?? "",
                fine: nil,
                nome: v.nome.t,
                sotto: v.dentro.str,
                colore: Color(hex: m?.colore ?? "#8E8E93"),
                fatta: v.fatta.vero || v.saltata.vero
            ) {
                if ["allenamenti", "mobilita"].contains(v.modulo.t) { Instradatore.s.allenati() } else if let m { apriModulo(m) }
            })
        }
        agenda.sort { $0.quando < $1.quando }

        let restano = agenda.filter { !$0.fatta }
        let prossima = agenda.first { !$0.fatta && ($0.fine.map(min) ?? $0.quando) >= oraMin }

        let fin = carte.finanze
        let abi = carte.abitudini
        let rnk = carte.rank
        let gettoni = (abi.gettoni.isNull ? abi.giornata : abi.gettoni).list.sorted { ($0.ora.str ?? "99") < ($1.ora.str ?? "99") }
        let fatteAbi = gettoni.filter { $0.fatta.vero || $0.saltata.vero }.count
        let abiRimaste = gettoni.filter { !$0.fatta.vero && !$0.saltata.vero }

        let seduteOggi = tr.seduteOggi.list
        let eFattaSeduta: (J) -> Bool = { ["verde", "giallo", "arancione"].contains($0.conformita.stato.t) || $0.stato.t == "fatto" || $0.stato.t == "minima" }
        let sedutaAperta = seduteOggi.first(where: { !eFattaSeduta($0) })
        let sedutaFatta = sedutaAperta == nil ? seduteOggi.first : nil

        let totPunti = gettoni.count + (seduteOggi.isEmpty ? 0 : 1) + agenda.count
        let fattiPunti = fatteAbi + (sedutaFatta != nil ? 1 : 0) + (agenda.count - restano.count)
        let progressoOggi = totPunti > 0 ? Double(fattiPunti) / Double(totPunti) : 1.0

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                // 1. Briefing del Life Coach: una frase chiara + anello unico della giornata
                briefingCoach(
                    progresso: progressoOggi,
                    prio: q.prio.list.first,
                    sedutaAperta: sedutaAperta,
                    sedutaFatta: sedutaFatta,
                    restano: restano.count,
                    tasks: tasks.count,
                    abiRimaste: abiRimaste.count,
                    oraMin: oraMin
                )

                // «Come sto»: recupero, sonno e sforzo scritti da Perf, solo se sono di oggi
                RigaComeSto()

                // 2. Unica Focus Card «ADESSO» (stile Domus Liquid Glass)
                focusCard(
                    q: q,
                    sedutaAperta: sedutaAperta,
                    regoleTr: regoleTr,
                    prossima: prossima,
                    primoTask: tasks.first,
                    oraMin: oraMin,
                    restano: restano.count
                )

                // 3. Pulse di oggi: griglia 2×2 pulita, simmetrica, senza rumore
                pulseOggi(
                    fin: fin,
                    pastoB: pastoB,
                    pastoG: pastoG,
                    gettoni: gettoni,
                    fatteAbi: fatteAbi,
                    tr: tr,
                    sedutaAperta: sedutaAperta,
                    sedutaFatta: sedutaFatta
                )

                // Pillola Rank compatta (solo se c'è una prova o stato rilevante)
                pillolaRank(rnk)

                // 4. Un solo blocco «Prossimi passi» con selettore pulito (niente 3 liste infinite)
                bloccoProssimiPassi(
                    restano: restano,
                    totaleAgenda: agenda.count,
                    tasks: tasks,
                    abiRimaste: abiRimaste,
                    totaleAbi: gettoni.count
                )
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .background(sfondoAmbientale)
        .navigationTitle(Self.saluto(ora: ora))
        .navigationSubtitle(dataLunga(oggi))
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar { BottoneImpostazioni() }
        .sheet(item: $taskAperto) { a in SchedaTask(idTask: a.task.id.t) }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) {
            ora = $0
            Task { await StatoPerf.s.aggiorna() }
        }
        .task { await StatoPerf.s.aggiorna(forza: true) }
    }

    private static func saluto(ora: Date) -> String {
        let h = Tempo.calRoma.component(.hour, from: ora)
        if h >= 5 && h < 13 { return "Buongiorno" }
        if h >= 13 && h < 18 { return "Buon pomeriggio" }
        if h >= 18 && h < 22 { return "Buonasera" }
        return "Buonanotte"
    }

    /// Sfondo calmo con leggerissimo alone morbido in alto (stile iOS 27 Liquid Glass / Domus).
    private var sfondoAmbientale: some View {
        ZStack(alignment: .top) {
            Color.sfondoLife.ignoresSafeArea()
            RadialGradient(
                colors: [Color.accentoLife.opacity(0.08), Color.clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 340
            )
            .ignoresSafeArea()
        }
    }

    // MARK: - 1. Briefing del Life Coach

    private func briefingCoach(
        progresso: Double,
        prio: J?,
        sedutaAperta: J?,
        sedutaFatta: J?,
        restano: Int,
        tasks: Int,
        abiRimaste: Int,
        oraMin: Int
    ) -> some View {
        let frase = fraseCoach(prio: prio, sedutaAperta: sedutaAperta, sedutaFatta: sedutaFatta, restano: restano, tasks: tasks, abiRimaste: abiRimaste, oraMin: oraMin)
        let perc = Int((Swift.min(1, Swift.max(0, progresso)) * 100).rounded())
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("IL TUO FOCUS")
                    .font(.caption2.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(Color.secondarioLife)
                Text(frase)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            ZStack {
                Anello(valore: progresso, misura: 46, spessore: 5, colore: perc >= 85 ? .successoLife : .accentoLife)
                Text("\(perc)%")
                    .font(.system(size: 11, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.primary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.lineaLife.opacity(0.45), lineWidth: 0.5)
        )
    }

    private func fraseCoach(
        prio: J?,
        sedutaAperta: J?,
        sedutaFatta: J?,
        restano: Int,
        tasks: Int,
        abiRimaste: Int,
        oraMin: Int
    ) -> String {
        if let p = prio, p.quando.str == "tardi" {
            return "Chiudi prima «\(p.nome.t)», poi il resto scivola via leggero."
        }
        if let s = sedutaAperta {
            let orario = s.ora.str.map { " alle \($0)" } ?? ""
            if oraMin >= 19 * 60 {
                return "Manca solo l'allenamento: anche la versione minima vale tutto."
            }
            return "Oggi conta «\(s.titolo.t)»\(orario). Una cosa alla volta."
        }
        if sedutaFatta != nil && restano == 0 && tasks == 0 && abiRimaste == 0 {
            return "Giornata chiusa al 100%. Recupera e goditi la serata."
        }
        if sedutaFatta != nil {
            if abiRimaste > 0 {
                return "Allenamento già portato a casa. Ti restano solo \(abiRimaste) abitudini."
            }
            return "Allenamento fatto. Il resto della giornata è in discesa."
        }
        if restano == 0 && tasks == 0 {
            return "Giornata leggera e libera. Prenditi il tuo ritmo."
        }
        if tasks > 0 {
            return "Poche cose chiare oggi: \(tasks) \(tasks == 1 ? "task" : "task") e \(restano) \(restano == 1 ? "impegno" : "impegni")."
        }
        return "Tutto sotto controllo. Segui solo il prossimo passo qui sotto."
    }

    // MARK: - 2. Unica Focus Card «Adesso» (Domus)

    @ViewBuilder
    private func focusCard(
        q: J,
        sedutaAperta: J?,
        regoleTr: J,
        prossima: VoceAgenda?,
        primoTask: J?,
        oraMin: Int,
        restano: Int
    ) -> some View {
        // Priorità 1: Urgenza / ritardo dal motore Life
        if let v = q.prio.list.first, v.quando.str == "tardi" {
            let m = Modulo.di(v.modulo.t)
            let sotto = [v.dentro.str, v.nomeFascia.str].compactMap { $0 }.joined(separator: " · ")
            domusFocus(
                badge: "IN RITARDO",
                icona: m?.icona ?? "bolt.fill",
                colore: .pericoloLife,
                titolo: v.nome.t,
                sotto: sotto
            ) {
                azionePrio(v, m: m, colore: .pericoloLife)
            }
        }
        // Priorità 2: Seduta di allenamento di oggi non ancora fatta
        else if let s = sedutaAperta {
            let rosso = Color(hex: "#FF453A")
            let haEs = !s.esercizi.list.isEmpty
            let eMista = haEs && (s.tipo.t == "mista" || s.km.d > 0 || !s.passi.list.isEmpty)
            let icona = eMista ? "figure.run" : s.tipo.t == "palestra" ? "dumbbell.fill" : s.tipo.t == "test" ? "stopwatch.fill" : "figure.run"
            let oraStr = s.ora.str ?? ""
            let quanto = [
                s.km.d > 0 ? String(format: "%.1f km", s.km.d).replacingOccurrences(of: ".", with: ",") : nil,
                s.minuti.d > 0 ? "\(Int(s.minuti.d))'" : nil,
                haEs ? "\(s.esercizi.list.count) esercizi" : nil,
                !oraStr.isEmpty ? "alle \(oraStr)" : nil
            ].compactMap { $0 }.joined(separator: " · ")
            let avvisoCoach = regoleTr.avvisi.list.first?.str

            domusFocus(
                badge: eMista ? "CORSA + PALESTRA" : "ALLENAMENTO DI OGGI",
                icona: icona,
                colore: rosso,
                titolo: s.titolo.t,
                sotto: quanto.isEmpty ? s.sottotitolo.t : quanto,
                notaCoach: avvisoCoach
            ) {
                HStack(spacing: 10) {
                    Button { apriTraining() } label: {
                        Label("Allenati", systemImage: "play.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(rosso, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    if !s.versioneMinima.isNull {
                        Button { apriTraining() } label: {
                            Text("Minima \(s.versioneMinima.minuti.int.map { "\($0)'" } ?? "")")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.primary)
                                .padding(.horizontal, 16)
                                .frame(height: 44)
                                .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        // Priorità 3: Priorità attuale (non in ritardo)
        else if let v = q.prio.list.first {
            let m = Modulo.di(v.modulo.t)
            let col = Color(hex: m?.colore ?? "#0A84FF")
            let sotto = [v.dentro.str, v.nomeFascia.str].compactMap { $0 }.joined(separator: " · ")
            domusFocus(
                badge: "ADESSO",
                icona: m?.icona ?? "sparkles",
                colore: col,
                titolo: v.nome.t,
                sotto: sotto
            ) {
                azionePrio(v, m: m, colore: col)
            }
        }
        // Priorità 4: Impegno di calendario imminente (entro 2 ore o in corso)
        else if let p = prossima, p.etichetta.contains(":"), p.quando - oraMin > -60, p.quando - oraMin <= 120 {
            let fra = p.quando - oraMin
            let badge = fra <= 0 ? "IN CORSO" : fra < 60 ? "TRA \(fra) MIN" : "ALLE \(p.etichetta)"
            domusFocus(
                badge: badge,
                icona: "calendar",
                colore: p.colore,
                titolo: p.nome,
                sotto: p.sotto ?? ""
            ) {
                Button(action: p.apre) {
                    Label("Apri in Calendario", systemImage: "arrow.up.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(p.colore, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        // Priorità 5: Primo task di oggi
        else if let t = primoTask {
            domusFocus(
                badge: "PROSSIMO TASK",
                icona: "checkmark.circle.fill",
                colore: .successoLife,
                titolo: t.title.t.isEmpty ? "Senza titolo" : t.title.t,
                sotto: Azioni.ora(t).map { "Previsto per le \($0)" } ?? "Da chiudere oggi"
            ) {
                HStack(spacing: 10) {
                    Button {
                        tocco()
                        Azioni.completa(t)
                    } label: {
                        Label("Segna fatto", systemImage: "checkmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(Color.successoLife, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Button { taskAperto = TaskAperto(task: t) } label: {
                        Text("Dettagli")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.primary)
                            .padding(.horizontal, 16)
                            .frame(height: 44)
                            .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        // Stato zen: tutto in ordine
        else {
            domusFocus(
                badge: "TUTTO IN ORDINE",
                icona: "sun.max.fill",
                colore: .successoLife,
                titolo: restano == 0 ? "Nessuna urgenza adesso" : "Momento libero",
                sotto: restano == 0 ? "Hai spazio per ricaricare le energie." : "Il prossimo impegno arriva più avanti."
            ) {
                EmptyView()
            }
        }
    }

    private func domusFocus<A: View>(
        badge: String,
        icona: String,
        colore: Color,
        titolo: String,
        sotto: String,
        notaCoach: String? = nil,
        @ViewBuilder azioni: () -> A
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: icona)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(colore.gradient, in: Circle())
                Text(badge)
                    .font(.caption2.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(colore)
                Spacer()
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(titolo)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Color.primary)
                    .lineLimit(2)
                if !sotto.isEmpty {
                    Text(sotto)
                        .font(.subheadline)
                        .foregroundStyle(Color.secondarioLife)
                        .lineLimit(2)
                }
            }

            if let notaCoach, !notaCoach.isEmpty {
                Label(notaCoach, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color(hex: "#FF9500"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(hex: "#FF9500").opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            azioni()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [colore.opacity(0.18), Color.cartaLife.opacity(0.92)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 26, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(colore.opacity(0.24), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func azionePrio(_ v: J, m: Modulo?, colore: Color) -> some View {
        if v.habitId.vero {
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                logica.chiama("home.fai", v)
            } label: {
                Label("Segna fatta", systemImage: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(colore, in: Capsule())
            }
            .buttonStyle(.plain)
        } else if v.apre.vero, let m {
            Button {
                if ["allenamenti", "mobilita"].contains(m.id) { Instradatore.s.allenati() } else { apriModulo(m) }
            } label: {
                Label(v.apre.t.contains("/inizia") ? "Avvia" : ["allenamenti", "mobilita"].contains(m.id) ? "Apri in Perf" : "Apri \(m.nome)", systemImage: "arrow.up.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(colore, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 3. Pulse di oggi (Griglia 2×2 stile Domus)

    private func pulseOggi(
        fin: J,
        pastoB: J,
        pastoG: J,
        gettoni: [J],
        fatteAbi: Int,
        tr: J,
        sedutaAperta: J?,
        sedutaFatta: J?
    ) -> some View {
        let kcal = Int(pastoG.totale.kcal.d)
        let kcalObj = pastoB.kcal.int ?? 0
        let ad = tr.aderenza
        let adTot = ad.totali.int ?? 0
        let adPerc = ad.perc.int ?? 0

        return VStack(alignment: .leading, spacing: 10) {
            Text("Oggi a colpo d'occhio")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.secondarioLife)
                .padding(.horizontal, 4)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                // 1. Budget oggi
                tileDomus(
                    titolo: "Budget",
                    icona: "eurosign.circle.fill",
                    colore: Color(hex: "#FF9500"),
                    apri: { Modulo.di("finanze").map(apriModulo) }
                ) {
                    Text(fin.isNull ? "—" : (fin.oggiPuoi.str ?? fin.valore.str ?? "—"))
                        .font(.title2.weight(.bold)).monospacedDigit()
                        .foregroundStyle(fin.oggiMale.vero ? Color.pericoloLife : Color.primary)
                        .lineLimit(1).minimumScaleFactor(0.65)
                    Text(fin.oggiMale.vero ? "oltre la soglia" : "disponibili oggi")
                        .font(.caption).foregroundStyle(Color.secondarioLife).lineLimit(1)
                }

                // 2. Energia & Pasti
                tileDomus(
                    titolo: "Pasti",
                    icona: "fork.knife",
                    colore: Color(hex: "#FF2D55"),
                    apri: { Modulo.di("pasti").map(apriModulo) }
                ) {
                    HStack(spacing: 8) {
                        Anello(valore: kcalObj > 0 ? Double(kcal) / Double(kcalObj) : 0, misura: 28, spessore: 4, colore: Color(hex: "#FF2D55"))
                        Text("\(kcal)")
                            .font(.title2.weight(.bold)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.65)
                    }
                    Text(kcalObj > 0 ? "su \(kcalObj) kcal" : "kcal oggi")
                        .font(.caption).foregroundStyle(Color.secondarioLife).lineLimit(1)
                }

                // 3. Abitudini
                tileDomus(
                    titolo: "Abitudini",
                    icona: "checkmark.seal.fill",
                    colore: Color(hex: "#5E5CE6"),
                    apri: { Modulo.di("abitudini").map(apriModulo) }
                ) {
                    HStack(spacing: 8) {
                        Anello(valore: gettoni.isEmpty ? 0 : Double(fatteAbi) / Double(gettoni.count), misura: 28, spessore: 4, colore: Color(hex: "#5E5CE6"))
                        (Text("\(fatteAbi)").font(.title2.weight(.bold)).monospacedDigit()
                         + Text("/\(gettoni.count)").font(.subheadline.weight(.medium)).foregroundColor(Color.secondarioLife))
                    }
                    Text(gettoni.isEmpty ? "nessuna oggi" : fatteAbi == gettoni.count ? "tutte chiuse ✓" : "\(gettoni.count - fatteAbi) da chiudere")
                        .font(.caption).foregroundStyle(Color.secondarioLife).lineLimit(1)
                }

                // 4. Training
                tileDomus(
                    titolo: "Allenamento",
                    icona: "figure.run",
                    colore: Color(hex: "#FF453A"),
                    apri: { apriTraining() }
                ) {
                    if sedutaFatta != nil {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.successoLife).font(.title3)
                            Text("Fatto").font(.title2.weight(.bold))
                        }
                        Text(adTot > 0 ? "Settimana \(adPerc)%" : (sedutaFatta?.titolo.t ?? "Completato"))
                            .font(.caption).foregroundStyle(Color.secondarioLife).lineLimit(1)
                    } else {
                        Text(adTot > 0 ? "\(adPerc)%" : (sedutaAperta != nil ? "Oggi" : "Riposo"))
                            .font(.title2.weight(.bold)).monospacedDigit()
                            .foregroundStyle(adTot > 0 && adPerc >= 85 ? Color.successoLife : Color.primary)
                            .lineLimit(1)
                        Text(adTot > 0 ? "\(ad.fatte.int ?? 0)/\(adTot) sedute sett." : (sedutaAperta?.titolo.t ?? "Giorno libero"))
                            .font(.caption).foregroundStyle(Color.secondarioLife).lineLimit(1)
                    }
                }
            }
        }
    }

    private func tileDomus<C: View>(
        titolo: String,
        icona: String,
        colore: Color,
        apri: @escaping () -> Void,
        @ViewBuilder contenuto: () -> C
    ) -> some View {
        Button {
            tocco()
            apri()
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: icona)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(colore)
                        .frame(width: 24, height: 24)
                        .background(colore.opacity(0.14), in: Circle())
                    Text(titolo)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.secondarioLife)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.terziarioLife)
                }
                VStack(alignment: .leading, spacing: 3) {
                    contenuto()
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.lineaLife.opacity(0.18), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Pillola Rank (discreta, solo se ha qualcosa da dire)

    @ViewBuilder
    private func pillolaRank(_ rnk: J) -> some View {
        if let m = Modulo.di("rank"), !rnk.isNull {
            let on = rnk.ontrack.list.first
            let valore = on?.titolo.t ?? rnk.valore.t
            let sotto = on != nil
                ? [on!.quando.t, on!.riga.t].filter { !$0.isEmpty }.joined(separator: " · ")
                : [rnk.prova.t, rnk.dettaglio.t].filter { !$0.isEmpty }.joined(separator: " · ")
            let col: Color = on != nil ? Color(hex: on!.colore.t) : (rnk.urgente.vero ? .pericoloLife : Color(hex: m.colore))

            if !valore.isEmpty || !sotto.isEmpty {
                Button {
                    tocco()
                    apriModulo(m)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: m.icona)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color(hex: m.colore))
                            .frame(width: 34, height: 34)
                            .background(Color(hex: m.colore).opacity(0.15), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Rank").font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                            if !sotto.isEmpty {
                                Text(sotto).font(.caption).foregroundStyle(Color.secondarioLife).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 8)
                        if !valore.isEmpty {
                            Text(valore)
                                .font(.caption.weight(.bold)).monospacedDigit()
                                .foregroundStyle(col)
                                .padding(.horizontal, 9).padding(.vertical, 4)
                                .background(col.opacity(0.14), in: Capsule())
                        }
                        Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(Color.terziarioLife)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 4. Unico blocco «Prossimi passi» (Prossimi · To do · Abitudini)

    private func bloccoProssimiPassi(
        restano: [VoceAgenda],
        totaleAgenda: Int,
        tasks: [J],
        abiRimaste: [J],
        totaleAbi: Int
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // Selettore compatto a pillole
            HStack(spacing: 6) {
                ForEach(FiltroPassi.allCases, id: \.self) { f in
                    let attiva = filtroPassi == f
                    let badge = f == .prossimi ? restano.count : f == .todo ? tasks.count : abiRimaste.count
                    Button {
                        tocco()
                        withAnimation(.snappy(duration: 0.22)) { filtroPassi = f }
                    } label: {
                        HStack(spacing: 5) {
                            Text(f.rawValue).font(.footnote.weight(attiva ? .semibold : .medium))
                            if badge > 0 {
                                Text("\(badge)")
                                    .font(.caption2.weight(.bold)).monospacedDigit()
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(attiva ? Color.white.opacity(0.24) : Color(uiColor: .tertiarySystemFill), in: Capsule())
                            }
                        }
                        .foregroundStyle(attiva ? .white : Color.secondarioLife)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(attiva ? Color.accentoLife : Color.cartaLife, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }

            // Contenuto unico, massimo 4 voci per mantenere calma e chiarezza
            VStack(spacing: 0) {
                switch filtroPassi {
                case .prossimi:
                    if restano.isEmpty {
                        rigaVuota(totaleAgenda > 0 ? "Hai chiuso tutto per oggi." : "Nessun impegno in calendario.")
                    } else {
                        ForEach(Array(restano.prefix(4).enumerated()), id: \.element.id) { i, v in
                            if i > 0 { Divider().padding(.leading, 68) }
                            Button(action: v.apre) {
                                HStack(spacing: 12) {
                                    VStack(alignment: .trailing, spacing: 1) {
                                        Text(v.etichetta == "tutto" ? "tutto" : v.etichetta)
                                            .font(.footnote.weight(.semibold)).monospacedDigit()
                                        if let f = v.fine {
                                            Text(f).font(.caption2).monospacedDigit().foregroundStyle(Color.secondarioLife)
                                        }
                                    }
                                    .frame(width: 42, alignment: .trailing)
                                    Capsule().fill(v.colore).frame(width: 3.5, height: 30)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(v.nome).font(.subheadline.weight(i == 0 ? .semibold : .regular)).lineLimit(1)
                                        if let s = v.sotto, !s.isEmpty {
                                            Text(s).font(.caption).foregroundStyle(Color.secondarioLife).lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        Divider().padding(.leading, 14)
                        piedeApri(restano.count > 4 ? "Vedi altri \(restano.count - 4) in Calendario" : "Apri Calendario") {
                            cambiaScheda("calendario")
                        }
                    }

                case .todo:
                    if tasks.isEmpty {
                        rigaVuota("Nessun task rimasto per oggi.")
                    } else {
                        ForEach(Array(tasks.prefix(4).enumerated()), id: \.element.id) { i, t in
                            if i > 0 { Divider().padding(.leading, 48) }
                            HStack(spacing: 12) {
                                Casella(task: t, lato: 22)
                                Text(t.title.t.isEmpty ? "Senza titolo" : t.title.t)
                                    .font(.subheadline).lineLimit(1)
                                Spacer(minLength: 0)
                                if let o = Azioni.ora(t) {
                                    Text(o).font(.caption).monospacedDigit().foregroundStyle(Color.secondarioLife)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                            .onTapGesture { taskAperto = TaskAperto(task: t) }
                        }
                        Divider().padding(.leading, 14)
                        piedeApri(tasks.count > 4 ? "Vedi tutti i \(tasks.count) task" : "Apri To do") {
                            cambiaScheda("oggi")
                        }
                    }

                case .abitudini:
                    if abiRimaste.isEmpty {
                        rigaVuota(totaleAbi > 0 ? "Tutte le abitudini di oggi sono chiuse ✓" : "Nessuna abitudine oggi.")
                    } else {
                        ForEach(Array(abiRimaste.prefix(5).enumerated()), id: \.offset) { i, r in
                            if i > 0 { Divider().padding(.leading, 52) }
                            Button {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                var v = r
                                v["modulo"] = "abitudini"
                                logica.chiama("home.fai", v)
                            } label: {
                                HStack(spacing: 12) {
                                    Text(r.emoji.str ?? "⭐️")
                                        .font(.title3)
                                        .frame(width: 30)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(r.nome.t).font(.subheadline.weight(.medium)).foregroundStyle(Color.primary).lineLimit(1)
                                        if let o = r.ora.str, !o.isEmpty {
                                            Text(o).font(.caption).monospacedDigit().foregroundStyle(Color.secondarioLife)
                                        }
                                    }
                                    Spacer(minLength: 8)
                                    Text("Fatta")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color(hex: "#5E5CE6"))
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(Color(hex: "#5E5CE6").opacity(0.14), in: Capsule())
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        Divider().padding(.leading, 14)
                        piedeApri("Apri Abitudini") { Modulo.di("abitudini").map(apriModulo) }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private func rigaVuota(_ testo: String) -> some View {
        Text(testo)
            .font(.subheadline)
            .foregroundStyle(Color.secondarioLife)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
    }

    private func piedeApri(_ testo: String, azione: @escaping () -> Void) -> some View {
        Button {
            tocco()
            azione()
        } label: {
            HStack {
                Text(testo).font(.footnote.weight(.semibold)).foregroundStyle(Color.accentoLife)
                Spacer()
                Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(Color.accentoLife)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Le sedute si aprono in Perf (se non si apre, Training in Life).
    private func apriTraining() {
        tocco()
        Instradatore.s.allenati()
    }
}

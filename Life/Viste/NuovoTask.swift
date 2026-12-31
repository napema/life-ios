import SwiftUI

/// Il pannello del «+». Dall'alto: cosa, quando, dove. Il resto sta in «Dettagli» e compare solo se c'è.
/// Quello che scrivi nel titolo («domani alle 15 #Studio !2») accende da solo le sue voci.
/// Invio aggiunge e resta aperto per il successivo; «Aggiungi» aggiunge e chiude.
struct NuovoTask: View {
    let contesto: [String: J]
    private enum Campo: Hashable {
        case titolo, note
        case voce(String)
    }
    private enum Calendario: Identifiable {
        case quando, scadenza, promemoria
        var id: Self { self }
    }
    private enum Giorno: CaseIterable {
        case oggi, sera, domani, unGiorno, data

        var nome: String {
            switch self {
            case .oggi: return "Oggi"
            case .sera: return "Stasera"
            case .domani: return "Domani"
            case .unGiorno: return "Un giorno"
            case .data: return "Data"
            }
        }
        var icona: String {
            switch self {
            case .oggi: return "star.fill"
            case .sera: return "moon.fill"
            case .domani: return "sunrise.fill"
            case .unGiorno: return "archivebox.fill"
            case .data: return "calendar"
            }
        }
    }

    @State private var testo = ""
    @State private var note = ""
    @State private var voci: [J] = []
    @State private var quando: Azioni.Quando?
    @State private var scadenza: String?
    @State private var priorita: Int?
    @State private var lista: (progetto: String, intestazione: String?)?
    @State private var etichette: [String] = []
    @State private var regola: String?
    @State private var minutiPrima: Set<Int> = []
    @State private var alle: [Date] = []
    @State private var calendario: Calendario?
    @State private var altezza: CGFloat = 320
    @State private var aggiunti = 0
    @FocusState private var fuoco: Campo?
    @Environment(\.dismiss) private var chiudi

    private var vuoto: Bool { testo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Quello che si capisce da ciò che è scritto.
    private var capito: J {
        guard !vuoto else { return .null }
        return Logica.s.chiama("parser.parseTask", .str(testo), ["projects": .arr(Azioni.progetti.map { .str($0.name.t) })])
    }

    var body: some View {
        let p = capito
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                testata
                scrittura
                giorni(p)
                dettagli(p)
                HStack(spacing: 10) {
                    menuLista(p)
                    Spacer(minLength: 0)
                    menuDettagli(p)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)
            .padding(.bottom, 14)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { altezza = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .buttonStyle(.plain)
        .presentationDetents([.height(min(max(altezza, 240), 620))])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.cartaLife)
        .animation(.snappy(duration: 0.2), value: altezza)
        .onAppear {
            if ProcessInfo.processInfo.environment["LIFE_DEMO"] == "nuovo:pieno" { testo = "Relazione domani alle 15 !1" }
            fuoco = .titolo
        }
        .sheet(item: $calendario, onDismiss: { fuoco = .titolo }) { c in
            switch c {
            case .quando:
                SceltaGiorno(titolo: "Quando", conOra: true) { g, o in quando = .data(g, o) }
            case .scadenza:
                SceltaGiorno(titolo: "Scadenza", conOra: false) { g, _ in scadenza = g }
            case .promemoria:
                SceltaGiorno(titolo: "Promemoria", conOra: true, oraObbligata: true) { g, o in alle.append(Tempo.istante(g, o)) }
            }
        }
    }

    // MARK: In alto

    private var testata: some View {
        ZStack {
            Group {
                if aggiunti > 0 {
                    Label(aggiunti == 1 ? "Aggiunto" : "\(aggiunti) aggiunti", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.successoLife)
                        .contentTransition(.numericText())
                } else {
                    Text("Nuovo task")
                }
            }
            .font(.headline)
            .animation(.snappy(duration: 0.25), value: aggiunti)
            HStack {
                Button {
                    tocco()
                    chiudi()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color.secondarioLife)
                        .frame(width: 36, height: 36)
                        .background(Color.primary.opacity(0.08), in: Circle())
                        .contentShape(Circle())
                }
                .accessibilityLabel("Chiudi")
                Spacer()
                Button {
                    salva()
                    chiudi()
                } label: {
                    Text("Aggiungi")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(vuoto ? Color.terziarioLife : Color.white)
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(vuoto ? Color.primary.opacity(0.08) : Color.accentoLife, in: Capsule())
                        .contentShape(Capsule())
                }
                .disabled(vuoto)
            }
        }
    }

    // MARK: Cosa

    private var scrittura: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "circle")
                .font(.system(size: 21, weight: .light))
                .foregroundStyle(Color.secondarioLife)
                .frame(height: 25)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                TextField("Cosa devi fare?", text: $testo, axis: .vertical)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1...4)
                    .focused($fuoco, equals: .titolo)
                    .submitLabel(.next)
                    .onChange(of: testo) { _, v in
                        guard v.contains("\n") else { return }
                        testo = v.replacingOccurrences(of: "\n", with: "")
                        salva()
                    }
                TextField("Note", text: $note, axis: .vertical)
                    .font(.subheadline)
                    .foregroundStyle(Color.primary.opacity(0.85))
                    .lineLimit(1...5)
                    .focused($fuoco, equals: .note)
                if !voci.isEmpty { checklist.padding(.top, 4) }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: Quando

    private func dettoQuando(_ p: J) -> (giorno: Giorno, etichetta: String, ora: String?)? {
        func di(_ g: String, _ o: String?) -> (giorno: Giorno, etichetta: String, ora: String?) {
            let quale: Giorno = g == Tempo.oggi() ? .oggi : g == Tempo.piuGiorni(Tempo.oggi(), 1) ? .domani : .data
            return (quale, (quale == .data ? Tempo.etichetta(g) : quale.nome) + (o.map { " \($0)" } ?? ""), o)
        }
        if let q = quando {
            switch q {
            case .oggi: return di(Tempo.oggi(), p.time.str)
            case .sera: return (.sera, "Stasera", p.time.str)
            case .unGiorno: return (.unGiorno, "Un giorno", nil)
            case .nessuno: return nil
            case .data(let g, let o): return di(g, o)
            }
        }
        if let g = p.date.str { return di(g, p.time.str) }
        if contesto["someday"]?.vero == true { return (.unGiorno, "Un giorno", nil) }
        if let d = contesto["due_at"]?.str, let g = Tempo.dataRoma(d) {
            let ora = contesto["due_has_time"]?.vero == true ? Tempo.oraRoma(d) : nil
            return contesto["evening"]?.vero == true ? (.sera, "Stasera", ora) : di(g, ora)
        }
        return nil
    }

    /// Cinque caselle uguali: si legge e si sceglie con un tocco solo. Ritoccando quella accesa si toglie la data.
    private func giorni(_ p: J) -> some View {
        let detto = dettoQuando(p)
        return HStack(spacing: 6) {
            ForEach(Giorno.allCases, id: \.self) { g in
                let sua = detto?.giorno == g
                Button {
                    toccoSelezione()
                    if g == .data { calendario = .quando } else { quando = sua ? .nessuno : scelta(g) }
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: g.icona)
                            .font(.system(size: 17, weight: .semibold))
                            .frame(height: 20)
                        Text(sua ? detto?.etichetta ?? g.nome : g.nome)
                            .font(.system(size: 12, weight: sua ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(sua ? Color.white : Color.primary.opacity(0.75))
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .background(sua ? Color.accentoLife : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(sua ? detto?.etichetta ?? g.nome : g.nome)
                .accessibilityAddTraits(sua ? .isSelected : [])
            }
        }
        .animation(.snappy(duration: 0.18), value: detto?.giorno)
    }

    private func scelta(_ g: Giorno) -> Azioni.Quando {
        switch g {
        case .oggi, .data: return .oggi
        case .sera: return .sera
        case .domani: return .data(Tempo.piuGiorni(Tempo.oggi(), 1), nil)
        case .unGiorno: return .unGiorno
        }
    }

    // MARK: Dettagli

    private struct Dettaglio: Identifiable {
        let id: String
        let icona: String
        let colore: Color
        let valore: String
        let voci: AnyView
    }

    /// Solo quelli scelti: una riga ciascuno, col suo valore. Si tocca per cambiarlo o toglierlo.
    private func scelti(_ p: J) -> [Dettaglio] {
        var out: [Dettaglio] = []
        if let scadenza {
            out.append(Dettaglio(id: "Scadenza", icona: "flag.fill", colore: .pericoloLife, valore: Tempo.etichetta(scadenza).maiuscola, voci: AnyView(vociScadenza)))
        }
        let livello = importanza(p)
        if let nome = [1: "Alta", 2: "Media", 3: "Bassa"][livello] {
            out.append(Dettaglio(id: "Priorità", icona: "exclamationmark.circle.fill", colore: livello == 1 ? .pericoloLife : livello == 2 ? Color(hex: "#FF9F0A") : .accentoLife, valore: nome, voci: AnyView(vociPriorita(p))))
        }
        if let r = regola ?? p.rrule.str, !r.isEmpty {
            out.append(Dettaglio(id: "Ripeti", icona: "repeat", colore: .secondarioLife, valore: Logica.s.chiama("ricorrenze.describeRrule", .str(r)).t.maiuscola, voci: AnyView(vociRipeti(p))))
        }
        let quanti = (dettoQuando(p)?.ora != nil ? minutiPrima.count : 0) + alle.count
        if quanti > 0 {
            out.append(Dettaglio(id: "Promemoria", icona: "bell.fill", colore: .secondarioLife, valore: quanti == 1 ? "1" : "\(quanti)", voci: AnyView(vociPromemoria(p))))
        }
        if !etichette.isEmpty {
            out.append(Dettaglio(id: "Tag", icona: "tag.fill", colore: .secondarioLife, valore: etichette.joined(separator: ", "), voci: AnyView(vociEtichette)))
        }
        return out
    }

    @ViewBuilder
    private func dettagli(_ p: J) -> some View {
        let righe = scelti(p)
        if !righe.isEmpty {
            VStack(spacing: 0) {
                ForEach(righe) { d in
                    if d.id != righe.first?.id { Divider().padding(.leading, 48) }
                    Menu { d.voci } label: {
                        HStack(spacing: 12) {
                            Image(systemName: d.icona).font(.system(size: 15, weight: .semibold)).foregroundStyle(d.colore).frame(width: 22)
                            Text(d.id).font(.subheadline).foregroundStyle(Color.primary)
                            Spacer(minLength: 12)
                            Text(d.valore).font(.subheadline.weight(.medium)).foregroundStyle(Color.secondarioLife).lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(Color.terziarioLife)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .contentShape(Rectangle())
                    }
                    .menuOrder(.fixed)
                }
            }
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func menuDettagli(_ p: J) -> some View {
        Menu {
            Menu { vociScadenza } label: { Label("Scadenza", systemImage: "flag") }
            Menu { vociPriorita(p) } label: { Label("Priorità", systemImage: "exclamationmark.circle") }
            Menu { vociRipeti(p) } label: { Label("Ripeti", systemImage: "repeat") }
            Menu { vociPromemoria(p) } label: { Label("Promemoria", systemImage: "bell") }
            Menu { vociEtichette } label: { Label("Tag", systemImage: "tag") }
            Button {
                tocco()
                aggiungiVoce()
            } label: { Label("Checklist", systemImage: "checklist") }
        } label: {
            capsula { Image(systemName: "plus").font(.footnote.weight(.bold)); Text("Dettagli") }
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Dettagli")
    }

    private func capsula<C: View>(@ViewBuilder _ contenuto: () -> C) -> some View {
        HStack(spacing: 7) { contenuto() }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.primary)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(height: 40)
            .background(Color.primary.opacity(0.08), in: Capsule())
            .contentShape(Capsule())
    }

    private func spunta(_ t: String, attiva: Bool, _ fai: @escaping () -> Void) -> some View {
        Button(action: fai) {
            if attiva { Label(t, systemImage: "checkmark") } else { Text(t) }
        }
    }

    @ViewBuilder
    private var vociScadenza: some View {
        Button("Oggi") { scadenza = Tempo.oggi() }
        Button("Domani") { scadenza = Tempo.piuGiorni(Tempo.oggi(), 1) }
        Button("Tra una settimana") { scadenza = Tempo.piuGiorni(Tempo.oggi(), 7) }
        Button { calendario = .scadenza } label: { Label("Scegli la data…", systemImage: "calendar") }
        if scadenza != nil {
            Button(role: .destructive) { scadenza = nil } label: { Label("Togli la scadenza", systemImage: "xmark.circle") }
        }
    }

    private func importanza(_ p: J) -> Int { priorita ?? p.priority.int ?? contesto["priority"]?.int ?? 4 }

    @ViewBuilder
    private func vociPriorita(_ p: J) -> some View {
        let valore = importanza(p)
        ForEach([(1, "Alta"), (2, "Media"), (3, "Bassa"), (4, "Nessuna")], id: \.0) { o in
            spunta(o.1, attiva: valore == o.0) { priorita = o.0 }
        }
    }

    @ViewBuilder
    private var vociEtichette: some View {
        let tutte = Set(Azioni.tasks.flatMap { $0.tags.list.map(\.t) }).union(etichette).sorted()
        Button {
            Domanda.chiedi(titolo: "Nuovo tag", conferma: "Aggiungi") { v in
                if !v.isEmpty, !etichette.contains(v) { etichette.append(v) }
            }
        } label: { Label("Nuovo tag…", systemImage: "plus") }
        ForEach(tutte, id: \.self) { n in
            spunta(n, attiva: etichette.contains(n)) {
                if let i = etichette.firstIndex(of: n) { etichette.remove(at: i) } else { etichette.append(n) }
            }
        }
    }

    private func regolaDi(_ frase: String) -> String? {
        Logica.s.chiama("parser.parseTask", .str(frase), [:]).rrule.str
    }

    @ViewBuilder
    private func vociRipeti(_ p: J) -> some View {
        let attuale = regola ?? p.rrule.str
        ForEach(["Ogni giorno", "Ogni settimana", "Ogni mese", "Ogni anno"], id: \.self) { f in
            spunta(f, attiva: attuale != nil && attuale == regolaDi(f.lowercased())) { regola = regolaDi(f.lowercased()) }
        }
        Button {
            Domanda.chiedi(titolo: "Ogni quanto?", valore: "ogni 2 settimane") { v in
                guard !v.isEmpty else { return }
                regola = regolaDi(v.hasPrefix("ogni") || v.hasPrefix("tutti") ? v : "ogni \(v)")
            }
        } label: { Label("Personalizza…", systemImage: "slider.horizontal.3") }
        if regola != nil {
            Button(role: .destructive) { regola = nil } label: { Label("Non si ripete", systemImage: "xmark.circle") }
        }
    }

    @ViewBuilder
    private func vociPromemoria(_ p: J) -> some View {
        if dettoQuando(p)?.ora != nil {
            ForEach([(0, "All'ora del task"), (10, "10 minuti prima"), (30, "30 minuti prima"), (60, "1 ora prima"), (1440, "1 giorno prima")], id: \.0) { o in
                spunta(o.1, attiva: minutiPrima.contains(o.0)) {
                    if minutiPrima.contains(o.0) { minutiPrima.remove(o.0) } else { minutiPrima.insert(o.0) }
                }
            }
        }
        Button { calendario = .promemoria } label: { Label("Scegli data e ora…", systemImage: "calendar.badge.clock") }
        if !alle.isEmpty {
            Button(role: .destructive) { alle = [] } label: { Label("Togli quelli a un'ora precisa", systemImage: "xmark.circle") }
        }
    }

    // MARK: Dove

    private func menuLista(_ p: J) -> some View {
        let dalTesto = p.projectFound.vero ? Azioni.progetti.first(where: { $0.name.t == p.project.t })?.id.str : nil
        let scelta = lista?.progetto ?? dalTesto ?? contesto["project_id"]?.str
        let progetto = scelta.flatMap { id in Azioni.progetti.first { $0.id.t == id } }
        let inEntrata = progetto == nil || progetto?.is_inbox.vero == true
        return Menu {
            ForEach(Azioni.progetti, id: \.id) { x in
                let nome = x.is_inbox.vero ? "In entrata" : x.name.t
                let intestazioni = Azioni.intestazioni(x.id.t).filter { $0.archived_at.isNull }
                if intestazioni.isEmpty {
                    spunta(nome, attiva: scelta == x.id.t) { lista = (x.id.t, nil) }
                } else {
                    Menu(nome) {
                        spunta(nome, attiva: scelta == x.id.t && lista?.intestazione == nil) { lista = (x.id.t, nil) }
                        ForEach(intestazioni, id: \.id) { h in
                            spunta(h.title.t, attiva: lista?.intestazione == h.id.t) { lista = (x.id.t, h.id.t) }
                        }
                    }
                }
            }
        } label: {
            capsula {
                if inEntrata {
                    Image(systemName: "tray.fill").font(.footnote.weight(.semibold)).foregroundStyle(LuogoTodo.entrata.colore)
                } else {
                    Circle().fill(Color.life(progetto?.color.str)).frame(width: 10, height: 10)
                }
                Text(inEntrata ? "In entrata" : progetto?.name.t ?? "Lista")
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(Color.secondarioLife)
            }
        }
        .accessibilityLabel("Lista: \(inEntrata ? "In entrata" : progetto?.name.t ?? "")")
    }

    // MARK: Checklist

    private var checklist: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(voci, id: \.id) { v in
                HStack(spacing: 8) {
                    Image(systemName: "circle").foregroundStyle(Color.terziarioLife)
                    TextField("Elemento", text: Binding(
                        get: { v.title.t },
                        set: { nuovo in voci = voci.map { x in
                            guard x.id == v.id else { return x }
                            var c = x
                            c["title"] = .str(nuovo)
                            return c
                        } }
                    ))
                    .font(.subheadline)
                    .focused($fuoco, equals: .voce(v.id.t))
                    .submitLabel(.next)
                    .onSubmit(aggiungiVoce)
                    Button {
                        voci.removeAll { $0.id == v.id }
                        fuoco = .titolo
                    } label: {
                        Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(Color.secondarioLife).frame(width: 28, height: 28)
                    }
                    .accessibilityLabel("Togli")
                }
            }
        }
    }

    private func aggiungiVoce() {
        let id = Azioni.nuovoId()
        voci.append(["id": .str(id), "title": "", "done": false])
        fuoco = .voce(id)
    }

    // MARK: Aggiungi

    private func salva() {
        guard !vuoto else { return }
        tocco()
        let p = capito
        var scelte: [String: J] = [:]
        if let quando {
            scelte["evening"] = false
            scelte["someday"] = false
            switch quando {
            case .oggi, .sera:
                let (d, h) = Azioni.scadenza(Tempo.oggi(), p.time.str)
                scelte["due_at"] = d
                scelte["due_has_time"] = .bool(h)
                if case .sera = quando { scelte["evening"] = true }
            case .unGiorno:
                scelte["due_at"] = J.null
                scelte["due_has_time"] = false
                scelte["someday"] = true
            case .nessuno:
                scelte["due_at"] = J.null
                scelte["due_has_time"] = false
            case .data(let g, let o):
                let (d, h) = Azioni.scadenza(g, o)
                scelte["due_at"] = d
                scelte["due_has_time"] = .bool(h)
            }
        }
        if let scadenza { scelte["deadline"] = .str(scadenza) }
        if let priorita { scelte["priority"] = .n(priorita) }
        if let lista {
            scelte["project_id"] = .str(lista.progetto)
            scelte["heading_id"] = .opz(lista.intestazione)
        }
        if !etichette.isEmpty { scelte["tags"] = .arr(etichette.map { .str($0) }) }
        if let regola { scelte["rrule"] = .str(regola) }
        let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { scelte["notes"] = .str(n) }
        let piene = voci.filter { !$0.title.t.trimmingCharacters(in: .whitespaces).isEmpty }
        if !piene.isEmpty { scelte["checklist"] = .arr(piene) }

        let conOra = dettoQuando(p)?.ora != nil
        let scelti = conOra ? minutiPrima : []
        let t = Azioni.creaTask(testo: testo, contesto: contesto, scelte: scelte, promemoriaAuto: scelti.isEmpty)
        if let t {
            for m in scelti.sorted() { Azioni.aggiungiPromemoria(t, minutiPrima: m) }
            for d in alle { Azioni.aggiungiPromemoria(t, alle: d) }
            if !scelti.isEmpty || !alle.isEmpty { Notifiche.s.chiediPermesso() }
            toccoSuccesso()
            withAnimation(.snappy(duration: 0.22)) {
                aggiunti += 1
            }
        }
        // Reset per il task successivo mantenendo lista e quando scelti (liste lunghe ultra-veloci!)
        testo = ""
        note = ""
        voci = []
        scadenza = nil
        priorita = nil
        etichette = []
        regola = nil
        minutiPrima = []
        alle = []
        fuoco = .titolo
        DispatchQueue.main.async { fuoco = .titolo }
    }
}

import SwiftUI

/// Un gruppo di task in una lista.
struct GruppoTask: Identifiable {
    var id: String
    var titolo: String? = nil
    var icona: String? = nil
    var coloreTitolo: Color? = nil
    var grande: String? = nil // il numero del giorno in Programmate
    var tasks: [J]
    var eventi: [J] = []
    var contesto: [String: J] = [:]
    var intestazione: J? = nil
}

/// Le opzioni di una riga.
struct OpzioniRiga {
    var mostraProgetto = false
    var mostraQuando = false
}

/// La casella tonda: la spunta scatta con anello e feedback tattile, poi la riga esce.
struct Casella: View {
    let task: J
    var lato: CGFloat = 20
    @State private var inCorso = false
    @State private var impulso = false
    @State private var lavoro: DispatchWorkItem?

    private var colore: Color {
        if !task.completed_at.isNull || inCorso { return .successoLife }
        switch task.priority.int ?? 4 {
        case 1: return Color(hex: "#FF453A")
        case 2: return Color(hex: "#FF9F0A")
        case 3: return .accentoLife
        default: return Color(uiColor: .tertiaryLabel)
        }
    }

    var body: some View {
        let fatto = !task.completed_at.isNull || inCorso
        Button {
            if !task.completed_at.isNull {
                tocco()
                Azioni.completa(task)
                return
            }
            if inCorso {
                tocco()
                lavoro?.cancel()
                inCorso = false
                impulso = false
                return
            }
            toccoSuccesso()
            inCorso = true
            impulso = true
            let w = DispatchWorkItem { Azioni.completa(task) }
            lavoro = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.36, execute: w)
        } label: {
            ZStack {
                Circle()
                    .stroke(colore.opacity(impulso ? 0 : 0.45), lineWidth: 2)
                    .frame(width: lato, height: lato)
                    .scaleEffect(impulso ? 1.85 : 0.9)
                    .opacity(impulso ? 0 : (inCorso ? 1 : 0))
                    .animation(.easeOut(duration: 0.34), value: impulso)
                RoundedRectangle(cornerRadius: lato * 0.30, style: .continuous)
                    .strokeBorder(colore, lineWidth: fatto ? 0 : 1.7)
                    .background(RoundedRectangle(cornerRadius: lato * 0.30, style: .continuous).fill(fatto ? colore : .clear))
                if fatto {
                    Image(systemName: "checkmark")
                        .font(.system(size: lato * 0.54, weight: .bold))
                        .foregroundStyle(.white)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: lato, height: lato)
            .scaleEffect(inCorso ? 1.14 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.65), value: inCorso)
            .frame(width: 34, height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Una riga di task.
struct RigaTask: View {
    let task: J
    var opzioni = OpzioniRiga()
    var coda: AnyView? = nil

    var body: some View {
        let oggi = Tempo.oggi()
        let d = Azioni.giorno(task)
        let progetto = Archivio.s.riga("projects", task.project_id.t)
        let scaduto = d != nil && d! < oggi
        let checklist = task.checklist.list
        let fattiCheck = checklist.filter(\.done.vero).count
        let ora = Azioni.ora(task)
        let scadenza = task.deadline.str.flatMap { $0.isEmpty ? nil : $0 }
        let completato = !task.completed_at.isNull
        let hasMeta = (opzioni.mostraQuando && d != nil)
            || (opzioni.mostraProgetto && progetto != nil && !progetto!.is_inbox.vero)
            || ora != nil
            || scadenza != nil
            || !checklist.isEmpty
            || task.rrule.vero
            || task.notes.vero
            || (scaduto && !opzioni.mostraQuando && !task.someday.vero)

        HStack(alignment: .top, spacing: 8) {
            Casella(task: task)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(task.title.t.isEmpty ? "Nuovo task" : task.title.t)
                        .font(.body)
                        .strikethrough(completato)
                        .foregroundStyle(task.title.t.isEmpty ? Color.terziarioLife : completato ? Color.secondarioLife : Color.primary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    coda
                }

                if hasMeta {
                    HStack(spacing: 8) {
                        if opzioni.mostraQuando, let d, !task.someday.vero {
                            if d <= oggi {
                                HStack(spacing: 3) {
                                    Image(systemName: task.evening.vero ? "moon.fill" : "star.fill")
                                    Text(scaduto ? Tempo.etichetta(d) : task.evening.vero ? "Stasera" : "Oggi")
                                }
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(scaduto ? Color.pericoloLife : task.evening.vero ? Color.indigo : Color.yellow)
                            } else {
                                Text(Tempo.breve(d))
                                    .font(.caption2.weight(.medium))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                                    .foregroundStyle(Color.secondarioLife)
                            }
                        } else if task.someday.vero, opzioni.mostraQuando {
                            Text("Un giorno").font(.caption2).foregroundStyle(Color.terziarioLife)
                        } else if scaduto, !task.someday.vero, let d {
                            Text(Tempo.etichetta(d)).font(.caption2.weight(.semibold)).foregroundStyle(Color.pericoloLife)
                        }

                        if let ora {
                            HStack(spacing: 3) {
                                Image(systemName: "clock")
                                Text(ora).monospacedDigit()
                            }
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(scaduto ? Color.pericoloLife : Color.secondarioLife)
                        }

                        if let scadenza {
                            HStack(spacing: 2) {
                                Image(systemName: "flag.fill")
                                Text(scadenza == oggi ? "oggi" : scadenza < oggi ? Tempo.etichetta(scadenza) : Tempo.breve(scadenza))
                            }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(scadenza <= oggi ? Color.rosaLife : Color.secondarioLife)
                        }

                        if !checklist.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: "checklist")
                                Text("\(fattiCheck)/\(checklist.count)").monospacedDigit()
                                Barra(valore: Double(fattiCheck) / Double(checklist.count), colore: fattiCheck == checklist.count ? .successoLife : .accentoLife, altezza: 3)
                                    .frame(width: 24)
                            }
                            .font(.caption2)
                            .foregroundStyle(fattiCheck == checklist.count ? Color.successoLife : Color.secondarioLife)
                        }

                        if task.rrule.vero { Image(systemName: "repeat").font(.caption2).foregroundStyle(Color.terziarioLife) }
                        if task.notes.vero { Image(systemName: "doc.text").font(.caption2).foregroundStyle(Color.terziarioLife) }

                        if opzioni.mostraProgetto, let progetto, !progetto.is_inbox.vero {
                            HStack(spacing: 4) {
                                Circle().fill(Color.life(progetto.color.str)).frame(width: 6, height: 6)
                                Text(progetto.name.t).lineLimit(1)
                            }
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Color.secondarioLife)
                        }
                        Spacer(minLength: 0)
                    }
                }

                if !task.tags.list.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(task.tags.list, id: \.self) { t in
                                Text(t.t)
                                    .font(.caption2.weight(.medium))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.06), in: Capsule())
                                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
                                    .foregroundStyle(Color.secondarioLife)
                            }
                        }
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 6)
        }
    }
}

/// La lista: righe scorrevoli in card raggruppate con gesti rapidi di iOS a 120Hz.
struct ListaTask: View {
    let gruppi: [GruppoTask]
    var opzioni = OpzioniRiga()
    var vuoto: String? = nil
    var iconaVuoto = "tray"
    /// Quale lista è: dà titolo, icona e colore alla testata.
    var luogo: LuogoTodo? = nil
    var titolo: String? = nil
    var contestoNuovo: [String: J]? = nil
    var testata: AnyView? = nil
    var coda: AnyView? = nil
    @State private var aperto: TaskAperto?
    @State private var scegliQuando: TaskAperto?
    @State private var scegliProgetto: TaskAperto?
    /// Il task aperto sul posto: gli altri si fanno da parte finché non lo richiudi.
    @State private var espanso: String?

    private var nome: String { titolo ?? luogo?.titolo ?? "" }

    var body: some View {
        let tuttiVuoti = gruppi.allSatisfy { $0.tasks.isEmpty && $0.eventi.isEmpty }
        Group {
            List {
                if !nome.isEmpty { testataPagina }
                if let testata {
                    testata
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 6, trailing: 6))
                        .opacity(espanso == nil ? 1 : 0.35)
                }
                if tuttiVuoti, let vuoto {
                    VStack(spacing: 10) {
                        Image(systemName: iconaVuoto)
                            .font(.system(size: 32, weight: .light))
                            .foregroundStyle(Color.terziarioLife)
                        Text(vuoto)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.secondarioLife)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 56)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
                ForEach(gruppi) { g in
                    if !g.tasks.isEmpty || !g.eventi.isEmpty || g.titolo != nil || g.grande != nil { sezione(g) }
                }
                if let coda {
                    coda
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 12, trailing: 6))
                        .opacity(espanso == nil ? 1 : 0.35)
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .environment(\.defaultMinListRowHeight, 30)
            .contentMargins(.top, 0, for: .scrollContent)
            .scrollContentBackground(.hidden)
            // Un tocco fuori richiude il task aperto
            .background { Color.sfondoLife.ignoresSafeArea().onTapGesture { chiudiEspanso() } }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await Archivio.s.sincronizza() }
        }
        .spazioBarra()
        .navigationTitle(nome)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } }
        .onAppear { Instradatore.s.contestoTask = contestoNuovo ?? [:] }
        .sheet(item: $aperto) { a in SchedaTask(idTask: a.task.id.t) }
        .sheet(item: $scegliQuando) { a in SceltaQuando(task: a.task) }
        .sheet(item: $scegliProgetto) { a in SceltaProgetto(task: a.task) }
    }

    private func sezione(_ g: GruppoTask) -> some View {
        Section {
            ForEach(g.eventi, id: \.self) { e in
                RigaEventoLista(evento: e)
                    .listRowInsets(EdgeInsets(top: 1, leading: 13, bottom: 1, trailing: 6))
                    .listRowBackground(Color.clear)
                    .opacity(espanso == nil ? 1 : 0.35)
            }
            ForEach(g.tasks, id: \.id) { t in rigaOScheda(t) }
        } header: {
            testataGruppo(g).opacity(espanso == nil ? 1 : 0.35)
        }
    }

    @ViewBuilder
    private func rigaOScheda(_ t: J) -> some View {
        if espanso == t.id.t {
            TaskSulPosto(
                idTask: t.id.t,
                tutto: { aperto = TaskAperto(task: t) },
                quando: { scegliQuando = TaskAperto(task: t) },
                lista: { scegliProgetto = TaskAperto(task: t) },
                chiudi: chiudiEspanso
            )
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 8, leading: -8, bottom: 8, trailing: -8))
        } else {
            riga(t)
                .listRowBackground(Color.clear)
                .opacity(espanso == nil ? 1 : 0.35)
        }
    }

    private func chiudiEspanso() {
        guard espanso != nil else { return }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        withAnimation(.snappy(duration: 0.28)) { espanso = nil }
    }

    /// Icona e nome della lista, grandi, dentro la pagina: scorrono via con lei.
    private var testataPagina: some View {
        HStack(spacing: 12) {
            if let luogo {
                if case .progetto(let id) = luogo, let p = Archivio.s.riga("projects", id) {
                    IconaProgetto(progetto: p, tasks: Azioni.tasks, misura: 26)
                } else {
                    Image(systemName: luogo.icona).font(.system(size: 24, weight: .semibold)).foregroundStyle(luogo.colore)
                }
            }
            Text(nome).font(.system(size: 28, weight: .bold)).lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.bottom, 6)
        .opacity(espanso == nil ? 1 : 0.35)
        .contentShape(Rectangle())
        .onTapGesture { chiudiEspanso() }
        .rigaNuda()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func testataGruppo(_ g: GruppoTask) -> some View {
        if let grande = g.grande {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(grande).font(.system(size: 26, weight: .bold)).monospacedDigit().foregroundStyle(Color.primary)
                VStack(alignment: .leading, spacing: 6) {
                    Rectangle().fill(Color.lineaLife.opacity(0.6)).frame(height: 0.5)
                    if let t = g.titolo { Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(Color.secondarioLife) }
                }
            }
            .textCase(nil)
            .padding(.leading, -12)
        } else if let h = g.intestazione {
            Menu {
                Button("Rinomina") { rinominaIntestazione(h) }
                Button("Archivia (completa i suoi task)") { Azioni.archivia(intestazione: h) }
                Button("Elimina intestazione", role: .destructive) { Azioni.elimina(intestazione: h) }
            } label: {
                Text(h.title.t).font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentoLife)
            }
        } else if let t = g.titolo {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    if let i = g.icona { Image(systemName: i).font(.footnote.weight(.semibold)).foregroundStyle(Color(hex: "#8E9BFF")) }
                    Text(t).font(.headline).foregroundStyle(g.coloreTitolo ?? Color.primary)
                }
                Rectangle().fill(Color.lineaLife.opacity(0.6)).frame(height: 0.5)
            }
            .textCase(nil)
            .padding(.leading, -12)
            .padding(.top, 6)
        }
    }

    private func rinominaIntestazione(_ h: J) {
        Domanda.chiedi(titolo: "Rinomina intestazione", valore: h.title.t) { v in
            if !v.isEmpty { Azioni.aggiorna(intestazione: h.id.t, ["title": .str(v)]) }
        }
    }

    private func riga(_ t: J) -> some View {
        let fatto = !t.completed_at.isNull
        let sera = t.evening.vero
        return RigaTask(task: t, opzioni: opzioni)
            .contentShape(Rectangle())
            .onTapGesture {
                if espanso != nil {
                    chiudiEspanso()
                } else {
                    toccoSelezione()
                    withAnimation(.snappy(duration: 0.3)) { espanso = t.id.t }
                }
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 6))
            .listRowSeparator(.hidden)
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button {
                    if fatto { tocco() } else { toccoSuccesso() }
                    Azioni.completa(t)
                } label: {
                    Label(fatto ? "Riapri" : "Fatto", systemImage: fatto ? "arrow.uturn.backward" : "checkmark.circle.fill")
                }
                .tint(fatto ? .accentoLife : .successoLife)
                if !fatto {
                    Button {
                        toccoSelezione()
                        Azioni.quando(t, sera ? .oggi : .sera)
                    } label: {
                        Label(sera ? "Oggi" : "Sera", systemImage: sera ? "star.fill" : "moon.fill")
                    }
                    .tint(sera ? .yellow : .indigo)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button(role: .destructive) {
                    toccoForte()
                    Azioni.elimina(t)
                } label: { Label("Elimina", systemImage: "trash") }
                if !fatto {
                    Button {
                        toccoForte()
                        Azioni.quando(t, .data(Tempo.piuGiorni(Tempo.oggi(), 1), nil))
                    } label: { Label("Domani", systemImage: "sunrise.fill") }
                    .tint(.indigo)
                }
                Button { scegliQuando = TaskAperto(task: t) } label: { Label("Quando", systemImage: "calendar") }.tint(.orange)
            }
            .contextMenu {
                Button { Azioni.completa(t) } label: { Label(t.completed_at.isNull ? "Completa" : "Riapri", systemImage: "checkmark") }
                Button { Azioni.quando(t, .oggi) } label: { Label("Oggi", systemImage: "star") }
                Button { Azioni.quando(t, .sera) } label: { Label("Questa sera", systemImage: "moon") }
                Button { Azioni.quando(t, .data(Tempo.piuGiorni(Tempo.oggi(), 1), nil)) } label: { Label("Domani", systemImage: "sunrise") }
                Button { Azioni.quando(t, .unGiorno) } label: { Label("Un giorno", systemImage: "archivebox") }
                Button { scegliQuando = TaskAperto(task: t) } label: { Label("Scegli la data…", systemImage: "calendar") }
                Button { scegliProgetto = TaskAperto(task: t) } label: { Label("Sposta in…", systemImage: "folder") }
                Menu {
                    ForEach([(1, "Alta"), (2, "Media"), (3, "Bassa"), (4, "Nessuna")], id: \.0) { p in
                        Button(p.1) { Azioni.modifica(t.id.t, ["priority": .n(p.0)], "Priorità \(p.1.lowercased())") }
                    }
                } label: { Label("Priorità", systemImage: "flag") }
                Button { Azioni.duplica(t) } label: { Label("Duplica", systemImage: "plus.square.on.square") }
                Button(role: .destructive) { Azioni.elimina(t) } label: { Label("Elimina", systemImage: "trash") }
            }
    }
}

/// Il task aperto dentro la lista: titolo, note, checklist e, in fondo, quando e il resto.
/// Tutto quello che c'è in più (ripeti, promemoria, tag) sta nella scheda intera, dietro i tre puntini.
struct TaskSulPosto: View {
    let idTask: String
    let tutto: () -> Void
    let quando: () -> Void
    let lista: () -> Void
    let chiudi: () -> Void
    @ObservedObject private var archivio = Archivio.s
    @State private var titolo = ""
    @State private var note = ""
    @State private var caricato = false
    @State private var scadenza = false
    private enum Campo: Hashable { case titolo, note, voce(String) }
    @FocusState private var fuoco: Campo?

    private var task: J { archivio.riga("tasks", idTask) ?? .null }

    var body: some View {
        let _ = archivio.versione
        let voci = task.checklist.list
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Casella(task: task)
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Nuovo task", text: $titolo, axis: .vertical)
                        .font(.body.weight(.medium))
                        .focused($fuoco, equals: .titolo)
                        .onChange(of: titolo) { _, v in
                            guard v.contains("\n") else { return }
                            titolo = v.replacingOccurrences(of: "\n", with: "")
                            chiudi()
                        }
                    TextField("Note", text: $note, axis: .vertical)
                        .font(.subheadline)
                        .foregroundStyle(Color.secondarioLife)
                        .lineLimit(1...12)
                        .focused($fuoco, equals: .note)
                }
                .padding(.top, 6)
            }
            if !voci.isEmpty {
                VStack(spacing: 0) {
                    ForEach(voci, id: \.id) { v in
                        Divider()
                        HStack(spacing: 10) {
                            Button { segna(v) } label: {
                                Image(systemName: v.done.vero ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 17))
                                    .foregroundStyle(v.done.vero ? Color.accentoLife : Color.terziarioLife)
                                    .frame(width: 26, height: 36)
                                    .contentShape(Rectangle())
                            }
                            TextField("Elemento", text: Binding(get: { v.title.t }, set: { rinomina(v, $0) }))
                                .font(.subheadline)
                                .strikethrough(v.done.vero)
                                .foregroundStyle(v.done.vero ? Color.secondarioLife : Color.primary)
                                .focused($fuoco, equals: .voce(v.id.t))
                                .submitLabel(.next)
                                .onSubmit(aggiungiVoce)
                        }
                    }
                }
                .padding(.leading, 42)
            }
            HStack(spacing: 2) {
                Button {
                    tocco()
                    quando()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: segnoQuando.icona).foregroundStyle(segnoQuando.colore)
                        Text(segnoQuando.testo)
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .contentShape(Rectangle())
                }
                Spacer(minLength: 4)
                azione("folder", "Sposta in una lista") { lista() }
                azione("checklist", "Checklist") { aggiungiVoce() }
                azione(task.deadline.vero ? "flag.fill" : "flag", "Scadenza", task.deadline.vero ? .rosaLife : .secondarioLife) { scadenza = true }
                azione("ellipsis", "Tutte le opzioni") {
                    salva()
                    tutto()
                }
            }
            .padding(.leading, 6)
        }
        .buttonStyle(.plain)
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
        .sheet(isPresented: $scadenza) { SceltaScadenza(task: task) }
        .onAppear {
            guard !caricato else { return }
            caricato = true
            titolo = task.title.t
            note = task.notes.t
        }
        .onChange(of: fuoco) { _, _ in salva() }
        .onDisappear(perform: salva)
    }

    private var segnoQuando: (icona: String, colore: Color, testo: String) {
        if task.someday.vero { return ("archivebox.fill", LuogoTodo.unGiorno.colore, "Un giorno") }
        guard let d = Azioni.giorno(task) else { return ("calendar", .secondarioLife, "Quando") }
        let ora = Azioni.ora(task).map { ", \($0)" } ?? ""
        if d == Tempo.oggi() { return task.evening.vero ? ("moon.fill", Color(hex: "#8E9BFF"), "Questa sera" + ora) : ("star.fill", LuogoTodo.oggi.colore, "Oggi" + ora) }
        return ("calendar", LuogoTodo.programmate.colore, Tempo.etichetta(d).maiuscola + ora)
    }

    private func azione(_ icona: String, _ nome: String, _ colore: Color = .secondarioLife, _ fai: @escaping () -> Void) -> some View {
        Button {
            tocco()
            fai()
        } label: {
            Image(systemName: icona)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(colore)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(nome)
    }

    private func aggiungiVoce() {
        let id = Azioni.nuovoId()
        Azioni.aggiorna(idTask, ["checklist": .arr(task.checklist.list + [["id": .str(id), "title": "", "done": false]])])
        DispatchQueue.main.async { fuoco = .voce(id) }
    }

    private func cambia(_ v: J, _ fai: (inout J) -> Void) {
        Azioni.aggiorna(idTask, ["checklist": .arr(task.checklist.list.map { x in
            guard x.id == v.id else { return x }
            var c = x
            fai(&c)
            return c
        })])
    }

    private func segna(_ v: J) {
        tocco()
        cambia(v) { $0["done"] = .bool(!v.done.vero) }
    }

    private func rinomina(_ v: J, _ testo: String) { cambia(v) { $0["title"] = .str(testo) } }

    private func salva() {
        guard caricato, !task.isNull else { return }
        let t = titolo.trimmingCharacters(in: .whitespacesAndNewlines)
        let n: J = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : .str(note)
        if t != task.title.t || n != task.notes { Azioni.aggiorna(idTask, ["title": .str(t), "notes": n]) }
    }
}

/// Un evento nella riga di una lista (Programmate).
struct RigaEventoLista: View {
    let evento: J
    var body: some View {
        let colore = Azioni.sorgenti.first { $0.id == evento.subscription_id.t }?.colore
        HStack(spacing: 8) {
            Capsule().fill(Color.life(colore)).frame(width: 3, height: 18)
            Text(evento.all_day.vero ? "tutto" : Tempo.oraRoma(evento.start_at.str) ?? "")
                .font(.caption).monospacedDigit().foregroundStyle(Color.secondarioLife)
            Text(evento.summary.t.isEmpty ? "(senza titolo)" : evento.summary.t).font(.subheadline).foregroundStyle(Color.secondarioLife).lineLimit(1)
        }
        .contentShape(Rectangle())
        .contextMenu { MenuEvento(e: evento) }
        .listRowSeparator(.hidden)
    }
}

/// Le domande di testo (come `prompt` sul sito).
enum Domanda {
    static func chiedi(titolo: String, valore: String = "", conferma: String = "OK", fatto: @escaping (String) -> Void) {
        guard let scena = UIApplication.shared.connectedScenes.first as? UIWindowScene, var cima = scena.keyWindow?.rootViewController else { return }
        while let p = cima.presentedViewController { cima = p }
        let a = UIAlertController(title: titolo, message: nil, preferredStyle: .alert)
        a.addTextField { $0.text = valore; $0.clearButtonMode = .whileEditing }
        a.addAction(UIAlertAction(title: "Annulla", style: .cancel))
        a.addAction(UIAlertAction(title: conferma, style: .default) { _ in
            fatto((a.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespaces))
        })
        cima.present(a, animated: true)
    }

    static func conferma(titolo: String, messaggio: String? = nil, azione: String = "Elimina", distruttiva: Bool = true, fatto: @escaping () -> Void) {
        guard let scena = UIApplication.shared.connectedScenes.first as? UIWindowScene, var cima = scena.keyWindow?.rootViewController else { return }
        while let p = cima.presentedViewController { cima = p }
        let a = UIAlertController(title: titolo, message: messaggio, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Annulla", style: .cancel))
        a.addAction(UIAlertAction(title: azione, style: distruttiva ? .destructive : .default) { _ in fatto() })
        cima.present(a, animated: true)
    }
}

// MARK: - Nuovo task

/// Il pannello del «+»: sale dal basso sopra la tastiera, con le opzioni della scheda di Windows.
/// Quello che scrivi nel titolo («domani alle 15 #Studio !2») accende da solo le sue voci.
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

    @State private var testo = ""
    @State private var note = ""
    @State private var conNote = false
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
    @State private var altezza: CGFloat = 210
    @State private var aggiunti = 0
    @State private var ultimoTitolo: String?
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
        let tokenRiconosciuti = anteprimaParser(p)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    if aggiunti > 0 {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.successoLife)
                            Text(aggiunti == 1 ? "Aggiunto" : "\(aggiunti) aggiunti")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.successoLife)
                                .contentTransition(.numericText())
                            if let ultimoTitolo {
                                Text("· \(ultimoTitolo)")
                                    .font(.caption)
                                    .foregroundStyle(Color.secondarioLife)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.successoLife.opacity(0.14), in: Capsule())
                        .transition(.move(edge: .top).combined(with: .opacity))
                    } else {
                        Text("Inserimento rapido")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.terziarioLife)
                    }
                    Spacer(minLength: 8)
                    Button("Fine") {
                        tocco()
                        chiudi()
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentoLife)
                }
                .animation(.snappy(duration: 0.25), value: aggiunti)

                HStack(alignment: .top, spacing: 10) {
                    TextField("Cosa devi fare? (es. Latte domani 9)", text: $testo, axis: .vertical)
                        .font(.title3.weight(.medium))
                        .lineLimit(1...4)
                        .focused($fuoco, equals: .titolo)
                        .submitLabel(.return)
                        .padding(.top, 5)
                        .onChange(of: testo) { _, v in
                            // Invio aggiunge il task e resta aperto per il successivo
                            guard v.contains("\n") else { return }
                            testo = v.replacingOccurrences(of: "\n", with: "")
                            salva()
                        }
                    Button(action: salva) {
                        Image(systemName: "arrow.up").font(.body.weight(.bold)).frame(width: 26, height: 26)
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.circle)
                    .disabled(vuoto)
                    .accessibilityLabel("Aggiungi")
                }

                if !tokenRiconosciuti.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(tokenRiconosciuti, id: \.testo) { badge in
                                HStack(spacing: 4) {
                                    Image(systemName: badge.icona)
                                        .font(.caption2.weight(.bold))
                                    Text(badge.testo)
                                        .font(.caption2.weight(.semibold))
                                }
                                .foregroundStyle(badge.colore)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(badge.colore.opacity(0.14), in: Capsule())
                            }
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                if conNote {
                    TextField("Note", text: $note, axis: .vertical)
                        .font(.subheadline)
                        .lineLimit(1...5)
                        .focused($fuoco, equals: .note)
                }
                if !voci.isEmpty { checklist }
                FlussoGettoni(spazio: 8) {
                    menuQuando(p)
                    menuScadenza
                    menuPriorita(p)
                    menuLista(p)
                    menuEtichette
                    menuRipeti(p)
                    menuPromemoria(p)
                    Button {
                        tocco()
                        aggiungiVoce()
                    } label: {
                        gettone(voci.isEmpty ? "Checklist" : "Checklist · \(voci.count)", "checklist", acceso: !voci.isEmpty)
                    }
                    Button {
                        tocco()
                        conNote.toggle()
                        fuoco = conNote ? .note : .titolo
                    } label: {
                        gettone("Note", "text.alignleft", acceso: conNote)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)
            .padding(.bottom, 14)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { altezza = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .buttonStyle(.plain)
        .presentationDetents([.height(min(max(altezza, 190), 560))])
        .presentationDragIndicator(.visible)
        .animation(.snappy(duration: 0.2), value: altezza)
        .animation(.snappy(duration: 0.2), value: tokenRiconosciuti.count)
        .onAppear { fuoco = .titolo }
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

    private func gettone(_ t: String, _ icona: String, acceso: Bool, colore: Color = .accentoLife) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icona).font(.footnote.weight(.semibold))
            Text(t).font(.subheadline.weight(.medium)).lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .foregroundStyle(acceso ? colore : Color.primary)
        .background(acceso ? colore.opacity(0.16) : Color(uiColor: .tertiarySystemFill), in: Capsule())
        .contentShape(Capsule())
    }

    private func spunta(_ t: String, _ icona: String? = nil, attiva: Bool, _ fai: @escaping () -> Void) -> some View {
        Button(action: fai) {
            if attiva {
                Label(t, systemImage: "checkmark")
            } else if let icona {
                Label(t, systemImage: icona)
            } else {
                Text(t)
            }
        }
    }

    // MARK: Quando

    private func dettoQuando(_ p: J) -> (etichetta: String, ora: String?)? {
        if let q = quando {
            switch q {
            case .oggi: return ("Oggi", p.time.str)
            case .sera: return ("Questa sera", p.time.str)
            case .unGiorno: return ("Un giorno", nil)
            case .nessuno: return nil
            case .data(let g, let o): return (Tempo.etichetta(g) + (o.map { " \($0)" } ?? ""), o)
            }
        }
        if let g = p.date.str {
            return (Tempo.etichetta(g) + (p.time.str.map { " \($0)" } ?? ""), p.time.str)
        }
        if contesto["someday"]?.vero == true { return ("Un giorno", nil) }
        if let d = contesto["due_at"]?.str, let g = Tempo.dataRoma(d) {
            let ora = contesto["due_has_time"]?.vero == true ? Tempo.oraRoma(d) : nil
            return (contesto["evening"]?.vero == true ? "Questa sera" : g == Tempo.oggi() ? "Oggi" : Tempo.etichetta(g), ora)
        }
        return nil
    }

    private func menuQuando(_ p: J) -> some View {
        let detto = dettoQuando(p)
        return Menu {
            Button { quando = .oggi } label: { Label("Oggi", systemImage: "star.fill") }
            Button { quando = .sera } label: { Label("Questa sera", systemImage: "moon.fill") }
            Button { quando = .data(Tempo.piuGiorni(Tempo.oggi(), 1), nil) } label: { Label("Domani", systemImage: "sunrise.fill") }
            Button { quando = .unGiorno } label: { Label("Un giorno", systemImage: "archivebox.fill") }
            Button { calendario = .quando } label: { Label("Scegli data e ora…", systemImage: "calendar") }
            if detto != nil {
                Button(role: .destructive) { quando = .nessuno } label: { Label("Togli la data", systemImage: "xmark.circle") }
            }
        } label: {
            gettone(detto?.etichetta ?? "Quando", "calendar", acceso: detto != nil)
        }
    }

    // MARK: Scadenza

    private var menuScadenza: some View {
        Menu {
            Button("Oggi") { scadenza = Tempo.oggi() }
            Button("Domani") { scadenza = Tempo.piuGiorni(Tempo.oggi(), 1) }
            Button("Tra una settimana") { scadenza = Tempo.piuGiorni(Tempo.oggi(), 7) }
            Button { calendario = .scadenza } label: { Label("Scegli la data…", systemImage: "calendar") }
            if scadenza != nil {
                Button(role: .destructive) { scadenza = nil } label: { Label("Togli la scadenza", systemImage: "xmark.circle") }
            }
        } label: {
            gettone(scadenza.map(Tempo.etichetta) ?? "Scadenza", "flag", acceso: scadenza != nil, colore: .pericoloLife)
        }
    }

    // MARK: Priorità

    private func menuPriorita(_ p: J) -> some View {
        let valore = priorita ?? p.priority.int ?? contesto["priority"]?.int ?? 4
        let nomi = [1: "Alta", 2: "Media", 3: "Bassa"]
        let colore: Color = valore == 1 ? Color(hex: "#FF453A") : valore == 2 ? Color(hex: "#FF9F0A") : .accentoLife
        return Menu {
            ForEach([(1, "Alta"), (2, "Media"), (3, "Bassa"), (4, "Nessuna")], id: \.0) { o in
                spunta(o.1, attiva: valore == o.0) { priorita = o.0 }
            }
        } label: {
            gettone(nomi[valore] ?? "Priorità", valore < 4 ? "flag.fill" : "exclamationmark.circle", acceso: valore < 4, colore: colore)
        }
    }

    // MARK: Lista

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
            gettone(inEntrata ? "In entrata" : progetto?.name.t ?? "Lista", inEntrata ? "tray" : "folder", acceso: !inEntrata)
        }
    }

    // MARK: Tag

    private var menuEtichette: some View {
        let note = Set(Azioni.tasks.flatMap { $0.tags.list.map(\.t) }).union(etichette).sorted()
        return Menu {
            Button {
                Domanda.chiedi(titolo: "Nuovo tag", conferma: "Aggiungi") { v in
                    if !v.isEmpty, !etichette.contains(v) { etichette.append(v) }
                }
            } label: { Label("Nuovo tag…", systemImage: "plus") }
            ForEach(note, id: \.self) { n in
                spunta(n, attiva: etichette.contains(n)) {
                    if let i = etichette.firstIndex(of: n) { etichette.remove(at: i) } else { etichette.append(n) }
                }
            }
        } label: {
            gettone(etichette.isEmpty ? "Tag" : etichette.count == 1 ? etichette[0] : "\(etichette.count) tag", "tag", acceso: !etichette.isEmpty)
        }
    }

    // MARK: Ripeti

    private func regolaDi(_ frase: String) -> String? {
        Logica.s.chiama("parser.parseTask", .str(frase), [:]).rrule.str
    }

    private func menuRipeti(_ p: J) -> some View {
        let attuale = regola ?? p.rrule.str
        return Menu {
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
        } label: {
            gettone(attuale.map { Logica.s.chiama("ricorrenze.describeRrule", .str($0)).t.maiuscola } ?? "Ripeti", "repeat", acceso: attuale != nil)
        }
    }

    // MARK: Promemoria

    private func menuPromemoria(_ p: J) -> some View {
        let haOra = dettoQuando(p)?.ora != nil
        let quanti = (haOra ? minutiPrima.count : 0) + alle.count
        return Menu {
            if haOra {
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
        } label: {
            gettone(quanti == 0 ? "Promemoria" : "Promemoria · \(quanti)", "bell", acceso: quanti > 0)
        }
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
        if conNote, !n.isEmpty { scelte["notes"] = .str(n) }
        let piene = voci.filter { !$0.title.t.trimmingCharacters(in: .whitespaces).isEmpty }
        if !piene.isEmpty { scelte["checklist"] = .arr(piene) }

        let conOra = dettoQuando(p)?.ora != nil
        let scelti = conOra ? minutiPrima : []
        let titoloPulito = testo.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = Azioni.creaTask(testo: testo, contesto: contesto, scelte: scelte, promemoriaAuto: scelti.isEmpty)
        if let t {
            for m in scelti.sorted() { Azioni.aggiungiPromemoria(t, minutiPrima: m) }
            for d in alle { Azioni.aggiungiPromemoria(t, alle: d) }
            if !scelti.isEmpty || !alle.isEmpty { Notifiche.s.chiediPermesso() }
            toccoSuccesso()
            withAnimation(.snappy(duration: 0.22)) {
                aggiunti += 1
                ultimoTitolo = t.title.str ?? titoloPulito
            }
        }
        // Reset per il task successivo mantenendo lista e quando scelti (liste lunghe ultra-veloci!)
        testo = ""
        note = ""
        conNote = false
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

    private struct BadgeParser {
        let icona: String
        let testo: String
        let colore: Color
    }

    private func anteprimaParser(_ p: J) -> [BadgeParser] {
        guard !p.isNull else { return [] }
        var out: [BadgeParser] = []
        if let g = p.date.str {
            let ora = p.time.str.map { " \($0)" } ?? ""
            out.append(BadgeParser(icona: "calendar", testo: Tempo.etichetta(g).maiuscola + ora, colore: .accentoLife))
        } else if let o = p.time.str {
            out.append(BadgeParser(icona: "clock", testo: o, colore: .accentoLife))
        }
        if let pr = p.priority.int, pr < 4 {
            let nome = pr == 1 ? "Alta" : pr == 2 ? "Media" : "Bassa"
            let col: Color = pr == 1 ? Color(hex: "#FF453A") : pr == 2 ? Color(hex: "#FF9F0A") : .accentoLife
            out.append(BadgeParser(icona: "flag.fill", testo: nome, colore: col))
        }
        if p.projectFound.vero, let proj = p.project.str, !proj.isEmpty {
            out.append(BadgeParser(icona: "folder", testo: proj, colore: .successoLife))
        }
        if let r = p.rrule.str, !r.isEmpty {
            let desc = Logica.s.chiama("ricorrenze.describeRrule", .str(r)).t
            if !desc.isEmpty { out.append(BadgeParser(icona: "repeat", testo: desc.maiuscola, colore: .indigo)) }
        }
        return out
    }
}

/// I gettoni vanno a capo: si vedono tutti, senza scorrere.
private struct FlussoGettoni: Layout {
    var spazio: CGFloat

    private func righe(_ sotto: Subviews, _ larghezza: CGFloat) -> [(indici: [Int], altezza: CGFloat)] {
        var out: [(indici: [Int], altezza: CGFloat)] = []
        var x: CGFloat = 0
        for (i, s) in sotto.enumerated() {
            let m = s.sizeThatFits(.unspecified)
            if out.isEmpty || x + m.width > larghezza {
                out.append(([], 0))
                x = 0
            }
            out[out.count - 1].indici.append(i)
            out[out.count - 1].altezza = max(out[out.count - 1].altezza, m.height)
            x += m.width + spazio
        }
        return out
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let larghezza = proposal.width ?? 340
        let r = righe(subviews, larghezza)
        return CGSize(width: larghezza, height: r.map(\.altezza).reduce(0, +) + spazio * CGFloat(max(0, r.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for riga in righe(subviews, bounds.width) {
            var x = bounds.minX
            for i in riga.indici {
                let m = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(m))
                x += m.width + spazio
            }
            y += riga.altezza + spazio
        }
    }
}

/// Un giorno dal calendario, con l'ora se serve.
private struct SceltaGiorno: View {
    let titolo: String
    let conOra: Bool
    var oraObbligata = false
    let fatto: (String, String?) -> Void
    @State private var giorno = Date()
    @State private var ora = Date()
    @State private var aOra = false
    @Environment(\.dismiss) private var chiudi

    var body: some View {
        NavigationStack {
            Form {
                DatePicker(titolo, selection: $giorno, displayedComponents: .date).datePickerStyle(.graphical)
                if conOra {
                    if !oraObbligata { Toggle("A un'ora precisa", isOn: $aOra) }
                    if aOra || oraObbligata { DatePicker("Ora", selection: $ora, displayedComponents: .hourAndMinute) }
                }
            }
            .fondoLife()
            .navigationTitle(titolo)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { chiudi() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fatto") {
                        fatto(Tempo.dataRoma(giorno), aOra || oraObbligata ? Tempo.oraRoma(ora) : nil)
                        chiudi()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .environment(\.timeZone, Tempo.roma)
        .presentationDetents([.large])
    }
}

// MARK: - La scheda del task

struct SchedaTask: View {
    let idTask: String
    @ObservedObject private var archivio = Archivio.s
    @State private var titolo = ""
    @State private var note = ""
    @State private var ripeti = ""
    @State private var nuovoTag = ""
    @State private var caricato = false
    @State private var sceltaQuando = false
    @State private var sceltaScadenza = false
    @State private var sceltaProgetto = false
    @State private var sceltaPromemoria = false
    @State private var quandoPromemoria = Date()
    @Environment(\.dismiss) private var chiudi

    private var task: J { archivio.riga("tasks", idTask) ?? .null }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .top, spacing: 4) {
                        Casella(task: task)
                        TextField("Titolo", text: $titolo, axis: .vertical).font(.title3.weight(.medium)).padding(.top, 5)
                    }
                    TextField("Note", text: $note, axis: .vertical).lineLimit(1...12).foregroundStyle(Color.secondarioLife)
                }
                Section {
                    Button { sceltaQuando = true } label: {
                        HStack {
                            Label("Quando", systemImage: "calendar")
                            Spacer()
                            Text(etichettaQuando).foregroundStyle(Color.secondarioLife)
                        }
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            let oggi = Tempo.oggi()
                            let g = Azioni.giorno(task)
                            Pillola(testo: "Oggi", attiva: g == oggi && !task.evening.vero && !task.someday.vero, colore: .accentoLife) {
                                Azioni.quando(task, .oggi)
                            }
                            Pillola(testo: "Stasera", attiva: g == oggi && task.evening.vero && !task.someday.vero, colore: .indigo) {
                                Azioni.quando(task, .sera)
                            }
                            Pillola(testo: "Domani", attiva: g == Tempo.piuGiorni(oggi, 1) && !task.someday.vero, colore: .orange) {
                                Azioni.quando(task, .data(Tempo.piuGiorni(oggi, 1), nil))
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    Button { sceltaScadenza = true } label: {
                        HStack {
                            Label("Scadenza", systemImage: "flag")
                            Spacer()
                            Text(task.deadline.str.map(Tempo.etichetta) ?? "Nessuna").foregroundStyle(Color.secondarioLife)
                        }
                    }
                    Button { sceltaProgetto = true } label: {
                        HStack {
                            Label("Lista", systemImage: "folder")
                            Spacer()
                            let p = archivio.riga("projects", task.project_id.t)
                            Text(p?.is_inbox.vero == true ? "In entrata" : p?.name.t ?? "").foregroundStyle(Color.secondarioLife)
                        }
                    }
                    Picker(selection: Binding(get: { task.priority.int ?? 4 }, set: { Azioni.aggiorna(idTask, ["priority": .n($0)]) })) {
                        Text("Alta").tag(1)
                        Text("Media").tag(2)
                        Text("Bassa").tag(3)
                        Text("Nessuna").tag(4)
                    } label: {
                        Label("Priorità", systemImage: "exclamationmark.circle")
                    }
                }
                .foregroundStyle(Color.primary)
                Section {
                    HStack {
                        Label("Ripeti", systemImage: "repeat")
                        TextField("es. ogni lunedì", text: $ripeti)
                            .multilineTextAlignment(.trailing)
                            .onChange(of: ripeti) { _, v in cambiaRipeti(v) }
                    }
                    if task.rrule.vero {
                        Text(Logica.s.chiama("ricorrenze.describeRrule", task.rrule).t.maiuscola).font(.footnote).foregroundStyle(Color.accentoLife)
                    } else if !ripeti.isEmpty {
                        Text("Non capito: prova «ogni 2 settimane»").font(.footnote).foregroundStyle(Color.secondarioLife)
                    }
                }
                Section("Checklist") {
                    ForEach(task.checklist.list, id: \.id) { v in
                        HStack {
                            Button { segna(v) } label: {
                                Image(systemName: v.done.vero ? "checkmark.circle.fill" : "circle").foregroundStyle(v.done.vero ? Color.accentoLife : Color.terziarioLife)
                            }
                            .buttonStyle(.plain)
                            TextField("Elemento", text: Binding(get: { v.title.t }, set: { rinomina(v, $0) }))
                                .strikethrough(v.done.vero)
                                .foregroundStyle(v.done.vero ? Color.secondarioLife : Color.primary)
                        }
                    }
                    .onDelete { i in
                        var l = task.checklist.list
                        l.remove(atOffsets: i)
                        Azioni.aggiorna(idTask, ["checklist": .arr(l)])
                    }
                    .onMove { da, a in
                        var l = task.checklist.list
                        l.move(fromOffsets: da, toOffset: a)
                        Azioni.aggiorna(idTask, ["checklist": .arr(l)])
                    }
                    Button {
                        Azioni.aggiorna(idTask, ["checklist": .arr(task.checklist.list + [["id": .str(Azioni.nuovoId()), "title": "", "done": false]])])
                    } label: {
                        Label("Aggiungi", systemImage: "plus")
                    }
                }
                Section("Tag") {
                    if !task.tags.list.isEmpty {
                        ForEach(task.tags.list, id: \.self) { t in Text(t.t) }
                            .onDelete { i in
                                var l = task.tags.list
                                l.remove(atOffsets: i)
                                Azioni.aggiorna(idTask, ["tags": .arr(l)])
                            }
                    }
                    TextField("Aggiungi tag…", text: $nuovoTag)
                        .textInputAutocapitalization(.never)
                        .submitLabel(.done)
                        .onSubmit(aggiungiTag)
                    let noti = tagSuggeriti
                    if !noti.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(noti, id: \.self) { s in
                                    Pillola(testo: s) {
                                        nuovoTag = s
                                        aggiungiTag()
                                    }
                                }
                            }
                        }
                    }
                }
                Section("Promemoria") {
                    ForEach(Azioni.promemoria(task: idTask), id: \.id) { r in
                        HStack {
                            let g = Tempo.dataRoma(r.remind_at.str) ?? ""
                            Text("\(Tempo.etichetta(g)) \(Tempo.oraRoma(r.remind_at.str) ?? "")\(r.status.str == "sent" ? " ✓" : "")")
                        }
                    }
                    .onDelete { i in
                        let l = Azioni.promemoria(task: idTask)
                        for n in i { Azioni.togliPromemoria(l[n]) }
                    }
                    if sceltaPromemoria {
                        DatePicker("Alle", selection: $quandoPromemoria)
                        Button("Aggiungi promemoria") {
                            Azioni.aggiungiPromemoria(task, alle: quandoPromemoria)
                            sceltaPromemoria = false
                            Notifiche.s.chiediPermesso()
                        }
                    } else {
                        Button { sceltaPromemoria = true } label: { Label("Aggiungi", systemImage: "bell") }
                    }
                }
                Section {
                    Button { Azioni.duplica(task); chiudi() } label: { Label("Duplica", systemImage: "plus.square.on.square") }
                    Button(role: .destructive) {
                        Azioni.elimina(task)
                        chiudi()
                    } label: { Label("Elimina", systemImage: "trash") }
                }
            }
            .fondoLife()
            .navigationTitle("Task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fine") { salva(); chiudi() }.fontWeight(.semibold) }
            }
            .sheet(isPresented: $sceltaQuando) { SceltaQuando(task: task) }
            .sheet(isPresented: $sceltaScadenza) { SceltaScadenza(task: task) }
            .sheet(isPresented: $sceltaProgetto) { SceltaProgetto(task: task) }
        }
        .onAppear {
            guard !caricato else { return }
            caricato = true
            titolo = task.title.t
            note = task.notes.t
            if task.rrule.vero { ripeti = Logica.s.chiama("ricorrenze.describeRrule", task.rrule).t }
        }
        .onDisappear(perform: salva)
    }

    private var etichettaQuando: String {
        if task.someday.vero { return "Un giorno" }
        guard let d = Azioni.giorno(task) else { return "Nessuna data" }
        let oggi = Tempo.oggi()
        var s = d == oggi ? (task.evening.vero ? "Questa sera" : "Oggi") : Tempo.etichetta(d)
        if let o = Azioni.ora(task) { s += " \(o)" }
        return s
    }

    private var tagSuggeriti: [String] {
        let miei = Set(task.tags.list.map(\.t))
        let tutti = Set(Azioni.tasks.flatMap { $0.tags.list.map(\.t) })
        return tutti.subtracting(miei).filter { nuovoTag.isEmpty || $0.lowercased().contains(nuovoTag.lowercased()) }.sorted().prefix(8).map { $0 }
    }

    private func aggiungiTag() {
        let t = nuovoTag.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        if !task.tags.list.contains(.str(t)) { Azioni.aggiorna(idTask, ["tags": .arr(task.tags.list + [.str(t)])]) }
        nuovoTag = ""
    }

    private func cambiaRipeti(_ v: String) {
        let t = v.trimmingCharacters(in: .whitespaces)
        guard caricato else { return }
        if t.isEmpty {
            if task.rrule.vero { Azioni.aggiorna(idTask, ["rrule": nil]) }
            return
        }
        let p = Logica.s.chiama("parser.parseTask", .str(t.hasPrefix("ogni") || t.hasPrefix("tutti") ? t : "ogni \(t)"), [:])
        if p.rrule != task.rrule { Azioni.aggiorna(idTask, ["rrule": p.rrule]) }
    }

    private func segna(_ v: J) {
        tocco()
        Azioni.aggiorna(idTask, ["checklist": .arr(task.checklist.list.map { x in
            guard x.id == v.id else { return x }
            var c = x
            c["done"] = .bool(!x.done.vero)
            return c
        })])
    }

    private func rinomina(_ v: J, _ testo: String) {
        Azioni.aggiorna(idTask, ["checklist": .arr(task.checklist.list.map { x in
            guard x.id == v.id else { return x }
            var c = x
            c["title"] = .str(testo)
            return c
        })])
    }

    private func salva() {
        guard !task.isNull else { return }
        let t = titolo.trimmingCharacters(in: .whitespacesAndNewlines)
        let n: J = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : .str(note)
        if t != task.title.t || n != task.notes { Azioni.aggiorna(idTask, ["title": .str(t), "notes": n]) }
        Azioni.scartaSeVuoto(idTask)
    }
}

// MARK: - Scelte

/// «Quando», come il JumpStart: oggi, stasera, domani, un giorno, una data.
struct SceltaQuando: View {
    let task: J
    @State private var giorno = Date()
    @State private var conOra = false
    @State private var ora = Date()
    @Environment(\.dismiss) private var chiudi

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { fai(.oggi) } label: { Label("Oggi", systemImage: "star.fill").foregroundStyle(Color.primary) }
                    Button { fai(.sera) } label: { Label("Questa sera", systemImage: "moon.fill").foregroundStyle(Color.primary) }
                    Button { fai(.data(Tempo.piuGiorni(Tempo.oggi(), 1), nil)) } label: { Label("Domani", systemImage: "sunrise.fill").foregroundStyle(Color.primary) }
                    Button { fai(.unGiorno) } label: { Label("Un giorno", systemImage: "archivebox.fill").foregroundStyle(Color.primary) }
                    if !task.due_at.isNull || task.someday.vero {
                        Button(role: .destructive) { fai(.nessuno) } label: { Label("Togli la data", systemImage: "xmark.circle") }
                    }
                }
                Section {
                    DatePicker("Giorno", selection: $giorno, displayedComponents: .date).datePickerStyle(.graphical)
                    Toggle("A un'ora precisa", isOn: $conOra)
                    if conOra { DatePicker("Ora", selection: $ora, displayedComponents: .hourAndMinute) }
                    Button("Scegli questa data") {
                        fai(.data(Tempo.dataRoma(giorno), conOra ? Tempo.oraRoma(ora) : nil))
                    }
                    .fontWeight(.semibold)
                }
            }
            .fondoLife()
            .navigationTitle("Quando")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annulla") { chiudi() } } }
        }
        .environment(\.timeZone, Tempo.roma)
        .onAppear {
            if let d = Tempo.data(task.due_at.str) {
                giorno = d
                ora = d
                conOra = task.due_has_time.vero
            }
        }
    }

    private func fai(_ q: Azioni.Quando) {
        tocco()
        Azioni.quando(task, q)
        chiudi()
    }
}

struct SceltaScadenza: View {
    let task: J
    @State private var giorno = Date()
    @Environment(\.dismiss) private var chiudi

    var body: some View {
        NavigationStack {
            List {
                Section {
                    DatePicker("Scadenza", selection: $giorno, displayedComponents: .date).datePickerStyle(.graphical)
                    Button("Imposta la scadenza") {
                        Azioni.modifica(task.id.t, ["deadline": .str(Tempo.dataRoma(giorno))], "Scadenza impostata")
                        chiudi()
                    }
                    .fontWeight(.semibold)
                    if task.deadline.vero {
                        Button("Togli la scadenza", role: .destructive) {
                            Azioni.modifica(task.id.t, ["deadline": nil], "Scadenza rimossa")
                            chiudi()
                        }
                    }
                }
            }
            .fondoLife()
            .navigationTitle("Scadenza")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annulla") { chiudi() } } }
        }
        .environment(\.timeZone, Tempo.roma)
        .onAppear {
            if let s = task.deadline.str { giorno = Tempo.istante(s, "12:00") }
        }
    }
}

struct SceltaProgetto: View {
    let task: J
    @Environment(\.dismiss) private var chiudi

    var body: some View {
        NavigationStack {
            List {
                ForEach(Azioni.progetti, id: \.id) { p in
                    Section {
                        Button {
                            Azioni.sposta(task, progetto: p.id.t)
                            chiudi()
                        } label: {
                            HStack {
                                IconaProgetto(progetto: p, tasks: Azioni.tasks)
                                Text(p.is_inbox.vero ? "In entrata" : p.name.t).foregroundStyle(Color.primary)
                                Spacer()
                                if task.project_id == p.id && task.heading_id.isNull { Image(systemName: "checkmark").foregroundStyle(Color.accentoLife) }
                            }
                        }
                        ForEach(Azioni.intestazioni(p.id.t).filter { $0.archived_at.isNull }, id: \.id) { h in
                            Button {
                                Azioni.sposta(task, progetto: p.id.t, intestazione: h.id.t)
                                chiudi()
                            } label: {
                                HStack {
                                    Text(h.title.t).font(.subheadline).foregroundStyle(Color.accentoLife).padding(.leading, 28)
                                    Spacer()
                                    if task.heading_id == h.id { Image(systemName: "checkmark").foregroundStyle(Color.accentoLife) }
                                }
                            }
                        }
                    }
                }
            }
            .fondoLife()
            .navigationTitle("Sposta in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annulla") { chiudi() } } }
        }
    }
}

/// L'emoji del progetto o il cerchio del suo avanzamento.
struct IconaProgetto: View {
    let progetto: J
    let tasks: [J]
    var misura: CGFloat = 20
    var body: some View {
        if progetto.is_inbox.vero {
            Image(systemName: "tray.fill").foregroundStyle(Color.accentoLife).frame(width: misura, height: misura)
        } else if let e = progetto.emoji.str, !e.isEmpty {
            Text(e).font(.system(size: misura - 2)).frame(width: misura, height: misura)
        } else {
            Anello(valore: Azioni.avanzamento(tasks, progetto.id.t), misura: misura - 2, spessore: 2.5, colore: .life(progetto.color.str))
                .frame(width: misura, height: misura)
        }
    }
}

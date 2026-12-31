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
    /// La luce della pagina è il colore della lista che stai guardando.
    private var tinta: Color? {
        if case .progetto(let id) = luogo { return Azioni.progetti.first { $0.id.t == id }.map { Color.life($0.color.str) } }
        return luogo?.colore
    }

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
            .background { SfondoLife(colore: tinta).contentShape(Rectangle()).onTapGesture { chiudiEspanso() } }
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

/// Un giorno dal calendario, con l'ora se serve.
struct SceltaGiorno: View {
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

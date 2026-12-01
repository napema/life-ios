import AVFoundation
import SwiftUI

// Le animazioni degli esercizi (il catalogo di openGym: 6.554 esercizi). Nell'app c'è solo l'indice
// (codice e nomi, `Risorse/esercizi.json`); immagini e animazioni stanno nello spazio privato
// «esercizi» di Supabase (still/<id>.webp, clip/<id>.mp4), si scaricano solo quelle che servono e
// restano nella cache. Il repository dell'app è pubblico: i file non ci vanno.

struct VoceEsercizio: Identifiable, Hashable {
    let id: String
    let nome: String
    let inglese: String
    let gruppo: String
    let attrezzo: String
    let muscolo: String

    /// Gli esercizi che caricano la spalla (spinte, trazioni, sopra la testa): fuori con la spalla a riposo.
    var rischioSpalla: Bool {
        if gruppo == "Spalle" { return true }
        let n = (nome + " " + inglese).lowercased()
        return ["panca", "bench", "press sopra", "overhead", "military", "lento", "trazion", "pull-up", "pull up", "chin", "dip", "push-up", "push up", "piegament", "croci", "fly", "lat machine", "pulldown", "rematore", "row", "alzate"].contains { n.contains($0) }
    }
}

final class IndiceEsercizi {
    static let s = IndiceEsercizi()
    private(set) var voci: [VoceEsercizio] = []
    private var perNome: [String: String] = [:]
    private var perId: [String: VoceEsercizio] = [:]
    private let serratura = NSLock()
    private var caricato = false

    static let gruppi = ["Gambe", "Polpacci", "Addome-Core", "Schiena", "Petto", "Spalle", "Braccia", "Avambracci", "Full-Body", "Cardio", "Collo", "Altro"]

    /// Si legge al primo uso, poi resta in memoria.
    func carica() {
        serratura.lock()
        defer { serratura.unlock() }
        guard !caricato else { return }
        caricato = true
        guard let u = Bundle.main.url(forResource: "esercizi", withExtension: "json"),
              let d = try? Data(contentsOf: u),
              let righe = try? JSONSerialization.jsonObject(with: d) as? [[String]] else { return }
        voci = righe.compactMap { r in
            guard r.count >= 6 else { return nil }
            return VoceEsercizio(id: r[0], nome: r[1].prefix(1).uppercased() + r[1].dropFirst(), inglese: r[2], gruppo: r[3], attrezzo: r[4], muscolo: r[5])
        }
        for v in voci {
            perId[v.id] = v
            perNome[Self.normale(v.nome)] = v.id
            perNome[Self.normale(v.inglese)] = v.id
        }
    }

    static func normale(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "it_IT"))
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    func voce(_ id: String) -> VoceEsercizio? {
        carica()
        return perId[id]
    }

    /// L'esercizio con questo nome (anche scritto a mano: «Leg press», «Calf raise seduto»…).
    func id(perNome nome: String) -> String? {
        carica()
        let n = Self.normale(nome)
        guard !n.isEmpty else { return nil }
        if let id = perNome[n] { return id }
        // il più simile: più parole in comune, e nome più corto a parità
        let parole = Set(n.split(separator: " ").map(String.init))
        var migliore: (String, Double, Int)?
        for v in voci {
            for testo in [v.nome, v.inglese] {
                let t = Self.normale(testo)
                let p = Set(t.split(separator: " ").map(String.init))
                let comuni = parole.intersection(p).count
                guard comuni > 0 else { continue }
                let punti = Double(comuni) / Double(max(parole.count, p.count))
                if punti > (migliore?.1 ?? 0) || (punti == migliore?.1 && t.count < (migliore?.2 ?? .max)) {
                    migliore = (v.id, punti, t.count)
                }
            }
        }
        guard let m = migliore, m.1 >= 0.5 else { return nil }
        serratura.lock()
        perNome[n] = m.0
        serratura.unlock()
        return m.0
    }

    func cerca(_ testo: String, gruppo: String?, soloSicuri: Bool, limite: Int = 150) -> [VoceEsercizio] {
        carica()
        let q = Self.normale(testo)
        let parole = q.split(separator: " ").map(String.init)
        var out: [VoceEsercizio] = []
        for v in voci {
            if let gruppo, v.gruppo != gruppo { continue }
            if soloSicuri, v.rischioSpalla { continue }
            if !parole.isEmpty {
                let t = Self.normale(v.nome + " " + v.inglese + " " + v.attrezzo + " " + v.muscolo)
                if !parole.allSatisfy({ t.contains($0) }) { continue }
            }
            out.append(v)
            if out.count >= limite { break }
        }
        return out
    }
}

/// Scarica (una volta) e tiene in cache le immagini e le animazioni.
actor MediaEsercizi {
    static let s = MediaEsercizi()
    private var inCorso: [String: Task<URL?, Never>] = [:]

    private static let cartella: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("esercizi", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    nonisolated static func locale(_ id: String, animazione: Bool) -> URL {
        cartella.appendingPathComponent(animazione ? "\(id).mp4" : "\(id).webp")
    }

    func file(_ id: String, animazione: Bool) async -> URL? {
        let dove = Self.locale(id, animazione: animazione)
        if FileManager.default.fileExists(atPath: dove.path) { return dove }
        let chiave = "\(id)-\(animazione)"
        if let t = inCorso[chiave] { return await t.value }
        let t = Task<URL?, Never> {
            let percorso = animazione ? "clip/\(id).mp4" : "still/\(id).webp"
            guard let risposta = try? await Rete.s.chiedi("\(Config.supabaseUrl)/storage/v1/object/esercizi/\(percorso)", metodo: "GET"), risposta.0.count > 200 else { return nil }
            try? risposta.0.write(to: dove, options: .atomic)
            return dove
        }
        inCorso[chiave] = t
        let r = await t.value
        inCorso[chiave] = nil
        return r
    }
}

/// L'immagine dell'esercizio (quadrata, angoli tondi). Senza immagine: il simbolo del gruppo.
struct AnteprimaEsercizio: View {
    let id: String?
    var lato: CGFloat = 44
    @State private var immagine: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: lato * 0.22, style: .continuous).fill(Color.white)
            if let immagine {
                Image(uiImage: immagine).resizable().scaledToFit().padding(lato * 0.06)
            } else {
                Image(systemName: "dumbbell.fill").font(.system(size: lato * 0.36)).foregroundStyle(Color(hex: "#BF5AF2").opacity(0.5))
            }
        }
        .frame(width: lato, height: lato)
        .clipShape(RoundedRectangle(cornerRadius: lato * 0.22, style: .continuous))
        .task(id: id) {
            guard let id else { return }
            let u = MediaEsercizi.locale(id, animazione: false)
            if let i = UIImage(contentsOfFile: u.path) { immagine = i; return }
            if let f = await MediaEsercizi.s.file(id, animazione: false), let i = UIImage(contentsOfFile: f.path) { immagine = i }
        }
    }
}

/// L'animazione in loop, muta (come le GIF di Hevy). Finché scarica, l'immagine ferma.
struct AnimazioneEsercizio: View {
    let id: String
    @State private var url: URL?

    var body: some View {
        ZStack {
            Color.white
            if let url {
                LoopVideo(url: url)
            } else {
                AnteprimaEsercizio(id: id, lato: 220)
                ProgressView().offset(y: 70)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .task(id: id) { url = await MediaEsercizi.s.file(id, animazione: true) }
    }
}

private struct LoopVideo: UIViewRepresentable {
    let url: URL

    final class Vista: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var giocatore: AVQueuePlayer?
        var ciclo: AVPlayerLooper?
    }

    func makeUIView(context: Context) -> Vista {
        let v = Vista()
        v.backgroundColor = .white
        let p = AVQueuePlayer()
        p.isMuted = true
        p.preventsDisplaySleepDuringVideoPlayback = false
        v.ciclo = AVPlayerLooper(player: p, templateItem: AVPlayerItem(url: url))
        v.giocatore = p
        (v.layer as? AVPlayerLayer)?.player = p
        (v.layer as? AVPlayerLayer)?.videoGravity = .resizeAspect
        p.play()
        return v
    }

    func updateUIView(_ v: Vista, context: Context) {}

    static func dismantleUIView(_ v: Vista, coordinator: ()) {
        v.giocatore?.pause()
        v.ciclo = nil
        v.giocatore = nil
    }
}

/// La scheda di un esercizio: animazione, gruppo, attrezzo, muscolo, istruzioni (se ci sono) e record.
struct SchedaEsercizio: View {
    let voce: VoceEsercizio
    @Environment(\.dismiss) private var chiudi

    var body: some View {
        let rec = tra("coach.recordEsercizio", .str(voce.nome))
        let istruzioni = tra("coach.catalogoEsercizi", ["cerca": .str(voce.nome)]).list.first { $0.id.t == voce.id }?.istruzioni.str ?? ""
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    AnimazioneEsercizio(id: voce.id)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(voce.nome).font(.title2.weight(.bold))
                        HStack(spacing: 6) {
                            etichetta(voce.gruppo)
                            etichetta(voce.attrezzo)
                            if voce.rischioSpalla { etichetta("Spalla", colore: Color(hex: "#FF9500")) }
                        }
                    }
                    if !istruzioni.isEmpty {
                        Text(istruzioni).font(.subheadline).foregroundStyle(Color.secondarioLife)
                    }
                    if (rec.sedute.int ?? 0) > 0 {
                        HStack(spacing: 12) {
                            Dato(etichetta: "Peso massimo", valore: "\(String(format: "%.1f", rec.maxKg.d).replacingOccurrences(of: ".0", with: "")) kg")
                            Dato(etichetta: "1RM stimato", valore: "\(String(format: "%.1f", rec.max1RM.d).replacingOccurrences(of: ".0", with: "")) kg")
                            Dato(etichetta: "Volte", valore: "\(rec.sedute.int ?? 0)")
                        }
                        .padding(14)
                        .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    Text("Animazioni © Gym visual (gymvisual.com), dal catalogo di openGym. Uso privato.").font(.caption2).foregroundStyle(Color.terziarioLife)
                }
                .padding(16)
            }
            .background(Color.sfondoLife)
            .navigationTitle("Esercizio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { chiudi() } } }
        }
    }

    private func etichetta(_ t: String, colore: Color = .secondarioLife) -> some View {
        Text(t.replacingOccurrences(of: "-", with: " ")).font(.caption.weight(.semibold)).foregroundStyle(colore)
            .padding(.horizontal, 8).frame(height: 22)
            .background(colore.opacity(0.14), in: Capsule())
    }
}

/// L'elenco degli esercizi, come in openGym: cerca, filtra per gruppo, protezione spalla.
/// Con `scegli` diventa il selettore del player (tocchi e si aggiunge).
struct ElencoEsercizi: View {
    var scegli: ((VoceEsercizio) -> Void)? = nil
    @Environment(\.dismiss) private var chiudi
    @State private var cerca = ""
    @State private var gruppo: String?
    @State private var soloSicuri = true
    @State private var aperto: VoceEsercizio?
    @State private var risultati: [VoceEsercizio] = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Pillola(testo: "Tutti", attiva: gruppo == nil, colore: Disciplina.palestra) { gruppo = nil }
                            ForEach(IndiceEsercizi.gruppi, id: \.self) { g in
                                Pillola(testo: g.replacingOccurrences(of: "-", with: " "), attiva: gruppo == g, colore: Disciplina.palestra) { gruppo = g }
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                    Toggle("Proteggi la spalla", isOn: $soloSicuri)
                }
                Section {
                    ForEach(risultati) { v in
                        HStack(spacing: 12) {
                            AnteprimaEsercizio(id: v.id, lato: 48)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(v.nome).font(.subheadline.weight(.medium)).lineLimit(2)
                                Text("\(v.gruppo.replacingOccurrences(of: "-", with: " ")) · \(v.attrezzo)").font(.caption).foregroundStyle(Color.secondarioLife).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            if let scegli {
                                Button {
                                    tocco()
                                    scegli(v)
                                    chiudi()
                                } label: {
                                    Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(Disciplina.palestra)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { aperto = v }
                    }
                } footer: {
                    if risultati.count >= 150 { Text("Ne vedi 150: scrivi per trovare gli altri.") }
                }
            }
            .searchable(text: $cerca, prompt: "Cerca tra 6.554 esercizi")
            .navigationTitle(scegli == nil ? "Esercizi" : "Aggiungi esercizio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: scegli == nil ? .confirmationAction : .cancellationAction) { Button(scegli == nil ? "Fine" : "Chiudi") { chiudi() } } }
            .sheet(item: $aperto) { v in SchedaEsercizio(voce: v) }
            .task(id: "\(cerca)|\(gruppo ?? "")|\(soloSicuri)") {
                // la ricerca gira fuori dal thread principale: niente scatti mentre scrivi
                let (c, g, s) = (cerca, gruppo, soloSicuri)
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
                let r = await Task.detached(priority: .userInitiated) { IndiceEsercizi.s.cerca(c, gruppo: g, soloSicuri: s) }.value
                if !Task.isCancelled { risultati = r }
            }
        }
    }
}

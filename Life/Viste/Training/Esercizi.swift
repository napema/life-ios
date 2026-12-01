import AVFoundation
import SwiftUI

// Le animazioni degli esercizi (il catalogo di openGym: 6.554 esercizi). Nell'app c'è solo l'indice
// (codice e nomi, `Risorse/esercizi.json`); immagini e animazioni stanno nello spazio privato
// «esercizi» di Supabase (still/<id>.webp, clip/<id>.mp4), si scaricano solo quelle che servono e
// restano nella cache su disco + RAM (NSCache) per scorrere a 120 Hz senza flicker.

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

/// Cache RAM thread-safe delle anteprime già decodificate: accesso sincrono a costo zero nel body (niente flicker).
final class CacheImmaginiEsercizi {
    static let s = CacheImmaginiEsercizi()
    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 400
        c.totalCostLimit = 40 * 1024 * 1024
        return c
    }()

    func prendi(_ id: String) -> UIImage? {
        cache.object(forKey: id as NSString)
    }

    func salva(_ img: UIImage, per id: String) {
        let costo = Int(img.size.width * img.size.height * img.scale * img.scale * 4)
        cache.setObject(img, forKey: id as NSString, cost: max(1, costo))
    }
}

/// Scarica (una volta, max 4 in parallelo) e tiene in cache su disco le immagini e le animazioni.
actor MediaEsercizi {
    static let s = MediaEsercizi()
    private var inCorso: [String: Task<URL?, Never>] = [:]
    private var mancanti: Set<String> = []
    private var attivi = 0
    private let maxAttivi = 4
    private var coda: [CheckedContinuation<Void, Never>] = []

    private static let cartella: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("esercizi", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    nonisolated static func locale(_ id: String, animazione: Bool) -> URL {
        cartella.appendingPathComponent(animazione ? "\(id).mp4" : "\(id).webp")
    }

    private func acquisisciSlot() async {
        if attivi < maxAttivi {
            attivi += 1
            return
        }
        await withCheckedContinuation { cont in
            coda.append(cont)
        }
    }

    private func rilasciaSlot() {
        if !coda.isEmpty {
            let prossimo = coda.removeFirst()
            prossimo.resume()
        } else {
            attivi = max(0, attivi - 1)
        }
    }

    func file(_ id: String, animazione: Bool) async -> URL? {
        let dove = Self.locale(id, animazione: animazione)
        if FileManager.default.fileExists(atPath: dove.path) { return dove }
        let chiave = "\(id)-\(animazione)"
        if mancanti.contains(chiave) { return nil }
        if let t = inCorso[chiave] { return await t.value }

        await acquisisciSlot()
        if Task.isCancelled {
            rilasciaSlot()
            return nil
        }

        let t = Task<URL?, Never> {
            let percorso = animazione ? "clip/\(id).mp4" : "still/\(id).webp"
            guard let risposta = try? await Rete.s.chiedi("\(Config.supabaseUrl)/storage/v1/object/esercizi/\(percorso)", metodo: "GET"), risposta.0.count > 200 else {
                return nil
            }
            try? risposta.0.write(to: dove, options: .atomic)
            return dove
        }
        inCorso[chiave] = t
        let r = await t.value
        inCorso[chiave] = nil
        if r == nil { mancanti.insert(chiave) }
        rilasciaSlot()
        return r
    }

    /// Decodifica immagine fuori dal main thread e la mette in CacheImmaginiEsercizi.
    nonisolated static func caricaImmagine(_ id: String) async -> UIImage? {
        if let cached = CacheImmaginiEsercizi.s.prendi(id) { return cached }
        let u = locale(id, animazione: false)
        let urlPronto: URL?
        if FileManager.default.fileExists(atPath: u.path) {
            urlPronto = u
        } else {
            guard !Task.isCancelled else { return nil }
            urlPronto = await MediaEsercizi.s.file(id, animazione: false)
        }
        guard let urlPronto, !Task.isCancelled else { return nil }
        let img = await Task.detached(priority: .utility) { () -> UIImage? in
            guard let raw = UIImage(contentsOfFile: urlPronto.path) else { return nil }
            return raw.preparingForDisplay() ?? raw
        }.value
        if let img {
            CacheImmaginiEsercizi.s.salva(img, per: id)
        }
        return img
    }
}

/// L'immagine dell'esercizio (quadrata, angoli tondi). Senza flicker nello scroll grazie a NSCache + decodifica async.
struct AnteprimaEsercizio: View {
    let id: String?
    var lato: CGFloat = 44
    @State private var caricata: UIImage?

    var body: some View {
        let img = id.flatMap { CacheImmaginiEsercizi.s.prendi($0) } ?? caricata
        ZStack {
            RoundedRectangle(cornerRadius: lato * 0.22, style: .continuous).fill(Color.white)
            if let img {
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(lato * 0.06)
            } else {
                Image(systemName: "dumbbell.fill")
                    .font(.system(size: lato * 0.36))
                    .foregroundStyle(Color(hex: "#BF5AF2").opacity(0.45))
            }
        }
        .frame(width: lato, height: lato)
        .clipShape(RoundedRectangle(cornerRadius: lato * 0.22, style: .continuous))
        .task(id: id) {
            guard let id else {
                caricata = nil
                return
            }
            if CacheImmaginiEsercizi.s.prendi(id) != nil { return }
            let img = await MediaEsercizi.caricaImmagine(id)
            if !Task.isCancelled, let img {
                caricata = img
            }
        }
    }
}

/// L'animazione in loop, muta (come le GIF di Hevy). L'immagine statica resta sotto finché il video non è pronto: zero flicker.
struct AnimazioneEsercizio: View {
    let id: String
    @State private var url: URL?
    @State private var videoPronto = false

    var body: some View {
        ZStack {
            Color.white
            AnteprimaEsercizio(id: id, lato: 220)
            if let url {
                LoopVideo(url: url, pronto: $videoPronto)
                    .opacity(videoPronto ? 1 : 0)
                    .animation(.easeIn(duration: 0.18), value: videoPronto)
            } else {
                ProgressView()
                    .tint(Color(hex: "#BF5AF2"))
                    .offset(y: 78)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .task(id: id) {
            videoPronto = false
            url = nil
            // Non interrompe la musica in sottofondo
            try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
            let f = await MediaEsercizi.s.file(id, animazione: true)
            if !Task.isCancelled { url = f }
        }
    }
}

private struct LoopVideo: UIViewRepresentable {
    let url: URL
    @Binding var pronto: Bool

    final class Vista: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var giocatore: AVQueuePlayer?
        var ciclo: AVPlayerLooper?
        var urlCorrente: URL?
        var osservatore: NSKeyValueObservation?
    }

    func makeUIView(context: Context) -> Vista {
        let v = Vista()
        v.backgroundColor = .clear
        (v.layer as? AVPlayerLayer)?.videoGravity = .resizeAspect
        configura(v, url: url)
        return v
    }

    func updateUIView(_ v: Vista, context: Context) {
        if v.urlCorrente != url {
            configura(v, url: url)
        }
    }

    private func configura(_ v: Vista, url: URL) {
        v.osservatore?.invalidate()
        v.giocatore?.pause()
        v.ciclo = nil
        v.giocatore = nil
        v.urlCorrente = url

        let p = AVQueuePlayer()
        p.isMuted = true
        p.automaticallyWaitsToMinimizeStalling = false
        p.preventsDisplaySleepDuringVideoPlayback = false
        let item = AVPlayerItem(url: url)
        v.ciclo = AVPlayerLooper(player: p, templateItem: item)
        v.giocatore = p

        if let layer = v.layer as? AVPlayerLayer {
            layer.player = p
            v.osservatore = layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { l, _ in
                if l.isReadyForDisplay {
                    DispatchQueue.main.async { self.pronto = true }
                }
            }
        }
        p.play()
    }

    static func dismantleUIView(_ v: Vista, coordinator: ()) {
        v.osservatore?.invalidate()
        v.osservatore = nil
        v.giocatore?.pause()
        v.ciclo = nil
        v.giocatore = nil
        (v.layer as? AVPlayerLayer)?.player = nil
    }
}

/// La scheda di un esercizio: animazione, gruppo, attrezzo, muscolo, istruzioni (se ci sono) e record.
struct SchedaEsercizio: View {
    let voce: VoceEsercizio
    @Environment(\.dismiss) private var chiudi
    @State private var rec: J = .null
    @State private var istruzioni = ""

    var body: some View {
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
            .task(id: voce.id) {
                rec = tra("coach.recordEsercizio", .str(voce.nome))
                istruzioni = tra("coach.catalogoEsercizi", ["cerca": .str(voce.nome)]).list.first { $0.id.t == voce.id }?.istruzioni.str ?? ""
            }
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
                let (c, g, s) = (cerca, gruppo, soloSicuri)
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
                let r = await Task.detached(priority: .userInitiated) { IndiceEsercizi.s.cerca(c, gruppo: g, soloSicuri: s) }.value
                if !Task.isCancelled { risultati = r }
            }
        }
    }
}

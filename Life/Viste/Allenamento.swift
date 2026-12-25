import SwiftUI

// Life ti dice cosa fare e quando; Perf ti dice come sta il corpo e come ti alleni.
// Qui ci sono il ponte verso Perf, la pagina «Allenamento» della scheda App e la riga «Come sto».

/// Le pagine di Perf. Se Perf non si apre (non c'è, o la firma è scaduta) parte la riserva in Life:
/// mai un tocco che non fa niente.
enum ApriPerf {
    enum Pagina: String {
        case oggi, fitness, diario, biologia, chiedi, registra
    }

    static func apri(_ pagina: Pagina, riserva: @escaping () -> Void) {
        guard let u = URL(string: "perf://\(pagina.rawValue)") else {
            riserva()
            return
        }
        UIApplication.shared.open(u, options: [:]) { aperta in
            if !aperta { DispatchQueue.main.async(execute: riserva) }
        }
    }
}

extension Instradatore {
    /// Training e Mobilità complete dentro Life: da Impostazioni, o quando Perf non si apre.
    func apriAllenamentoLife(scheda: String = "oggi", seduta: String? = nil) {
        guard let m = Modulo.di("allenamenti") else { return }
        riservaAllenamento = true
        if aperta?.modulo != m { schedaIniziale = scheda }
        apri(m, da: "riserva")
        if let seduta { self.seduta = seduta }
    }

    /// Le sedute, la mobilità e i loro promemoria: si aprono in Perf.
    func allenati(_ pagina: ApriPerf.Pagina = .fitness, seduta: String? = nil) {
        ApriPerf.apri(pagina) { [weak self] in self?.apriAllenamentoLife(seduta: seduta) }
    }
}

// MARK: - La pagina Allenamento (scheda App)

/// Solo cosa c'è da fare: la seduta di oggi, la prossima e il tasto per Perf.
struct VistaAllenamento: View {
    @ObservedObject private var logica = Logica.s
    @ObservedObject private var archivio = Archivio.s
    private let rosso = Color(hex: "#FF453A")

    var body: some View {
        let _ = logica.versione
        let _ = archivio.versione
        let oggi = Tempo.oggi()
        let q = logica.chiama("allenamenti.coach.quadroV2", .str(oggi), .n(0))
        let diOggi = q.seduteOggi.list
        let prossima: J? = q.prossima.isNull ? nil : q.prossima
        return Pagina {
            Sezione("Oggi") {
                VStack(spacing: 0) {
                    if diOggi.isEmpty {
                        Text("Niente in programma: oggi si riposa.")
                            .font(.subheadline)
                            .foregroundStyle(Color.secondarioLife)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                    }
                    ForEach(Array(diOggi.enumerated()), id: \.offset) { i, s in
                        if i > 0 { Divider().padding(.leading, 62) }
                        RigaSeduta(seduta: s, oggi: oggi)
                    }
                }
                .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }

            if let prossima, !diOggi.contains(where: { $0.id.t == prossima.id.t }) {
                Sezione("La prossima") {
                    RigaSeduta(seduta: prossima, oggi: oggi)
                        .background(Color.cartaLife, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            }

            Button {
                tocco()
                Instradatore.s.allenati()
            } label: {
                Label("Apri in Perf", systemImage: "arrow.up.forward.app")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(rosso, in: Capsule())
            }
            .buttonStyle(.plain)

            Text("Come stai, i carichi, la palestra, la mobilità e il piano sono in Perf. Se Perf non c'è, le pagine complete restano in Impostazioni → Allenamento in Life.")
                .font(.footnote)
                .foregroundStyle(Color.secondarioLife)
                .padding(.horizontal, 4)
        }
        .navigationTitle("Allenamento")
        .toolbar { BottoneImpostazioni() }
    }
}

/// Una seduta: icona, titolo, quando, quanto e la spunta se è fatta. Toccandola si apre Perf.
private struct RigaSeduta: View {
    let seduta: J
    let oggi: String

    private var fatta: Bool {
        ["verde", "giallo", "arancione"].contains(seduta.conformita.stato.t) || seduta.stato.t == "fatto" || seduta.stato.t == "minima"
    }

    private var icona: String {
        let s = seduta
        if s.tipo.t == "palestra" { return "dumbbell.fill" }
        if s.tipo.t == "test" { return "stopwatch.fill" }
        return "figure.run"
    }

    private var quando: String {
        let g = seduta.data.t
        let giorno = g == oggi ? "Oggi" : g == Tempo.piuGiorni(oggi, 1) ? "Domani" : Tempo.etichetta(g).maiuscola
        return [giorno, seduta.ora.str.map { "alle \($0)" }].compactMap { $0 }.joined(separator: " ")
    }

    private var quanto: String {
        let s = seduta
        return [
            s.km.d > 0 ? String(format: "%.1f km", s.km.d).replacingOccurrences(of: ".", with: ",") : nil,
            s.minuti.d > 0 ? "\(Int(s.minuti.d))'" : nil,
            s.esercizi.list.isEmpty ? nil : "\(s.esercizi.list.count) esercizi",
        ].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        Button {
            tocco()
            Instradatore.s.allenati(seduta: seduta.id.str)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icona)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color(hex: "#FF453A"), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(seduta.titolo.str ?? "Allenamento")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Text([quando, quanto].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(Color.secondarioLife)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if fatta {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.successoLife).font(.title3)
                } else {
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.terziarioLife)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Come sto (da Perf)

/// Il riepilogo che Perf scrive in `riepiloghi` (modulo «perf»): qui si legge e basta, senza ricalcolare.
@MainActor
final class StatoPerf: ObservableObject {
    static let s = StatoPerf()
    @Published private(set) var oggi: J = .null
    private var ultimaLettura: Date?

    /// Al massimo una lettura ogni due minuti, se non serve davvero.
    func aggiorna(forza: Bool = false) async {
        if !forza, let u = ultimaLettura, Date().timeIntervalSince(u) < 120 { return }
        guard Rete.s.connesso else { return }
        ultimaLettura = Date()
        var query = "select=dati&modulo=eq.perf"
        if let uid = Rete.s.sessione?.userId { query += "&user_id=eq.\(uid)" }
        guard let riga = try? await Rete.s.righe("riepiloghi", query, da: 0, a: 0).first else { return }
        oggi = riga.dati.oggi
    }
}

/// Una riga piccola: recupero, sonno e obiettivo di sforzo di oggi. Toccandola si apre Perf.
struct RigaComeSto: View {
    @ObservedObject private var stato = StatoPerf.s

    private func valore(_ j: J) -> String { j.num.map { String(Int($0.rounded())) } ?? "-" }

    private func sforzo(_ o: J) -> String {
        if o.da.num == nil && o.a.num == nil { return "-" }
        return "\(valore(o.da))–\(valore(o.a))"
    }

    var body: some View {
        let o = stato.oggi
        Group {
            if !o.isNull, o.data.t == Tempo.oggi() {
                Button {
                    tocco()
                    Instradatore.s.allenati(.oggi)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "heart.text.square.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color(hex: "#FF8B3D"))
                        Text("Come sto")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.primary)
                        Spacer(minLength: 6)
                        dato("Recupero", valore(o.recupero))
                        dato("Sonno", valore(o.sonno))
                        dato("Sforzo", sforzo(o.obiettivo_sforzo))
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.terziarioLife)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.cartaLife, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Come sto: recupero \(valore(o.recupero)), sonno \(valore(o.sonno)), sforzo \(sforzo(o.obiettivo_sforzo))\(o.giudizio.str.map { ", \($0)" } ?? "")")
            }
        }
    }

    private func dato(_ nome: String, _ v: String) -> some View {
        VStack(spacing: 0) {
            Text(v).font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(Color.primary)
            Text(nome).font(.system(size: 9, weight: .medium)).foregroundStyle(Color.secondarioLife)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

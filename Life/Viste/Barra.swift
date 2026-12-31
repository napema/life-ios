import SwiftUI

// La barra di Life: una sola, sempre in fondo. Sulla Home porta ai moduli; dentro un modulo diventa
// casa, le sue pagine e il «+». Il vetro è di sistema e passa da una forma all'altra.

/// Una pagina di un modulo, come sta nella barra.
struct PaginaModulo: Identifiable, Equatable {
    let id: String
    let titolo: String
    let icona: String
}

extension Modulo {
    /// Le pagine del modulo. La prima è quella da cui si parte ogni volta che lo si apre.
    var pagine: [PaginaModulo] {
        let altro = PaginaModulo(id: "altro", titolo: "Altro", icona: "ellipsis")
        switch id {
        case "calendario":
            return [
                PaginaModulo(id: "day", titolo: "Giorno", icona: "calendar.day.timeline.left"),
                PaginaModulo(id: "three", titolo: "3 giorni", icona: "rectangle.split.3x1"),
                PaginaModulo(id: "week", titolo: "Settimana", icona: "calendar.badge.clock"),
                PaginaModulo(id: "month", titolo: "Mese", icona: "calendar"),
            ]
        case "finanze":
            return [
                PaginaModulo(id: "home", titolo: "Riepilogo", icona: "eurosign.circle"),
                PaginaModulo(id: "movimenti", titolo: "Movimenti", icona: "list.bullet"),
                PaginaModulo(id: "analisi", titolo: "Analisi", icona: "chart.bar.fill"),
                altro,
            ]
        case "abitudini":
            return [
                PaginaModulo(id: "oggi", titolo: "Oggi", icona: "checkmark.circle"),
                PaginaModulo(id: "progressi", titolo: "Progressi", icona: "chart.line.uptrend.xyaxis"),
                altro,
            ]
        case "rank":
            return [
                PaginaModulo(id: "quadro", titolo: "Quadro", icona: "graduationcap"),
                PaginaModulo(id: "voti", titolo: "Voti", icona: "list.number"),
                PaginaModulo(id: "andamento", titolo: "Andamento", icona: "chart.line.uptrend.xyaxis"),
                altro,
            ]
        case "sezione":
            return [
                PaginaModulo(id: "quadro", titolo: "Quadro", icona: "person.3"),
                PaginaModulo(id: "giornata", titolo: "Giornata", icona: "clock"),
                PaginaModulo(id: "messaggio", titolo: "Messaggio", icona: "paperplane"),
                PaginaModulo(id: "appunti", titolo: "Appunti", icona: "note.text"),
                altro,
            ]
        default:
            return []
        }
    }
}

/// Il foglio che apre il «+» di un modulo.
enum FoglioPiu: Identifiable {
    case evento(NuovoEventoBersaglio)
    case abitudine
    case prova(soloVoto: Bool)

    var id: String {
        switch self {
        case .evento(let b): return b.id.uuidString
        case .abitudine: return "abitudine"
        case .prova: return "prova"
        }
    }
}

/// Quanto spazio lasciare in fondo alle pagine: la barra ci galleggia sopra.
let altezzaBarraLife: CGFloat = 60

extension View {
    /// In fondo a una pagina che scorre: l'ultima riga si ferma sopra la barra.
    func spazioBarra() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: altezzaBarraLife + 4) }
    }
}

struct BarraLife: View {
    @ObservedObject private var instradatore = Instradatore.s
    @ObservedObject private var scena = Scena.s
    @ObservedObject private var preferenze = Preferenze.s
    @Namespace private var vetro
    @Namespace private var scelta
    @State private var tastiera = false

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 9) {
                if let modulo = scena.modulo?.modulo {
                    casa
                    if modulo.pagine.isEmpty {
                        Spacer(minLength: 0)
                    } else {
                        pagine(modulo)
                    }
                    piu(modulo)
                } else {
                    moduli
                }
            }
            .frame(height: altezzaBarraLife)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, -6)
        .opacity(tastiera ? 0 : 1)
        .allowsHitTesting(!tastiera)
        .animation(.easeOut(duration: 0.18), value: tastiera)
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: scena.modulo)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in tastiera = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in tastiera = false }
    }

    // MARK: Sulla Home

    /// Il vetro resta, ma fumé: colori schiariti dove servono e nomi bianchi pieni.
    private var moduli: some View {
        HStack(spacing: 0) {
            ForEach(Modulo.app) { m in
                Button {
                    tocco()
                    instradatore.apri(m)
                } label: {
                    voce(m.nome, m.icona, Color(hex: m.colore).leggibileSulNero, .white, grande: true)
                }
                .buttonStyle(StilePremuto())
            }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassEffect(.regular.tint(.black.opacity(0.36)).interactive(), in: .capsule)
        .glassEffectID("centro", in: vetro)
        .environment(\.colorScheme, .dark)
    }

    // MARK: Dentro un modulo

    /// Un tocco torna alla Home; tenendo premuto si salta a un altro modulo.
    private var casa: some View {
        Menu {
            ForEach(Modulo.app.filter { $0 != scena.modulo?.modulo }) { m in
                Button { instradatore.apri(m) } label: { Label(m.nome, systemImage: m.icona) }
            }
        } label: {
            Image(systemName: "house.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Color.primary)
                .frame(width: altezzaBarraLife, height: altezzaBarraLife)
                .contentShape(Circle())
        } primaryAction: {
            tocco()
            instradatore.chiudi()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Home")
        .glassEffect(.regular.interactive(), in: .circle)
        .glassEffectID("casa", in: vetro)
    }

    private func pagine(_ m: Modulo) -> some View {
        let attiva = m.id == "calendario" ? preferenze.modoCalendario : instradatore.pagina
        let colore = Color(hex: m.colore)
        return HStack(spacing: 0) {
            ForEach(m.pagine) { p in
                let sua = p.id == attiva
                Button {
                    toccoSelezione()
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) { instradatore.vai(p.id) }
                } label: {
                    voce(p.titolo, p.icona, sua ? colore : Color.primary.opacity(0.8), sua ? colore : Color.primary.opacity(0.7))
                        .background {
                            if sua {
                                Capsule()
                                    .fill(Color.primary.opacity(0.1))
                                    .padding(.vertical, 5)
                                    .matchedGeometryEffect(id: "attiva", in: scelta)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(sua ? .isSelected : [])
            }
        }
        .padding(.horizontal, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassEffect(.regular.interactive(), in: .capsule)
        .glassEffectID("centro", in: vetro)
    }

    private func voce(_ titolo: String, _ icona: String, _ coloreIcona: Color, _ coloreTesto: Color, grande: Bool = false) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icona)
                .font(.system(size: grande ? 21 : 18, weight: .semibold))
                .foregroundStyle(coloreIcona)
                .frame(height: grande ? 24 : 22)
            Text(titolo)
                .font(.system(size: grande ? 10.5 : 10, weight: grande ? .semibold : .medium))
                .foregroundStyle(coloreTesto)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func piu(_ m: Modulo) -> some View {
        switch m.id {
        case "todo":
            // Il «+» di Things: pieno e blu, è il gesto che si fa di più
            Button {
                tocco()
                instradatore.contestoNuovo = instradatore.contestoTask
                instradatore.nuovoTask = true
            } label: { segnoPiu(.white) }
                .buttonStyle(.plain)
                .accessibilityLabel("Nuovo task")
                .glassEffect(.regular.tint(Color.accentoLife).interactive(), in: .circle)
                .glassEffectID("piu", in: vetro)
        case "finanze":
            Menu {
                Button { Fogli.s.apri(.lista) } label: { Label("Lista d'attesa", systemImage: "clock") }
                Button { Fogli.s.apri(.movimento(nil, "giro", nil)) } label: { Label("Giroconto, rimborso, reso", systemImage: "arrow.left.arrow.right") }
                Button { Fogli.s.apri(.previsto) } label: { Label("Pagamento previsto", systemImage: "calendar") }
                Button { Fogli.s.apri(.movimento(nil, "in", nil)) } label: { Label("Entrata", systemImage: "plus") }
                Button { Fogli.s.apri(.movimento(nil, "out", nil)) } label: { Label("Uscita", systemImage: "minus") }
            } label: { segnoPiu(Color(hex: m.colore)) }
                .menuOrder(.fixed)
                .buttonStyle(.plain)
                .accessibilityLabel("Aggiungi")
                .glassEffect(.regular.interactive(), in: .circle)
                .glassEffectID("piu", in: vetro)
        case "calendario":
            tondo(m, "Nuovo evento") { instradatore.piu = .evento(eventoNuovo) }
        case "abitudini":
            tondo(m, "Nuova abitudine") { instradatore.piu = .abitudine }
        case "rank":
            tondo(m, instradatore.pagina == "voti" ? "Registra voto" : "Nuova prova") { instradatore.piu = .prova(soloVoto: instradatore.pagina == "voti") }
        default:
            EmptyView()
        }
    }

    private func tondo(_ m: Modulo, _ nome: String, _ fai: @escaping () -> Void) -> some View {
        Button {
            tocco()
            fai()
        } label: { segnoPiu(Color(hex: m.colore)) }
            .buttonStyle(.plain)
            .accessibilityLabel(nome)
            .glassEffect(.regular.interactive(), in: .circle)
            .glassEffectID("piu", in: vetro)
    }

    private func segnoPiu(_ colore: Color) -> some View {
        Image(systemName: "plus")
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(colore)
            .frame(width: altezzaBarraLife, height: altezzaBarraLife)
            .contentShape(Circle())
    }

    /// Il giorno che stai guardando; se è oggi, dalla prossima ora piena.
    private var eventoNuovo: NuovoEventoBersaglio {
        let oggi = Tempo.oggi()
        let g = StatoCalendario.s.ancora ?? oggi
        let h = g == oggi ? min(22, minutiCalendario(Tempo.oraRoma(Date())) / 60 + 1) : 9
        return NuovoEventoBersaglio(giorno: g, inizio: String(format: "%02d:00", h), fine: String(format: "%02d:00", h + 1))
    }
}

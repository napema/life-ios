import AVFoundation
import SwiftUI

// PlayerCorsa.swift — Player vocale guidato per Tapis Precor (velocità enorme in km/h) e Outdoor (passo/km).
// Tiene lo schermo acceso, guida a voce in italiano (AVSpeechSynthesizer), vibra ai cambi di blocco,
// e a fine corsa propone subito i 10 minuti di Mobilità guidata nello stesso flusso.

final class VoceCoach {
    static let s = VoceCoach()
    private let synth = AVSpeechSynthesizer()

    func di(_ testo: String) {
        guard !testo.isEmpty else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers, .mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {}
        synth.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: testo)
        u.voice = AVSpeechSynthesisVoice(language: "it-IT")
        u.rate = 0.50
        synth.speak(u)
    }

    func ferma() {
        synth.stopSpeaking(at: .immediate)
    }
}

struct PlayerCorsa: View {
    let seduta: J
    let minima: Bool
    var onApriMobilita: ((String) -> Void)? = nil

    @Environment(\.dismiss) private var chiudi
    @State private var modoTapis: Bool
    @State private var passi: [J] = []
    @State private var indice = 0
    @State private var secondiRimasti = 0
    @State private var secondiTotaliTrascorsi = 0
    @State private var inCorso = false
    @State private var finito = false
    @State private var voceAttiva = true
    @State private var timer: Timer?

    init(seduta: J, minima: Bool = false, onApriMobilita: ((String) -> Void)? = nil) {
        self.seduta = seduta
        self.minima = minima
        self.onApriMobilita = onApriMobilita
        _modoTapis = State(initialValue: seduta.tapis.vero)
    }

    private var passoCorrente: J? {
        passi.indices.contains(indice) ? passi[indice] : nil
    }

    private var prossimoPasso: J? {
        passi.indices.contains(indice + 1) ? passi[indice + 1] : nil
    }

    private func durataPasso(_ p: J) -> Int {
        if p.tipo.t == "tempo", let s = p.secondi.int, s > 0 { return s }
        if p.tipo.t == "distanza", let m = p.metri.num, m > 0 {
            let ps = p.passoSec.num ?? 300
            return max(15, Int((m / 1000.0 * ps).rounded()))
        }
        return 600
    }

    private func coloreIntensita(_ i: String) -> Color {
        switch i {
        case "warmup": return Color(hex: "#30B0C7")
        case "interval": return Color(hex: "#FF453A")
        case "recovery": return Color(hex: "#30D158")
        case "cooldown": return Color(hex: "#0A84FF")
        default: return Color(hex: "#FF9500")
        }
    }

    private func fmtTempo(_ s: Int) -> String {
        let sec = max(0, s)
        let h = sec / 3600
        let m = (sec % 3600) / 60
        let r = sec % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, r) : String(format: "%02d:%02d", m, r)
    }

    private func fmtKmh(_ v: Double?) -> String {
        guard let v, v > 0 else { return "—" }
        return String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
    }

    private func fmtPasso(_ sec: Double?) -> String {
        guard let sec, sec > 0 else { return "—" }
        let t = Int(sec.rounded())
        return String(format: "%d:%02d/km", t / 60, t % 60)
    }

    var body: some View {
        let accento = passoCorrente.map { coloreIntensita($0.intensita.t) } ?? Color(hex: "#FF453A")
        ZStack {
            Color.black.ignoresSafeArea()
            RadialGradient(colors: [accento.opacity(0.28), .clear], center: .top, startRadius: 20, endRadius: 420)
                .ignoresSafeArea()

            if finito {
                schermataFine
            } else {
                VStack(spacing: 18) {
                    // Barra superiore
                    HStack {
                        Button {
                            fermaTutto()
                            chiudi()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.body.weight(.semibold))
                                .frame(width: 38, height: 38)
                                .glassEffect(.regular.interactive(), in: .circle)
                        }
                        .foregroundStyle(.white)

                        Spacer()

                        Picker("Modo", selection: $modoTapis) {
                            Text("Tapis km/h").tag(true)
                            Text("Outdoor").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 190)

                        Spacer()

                        Button {
                            voceAttiva.toggle()
                            if !voceAttiva { VoceCoach.s.ferma() }
                        } label: {
                            Image(systemName: voceAttiva ? "speaker.wave.2.fill" : "speaker.slash.fill")
                                .font(.body.weight(.semibold))
                                .frame(width: 38, height: 38)
                                .glassEffect(.regular.interactive(), in: .circle)
                        }
                        .foregroundStyle(voceAttiva ? .white : .gray)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                    // Titolo + avanzamento blocchi
                    VStack(spacing: 4) {
                        Text(minima ? (seduta.versioneMinima.titolo.str ?? "Versione minima") : seduta.titolo.t)
                            .font(.headline)
                            .foregroundStyle(.white)
                        Text("Blocco \(min(indice + 1, max(1, passi.count))) di \(max(1, passi.count)) · Totale \(fmtTempo(secondiTotaliTrascorsi))")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                            .monospacedDigit()
                    }

                    // Barra segmenti blocchi
                    HStack(spacing: 4) {
                        ForEach(passi.indices, id: \.self) { i in
                            Capsule()
                                .fill(i < indice ? Color.successoLife : i == indice ? accento : Color.white.opacity(0.18))
                                .frame(height: 5)
                        }
                    }
                    .padding(.horizontal, 20)

                    Spacer()

                    if let p = passoCorrente {
                        let kmh = p.kmh.num
                        let passo = p.passoSec.num
                        VStack(spacing: 14) {
                            Text(p.nome.t.uppercased())
                                .font(.subheadline.weight(.bold))
                                .tracking(1.2)
                                .foregroundStyle(accento)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 5)
                                .background(accento.opacity(0.18), in: Capsule())

                            // Dato principale GIGANTE: velocità Precor km/h (Tapis) o passo (Outdoor)
                            if modoTapis {
                                VStack(spacing: 2) {
                                    Text(fmtKmh(kmh))
                                        .font(.system(size: 86, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(.white)
                                    Text("km/h · tapis Precor")
                                        .font(.headline)
                                        .foregroundStyle(.white.opacity(0.7))
                                    Text("\(fmtPasso(passo))\(p.zonaFC.vero ? " · \(p.zonaFC.t)" : "")")
                                        .font(.subheadline)
                                        .foregroundStyle(.white.opacity(0.55))
                                }
                            } else {
                                VStack(spacing: 2) {
                                    Text(fmtPasso(passo))
                                        .font(.system(size: 64, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(.white)
                                    if p.zonaFC.vero {
                                        Text("Zona target \(p.zonaFC.t)")
                                            .font(.headline)
                                            .foregroundStyle(accento)
                                    }
                                }
                            }

                            // Timer del blocco
                            Text(fmtTempo(secondiRimasti))
                                .font(.system(size: 52, weight: .semibold, design: .monospaced))
                                .foregroundStyle(secondiRimasti <= 5 && inCorso ? Color(hex: "#FFD60A") : .white)
                                .padding(.top, 6)

                            if p.tipo.t == "distanza", let m = p.metri.int {
                                Text(m >= 1000 ? "\(String(format: "%.1f", Double(m) / 1000).replacingOccurrences(of: ".", with: ",")) km" : "\(m) m")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                        }
                    }

                    Spacer()

                    // Prossimo blocco
                    if let next = prossimoPasso {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("PROSSIMO").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.5))
                                Text(next.nome.t).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            }
                            Spacer()
                            Text(modoTapis ? "\(fmtKmh(next.kmh.num)) km/h" : fmtPasso(next.passoSec.num))
                                .font(.headline).monospacedDigit().foregroundStyle(.white.opacity(0.9))
                        }
                        .padding(14)
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .padding(.horizontal, 16)
                    }

                    // Controlli Liquid Glass
                    HStack(spacing: 22) {
                        Button { vaiBlocco(indice - 1) } label: {
                            Image(systemName: "backward.fill")
                                .font(.title2)
                                .frame(width: 58, height: 58)
                                .glassEffect(.regular.interactive(), in: .circle)
                        }
                        .foregroundStyle(.white)
                        .disabled(indice == 0)
                        .opacity(indice == 0 ? 0.35 : 1)

                        Button { togglePlay() } label: {
                            Image(systemName: inCorso ? "pause.fill" : "play.fill")
                                .font(.title)
                                .frame(width: 78, height: 78)
                                .foregroundStyle(.black)
                                .background(accento, in: Circle())
                        }

                        Button { vaiBlocco(indice + 1) } label: {
                            Image(systemName: "forward.fill")
                                .font(.title2)
                                .frame(width: 58, height: 58)
                                .glassEffect(.regular.interactive(), in: .circle)
                        }
                        .foregroundStyle(.white)
                    }
                    .padding(.bottom, 22)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            preparaPassi()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            fermaTutto()
        }
    }

    private var schermataFine: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(Color.successoLife)
            Text("Corsa completata!")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(.white)
            Text("\(seduta.titolo.t) · \(fmtTempo(secondiTotaliTrascorsi))")
                .font(.headline)
                .foregroundStyle(.white.opacity(0.75))

            VStack(spacing: 12) {
                PulsantePieno(testo: "Avvia 10 min Mobilità post-corsa", colore: Color(hex: "#30B0C7"), icona: "figure.flexibility") {
                    salvaCompletamento()
                    let tipoMob = seduta.mobilita.tipo.str ?? "post-corsa"
                    chiudi()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        onApriMobilita?(tipoMob)
                    }
                }
                PulsantePieno(testo: "Salva e chiudi", colore: Color.successoLife, icona: "checkmark") {
                    salvaCompletamento()
                    chiudi()
                }
            }
            .padding(.horizontal, 24)
            Spacer()
        }
    }

    private func preparaPassi() {
        if minima {
            let minMin = seduta.versioneMinima.minuti.int ?? 20
            passi = [["nome": "Versione minima Z2", "tipo": "tempo", "secondi": .n(minMin * 60), "intensita": "active", "passoSec": .n(360), "kmh": .num(10.0), "zonaFC": "Z2"]]
        } else {
            let espansi = seduta.passiEspansi.list
            if !espansi.isEmpty {
                passi = espansi
            } else {
                let minDur = seduta.minuti.int ?? 35
                passi = [["nome": seduta.titolo, "tipo": "tempo", "secondi": .n(minDur * 60), "intensita": "active", "passoSec": .n(360), "kmh": .num(10.0), "zonaFC": "Z2"]]
            }
        }
        indice = 0
        if let p = passi.first { secondiRimasti = durataPasso(p) }
    }

    private func togglePlay() {
        tocco()
        if inCorso {
            timer?.invalidate()
            inCorso = false
            aggiornaLive()
        } else {
            inCorso = true
            annunciaCorrente()
            aggiornaLive()
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                secondiTotaliTrascorsi += 1
                if secondiRimasti > 1 {
                    secondiRimasti -= 1
                    if voceAttiva && (secondiRimasti == 3 || secondiRimasti == 2 || secondiRimasti == 1) {
                        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                    }
                } else {
                    vaiBlocco(indice + 1)
                }
            }
        }
    }

    private func vaiBlocco(_ nuovo: Int) {
        tocco()
        if nuovo < 0 { return }
        if nuovo >= passi.count {
            fermaTutto()
            finito = true
            if voceAttiva { VoceCoach.s.di("Allenamento completato. Ottimo lavoro! Adesso dieci minuti di mobilità.") }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            return
        }
        indice = nuovo
        secondiRimasti = durataPasso(passi[indice])
        if inCorso { annunciaCorrente() }
        aggiornaLive()
    }

    /// La Live Activity: il blocco di adesso, il ritmo e quanto manca alla fine del blocco.
    private func aggiornaLive() {
        guard let p = passoCorrente else { return }
        var dettaglio = "Blocco \(indice + 1) di \(passi.count)"
        if modoTapis, let kmh = p.kmh.num { dettaglio += " · \(fmtKmh(kmh)) km/h" } else if let ps = p.passoSec.num { dettaglio += " · \(fmtPasso(ps))" }
        let stato = AttivitaAllenamento.ContentState(
            titolo: p.nome.t,
            dettaglio: dettaglio,
            inizio: Date().addingTimeInterval(-Double(secondiTotaliTrascorsi)),
            fermoSu: inCorso ? nil : Double(secondiTotaliTrascorsi),
            recuperoFine: inCorso ? Date().addingTimeInterval(Double(secondiRimasti)) : nil,
            fatte: indice,
            totali: passi.count
        )
        LiveAttivita.s.avvia(nome: seduta.titolo.t, tipo: "corsa", stato: stato)
    }

    private func annunciaCorrente() {
        guard voceAttiva, let p = passoCorrente else { return }
        var frase = p.nome.t
        if modoTapis, let kmh = p.kmh.num {
            frase += ", imposta il tapis a \(fmtKmh(kmh)) chilometri orari"
        } else if let ps = p.passoSec.num {
            frase += ", passo \(fmtPasso(ps).replacingOccurrences(of: "/km", with: " al chilometro"))"
        }
        VoceCoach.s.di(frase)
    }

    private func salvaCompletamento() {
        if !seduta.id.t.isEmpty {
            tra("coach.segnaSeduta", seduta.id, .str(minima ? "minima" : "fatto"))
        }
        // Salva anche la corsa nello storico se durata >= 3 min
        if secondiTotaliTrascorsi >= 180 {
            let kmStimati = seduta.km.d > 0 ? (minima ? seduta.km.d * 0.55 : seduta.km.d) : Double(secondiTotaliTrascorsi) / 360.0
            tra("dati.salvaCorse", [[
                "data": .str(Tempo.oggi()),
                "km": .num((kmStimati * 100).rounded() / 100),
                "secondi": .n(secondiTotaliTrascorsi),
                "titolo": .str(minima ? "\(seduta.titolo.t) (minima)" : seduta.titolo.t),
                "manuale": true,
            ]])
        }
        avviso("Corsa salvata.")
    }

    private func fermaTutto() {
        timer?.invalidate()
        timer = nil
        inCorso = false
        VoceCoach.s.ferma()
        LiveAttivita.s.termina()
    }
}

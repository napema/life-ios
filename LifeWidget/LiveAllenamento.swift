import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// L'allenamento in corso sulla schermata di blocco e nella Dynamic Island. Pochi elementi, grandi e
/// leggibili, nello spazio che iOS concede (come Timer e Fitness):
/// - in serie: esercizio, «60 kg × 8», «Serie 2/4», un solo pulsante ✓;
/// - in recupero: l'anello col tempo che scende, cosa viene dopo, +15 e salta.
struct LiveAllenamento: Widget {
    static let accento = Color(red: 1.0, green: 0.27, blue: 0.23)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AttivitaAllenamento.self) { c in
            BloccoSchermo(c: c)
                .activityBackgroundTint(.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label { Text(c.state.titolo).lineLimit(1) } icon: { Image(systemName: icona(c)) }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Self.accento)
                        .frame(maxWidth: 170, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Tempo(stato: c.state).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Riga(stato: c.state, compatta: true).padding(.top, 2)
                }
            } compactLeading: {
                Image(systemName: icona(c)).foregroundStyle(Self.accento)
            } compactTrailing: {
                if let fine = c.state.recuperoFine, fine > .now {
                    Text(timerInterval: Date.now...fine, countsDown: true).monospacedDigit().frame(width: 40).foregroundStyle(Self.accento)
                } else {
                    Text("\(c.state.fatte)/\(c.state.totali)").monospacedDigit().foregroundStyle(.white)
                }
            } minimal: {
                Image(systemName: icona(c)).foregroundStyle(Self.accento)
            }
            .keylineTint(Self.accento)
        }
    }

    private func icona(_ c: ActivityViewContext<AttivitaAllenamento>) -> String {
        c.attributes.tipo == "palestra" ? "dumbbell.fill" : "figure.run"
    }
}

private struct Tempo: View {
    let stato: AttivitaAllenamento.ContentState
    var body: some View {
        if let fermo = stato.fermoSu {
            Label(Duration.seconds(fermo).formatted(.time(pattern: fermo >= 3600 ? .hourMinuteSecond : .minuteSecond)), systemImage: "pause.fill")
        } else {
            Text(stato.inizio, style: .timer).multilineTextAlignment(.trailing)
        }
    }
}

/// La schermata di blocco: due righe d'intestazione, la riga principale, la barra.
private struct BloccoSchermo: View {
    let c: ActivityViewContext<AttivitaAllenamento>
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: c.attributes.tipo == "palestra" ? "dumbbell.fill" : "figure.run")
                    .font(.caption.weight(.bold)).foregroundStyle(LiveAllenamento.accento)
                Text(c.state.titolo).font(.headline).foregroundStyle(.white).lineLimit(1)
                Spacer(minLength: 8)
                Tempo(stato: c.state).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: 80, alignment: .trailing)
            }
            Riga(stato: c.state, compatta: false)
            if c.state.totali > 0 {
                ProgressView(value: Double(min(c.state.fatte, c.state.totali)), total: Double(max(1, c.state.totali)))
                    .tint(LiveAllenamento.accento)
                    .scaleEffect(x: 1, y: 0.7, anchor: .center)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

/// La riga principale: la serie da fare (o il recupero) a sinistra, i pulsanti a destra.
private struct Riga: View {
    let stato: AttivitaAllenamento.ContentState
    let compatta: Bool

    var body: some View {
        if let fine = stato.recuperoFine, fine > .now {
            HStack(spacing: 12) {
                ProgressView(timerInterval: Date.now...fine, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.circular)
                .tint(LiveAllenamento.accento)
                .frame(width: compatta ? 26 : 30, height: compatta ? 26 : 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text(timerInterval: Date.now...fine, countsDown: true)
                        .font(.system(compatta ? .title3 : .title2, design: .rounded).weight(.bold)).monospacedDigit()
                        .foregroundStyle(.white)
                    Text("poi \(stato.obiettivo ?? stato.dettaglio)").font(.caption).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                }
                Spacer(minLength: 6)
                if stato.azioni {
                    Button(intent: PiuRecuperoIntent()) { Pillola(testo: "+15", pieno: false) }.buttonStyle(.plain)
                    Button(intent: SaltaRecuperoIntent()) { Pillola(testo: "Salta", pieno: true) }.buttonStyle(.plain)
                }
            }
        } else {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(stato.obiettivo ?? stato.dettaglio)
                        .font(.system(compatta ? .title3 : .title2, design: .rounded).weight(.bold)).monospacedDigit()
                        .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                    Text([stato.obiettivo != nil ? stato.dettaglio : nil, stato.prima].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                }
                Spacer(minLength: 6)
                if stato.azioni, stato.obiettivo != nil {
                    Button(intent: SerieFattaIntent()) {
                        Image(systemName: "checkmark")
                            .font(.system(size: compatta ? 17 : 19, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: compatta ? 40 : 46, height: compatta ? 40 : 46)
                            .background(LiveAllenamento.accento, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Serie fatta")
                }
            }
        }
    }
}

private struct Pillola: View {
    let testo: String
    let pieno: Bool
    var body: some View {
        Text(testo)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(pieno ? LiveAllenamento.accento : Color.white.opacity(0.18), in: Capsule())
    }
}

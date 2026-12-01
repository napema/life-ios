import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// L'allenamento in corso sulla schermata di blocco e nella Dynamic Island, come Hevy: l'esercizio,
/// la serie da fare con peso e ripetizioni, la volta scorsa, il recupero che scende e i pulsanti
/// (serie fatta, +15", salta) senza aprire l'app.
struct LiveAllenamento: Widget {
    static let accento = Color(red: 1.0, green: 0.27, blue: 0.23)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AttivitaAllenamento.self) { c in
            VistaBloccoAllenamento(c: c)
                .activityBackgroundTint(Color.black.opacity(0.6))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: c.attributes.tipo == "palestra" ? "dumbbell.fill" : "figure.run")
                        .font(.title3).foregroundStyle(Self.accento).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TempoAllenamento(stato: c.state).font(.callout.weight(.semibold)).monospacedDigit().padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(c.state.titolo).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        RigaSerie(stato: c.state)
                        if c.state.azioni { Pulsanti(stato: c.state) }
                    }
                }
            } compactLeading: {
                Image(systemName: c.attributes.tipo == "palestra" ? "dumbbell.fill" : "figure.run").foregroundStyle(Self.accento)
            } compactTrailing: {
                if let fine = c.state.recuperoFine, fine > .now {
                    Text(timerInterval: Date.now...fine, countsDown: true).monospacedDigit().frame(width: 42).foregroundStyle(Self.accento)
                } else {
                    Text("\(c.state.fatte)/\(c.state.totali)").monospacedDigit()
                }
            } minimal: {
                if let fine = c.state.recuperoFine, fine > .now {
                    ProgressView(timerInterval: Date.now...fine, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                        .progressViewStyle(.circular).tint(Self.accento)
                } else {
                    Image(systemName: c.attributes.tipo == "palestra" ? "dumbbell.fill" : "figure.run").foregroundStyle(Self.accento)
                }
            }
        }
    }
}

private struct TempoAllenamento: View {
    let stato: AttivitaAllenamento.ContentState
    var body: some View {
        if let fermo = stato.fermoSu {
            Text(Duration.seconds(fermo).formatted(.time(pattern: fermo >= 3600 ? .hourMinuteSecond : .minuteSecond)))
        } else {
            Text(stato.inizio, style: .timer)
        }
    }
}

/// La serie da fare (o il recupero che scende), con la volta scorsa.
private struct RigaSerie: View {
    let stato: AttivitaAllenamento.ContentState
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if let fine = stato.recuperoFine, fine > .now {
                ProgressView(timerInterval: Date.now...fine, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                    .progressViewStyle(.circular).tint(LiveAllenamento.accento).frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Recupero").font(.caption).foregroundStyle(.secondary)
                    Text(timerInterval: Date.now...fine, countsDown: true).font(.title2.weight(.bold)).monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text("Poi").font(.caption).foregroundStyle(.secondary)
                    Text(stato.obiettivo ?? stato.dettaglio).font(.subheadline.weight(.semibold)).lineLimit(1)
                }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(stato.dettaglio).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Text(stato.obiettivo ?? "").font(.title2.weight(.bold)).monospacedDigit().lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    if let prima = stato.prima { Text(prima).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    if let dopo = stato.prossimo { Text("Dopo: \(dopo)").font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
            }
        }
    }
}

private struct Pulsanti: View {
    let stato: AttivitaAllenamento.ContentState
    var body: some View {
        HStack(spacing: 8) {
            if stato.recuperoFine.map({ $0 > .now }) == true {
                Button(intent: PiuRecuperoIntent()) { Label("+15\"", systemImage: "plus").frame(maxWidth: .infinity) }
                    .tint(.gray)
                Button(intent: SaltaRecuperoIntent()) { Label("Salta", systemImage: "forward.fill").frame(maxWidth: .infinity) }
                    .tint(LiveAllenamento.accento)
            } else if stato.obiettivo != nil {
                Button(intent: SerieFattaIntent()) { Label("Serie fatta", systemImage: "checkmark").frame(maxWidth: .infinity) }
                    .tint(LiveAllenamento.accento)
            }
        }
        .buttonStyle(.borderedProminent)
        .font(.subheadline.weight(.semibold))
    }
}

private struct VistaBloccoAllenamento: View {
    let c: ActivityViewContext<AttivitaAllenamento>
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: c.attributes.tipo == "palestra" ? "dumbbell.fill" : "figure.run").foregroundStyle(LiveAllenamento.accento)
                Text(c.attributes.nome).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                Spacer()
                if c.state.fermoSu != nil { Image(systemName: "pause.fill").font(.caption).foregroundStyle(.white.opacity(0.7)) }
                TempoAllenamento(stato: c.state).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(.white)
            }
            Text(c.state.titolo).font(.title3.weight(.bold)).foregroundStyle(.white).lineLimit(1)
            RigaSerie(stato: c.state).foregroundStyle(.white)
            if c.state.totali > 0 {
                ProgressView(value: Double(c.state.fatte), total: Double(max(1, c.state.totali))).tint(LiveAllenamento.accento)
            }
            if c.state.azioni { Pulsanti(stato: c.state) }
        }
        .padding(16)
    }
}

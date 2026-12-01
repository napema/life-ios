import ActivityKit
import SwiftUI
import WidgetKit

/// L'allenamento in corso sulla schermata di blocco e nella Dynamic Island: esercizio, serie,
/// tempo e recupero che scende (come Hevy).
struct LiveAllenamento: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AttivitaAllenamento.self) { c in
            VistaBloccoAllenamento(c: c)
                .activityBackgroundTint(Color.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { c in
            let colore = Self.colore(c.attributes.tipo)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(c.attributes.tipo == "palestra" ? "Palestra" : "Corsa", systemImage: c.attributes.tipo == "palestra" ? "dumbbell.fill" : "figure.run")
                        .font(.caption.weight(.semibold)).foregroundStyle(colore)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Tempo(stato: c.state).font(.callout.weight(.semibold)).monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(c.state.titolo).font(.headline).lineLimit(1)
                        HStack {
                            Text(c.state.dettaglio).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                            if let fine = c.state.recuperoFine, fine > .now {
                                Label { Text(timerInterval: Date.now...fine, countsDown: true).monospacedDigit() } icon: { Image(systemName: "timer") }
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(colore)
                            }
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: c.attributes.tipo == "palestra" ? "dumbbell.fill" : "figure.run").foregroundStyle(colore)
            } compactTrailing: {
                if let fine = c.state.recuperoFine, fine > .now {
                    Text(timerInterval: Date.now...fine, countsDown: true).monospacedDigit().frame(width: 44).foregroundStyle(colore)
                } else {
                    Text("\(c.state.fatte)/\(c.state.totali)").monospacedDigit()
                }
            } minimal: {
                Image(systemName: c.attributes.tipo == "palestra" ? "dumbbell.fill" : "figure.run").foregroundStyle(colore)
            }
        }
    }

    static func colore(_ tipo: String) -> Color {
        tipo == "palestra" ? Color(red: 0.75, green: 0.35, blue: 0.95) : Color(red: 0.04, green: 0.52, blue: 1)
    }
}

private struct Tempo: View {
    let stato: AttivitaAllenamento.ContentState
    var body: some View {
        if let fermo = stato.fermoSu {
            Text(Duration.seconds(fermo).formatted(.time(pattern: fermo >= 3600 ? .hourMinuteSecond : .minuteSecond)))
        } else {
            Text(stato.inizio, style: .timer)
        }
    }
}

private struct VistaBloccoAllenamento: View {
    let c: ActivityViewContext<AttivitaAllenamento>
    var body: some View {
        let colore = LiveAllenamento.colore(c.attributes.tipo)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(c.attributes.nome, systemImage: c.attributes.tipo == "palestra" ? "dumbbell.fill" : "figure.run")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(colore).lineLimit(1)
                Spacer()
                Tempo(stato: c.state).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(.white)
                if c.state.fermoSu != nil { Image(systemName: "pause.fill").font(.caption).foregroundStyle(.white.opacity(0.7)) }
            }
            Text(c.state.titolo).font(.title3.weight(.bold)).foregroundStyle(.white).lineLimit(1)
            HStack {
                Text(c.state.dettaglio).font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                Spacer()
                if let fine = c.state.recuperoFine, fine > .now {
                    Label { Text(timerInterval: Date.now...fine, countsDown: true).monospacedDigit() } icon: { Image(systemName: "timer") }
                        .font(.headline).foregroundStyle(colore)
                }
            }
            if c.state.totali > 0 {
                ProgressView(value: Double(c.state.fatte), total: Double(max(1, c.state.totali))).tint(colore)
            }
        }
        .padding(16)
    }
}

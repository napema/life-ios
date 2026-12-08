import AppIntents
import SwiftUI
import WidgetKit

@main
struct LifeWidgets: WidgetBundle {
    var body: some Widget {
        WidgetOggi()
        LiveAllenamento()
        WidgetTodo()
        WidgetPromemoria()
        WidgetEventi()
        WidgetCalendario()
        WidgetFinanze()
        WidgetBloccoEvento()
        WidgetBloccoTodo()
        ControlloNuovoTask()
    }
}

struct Fornitore: TimelineProvider {
    func placeholder(in context: Context) -> VoceWidget { VoceWidget(date: Date(), dati: .esempio) }

    func getSnapshot(in context: Context, completion: @escaping (VoceWidget) -> Void) {
        completion(VoceWidget(date: Date(), dati: ClienteWidget.cache ?? .esempio))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<VoceWidget>) -> Void) {
        Task {
            let ora = Date()
            let recente = ClienteWidget.azioneRecente
            var dati: DatiWidget?
            if recente, let c = ClienteWidget.cache {
                // Subito dopo una spunta dal widget: risponde in <5ms con la cache locale (animazione istantanea)
                dati = c
            } else {
                dati = await ClienteWidget.scarica() ?? ClienteWidget.cache
            }

            var voci: [VoceWidget] = []
            let datiPuliti = dati.map { ClienteWidget.senzaCompletati($0) }
            if let d = dati, d.task.contains(where: { $0.completato == true }), let puliti = datiPuliti {
                // Frame 1 (subito): spunta piena + barrato stile Apple Promemoria
                voci.append(VoceWidget(date: ora, dati: d))
                // Frame 2 (+0.9s): il task esce dolcemente e il contatore scende
                voci.append(VoceWidget(date: ora.addingTimeInterval(0.9), dati: puliti))
            } else {
                voci.append(VoceWidget(date: ora, dati: datiPuliti))
            }

            // Quando un evento di oggi comincia o finisce, il widget cambia da solo
            let cal = Calendar.current
            for orario in Set((datiPuliti?.eventi ?? []).flatMap { [$0.inizio, $0.fine] }.compactMap { $0 }) {
                let p = orario.split(separator: ":").compactMap { Int($0) }
                guard p.count == 2, let d = cal.date(bySettingHour: p[0], minute: p[1], second: 0, of: ora), d > ora.addingTimeInterval(2) else { continue }
                voci.append(VoceWidget(date: d, dati: datiPuliti))
            }
            // Mezzanotte: cambia giorno subito senza restare fermo a ieri
            if let domani = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: ora)), domani > ora {
                voci.append(VoceWidget(date: domani, dati: datiPuliti))
            }
            voci.sort { $0.date < $1.date }
            let prossimoAgg = recente ? ora.addingTimeInterval(90) : ora.addingTimeInterval(15 * 60)
            completion(Timeline(entries: voci, policy: .after(prossimoAgg)))
        }
    }
}

private extension View {
    func sfondoWidget() -> some View {
        containerBackground(for: .widget) { Color(uiColor: .systemBackground) }
    }
}

private let famiglieHome: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]
private let famiglieBlocco: [WidgetFamily] = [.accessoryInline, .accessoryCircular, .accessoryRectangular]

struct WidgetOggi: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "life.oggi", provider: Fornitore()) { VistaOggiWidget(v: $0).sfondoWidget() }
            .configurationDisplayName("Oggi")
            .description("Eventi e task di oggi: spunta i task, tocca per aprire.")
            .supportedFamilies(famiglieHome)
    }
}

struct WidgetTodo: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "life.todo", provider: Fornitore()) { VistaTodoWidget(v: $0).sfondoWidget() }
            .configurationDisplayName("To do")
            .description("I task di oggi, da spuntare direttamente qui.")
            .supportedFamilies(famiglieHome)
    }
}

struct WidgetPromemoria: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "life.promemoria", provider: Fornitore()) { VistaPromemoriaWidget(v: $0).sfondoWidget() }
            .configurationDisplayName("Promemoria")
            .description("I task di oggi, nello stile di Promemoria.")
            .supportedFamilies(famiglieHome)
    }
}

struct WidgetEventi: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "life.eventi", provider: Fornitore()) { VistaEventiWidget(v: $0).sfondoWidget() }
            .configurationDisplayName("Prossimi eventi")
            .description("Cosa c'è in arrivo. Tocca un evento per aprirlo.")
            .supportedFamilies(famiglieHome)
    }
}

struct WidgetCalendario: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "life.calendario", provider: Fornitore()) { VistaCalendarioWidget(v: $0).sfondoWidget() }
            .configurationDisplayName("Calendario")
            .description("Il mese e i prossimi eventi.")
            .supportedFamilies(famiglieHome)
    }
}

struct WidgetFinanze: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "life.finanze", provider: Fornitore()) { _ in VistaFinanzeWidget().sfondoWidget() }
            .configurationDisplayName("Finanze")
            .description("Segna un'uscita o un'entrata.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct WidgetBloccoEvento: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "life.blocco.evento", provider: Fornitore()) { BloccoEventoWidget(v: $0).containerBackground(for: .widget) { Color.clear } }
            .configurationDisplayName("Prossimo evento")
            .description("Il prossimo evento di oggi. Tocca per aprirlo.")
            .supportedFamilies(famiglieBlocco)
    }
}

struct WidgetBloccoTodo: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "life.blocco.todo", provider: Fornitore()) { BloccoTodoWidget(v: $0).containerBackground(for: .widget) { Color.clear } }
            .configurationDisplayName("To do")
            .description("Quanti task hai oggi. Tocca per aprirli.")
            .supportedFamilies(famiglieBlocco)
    }
}

/// Il pulsante per la schermata di blocco e il Centro di Controllo.
struct ControlloNuovoTask: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "life.controllo.nuovotask") {
            ControlWidgetButton(action: ApriLifeIntent(LinkLife.nuovoTask)) {
                Label("Nuovo task", systemImage: "plus.circle")
            }
        }
        .displayName("Nuovo task")
    }
}

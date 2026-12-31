import Foundation

/// Dati finti per gli screenshot della compilazione (LIFE_DEMO): mai in uso sul telefono vero.
enum Dimostrazione {
    static func carica() {
        guard !Rete.s.connesso else { return }

        let oggi = Tempo.oggi()
        // L'evento su cui provano le dita: a ogni avvio torna al suo posto, vicino a dove si apre la griglia
        let oraProva = min(21, minutiCalendario(Tempo.oraRoma(Date())) / 60 + 1)
        Archivio.s.scrivi("events", [["id": "demo-e3", "calendar_id": "demo-cal", "title": "Riunione", "notes": nil, "location": nil, "start_at": .str(Tempo.iso(Tempo.istante(oggi, String(format: "%02d:00", oraProva)))), "end_at": .str(Tempo.iso(Tempo.istante(oggi, String(format: "%02d:30", oraProva + 1)))), "all_day": false, "rrule": nil, "deleted_at": nil]], sincronizza: false)
        guard Archivio.s.tutte("projects").isEmpty else { return }
        let inbox = "demo-inbox"
        let progetto = "demo-progetto"
        Archivio.s.scrivi("projects", [
            ["id": .str(inbox), "name": "In entrata", "color": "#0A84FF", "is_inbox": true, "sort_order": 0, "archived_at": nil, "deleted_at": nil, "completed_at": nil],
            ["id": .str(progetto), "name": "Casa", "color": "#34C759", "emoji": "🏠", "is_inbox": false, "sort_order": 1, "archived_at": nil, "deleted_at": nil, "completed_at": nil],
        ], sincronizza: false)
        Archivio.s.scrivi("calendars", ["id": "demo-cal", "name": "Personale", "color": "#5E5CE6", "is_default": true, "hidden": false, "sort_order": 0, "deleted_at": nil])
        let titoli = ["Chiamare il dentista", "Comprare il pane", "Preparare la borsa", "Rivedere gli appunti"]
        for (i, t) in titoli.enumerated() {
            let conOra = i == 0
            Archivio.s.scrivi("tasks", [
                ["id": .str("demo-t\(i)"), "project_id": .str(i == 2 ? progetto : inbox), "title": .str(t), "notes": nil, "due_at": .str(Tempo.iso(Tempo.istante(oggi, conOra ? "17:30" : nil))), "due_has_time": .bool(conOra), "evening": .bool(i == 3), "someday": false, "deadline": nil, "checklist": [], "tags": i == 1 ? ["spesa"] : [], "priority": i == 0 ? 2 : 4, "rrule": nil, "series_id": nil, "completed_at": nil, "sort_order": .n(i), "deleted_at": nil],
            ], sincronizza: false)
        }
        Archivio.s.scrivi("events", ["id": "demo-e1", "calendar_id": "demo-cal", "title": "Lezione", "notes": nil, "location": "Aula 3", "start_at": .str(Tempo.iso(Tempo.istante(oggi, "09:00"))), "end_at": .str(Tempo.iso(Tempo.istante(oggi, "10:30"))), "all_day": false, "rrule": nil, "deleted_at": nil])
        Archivio.s.scrivi("events", ["id": "demo-e2", "calendar_id": "demo-cal", "title": "Palestra", "notes": nil, "location": nil, "start_at": .str(Tempo.iso(Tempo.istante(oggi, "18:30"))), "end_at": .str(Tempo.iso(Tempo.istante(oggi, "19:30"))), "all_day": false, "rrule": nil, "deleted_at": nil])
    }

    /// Un ciclo di spese inventate, perché Finanze si veda piena.
    static func finanze() {
        let l = Logica.s
        guard !Rete.s.connesso, l.chiama("finanze.dati.movimentiVivi").list.isEmpty else { return }
        let oggi = Tempo.oggi()
        func movimento(_ id: String, _ giorni: Int, _ tipo: String, _ imp: Int, _ nota: String, _ cat: J, _ pocket: String = "principale", stip: Bool = false) {
            l.chiama("finanze.dati.salvaMovimento", ["id": .str(id), "data": .str(Tempo.piuGiorni(oggi, -giorni)), "tipo": .str(tipo), "imp": .n(imp), "nota": .str(nota), "stip": .bool(stip), "cat": cat, "sub": nil, "rif": nil, "ecc": false, "pocket": .str(pocket), "pocketTo": nil])
        }
        movimento("demo-m0", 12, "in", 150000, "Stipendio", nil, stip: true)
        movimento("demo-m1", 12, "in", 40000, "Saldo", nil, "fisse")
        let spese: [(Int, Int, String, String)] = [(0, 480, "Bar", "cibo"), (0, 1250, "Mercato", "spesa"), (1, 3420, "Supermercato", "spesa"), (2, 1800, "Pizza", "cibo"), (3, 2500, "Cinema", "svago"), (5, 4100, "Benzina", "auto"), (6, 2790, "Supermercato", "spesa"), (8, 1500, "Barbiere", "cura"), (10, 3650, "Casalinghi", "casa")]
        for (i, v) in spese.enumerated() { movimento("demo-s\(i)", v.0, "out", v.1, v.2, .str(v.3)) }
        for (i, r) in [(1, 999, "Abbonamento"), (3, 3500, "Telefono"), (6, 4500, "Palestra")].enumerated() {
            let g = Tempo.parti(Tempo.piuGiorni(oggi, r.0)).2
            l.chiama("finanze.dati.salvaRicorrente", ["id": .str("demo-r\(i)"), "nome": .str(r.2), "imp": .n(r.1), "cat": "fisse", "pocket": "fisse", "tipo": "fissa", "cadenza": "mensile", "giorno": .n(g), "attivo": true])
        }
    }
}

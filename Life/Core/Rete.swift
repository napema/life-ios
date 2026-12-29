import Foundation
import Security

/// La sessione di Supabase, nel portachiavi dell'iPhone.
struct Sessione: Codable {
    var access: String
    var refresh: String
    var scade: Double
    var userId: String
    var email: String?
}

struct ErroreRete: LocalizedError {
    let messaggio: String
    /// La risposta del server, se c'è stata.
    var codice = 0
    /// Il server ha risposto e ha detto di no: aspettare non serve.
    var accessoPerso: Bool { [400, 401, 403].contains(codice) }
    var errorDescription: String? { messaggio }
}

/// Accesso e REST di Supabase, senza dipendenze: le stesse chiamate che fa il sito.
final class Rete: ObservableObject {
    static let s = Rete()

    @Published private(set) var sessione: Sessione?
    /// Vero quando Supabase non accetta più questo accesso: senza dirlo, sync e Perf resterebbero fermi in silenzio.
    @Published private(set) var daRifare = false

    private let urlBase = Config.supabaseUrl
    private let sessioneURL: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()
    private let serratura = NSLock()
    private var sessioneInterna: Sessione?
    private var rinnovo: Task<String, Error>?

    init() {
        let letta = Self.leggiPortachiavi()
        sessioneInterna = letta
        sessione = letta
    }

    var connesso: Bool {
        serratura.lock()
        defer { serratura.unlock() }
        return sessioneInterna != nil
    }
    var tokenCorrente: String? {
        serratura.lock()
        defer { serratura.unlock() }
        return sessioneInterna?.access
    }
    var sessioneCorrente: Sessione? {
        serratura.lock()
        defer { serratura.unlock() }
        return sessioneInterna
    }

    // MARK: Accesso

    func inviaCodice(email: String) async throws {
        _ = try await auth("otp", corpo: ["email": .str(email), "create_user": false])
    }

    func verificaCodice(email: String, codice: String) async throws {
        let r = try await auth("verify", corpo: ["email": .str(email), "token": .str(codice), "type": "email"])
        try salva(r)
    }

    /// Il link dell'email incollato: contiene il token monouso.
    func verificaLink(_ testo: String) async throws {
        if let cancelletto = testo.firstIndex(of: "#") {
            let frammento = String(testo[testo.index(after: cancelletto)...])
            var v: [String: String] = [:]
            for p in frammento.split(separator: "&") {
                let kv = p.split(separator: "=", maxSplits: 1).map(String.init)
                if kv.count == 2 { v[kv[0]] = kv[1].removingPercentEncoding ?? kv[1] }
            }
            if let refresh = v["refresh_token"] {
                let r = try await auth("token?grant_type=refresh_token", corpo: ["refresh_token": .str(refresh)])
                try salva(r)
                return
            }
            if let e = v["error_description"] {
                throw ErroreRete(messaggio: "Link non valido o scaduto: \(e.replacingOccurrences(of: "+", with: " ")).")
            }
        }
        guard let c = URLComponents(string: testo),
              let token = c.queryItems?.first(where: { $0.name == "token" || $0.name == "token_hash" })?.value
        else { throw ErroreRete(messaggio: "Link non riconosciuto: copia il link dell'email.") }
        let tipo = c.queryItems?.first(where: { $0.name == "type" })?.value ?? "email"
        do {
            try salva(try await auth("verify", corpo: ["token_hash": .str(token), "type": "email"]))
        } catch {
            try salva(try await auth("verify", corpo: ["token_hash": .str(token), "type": .str(tipo)]))
        }
    }

    func accedi(email: String, password: String) async throws {
        do {
            let r = try await auth("token?grant_type=password", corpo: ["email": .str(email), "password": .str(password)])
            try salva(r)
        } catch {
            if error.localizedDescription.contains("Invalid login") {
                throw ErroreRete(messaggio: "Email o password sbagliate. La password si imposta da Impostazioni su un dispositivo dove sei già dentro.")
            }
            throw error
        }
    }

    func cambiaPassword(_ nuova: String) async throws {
        let (_, _) = try await chiedi("\(urlBase)/auth/v1/user", metodo: "PUT", corpo: (["password": .str(nuova)] as J).codificato, autenticato: true)
    }

    func esci() {
        ClienteWidget.collega(indirizzo: nil)
        serratura.lock()
        rinnovo?.cancel()
        rinnovo = nil
        sessioneInterna = nil
        serratura.unlock()
        Self.scriviPortachiavi(nil)
        aggiornaStato(sessione: nil, daRifare: false)
    }

    private func auth(_ percorso: String, corpo: J) async throws -> J {
        let (d, _) = try await chiedi(
            "\(urlBase)/auth/v1/\(percorso)",
            metodo: "POST",
            corpo: corpo.codificato,
            autenticato: false,
            riprova: percorso.hasPrefix("token?grant_type=refresh")
        )
        return J.parse(d)
    }

    @discardableResult
    private func salva(_ r: J) throws -> Sessione {
        guard let access = r.access_token.str, let refresh = r.refresh_token.str else {
            throw ErroreRete(messaggio: "Risposta di accesso non valida.")
        }
        let durata = r.expires_in.num ?? 3600
        let s = Sessione(access: access, refresh: refresh, scade: Date().timeIntervalSince1970 + durata, userId: r.user.id.t, email: r.user.email.str)
        serratura.lock()
        sessioneInterna = s
        serratura.unlock()
        Self.scriviPortachiavi(s)
        aggiornaStato(sessione: s, daRifare: false)
        return s
    }

    private func segnaDaRifare(_ valore: Bool) {
        if Thread.isMainThread { daRifare = valore }
        else { DispatchQueue.main.async { self.daRifare = valore } }
    }

    private func aggiornaStato(sessione s: Sessione?, daRifare d: Bool) {
        if Thread.isMainThread {
            sessione = s
            daRifare = d
        } else {
            DispatchQueue.main.async {
                self.sessione = s
                self.daRifare = d
            }
        }
    }

    /// Un token valido, rinnovandolo se serve (una sola richiesta alla volta tra tutti i thread).
    func token() async throws -> String {
        let attuale: Sessione
        let inCorso: Task<String, Error>
        serratura.lock()
        guard let s = sessioneInterna else {
            serratura.unlock()
            throw ErroreRete(messaggio: "Accesso non fatto", codice: 401)
        }
        if s.scade - Date().timeIntervalSince1970 > 60 {
            serratura.unlock()
            return s.access
        }
        if let r = rinnovo {
            inCorso = r
            serratura.unlock()
            return try await inCorso.value
        }
        attuale = s
        let t = Task<String, Error> {
            defer {
                self.serratura.lock()
                self.rinnovo = nil
                self.serratura.unlock()
            }
            do {
                let r = try await self.auth("token?grant_type=refresh_token", corpo: ["refresh_token": .str(attuale.refresh)])
                let nuova = try self.salva(r)
                return nuova.access
            } catch let e as ErroreRete where e.accessoPerso {
                self.segnaDaRifare(true)
                throw ErroreRete(messaggio: "L'accesso a Life è scaduto: rientra dalle Impostazioni.", codice: e.codice)
            }
        }
        rinnovo = t
        inCorso = t
        serratura.unlock()
        return try await inCorso.value
    }

    // MARK: REST

    func chiedi(_ url: String, metodo: String, corpo: Data? = nil, intestazioni: [String: String] = [:], autenticato: Bool = true, riprova: Bool = false) async throws -> (Data, HTTPURLResponse) {
        guard let u = URL(string: url) else { throw ErroreRete(messaggio: "Indirizzo non valido") }
        var q = URLRequest(url: u)
        q.httpMethod = metodo
        q.httpBody = corpo
        q.setValue(Config.supabaseKey, forHTTPHeaderField: "apikey")
        q.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if autenticato { q.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization") }
        for (k, v) in intestazioni { q.setValue(v, forHTTPHeaderField: k) }
        let (d, h) = try await manda(q, tentativi: riprova ? 3 : 1)
        if !(200..<300).contains(h.statusCode) {
            let e = J.parse(d)
            if autenticato && h.statusCode == 401 { segnaDaRifare(true) }
            throw ErroreRete(messaggio: e.msg.str ?? e.message.str ?? e.error_description.str ?? e.error.str ?? "Errore \(h.statusCode)", codice: h.statusCode)
        }
        return (d, h)
    }

    /// Passando dal Wi-Fi alla rete del telefono una richiesta cade spesso, e subito dopo riesce.
    private func manda(_ q: URLRequest, tentativi: Int) async throws -> (Data, HTTPURLResponse) {
        var n = 1
        while true {
            do {
                let (d, r) = try await sessioneURL.data(for: q)
                guard let h = r as? HTTPURLResponse else { throw ErroreRete(messaggio: "Risposta non valida") }
                if n >= tentativi || !Self.passeggero(h.statusCode) { return (d, h) }
            } catch let e as URLError where n < tentativi && Self.passeggero(e.code) {}
            try await Task.sleep(nanoseconds: UInt64(n) * 1_000_000_000)
            n += 1
        }
    }

    private static func passeggero(_ codice: Int) -> Bool { codice == 429 || (500...599).contains(codice) }
    private static func passeggero(_ codice: URLError.Code) -> Bool {
        [.timedOut, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .secureConnectionFailed].contains(codice)
    }

    /// Una pagina di righe: `tabella?filtri`, con l'intervallo.
    func righe(_ tabella: String, _ query: String, da: Int, a: Int) async throws -> [J] {
        let (d, _) = try await chiedi("\(urlBase)/rest/v1/\(tabella)?\(query)", metodo: "GET", intestazioni: ["Range": "\(da)-\(a)", "Range-Unit": "items"], riprova: true)
        return J.parse(d).list
    }

    func upsert(_ tabella: String, _ righe: [J], conflitto: String = "id") async throws {
        _ = try await chiedi("\(urlBase)/rest/v1/\(tabella)?on_conflict=\(conflitto)", metodo: "POST", corpo: J.arr(righe).codificato, intestazioni: ["Prefer": "resolution=merge-duplicates"], riprova: true)
    }

    func elimina(_ tabella: String, ids: [String]) async throws {
        let lista = ids.joined(separator: ",")
        _ = try await chiedi("\(urlBase)/rest/v1/\(tabella)?id=in.(\(lista))", metodo: "DELETE")
    }

    func funzione(_ nome: String) async throws {
        _ = try await chiedi("\(urlBase)/functions/v1/\(nome)", metodo: "POST", corpo: Data("{}".utf8))
    }

    // MARK: Portachiavi

    private static let servizio = "life.sessione"

    private static func leggiPortachiavi() -> Sessione? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: servizio, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var r: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return nil }
        return try? JSONDecoder().decode(Sessione.self, from: d)
    }

    private static func scriviPortachiavi(_ s: Sessione?) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: servizio]
        SecItemDelete(base as CFDictionary)
        guard let s, let d = try? JSONEncoder().encode(s) else { return }
        var nuovo = base
        nuovo[kSecValueData as String] = d
        nuovo[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(nuovo as CFDictionary, nil)
    }
}

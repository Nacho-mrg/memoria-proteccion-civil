import Foundation
import CryptoKit

// Quién puede entrar: cuentas de Firebase (las crea el administrador en la consola) y un PIN en cada equipo. En Windows, windows/cuenta.js: cambiar los dos a la vez.
// El PIN es el mismo en todos los equipos: en Realtime Database, en pines/<cuenta>, hay una huella con la que se comprueba (nunca el PIN). Las reglas están en recursos/reglas-firebase.json.
// A Google solo van el correo, la contraseña, la sesión y esa huella. Los partes, el histórico y las memorias no salen del equipo.
// Cada función devuelve la pantalla que toca (paso) y, si algo ha ido mal, por qué (error).
enum Paso: Equatable { case preparando, abierta, entrar, cambiar, antigua, crearPin, ponPin, pin, bloqueada, recupera, danada }
struct Respuesta: Sendable { var paso: Paso?; var correo = "", error = "", hecho = "", cambiado = false, libre = false }
struct Huella: Codable, Equatable { var id: String, sal: String, vueltas: Int, huella: String
    static func calcula(_ pin: String, _ sal: Data, _ n: Int) -> Data { Caja.deriva(pin, sal, n).withUnsafeBytes { Data($0) } }
    init(_ pin: String) { let s = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }; id = UUID().uuidString.lowercased(); sal = s.base64EncodedString(); vueltas = Caja.VUELTAS; huella = Self.calcula(pin, s, Caja.VUELTAS).base64EncodedString() }
    var vale: Bool { (100_000...10_000_000).contains(vueltas) && Data(base64Encoded: sal) != nil && Data(base64Encoded: huella)?.count == 32 }
    func es(_ pin: String) -> Bool { guard pin.hay(#"^[0-9]{6}$"#), let s = Data(base64Encoded: sal), let h = Data(base64Encoded: huella) else { return false }; return zip(Self.calcula(pin, s, vueltas), h).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0 }
}
final class Cuenta: @unchecked Sendable {
    struct Malo: LocalizedError { var codigo = ""; var red = false; var texto: String; var errorDescription: String? { texto } }
    struct Conf: Decodable { var clave: String, pines: String }
    struct Sesion: Codable { var refresco: String, visto: Double }
    struct Entrando { var uid: String, correo: String, clave: String? = nil, antes: String? = nil, refresco: String? = nil, id: String? = nil, olvidado = false, cambiar = false, pin: Huella? = nil, mal = 0 }
    static let DIAS = 7.0, MINIMO = 8, ECHA = ["USER_DISABLED", "USER_NOT_FOUND", "TOKEN_EXPIRED", "INVALID_REFRESH_TOKEN"], MUCHOS = "Demasiados intentos con el PIN. Entra con tu contraseña.", CERRAR = "Demasiados intentos. Para volver a probar, cierra la aplicación y entra otra vez."
    static let TEXTO = ["EMAIL_EXISTS": "Ya hay una cuenta con ese correo.", "ADMIN_ONLY_OPERATION": "Firebase no deja crear cuentas. El administrador tiene que activarlo en Authentication, Configuración, Acciones del usuario.", "OPERATION_NOT_ALLOWED": "Firebase no deja crear cuentas. El administrador tiene que activarlo en Authentication, Configuración, Acciones del usuario.", "INVALID_LOGIN_CREDENTIALS": "El correo o la contraseña no son correctos.", "INVALID_PASSWORD": "El correo o la contraseña no son correctos.", "EMAIL_NOT_FOUND": "El correo o la contraseña no son correctos.", "INVALID_EMAIL": "Ese correo no es válido.", "MISSING_EMAIL": "Escribe tu correo.", "USER_DISABLED": "Tu cuenta está desactivada. Habla con quien administra las cuentas.", "USER_NOT_FOUND": "Tu cuenta ya no existe. Habla con quien administra las cuentas.",
        "TOO_MANY_ATTEMPTS_TRY_LATER": "Demasiados intentos seguidos. Espera unos minutos y vuelve a probar.", "RESET_PASSWORD_EXCEED_LIMIT": "Se han pedido demasiados correos. Espera un rato y vuelve a probar.", "WEAK_PASSWORD": "Esa contraseña es demasiado fácil. Prueba con otra más larga.", "PASSWORD_DOES_NOT_MEET_REQUIREMENTS": "Esa contraseña no cumple las condiciones de la agrupación. Prueba con otra más larga, con letras y números.", "TOKEN_EXPIRED": "La sesión ha caducado o la contraseña ha cambiado. Vuelve a entrar.", "INVALID_REFRESH_TOKEN": "La sesión ha caducado. Vuelve a entrar."]
    var ahora: () -> Double = { Date().timeIntervalSince1970 }
    private var s: Entrando?, ficha: String?, dada = 0.0, suya: String?      // s: lo que se sabe mientras se entra; ficha: permiso de la última comprobación
    private let conf = (try? JSONDecoder().decode(Conf.self, from: recurso("cuentas.json"))) ?? Conf(clave: "", pines: "")
    private var base: String? {
        #if PRUEBAS
        return ProcessInfo.processInfo.environment["MEMORIA_CUENTAS"]
        #else
        return nil
        #endif
    }
    static func malPin(_ p: String) -> String? { if !p.hay(#"^[0-9]{6}$"#) { return "El PIN tiene que tener 6 cifras." }; return Set(p).count == 1 || "01234567890".contains(p) || "09876543210".contains(p) ? "Ese PIN es demasiado fácil. Elige otro." : nil }
    static let LIBRE = "123456"      // el PIN que vale, solo para poner otro, cuando a alguien le desbloquean la aplicación
    static let INICIAL = "12345678prote"      // la de todas las cuentas creadas desde la aplicación. Hay que cambiarla al entrar
    static func malClave(_ c: String) -> String? { c == INICIAL ? "Esa es la contraseña inicial de todas las cuentas. Pon otra que solo sepas tú." : c.count < MINIMO ? "La contraseña nueva tiene que tener al menos \(MINIMO) caracteres." : nil }

    // MARK: Firebase
    private func pide(_ u: String, _ metodo: String, _ cuerpo: Data?, _ t: Double) async throws -> (Data, Int) {
        var q = URLRequest(url: URL(string: u)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: t); q.httpMethod = metodo; q.httpBody = cuerpo; if cuerpo != nil { q.setValue("application/json", forHTTPHeaderField: "Content-Type"); q.setValue("es", forHTTPHeaderField: "X-Firebase-Locale") }
        let z = URLSession(configuration: .ephemeral); defer { z.finishTasksAndInvalidate() }; let (d, r) = try await z.data(for: q); return (d, (r as? HTTPURLResponse)?.statusCode ?? 0) }
    private func llama(_ url: String, _ x: [String: Any]) async throws -> [String: Any] {
        guard let (d, n) = try? await pide("\(url)?key=\(conf.clave)", "POST", JSONSerialization.data(withJSONObject: x), 12), let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { throw Malo(red: true, texto: "No se ha podido conectar. Comprueba la conexión a internet.") }
        if n == 200 { return j }; let c = ((j["error"] as? [String: Any])?["message"] as? String ?? "\(n)").split(separator: " ").first.map(String.init) ?? "\(n)"
        throw Malo(codigo: c, red: n >= 500, texto: Self.TEXTO[c] ?? "El servicio de cuentas ha respondido con un error (\(c)). Vuelve a probar en un rato.") }
    private func cuentas(_ que: String, _ x: [String: Any]) async throws -> [String: Any] { try await llama("\(base ?? "https://identitytoolkit.googleapis.com")/v1/accounts:\(que)", x) }
    private func firma(_ correo: String, _ clave: String) async throws -> (uid: String, correo: String, id: String, refresco: String) { let r = try await cuentas("signInWithPassword", ["email": correo, "password": clave, "returnSecureToken": true])
        guard let u = r["localId"] as? String, Caja.uidBueno(u), let i = r["idToken"] as? String, let f = r["refreshToken"] as? String else { throw Malo(texto: "El servicio de cuentas ha respondido algo que no se entiende.") }; return (u, r["email"] as? String ?? correo, i, f) }
    /// Cuenta nueva para otra persona. No cambia la sesión de quien la crea; quita la deshace si luego falla algo
    func alta(_ correo: String, _ clave: String) async throws -> (uid: String, quita: () async -> Void) { let r = try await cuentas("signUp", ["email": correo, "password": clave, "returnSecureToken": true]); guard let u = r["localId"] as? String, Caja.uidBueno(u), let i = r["idToken"] as? String else { throw Malo(texto: "El servicio de cuentas ha respondido algo que no se entiende.") }; return (u, { _ = try? await self.cuentas("delete", ["idToken": i]) }) }
    /// Cuáles de estos correos ya no tienen cuenta. Firebase no deja preguntarlo, así que se intenta crear cada una con una contraseña que nunca acepta: si la cuenta existe, lo dice.
    /// propio: un correo que seguro que existe. Si con él no contesta eso, se prueba con una contraseña válida y, si llega a crearse, se borra en el acto
    func borradas(_ correos: [String], propio: String) async throws -> [String] { enum Hay { case si, corta, creada(String) }
        func existe(_ c: String, _ clave: String) async throws -> Hay { do { return .creada(try await cuentas("signUp", ["email": c, "password": clave, "returnSecureToken": true])["idToken"] as? String ?? "") } catch let e as Malo { if e.codigo == "EMAIL_EXISTS" { return .si }; if ["WEAK_PASSWORD", "PASSWORD_DOES_NOT_MEET_REQUIREMENTS", "MISSING_PASSWORD"].contains(e.codigo) { return .corta }; throw e } }
        var claro = false, fuera: [String] = []; if case .si = try await existe(propio, "1") { claro = true }
        for c in correos { var r = try await existe(c, "1"); if case .corta = r, !claro { r = try await existe(c, SymmetricKey(size: .bits192).withUnsafeBytes { Data($0).base64EncodedString() } + "aA1!"); if case .corta = r { throw Malo(texto: "Firebase no deja comprobar qué cuentas existen.") } }
            if case .si = r { continue }; if case .creada(let i) = r { do { _ = try await cuentas("delete", ["idToken": i]) } catch { _ = try await cuentas("delete", ["idToken": i]) } }; fuera.append(c) }; return fuera }
    enum Nube { case hay(Huella), no, nose }
    private func nube(_ uid: String, _ id: String) -> String { let t = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._"))) ?? ""; return "\(base ?? conf.pines)/pines/\(uid).json?auth=\(t)" }
    private func leePin(_ uid: String, _ id: String) async -> Nube { guard let (d, n) = try? await pide(nube(uid, id), "GET", nil, 8), n == 200 else { return .nose }
        if String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "null" { return .no }; guard let h = try? JSONDecoder().decode(Huella.self, from: d), h.vale else { return .nose }; return .hay(h) }
    /// Sube la huella del PIN. Si no se puede, se sigue con el PIN de este equipo y se intenta en otra ocasión
    private func subePin(_ pin: String, _ id: String?) async throws { try Caja.apunta { $0.porSubir = true }; guard let id, let u = Caja.uid else { return }; let h = Huella(pin)
        if let d = try? JSONEncoder().encode(h), let (_, n) = try? await pide(nube(u, id), "PUT", d, 8), n == 200 { try Caja.apunta { $0.porSubir = false; $0.idPin = h.id } } }

    /// Al agotar los intentos el equipo ya no tiene sesión: avisa sin ella, y las reglas solo lo aceptan de un equipo que haya dejado su llave de rescate
    private func avisaBloqueo() async { guard let u = Caja.uid, let d = Caja.rescate else { return }; try? Caja.apunta { $0.avisado = true }; _ = try? await pide("\(datos)/bloqueos/\(u)/\(d)/fecha.json", "PUT", Data(#"{".sv":"timestamp"}"#.utf8), 8) }
    private func bloqueada() -> Respuesta { Task.detached { await self.avisaBloqueo() }; return Respuesta(paso: .bloqueada, correo: Caja.correo) }
    private func agotado() -> Respuesta { Caja.cierra(); return Caja.rescate != nil ? bloqueada() : fuera(Self.MUCHOS) }
    /// Ya registrada la cuenta (Nube.acceso): deja la llave de rescate de este equipo, la primera vez y después de cada bloqueo, y quita el aviso
    private var preparando = false; func prepara() { let ya = Caja.seguido { () -> Bool in defer { preparando = true }; return preparando }; if ya { return }; Task.detached { await self.preparala(); Caja.seguido { self.preparando = false } } }
    private func preparala() async { guard let u = Caja.uid, let f = ficha, suya == u, Caja.abierta else { return }; let v = Caja.rescate; if v != nil, Caja.datos?.avisado != true { return }
        let d = SymmetricKey(size: .bits256).withUnsafeBytes { $0.prefix(9).map { String(format: "%02x", $0) }.joined() }, k = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0).base64EncodedString() }; var x: [String: Any] = ["rescates/\(u)/\(d)": k, "bloqueos/\(u)\(v.map { "/" + $0 } ?? "")": NSNull()]; if let v { x["rescates/\(u)/\(v)"] = NSNull() }
        let t = f.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._"))) ?? ""
        if let c = try? JSONSerialization.data(withJSONObject: x), let (_, n) = try? await pide("\(datos)/.json?auth=\(t)", "PATCH", c, 8), n == 200 { try? Caja.ponRescate(u, d, k) } }

    /// Dónde está la base de datos
    var datos: String { base ?? conf.pines }
    /// Permiso para leer y escribir en la base de datos. Dura una hora; se renueva antes
    func permiso() async throws -> String { guard Caja.abierta else { throw Malo(texto: "La aplicación está bloqueada.") }; let d = ahora() - dada
        if ficha == nil || suya != Caja.uid || d > 3000 || d < 0, let m = try await comprueba() { throw Malo(texto: m) }
        guard let f = ficha else { throw Malo(red: true, texto: "No se ha podido conectar. Comprueba la conexión a internet.") }; return f }

    // MARK: pasos
    private func con(_ f: () async throws -> Respuesta) async -> Respuesta { do { return try await f() } catch { return Respuesta(error: error.localizedDescription) } }
    private func anota(_ r: String) throws { try Caja.escribe("sesion", JSONEncoder().encode(Sesion(refresco: r, visto: ahora()))) }
    private func abierta() -> Respuesta { s = nil; return Respuesta(paso: .abierta, correo: Caja.correo) }
    private func fuera(_ e: String = "") -> Respuesta { let c = Caja.correo; Caja.cierra(); return Respuesta(paso: .entrar, correo: c, error: e) }
    private func pantallaPin(_ e: String = "") -> Respuesta { guard let u = Caja.ultimo else { return Respuesta(paso: .entrar, error: e) }; let l = Caja.elige(u) == .lista; return l && Caja.valePin ? Respuesta(paso: .pin, correo: Caja.correo, error: e) : l && Caja.quedan <= 0 && Caja.rescate != nil ? bloqueada() : fuera(e) }
    private func quien() throws -> Entrando { guard let s else { throw Malo(texto: "Vuelve a entrar con tu contraseña.") }; return s }
    private func pidePin(_ s: Entrando) -> Respuesta { Respuesta(paso: s.pin != nil && !s.olvidado ? .ponPin : .crearPin, correo: s.correo) }      // con PIN en la nube se usa ese; si no, se crea
    private func listo(_ s: Entrando) throws -> Respuesta { try Caja.apunta { $0.correo = s.correo; $0.fallos = 0; $0.fuera = false }; try Caja.recuerda(); if let r = s.refresco { try anota(r) }; if let i = s.id { ficha = i; dada = ahora(); suya = s.uid }; return abierta() }
    /// Con la cuenta ya comprobada: qué falta para abrir lo guardado
    private func sigue() throws -> Respuesta { let s = try quien(); if s.cambiar { return Respuesta(paso: .cambiar, correo: s.correo) }
        switch Caja.elige(s.uid) {
        case .danada: return Respuesta(paso: .danada, correo: s.correo)
        case .nueva: return try Caja.heredable() == .bloqueada ? Respuesta(paso: .antigua, correo: s.correo) : pidePin(s)
        case .lista:
            for c in [s.clave, s.antes].compactMap({ $0 }) where Caja.abrirCuenta(c) { if c != s.clave, let n = s.clave { try Caja.ponCuenta(n) }
                if s.olvidado || Caja.quedan <= 0 { return Respuesta(paso: .crearPin, correo: s.correo) }
                if let p = s.pin, Caja.datos?.porSubir != true, p.id != Caja.datos?.idPin { return pidePin(s) }; return try listo(s) }
            if Caja.quedan <= 0 { try Caja.apunta { $0.fallos = 0 } }      // ha entrado con su cuenta: vuelve a tener intentos
            return Respuesta(paso: .recupera, correo: s.correo) } }      // la contraseña se cambió fuera de la aplicación: lo guardado solo se abre con el PIN
    /// La cuenta sigue activa (nil). Sin conexión vale lo comprobado en los últimos días
    private func comprueba() async throws -> String? { ficha = nil
        guard let x = (try? Caja.lee("sesion")).flatMap({ $0 }).flatMap({ try? JSONDecoder().decode(Sesion.self, from: $0) }) else { try Caja.apunta { $0.fuera = true }; return "Vuelve a entrar con tu contraseña." }
        do { let r = try await llama("\(base ?? "https://securetoken.googleapis.com")/v1/token", ["grant_type": "refresh_token", "refresh_token": x.refresco]); if !Caja.abierta { return nil }
            guard r["user_id"] as? String == Caja.uid, let n = r["refresh_token"] as? String else { throw Malo(codigo: "TOKEN_EXPIRED", texto: Self.TEXTO["TOKEN_EXPIRED"]!) }; try anota(n); ficha = r["id_token"] as? String; dada = ahora(); suya = Caja.uid; return nil
        } catch let e as Malo { if !Caja.abierta { return nil }; if Self.ECHA.contains(e.codigo) { try Caja.apunta { $0.fuera = true }; return e.texto }
            let d = ahora() - x.visto; return d >= -3600 && d <= Self.DIAS*86400 ? nil : "Hace más de \(Int(Self.DIAS)) días que no se comprueba tu cuenta. Conéctate a internet y vuelve a entrar." } }

    func arrancar() async -> Respuesta { pantallaPin() }
    func entrar(_ c: String, _ clave: String, olvidado: Bool) async -> Respuesta { await con { let c = c.trimmingCharacters(in: .whitespacesAndNewlines); if c.isEmpty || clave.isEmpty { return Respuesta(error: "Escribe el correo y la contraseña.") }
        let r = try await firma(c, clave), u = (try await cuentas("lookup", ["idToken": r.id])["users"] as? [[String: Any]])?.first ?? [:], cambio = (u["passwordUpdatedAt"] as? NSNumber)?.doubleValue ?? 0, alta = Double(u["createdAt"] as? String ?? "") ?? 0
        var x = Entrando(uid: r.uid, correo: r.correo, clave: clave, refresco: r.refresco, id: r.id, olvidado: olvidado, cambiar: clave == Self.INICIAL || cambio > 0 && cambio - alta < 5000)      // sigue con la contraseña que le dio el administrador
        if case .hay(let h) = await leePin(r.uid, r.id) { x.pin = h }; s = x; return try sigue() } }
    func olvidada(_ c: String) async -> Respuesta { await con { let c = c.trimmingCharacters(in: .whitespacesAndNewlines); if c.isEmpty { return Respuesta(error: "Escribe tu correo arriba y vuelve a pulsar.") }
        do { _ = try await cuentas("sendOobCode", ["requestType": "PASSWORD_RESET", "email": c]) } catch let e as Malo where e.codigo == "EMAIL_NOT_FOUND" {}
        return Respuesta(hecho: "Si ese correo tiene cuenta, te llegará un mensaje para poner otra contraseña. Mira también en el correo no deseado.") } }
    func cambiar(_ nueva: String) async -> Respuesta { await con { if let m = Self.malClave(nueva) { return Respuesta(error: m) }; var x = try quien(); if nueva == x.clave { return Respuesta(error: "La contraseña nueva tiene que ser distinta de la que te dieron.") }
        let r = try await cuentas("update", ["idToken": x.id ?? "", "password": nueva, "returnSecureToken": true]); x.antes = x.clave; x.clave = nueva; x.refresco = r["refreshToken"] as? String ?? x.refresco; x.id = r["idToken"] as? String ?? x.id; x.cambiar = false; s = x; return try sigue() } }
    func antigua(_ c: String?) async -> Respuesta { await con { let x = try quien(); guard let c else { Caja.sinHeredar(); return pidePin(x) }; return Caja.abrirAntigua(c) ? pidePin(x) : Respuesta(error: "Esa no es la contraseña que tenía la aplicación.") } }
    func recupera(_ pin: String) async -> Respuesta { await con { let x = try quien(); if Caja.quedan <= 0 { return Respuesta(error: Self.CERRAR) }; if try !Caja.abrirPin(pin) { return Respuesta(error: Caja.quedan <= 0 ? Self.CERRAR : "El PIN no es correcto.") }; if let c = x.clave { try Caja.ponCuenta(c) }; return try listo(x) } }
    private func instala(_ pin: String, _ x: Entrando) throws { if Caja.abiertaDe(x.uid) { try Caja.ponPin(pin) } else if let c = x.clave { try Caja.funda(x.uid, correo: x.correo, cuenta: c, pin: pin) } else { throw Malo(texto: "Vuelve a entrar con tu contraseña.") } }
    func creaPin(_ pin: String) async -> Respuesta { await con { if let m = Self.malPin(pin) { return Respuesta(error: m) }; let x = try quien(); try instala(pin, x); try await subePin(pin, x.id); return try listo(x) } }
    /// El PIN que ya tiene la cuenta, creado o cambiado en otro equipo
    func ponPin(_ pin: String?) async -> Respuesta { await con { var x = try quien(); guard let pin else { x.olvidado = true; s = x; return Respuesta(paso: .crearPin, correo: x.correo) }; guard let h = x.pin else { return pidePin(x) }
        if !h.es(pin) { x.mal += 1; s = x; if x.mal < Caja.FALLOS { return Respuesta(error: "El PIN no es correcto.") }; if x.clave != nil { x.olvidado = true; s = x; return Respuesta(paso: .crearPin, correo: x.correo, error: "Demasiados intentos. Crea un PIN nuevo.") }; try Caja.apunta { $0.fuera = true; $0.fallos = Caja.FALLOS }; return agotado() }
        try instala(pin, x); try Caja.apunta { $0.idPin = h.id; $0.porSubir = false }; return try listo(x) } }
    func abrePin(_ pin: String) async -> Respuesta { await con { if !Caja.valePin { return agotado() }
        if try !Caja.abrirPin(pin) { return Caja.valePin ? Respuesta(error: "El PIN no es correcto. \(Caja.quedan == 1 ? "Queda 1 intento" : "Quedan \(Caja.quedan) intentos").") : agotado() }
        if let m = try await comprueba() { Caja.cierra(); return pantallaPin(m) }; let u = Caja.uid ?? "", n: Nube; if let f = ficha { n = await leePin(u, f) } else { n = .nose }; if !Caja.abierta { return pantallaPin() }
        switch n { case .nose: break; case .no: try await subePin(pin, ficha); case .hay(let h): if Caja.datos?.porSubir == true { try await subePin(pin, ficha) } else if h.id != Caja.datos?.idPin { s = Entrando(uid: u, correo: Caja.correo, pin: h); return Respuesta(paso: .ponPin, correo: Caja.correo, cambiado: true) } }
        return abierta() } }
    /// Desbloqueada por quien puede dar permisos: con el PIN de siempre para esto se abre, y hay que poner otro
    func desbloquea(_ pin: String) async -> Respuesta { await con { if pin != Self.LIBRE { return Respuesta(error: "Con la aplicación bloqueada solo vale el PIN \(Self.LIBRE), cuando ya te la hayan desbloqueado.") }; await avisaBloqueo(); let no = "Este equipo no se puede desbloquear así. Entra con tu contraseña."
        guard let u = Caja.uid, let d = Caja.rescate else { return Respuesta(error: no) }; guard let (b, n) = try? await pide("\(datos)/rescates/\(u)/\(d).json", "GET", nil, 8) else { return Respuesta(error: "No se ha podido conectar. Comprueba la conexión a internet.") }; if n != 200 { return Respuesta(error: "Todavía no te la han desbloqueado.") }
        guard let k = try? JSONDecoder().decode(String.self, from: b), Caja.abrirRescate(k) else { return Respuesta(error: no) }; if let m = try await comprueba() { return fuera(m) }; s = Entrando(uid: u, correo: Caja.correo, id: ficha, olvidado: true); return Respuesta(paso: .crearPin, correo: Caja.correo, libre: true) } }
    func otraCuenta(_ c: String) -> Respuesta { s = nil; Caja.cierra(); return Respuesta(paso: .entrar, correo: c) }
    func empieza() async -> Respuesta { await con { let x = try quien(); try Caja.vacia(x.uid); return Respuesta(paso: .crearPin, correo: x.correo) } }
    func bloquear() -> Respuesta { Caja.cierra(); return pantallaPin() }
    func cerrarSesion() -> Respuesta { try? Caja.apunta { $0.fuera = true }; return fuera() }
    func revisa() async -> Respuesta { await con { guard Caja.abierta, let m = try await comprueba() else { return Respuesta() }; Caja.cierra(); return pantallaPin(m) } }
    func cambiaClave(_ actual: String, _ nueva: String) async -> Respuesta { await con { if let m = Self.malClave(nueva) { return Respuesta(error: m) }; if nueva == actual { return Respuesta(error: "La contraseña nueva es igual que la actual.") }
        let r: (uid: String, correo: String, id: String, refresco: String); do { r = try await firma(Caja.correo, actual) } catch let e as Malo where e.codigo.contains("CREDENTIALS") || e.codigo == "INVALID_PASSWORD" { return Respuesta(error: "La contraseña actual no es correcta.") }
        if r.uid != Caja.uid { return Respuesta(error: "Esa contraseña no es de esta cuenta.") }; let n = try await cuentas("update", ["idToken": r.id, "password": nueva, "returnSecureToken": true]); try Caja.ponCuenta(nueva); try anota(n["refreshToken"] as? String ?? r.refresco); return Respuesta() } }
    func cambiaPin(_ actual: String, _ nuevo: String) async -> Respuesta { await con { if let m = Self.malPin(nuevo) { return Respuesta(error: m) }
        if try !Caja.abrirPin(actual) { return Caja.valePin ? Respuesta(error: "El PIN actual no es correcto.") : agotado() }
        try Caja.ponPin(nuevo); _ = try await comprueba(); try await subePin(nuevo, ficha); return Caja.datos?.porSubir == true ? Respuesta(hecho: "El PIN ha cambiado en este equipo. En los demás seguirá el anterior hasta que haya conexión.") : Respuesta() } }
}

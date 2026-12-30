import SwiftUI
import CryptoKit
import CommonCrypto

// Todo lo que guarda la aplicación va cifrado y autenticado (AES-GCM). En Windows, lo mismo está en windows/caja.js: cambiar los dos a la vez.
//   cuenta.json              la última cuenta que ha entrado en este Mac
//   usuarios/<cuenta>/       lo de cada cuenta, aparte
//     llave.json             qué caja vale, y su clave cifrada dos veces: con el PIN y con la contraseña de la cuenta
//     caja-…/                indice, historico, datos_2026, revisados_2026, ajustes, sesion, carpetas/<id>/{ficha, lectura, 0, 1, 2…}
// Hasta la 1.2.6.1 había una sola llave.json fuera de usuarios, con contraseña propia o sin ella: pasa a la primera cuenta que entra.
// Cada archivo va atado a su ruta: si se cambia, se intercambia con otro o se trae de otra caja, no se abre.
enum Caja {
    struct Sobre: Codable { var sal: Data, vueltas: Int, envuelta: Data }      // la clave de la caja, cifrada con el PIN o con la contraseña
    struct Llave: Codable { var caja: String; var clave: Data?; var sal: Data?; var vueltas: Int?; var envuelta: Data?; var limpiar = false      // sal, vueltas y envuelta: la contraseña de la 1.2.6.1
        var correo: String?, fallos: Int?, fuera: Bool?, idPin: String?, porSubir: Bool?, pin: Sobre?, cuenta: Sobre?, rescate: Sobre?, idRescate: String?, avisado: Bool? }
    enum Estado { case nueva, lista, danada }; enum Herencia { case nada, abierta, bloqueada, danada }
    static let VUELTAS = 600_000, FALLOS = 5
    private static var raiz = GUARDADO, quien: String?, antigua = false      // antigua: lo abierto es lo de la versión anterior
    private static var archivo: URL { raiz.appendingPathComponent("llave.json") }
    private static let cerrojo = NSRecursiveLock()
    private static var clave: SymmetricKey?, llave: Llave?
    static func seguido<T>(_ f: () throws -> T) rethrows -> T { cerrojo.lock(); defer { cerrojo.unlock() }; return try f() }
    static var abierta: Bool { seguido { clave != nil && !antigua } }
    static func url(_ r: String) -> URL? { seguido { llave.map { raiz.appendingPathComponent($0.caja).appendingPathComponent(r) } } }

    // MARK: archivos
    static func lee(_ r: String) throws -> Data? { try seguido {
        guard let k = clave, let u = url(r) else { throw Fallo("La aplicación está bloqueada.") }
        guard FileManager.default.fileExists(atPath: u.path) else { if r != "indice", indice()?.contains(r) ?? true { throw Alterado() }; return nil }
        return try abre(Data(contentsOf: u), k, r) } }
    static func escribe(_ r: String, _ d: Data) throws { try seguido {
        guard let k = clave, let u = url(r) else { throw Fallo("La aplicación está bloqueada.") }; try pon(d, u, k, r); if enIndice(r) { anota { $0.insert(r) } } } }
    static func borra(_ r: String) { seguido { guard clave != nil, let u = url(r) else { return }; anota { l in l = l.filter { $0 != r && !$0.hasPrefix(r + "/") } }; try? FileManager.default.removeItem(at: u) } }
    /// Lo que tiene que haber guardado, para saber si falta algo que la aplicación no ha borrado. nil: el propio índice se ha tocado
    static func indice() -> Set<String>? { (try? lee("indice")).flatMap { $0 }.flatMap { try? JSONDecoder().decode(Set<String>.self, from: $0) } }
    private static func enIndice(_ r: String) -> Bool { r == "historico" || r.hasPrefix("datos_") || r.hasSuffix("/ficha") }
    private static func anota(_ f: (inout Set<String>) -> Void) { guard let k = clave, let u = url("indice"), let c = url("") else { return }
        var l = indice() ?? Set(archivos(c.resolvingSymlinksInPath()).filter(enIndice)); f(&l); if let d = try? JSONEncoder().encode(l) { try? pon(d, u, k, "indice") } }
    private static func abre(_ d: Data, _ k: SymmetricKey, _ r: String) throws -> Data {
        do { return try AES.GCM.open(AES.GCM.SealedBox(combined: d), using: k, authenticating: Data(r.utf8)) } catch { throw Alterado() } }
    private static func pon(_ d: Data, _ u: URL, _ k: SymmetricKey, _ r: String) throws { try crudo(AES.GCM.seal(d, using: k, authenticating: Data(r.utf8)).combined!, u) }
    private static func crudo(_ d: Data, _ u: URL) throws { let fm = FileManager.default
        try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try d.write(to: u, options: .atomic); try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: u.path) }

    // MARK: PIN y contraseña
    static func deriva(_ c: String, _ sal: Data, _ n: Int) -> SymmetricKey {
        let p = Array(c.precomposedStringWithCanonicalMapping.utf8).map { Int8(bitPattern: $0) }, s = [UInt8](sal); var o = [UInt8](repeating: 0, count: 32)
        CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), p, p.count, s, s.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(n), &o, 32); return SymmetricKey(data: o) }
    private static func sobre(_ k: SymmetricKey, _ c: String, _ que: String) throws -> Sobre { let s = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        return Sobre(sal: s, vueltas: VUELTAS, envuelta: try AES.GCM.seal(k.withUnsafeBytes { Data($0) }, using: deriva(c, s, VUELTAS), authenticating: Data(que.utf8)).combined!) }
    private static func saca(_ x: Sobre?, _ c: String, _ que: String) -> SymmetricKey? { guard let x, (1...10_000_000).contains(x.vueltas) else { return nil }
        return (try? abre(x.envuelta, deriva(c, x.sal, x.vueltas), que)).map { SymmetricKey(data: $0) } }
    private static func ponLlave(_ l: Llave) throws { try crudo(JSONEncoder().encode(l), archivo); llave = l }
    static func apunta(_ f: (inout Llave) -> Void) throws { try seguido { guard var l = llave, !antigua else { return }; f(&l); try ponLlave(l) } }
    static var uid: String? { seguido { quien } }
    static var datos: Llave? { seguido { antigua ? nil : llave } }
    static var correo: String { datos?.correo ?? "" }
    static var quedan: Int { FALLOS - (datos?.fallos ?? 0) }
    static var valePin: Bool { datos?.pin != nil && datos?.fuera != true && quedan > 0 }
    static func cierra() { seguido { clave = nil } }
    static func abrirCuenta(_ c: String) -> Bool { seguido { guard let l = datos, let k = saca(l.cuenta, c, "cuenta " + l.caja) else { return false }; clave = k; return true } }
    /// El fallo se apunta antes de probar, para que cerrar la aplicación a medias no dé más intentos
    static func abrirPin(_ c: String) throws -> Bool { try seguido { guard quedan > 0, let l = datos else { return false }; try apunta { $0.fallos = ($0.fallos ?? 0) + 1 }
        guard let k = saca(l.pin, c, "pin " + l.caja) else { return false }; clave = k; try apunta { $0.fallos = 0 }; return true } }
    static func ponPin(_ c: String) throws { try seguido { guard let k = clave, let l = datos else { throw Fallo("La aplicación está bloqueada.") }; let x = try sobre(k, c, "pin " + l.caja); try apunta { $0.pin = x; $0.fallos = 0 } } }
    static func ponCuenta(_ c: String) throws { try seguido { guard let k = clave, let l = datos else { throw Fallo("La aplicación está bloqueada.") }; let x = try sobre(k, c, "cuenta " + l.caja); try apunta { $0.cuenta = x } } }
    /// Llave de rescate: la mitad que abre este sobre está en Firebase, que solo la da si alguien desbloquea este equipo
    static var rescate: String? { datos?.rescate != nil ? datos?.idRescate : nil }
    static func abrirRescate(_ c: String) -> Bool { seguido { guard let l = datos, let k = saca(l.rescate, c, "rescate " + l.caja) else { return false }; clave = k; return true } }
    static func ponRescate(_ u: String, _ id: String, _ c: String) throws { try seguido { guard abiertaDe(u), let k = clave, let l = datos else { return }; let x = try sobre(k, c, "rescate " + l.caja); try apunta { $0.rescate = x; $0.idRescate = id; $0.avisado = false } } }
    private static func archivos(_ u: URL) -> [String] {
        (FileManager.default.enumerator(atPath: u.path)?.compactMap { $0 as? String } ?? []).filter { r in var d: ObjCBool = false; return !r.split(separator: "/").contains { $0.hasPrefix(".") } && FileManager.default.fileExists(atPath: u.appendingPathComponent(r).path, isDirectory: &d) && !d.boolValue } }
    private static func estrena(_ de: Llave, _ secretos: (pin: String, cuenta: String)? = nil, _ llena: (URL, SymmetricKey) throws -> Void) throws {
        var l = de; l.caja = "caja-" + UUID().uuidString; let k = SymmetricKey(size: .bits256), u = raiz.appendingPathComponent(l.caja), fm = FileManager.default
        do {
            try fm.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); try llena(u, k)
            let i = u.appendingPathComponent("indice"); if !fm.fileExists(atPath: i.path) { try pon(JSONEncoder().encode(Set(archivos(u.resolvingSymlinksInPath()).filter(enIndice))), i, k, "indice") }
            try sella(&l, k, secretos)
            try crudo(JSONEncoder().encode(l), archivo)
        } catch { try? fm.removeItem(at: u); throw error }
        llave = l; clave = k }
    private static func sella(_ l: inout Llave, _ k: SymmetricKey, _ s: (pin: String, cuenta: String)?) throws { if let s { l.pin = try sobre(k, s.pin, "pin " + l.caja); l.cuenta = try sobre(k, s.cuenta, "cuenta " + l.caja) } else { l.clave = k.withUnsafeBytes { Data($0) } } }

    // MARK: arranque
    private static func leeLlave() -> Llave? { (try? Data(contentsOf: archivo)).flatMap { try? JSONDecoder().decode(Llave.self, from: $0) }.flatMap { $0.caja.hasPrefix("caja-") && !$0.caja.contains("/") ? $0 : nil } }
    private static func nombres(_ u: URL) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: u.path)) ?? [] }
    private static func casa(_ u: String) -> URL { GUARDADO.appendingPathComponent("usuarios").appendingPathComponent(u) }
    static func uidBueno(_ u: String?) -> Bool { u?.hay("^[A-Za-z0-9_-]{1,128}$") ?? false }
    static var ultimo: String? { struct X: Decodable { var uid: String }; let u = (try? Data(contentsOf: GUARDADO.appendingPathComponent("cuenta.json"))).flatMap { try? JSONDecoder().decode(X.self, from: $0) }?.uid; return uidBueno(u) ? u : nil }
    static func recuerda() throws { try seguido { if let q = quien { try crudo(JSONEncoder().encode(["uid": q]), GUARDADO.appendingPathComponent("cuenta.json")) } } }
    /// Lo que hay de una cuenta en este Mac: nada, listo para abrirlo o dañado
    static func elige(_ u: String) -> Estado { seguido { let fm = FileManager.default; clave = nil; llave = nil; antigua = false; raiz = casa(u); quien = u
        guard fm.fileExists(atPath: archivo.path) else { return nombres(raiz).contains { $0.hasPrefix("caja-") && archivos(raiz.appendingPathComponent($0).resolvingSymlinksInPath()).contains(where: enIndice) } ? .danada : .nueva }
        guard let l = leeLlave() else { return .danada }; let d = raiz.appendingPathComponent(l.caja), v = GUARDADO.appendingPathComponent(l.caja)
        if !fm.fileExists(atPath: d.path), fm.fileExists(atPath: v.path), (try? fm.moveItem(at: v, to: d)) != nil { try? fm.removeItem(at: GUARDADO.appendingPathComponent("llave.json")) }      // se cortó justo al pasar lo de la versión anterior
        guard l.pin != nil, l.cuenta != nil, fm.fileExists(atPath: d.appendingPathComponent("indice").path) else { return .danada }; llave = l; return .lista } }
    /// Lo que guardó la 1.2.6.1 o anterior. Si no tenía contraseña queda abierto; si la tenía, hay que pedirla
    static func heredable() throws -> Herencia { try seguido { raiz = GUARDADO; clave = nil; llave = nil; antigua = false; let hay = FileManager.default.fileExists(atPath: archivo.path)
        if !hay && !nombres(raiz).contains(where: suelto) { return .nada }
        if hay { guard let l = leeLlave(), l.clave?.count == 32 || l.envuelta != nil, FileManager.default.fileExists(atPath: raiz.appendingPathComponent(l.caja + "/indice").path) else { return .danada }
            llave = l; antigua = true; if l.envuelta != nil { return .bloqueada }; clave = SymmetricKey(data: l.clave!); limpiar(); return .abierta }
        try estrena(Llave(caja: "", limpiar: true), nil, migra); limpiar(); antigua = true; return .abierta } }
    static func abrirAntigua(_ c: String) -> Bool { seguido { guard antigua, let l = llave, let s = l.sal, let n = l.vueltas, let e = l.envuelta, let k = saca(Sobre(sal: s, vueltas: n, envuelta: e), c, "llave " + l.caja) else { return false }; clave = k; return true } }
    static func sinHeredar() { seguido { antigua = false; llave = nil; clave = nil } }
    /// Primera vez de una cuenta en este Mac: se queda con lo de la versión anterior, si se ha podido abrir, o empieza de cero
    static func funda(_ u: String, correo: String, cuenta: String, pin: String) throws { try seguido { let fm = FileManager.default; var l = Llave(caja: ""); l.correo = correo; l.fallos = 0
        if antigua, let k = clave, let v = llave?.caja { let d = casa(u); l.caja = v; try sella(&l, k, (pin, cuenta)); raiz = d; try crudo(JSONEncoder().encode(l), archivo); try fm.moveItem(at: GUARDADO.appendingPathComponent(v), to: d.appendingPathComponent(v)); try? fm.removeItem(at: GUARDADO.appendingPathComponent("llave.json")); llave = l; antigua = false }
        else { raiz = casa(u); antigua = false; try estrena(l, (pin, cuenta)) { _, _ in } }
        quien = u; limpiar() } }
    static func abiertaDe(_ u: String) -> Bool { seguido { abierta && quien == u } }
    /// PIN y contraseña olvidados o llave dañada: se borra lo que esta cuenta tiene en este Mac
    static func vacia(_ u: String) throws { try seguido { clave = nil; llave = nil; antigua = false; quien = nil; raiz = GUARDADO; if FileManager.default.fileExists(atPath: casa(u).path) { try FileManager.default.removeItem(at: casa(u)) } } }
    private static func suelto(_ n: String) -> Bool { ["historico.json", "carpetas"].contains(n) || n.hay(#"^datos_\d+\.json$"#) }
    private static func migra(_ u: URL, _ k: SymmetricKey) throws { let fm = FileManager.default
        func mete(_ d: Data, _ r: String) throws { let x = u.appendingPathComponent(r); try pon(d, x, k, r); guard try abre(Data(contentsOf: x), k, r) == d else { throw Fallo("No se ha podido comprobar lo guardado.") } }
        for n in (try? fm.contentsOfDirectory(atPath: GUARDADO.path)) ?? [] where n == "historico.json" || n.hay(#"^datos_\d+\.json$"#) { try mete(Data(contentsOf: GUARDADO.appendingPathComponent(n)), String(n.dropLast(5))) }
        let c = GUARDADO.appendingPathComponent("carpetas")
        for id in (try? fm.contentsOfDirectory(atPath: c.path)) ?? [] where !id.hasPrefix(".") {
            let d = c.appendingPathComponent(id); guard let j = try? Data(contentsOf: d.appendingPathComponent("ficha.json")), var f = try? JSONDecoder().decode(Ficha.self, from: j), f.id == id else { continue }
            let p = d.appendingPathComponent("partes").resolvingSymlinksInPath(), l = archivos(p).sorted(); f.archivos = l
            for (i, r) in l.enumerated() { try autoreleasepool { try mete(Data(contentsOf: p.appendingPathComponent(r)), "carpetas/\(id)/\(i)") } }
            try mete(JSONEncoder().encode(f), "carpetas/\(id)/ficha") } }
    /// Borra las cajas que ya no valen y, tras convertirlo, lo que había sin cifrar
    private static func limpiar() { guard var l = llave else { return }; let fm = FileManager.default
        for n in nombres(raiz) where (n.hasPrefix("caja-") && n != l.caja) || (l.limpiar && suelto(n)) { try? fm.removeItem(at: raiz.appendingPathComponent(n)) }
        if l.limpiar { l.limpiar = false; if (try? crudo(JSONEncoder().encode(l), archivo)) != nil { llave = l } } }
}
struct Alterado: LocalizedError { var errorDescription: String? { "Se ha modificado desde fuera de la aplicación y no se va a usar." } }

/// Estado de la aplicación para las pantallas
@MainActor final class Cerrojo: ObservableObject {
    static let uno = Cerrojo()
    @Published var paso = Paso.preparando
    @Published var va = Respuesta()      // lo último que ha contestado Cuenta
    @Published var ocupada = false      // leyendo o guardando: no se puede bloquear a medias
    @Published var olvidoPin = false
    var uid: String?      // de quién es lo que está abierto
    struct Opciones: Codable, Equatable { var bloqueo = 10, minimo = 0 }      // minutos sin usarla para bloquearse (0: nunca) y horas mínimas de voluntarios
    @Published var opciones = Opciones() { didSet { if opciones != oldValue, paso == .abierta, !cargando { try? Caja.escribe("ajustes", JSONEncoder().encode(opciones)) } } }
    let cuenta = Cuenta()
    private var cargando = false, ultima = Date(), revisada = Date(), raton = NSPoint.zero, oye: Any?, reloj: Timer?
    private func abierta() { cargando = true; opciones = (try? Caja.lee("ajustes")).flatMap { $0 }.flatMap { try? JSONDecoder().decode(Opciones.self, from: $0) } ?? Opciones(); cargando = false; ultima = Date(); revisada = Date(); uid = Caja.uid; vigilar() }
    // Bloqueo automático. Va por la hora del reloj: si el Mac ha estado dormido, también cuenta.
    private func vigilar() { guard reloj == nil else { return }
        oye = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .mouseMoved, .leftMouseDragged]) { [weak self] e in MainActor.assumeIsolated { self?.uso(Date()) }; return e }
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { guard let s = self else { return }; let p = NSEvent.mouseLocation, mueve = NSApp.isActive && p != s.raton; s.raton = p; if mueve || s.ocupada { s.uso(Date()) } else { s.caduca(Date()) }
            if s.paso == .abierta, !s.ocupada, Date().timeIntervalSince(s.revisada) >= 3600 { s.revisada = Date(); Task { await s.revisar() } } } }; RunLoop.main.add(t, forMode: .common); reloj = t }
    /// true si ya ha pasado el tiempo; entonces se bloquea
    @discardableResult func caduca(_ d: Date) -> Bool { guard paso == .abierta, !ocupada, opciones.bloqueo > 0, d.timeIntervalSince(ultima) >= Double(opciones.bloqueo*60) else { return false }; bloquear(); return true }
    func uso(_ d: Date) { if !caduca(d) { ultima = d } }
    /// Pide algo a Cuenta y pasa a la pantalla que toque
    @discardableResult func haz(_ f: @escaping @Sendable (Cuenta) async -> Respuesta) async -> Respuesta { let c = cuenta, r = await Task.detached { await f(c) }.value; pon(r); return r }
    private func pon(_ r: Respuesta) { guard let p = r.paso else { return }; if p != .entrar { olvidoPin = false }; va = r; if p == .abierta { abierta() }; paso = p }
    func arrancar() async { await haz { await $0.arrancar() } }
    func bloquear() { guard paso == .abierta, !ocupada else { return }; pon(cuenta.bloquear()) }
    func cerrarSesion() { guard !ocupada else { return }; pon(cuenta.cerrarSesion()) }
    /// Mientras está abierta, cada hora se mira que la cuenta siga activa
    func revisar() async { let c = cuenta, r = await Task.detached { await c.revisa() }.value; if paso == .abierta, !ocupada { pon(r); if paso == .abierta, r.paso == nil { await Centro.uno.comprueba() } } else if r.paso != nil { revisada = .distantPast } }
}

/// Lo que se ve hasta que se abre: iniciar sesión, crear el PIN, escribirlo… Los textos, iguales que en windows/app.js
struct Bloqueo: View { @ObservedObject var C = Cerrojo.uno; @State private var a = ""; @State private var b = ""; @State private var error = ""; @State private var hecho = ""; @State private var espera = false; @State private var borrar = false; @FocusState private var foco: Int?
    struct Hoja { var t: String, p = "", c: [(String, Int)] = [], boton = "" }      // 0: correo, 1: contraseña, 2: PIN
    var hoja: Hoja { switch C.paso {
        case .preparando, .abierta: return Hoja(t: "Abriendo…")
        case .entrar: return Hoja(t: "Inicia sesión", p: "Con el correo y la contraseña que te ha dado la agrupación.", c: [("Correo", 0), ("Contraseña", 1)], boton: "Entrar")
        case .cambiar: return Hoja(t: "Pon tu propia contraseña", p: "Es la primera vez que entras. Cambia la contraseña que te dieron por una que solo sepas tú, de al menos 8 caracteres.", c: [("Contraseña nueva", 1), ("Repítela", 1)], boton: "Guardar")
        case .antigua: return Hoja(t: "Escribe la contraseña que tenía la aplicación", p: "La que ponías hasta ahora para abrirla en este equipo. Solo hace falta esta vez, para pasar a tu cuenta los partes y el histórico guardados.", c: [("Contraseña", 1)], boton: "Continuar")
        case .crearPin: return Hoja(t: "Crea tu PIN", p: C.va.libre ? "Te han desbloqueado la aplicación. Pon un PIN nuevo de seis cifras que solo sepas tú." : "Seis cifras para entrar rápido a partir de ahora.", c: [("PIN", 2), ("Repite el PIN", 2)], boton: "Guardar PIN")
        case .ponPin: return Hoja(t: "Escribe tu PIN", p: C.va.cambiado ? "Has cambiado el PIN en otro equipo. Escribe el nuevo." : "El que ya usas en tu otro equipo.", c: [("PIN", 2)], boton: "Entrar")
        case .pin: return Hoja(t: "Escribe tu PIN", p: C.va.correo, c: [("PIN", 2)], boton: "Entrar")
        case .bloqueada: return Hoja(t: "Aplicación bloqueada", p: "Se han gastado los intentos del PIN. Pide al administrador, o a quien pueda dar permisos, que la desbloquee en «Personas». Después entra con el PIN 123456 y pon uno nuevo.", c: [("PIN", 2)], boton: "Entrar")
        case .recupera: return Hoja(t: "Escribe tu PIN", p: "Tu contraseña ha cambiado. Para volver a abrir lo guardado en este equipo hace falta el PIN que usabas aquí.", c: [("PIN", 2)], boton: "Continuar")
        case .danada: return Hoja(t: "No se puede abrir lo que hay guardado", p: "El archivo con la llave falta, está dañado o se ha modificado desde fuera.") } }
    var body: some View { let h = hoja
        GeometryReader { g in HStack(spacing: 0) { VStack(alignment: .leading, spacing: 8) { Spacer(); Text("Protección Civil Guadarrama").font(.system(size: 26*ESC, weight: .semibold)); Text("Formación, inventario y memoria de la agrupación").foregroundColor(Color(0xc9d3ec)) }.foregroundColor(.white).padding(36).frame(width: g.size.width*0.38, alignment: .leading).frame(maxHeight: .infinity).background(MARINO); NARANJA.frame(width: 4)
        VStack(spacing: 12) {
            Logo(alto: 120).padding(.bottom, 8)
            Text(h.t).font(.system(size: 21*ESC, weight: .semibold)).multilineTextAlignment(.center)
            if !h.p.isEmpty { Text(h.p).font(.system(size: 14*ESC)).foregroundColor(GRIS).multilineTextAlignment(.center).frame(maxWidth: 420*ESC).fixedSize(horizontal: false, vertical: true) }
            if C.paso == .preparando { ProgressView().controlSize(.small) }
            if !h.c.isEmpty { VStack(alignment: .leading, spacing: 5) { casilla(h.c[0], $a, 0); if h.c.count > 1 { VStack(alignment: .leading, spacing: 5) { casilla(h.c[1], $b, 1) }.padding(.top, 7) } }.frame(width: 300*ESC).padding(.top, 4)
                Button(h.boton, action: envia).buttonStyle(Boton(lleno: true)).padding(.top, 4) }
            HStack(spacing: 22) { switch C.paso {
                case .entrar: enlace("He olvidado la contraseña") { let c = a; pide { await $0.olvidada(c) } }
                case .antigua: enlace("Seguir sin esos datos") { pide { await $0.antigua(nil) } }
                case .ponPin: enlace("He olvidado el PIN") { if C.va.cambiado { conClave() } else { pide { await $0.ponPin(nil) } } }
                case .pin: enlace("He olvidado el PIN", conClave); enlace("Entrar con otra cuenta") { pide { $0.otraCuenta("") } }
                case .bloqueada: enlace("Entrar con mi contraseña", conClave); enlace("Entrar con otra cuenta") { pide { $0.otraCuenta("") } }
                case .recupera: enlace("No me acuerdo: empezar de cero…") { borrar = true }
                case .danada: Button("Borrar lo guardado y empezar de cero…") { borrar = true }.buttonStyle(Boton(rojo: true)); enlace("Entrar con otra cuenta") { pide { $0.otraCuenta("") } }
                default: EmptyView() } }.padding(.top, 2)
            if hecho.isEmpty { Text(error.isEmpty ? " " : error).foregroundColor(ROJO).multilineTextAlignment(.center).frame(maxWidth: 420*ESC).fixedSize(horizontal: false, vertical: true) } else { Text(hecho).foregroundColor(AZUL).multilineTextAlignment(.center).frame(maxWidth: 420*ESC).fixedSize(horizontal: false, vertical: true) }
        }.font(.system(size: 14*ESC)).disabled(espera).padding(24).frame(maxWidth: .infinity, maxHeight: .infinity) } }.onAppear(perform: prepara).onChange(of: C.paso) { _ in prepara() }
        .alert("¿Borrar lo guardado y empezar de cero?", isPresented: $borrar) { Button("Borrar todo", role: .destructive) { pide { await $0.empieza() } }; Button("Cancelar", role: .cancel) {} } message: { Text("Se borran las copias de los partes, el histórico y las cifras corregidas a mano que esta cuenta tiene en este equipo. Tus carpetas originales, tu Excel y las memorias ya guardadas no se tocan.") } }
    @ViewBuilder func casilla(_ c: (String, Int), _ v: Binding<String>, _ n: Int) -> some View {
        Text(c.0).font(.system(size: 13*ESC, weight: .semibold))
        Group { if c.1 == 0 { TextField("", text: v) } else { SecureField("", text: v) } }.textFieldStyle(.plain).padding(.horizontal, 10).padding(.vertical, 7).background(RoundedRectangle(cornerRadius: 6).fill(Color.white)).overlay(RoundedRectangle(cornerRadius: 6).stroke(foco == n ? AZUL : LINEA, lineWidth: foco == n ? 2 : 1)).font(.system(size: (c.1 == 2 ? 22 : 15)*ESC)).multilineTextAlignment(c.1 == 2 ? .center : .leading).focused($foco, equals: n).onSubmit(envia).accessibilityLabel(c.0)
            .onChange(of: v.wrappedValue) { x in guard c.1 == 2 else { return }; let y = String(x.filter { "0123456789".contains($0) }.prefix(6)); if y != x { v.wrappedValue = y } else if y.count == 6, hoja.c.count == 1, !espera { envia() } } }
    func enlace(_ t: String, _ f: @escaping () -> Void) -> some View { Button(t, action: f).buttonStyle(.plain).foregroundColor(AZUL) }
    func prepara() { a = C.paso == .entrar ? C.va.correo : ""; b = ""; error = C.va.error; hecho = ""; let n = a.isEmpty ? 0 : 1; DispatchQueue.main.async { foco = n } }
    func conClave() { let c = C.va.correo; C.olvidoPin = true; pide { $0.otraCuenta(c) } }
    func pide(_ f: @escaping @Sendable (Cuenta) async -> Respuesta) { guard !espera else { return }; espera = true; error = ""; hecho = ""
        Task { let r = await C.haz(f); espera = false; if r.paso == nil { error = r.error; hecho = r.hecho; if !r.error.isEmpty { if C.paso == .entrar { b = ""; foco = 1 } else { a = ""; b = ""; foco = 0 } } } else { prepara() } } }
    func envia() { let x = a, y = b, o = C.olvidoPin; guard !x.isEmpty, hoja.c.count < 2 || !y.isEmpty else { if hoja.c.count > 1, !x.isEmpty { foco = 1 }; return }
        switch C.paso {
        case .entrar: pide { await $0.entrar(x, y, olvidado: o) }
        case .cambiar: if x != y { error = "Las dos contraseñas no coinciden." } else { pide { await $0.cambiar(x) } }
        case .antigua: pide { await $0.antigua(x) }
        case .crearPin: if x != y { error = "Los dos PIN no coinciden." } else { pide { await $0.creaPin(x) } }
        case .ponPin: pide { await $0.ponPin(x) }
        case .pin: pide { await $0.abrePin(x) }
        case .bloqueada: pide { await $0.desbloquea(x) }
        case .recupera: pide { await $0.recupera(x) }
        default: break } } }

/// Cambiar el PIN o la contraseña de la cuenta, desde Ajustes
struct Cambio: View { @ObservedObject var C = Cerrojo.uno; var pin: Bool; var cerrar: (String) -> Void
    @State private var actual = ""; @State private var a = ""; @State private var b = ""; @State private var error = ""; @State private var espera = false
    var body: some View { VStack(alignment: .leading, spacing: 12) {
            Logo(alto: 64); Text(pin ? "Cambiar el PIN" : "Cambiar la contraseña").font(.system(size: 17*ESC, weight: .bold))
            Text(pin ? "Valdrá para todos los equipos en los que uses esta cuenta." : "Es la de tu cuenta: valdrá para todos los equipos. Los demás te pedirán que vuelvas a entrar.").foregroundColor(GRIS).fixedSize(horizontal: false, vertical: true)
            SecureField(pin ? "PIN actual" : "Contraseña actual", text: $actual); SecureField(pin ? "PIN nuevo (6 cifras)" : "Contraseña nueva (al menos \(Cuenta.MINIMO) caracteres)", text: $a); SecureField(pin ? "Repite el PIN nuevo" : "Repite la contraseña nueva", text: $b)
            if !error.isEmpty { Text(error).foregroundColor(ROJO).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 0)
            HStack { if espera { ProgressView().controlSize(.small); Text("Guardando…").foregroundColor(GRIS) }; Spacer(); Button("Cancelar") { cerrar("") }.buttonStyle(Boton()).keyboardShortcut(.cancelAction); Button("Guardar", action: guarda).buttonStyle(Boton(lleno: true)).keyboardShortcut(.defaultAction) }.disabled(espera)
        }.textFieldStyle(.roundedBorder).padding(20).font(.system(size: 13*ESC)).frame(width: 520*ESC, height: 370*ESC).background(Color.white).foregroundColor(TINTA).interactiveDismissDisabled(espera) }
    func guarda() { guard !actual.isEmpty, !a.isEmpty, !espera else { return }; if a != b { error = pin ? "Los dos PIN nuevos no coinciden." : "Las dos contraseñas nuevas no coinciden."; return }
        error = ""; espera = true; C.ocupada = true; let x = actual, y = a, p = pin
        Task { let r = await C.haz { p ? await $0.cambiaPin(x, y) : await $0.cambiaClave(x, y) }; espera = false; C.ocupada = false; C.uso(Date()); if r.paso == nil, !r.error.isEmpty { error = r.error } else { cerrar(r.hecho.isEmpty ? (p ? "PIN cambiado." : "Contraseña cambiada.") : r.hecho) } } } }

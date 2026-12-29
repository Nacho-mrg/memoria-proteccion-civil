import SwiftUI
import CryptoKit
import CommonCrypto

// Todo lo que guarda la aplicación va cifrado y autenticado (AES-GCM). En Windows, lo mismo está en windows/caja.js: cambiar los dos a la vez.
//   llave.json    dice qué caja vale y lleva su clave: cifrada con la contraseña o, si no hay contraseña, tal cual
//   caja-…/       indice, historico, datos_2026, revisados_2026, ajustes, carpetas/<id>/{ficha, lectura, 0, 1, 2…}
// Cada archivo va atado a su ruta: si se cambia, se intercambia con otro o se trae de otra caja, no se abre.
enum Caja {
    struct Llave: Codable { var caja: String; var clave: Data?; var sal: Data?; var vueltas: Int?; var envuelta: Data?; var limpiar = false }
    enum Estado { case abierta, bloqueada, danada }
    static let archivo = GUARDADO.appendingPathComponent("llave.json"), VUELTAS = 600_000, MINIMO = 8
    private static let cerrojo = NSRecursiveLock()
    private static var clave: SymmetricKey?, llave: Llave?
    static func seguido<T>(_ f: () throws -> T) rethrows -> T { cerrojo.lock(); defer { cerrojo.unlock() }; return try f() }
    static var conClave: Bool { seguido { llave?.envuelta != nil } }
    static var abierta: Bool { seguido { clave != nil } }
    static func url(_ r: String) -> URL? { seguido { llave.map { GUARDADO.appendingPathComponent($0.caja).appendingPathComponent(r) } } }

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

    // MARK: contraseña
    private static func deriva(_ c: String, _ sal: Data, _ n: Int) -> SymmetricKey {
        let p = Array(c.precomposedStringWithCanonicalMapping.utf8).map { Int8(bitPattern: $0) }, s = [UInt8](sal); var o = [UInt8](repeating: 0, count: 32)
        CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), p, p.count, s, s.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(n), &o, 32); return SymmetricKey(data: o) }
    private static func desenvuelve(_ l: Llave, _ c: String) -> SymmetricKey? {
        guard let s = l.sal, let n = l.vueltas, (1...10_000_000).contains(n), let e = l.envuelta else { return nil }
        return (try? abre(e, deriva(c, s, n), "llave " + l.caja)).map { SymmetricKey(data: $0) } }
    static func abrir(_ c: String) -> Bool { seguido { guard let l = llave, let k = desenvuelve(l, c) else { return false }; clave = k; limpiar(); return true } }
    static func vale(_ c: String) -> Bool { seguido { llave.flatMap { desenvuelve($0, c) } != nil } }
    static func bloquear() { seguido { if conClave { clave = nil } } }
    /// Pone, cambia o quita (nil) la contraseña. Siempre con una clave nueva: se vuelve a cifrar todo en otra caja y solo entonces se deja de usar la anterior.
    static func ponerClave(_ c: String?) throws { try seguido {
        guard let k = clave, let l = llave else { throw Fallo("La aplicación está bloqueada.") }
        let vieja = GUARDADO.appendingPathComponent(l.caja).resolvingSymlinksInPath()
        try estrena(c, limpiar: l.limpiar) { nueva, k2 in
            for r in archivos(vieja) { let d = try Data(contentsOf: vieja.appendingPathComponent(r)), u = nueva.appendingPathComponent(r)
                if let x = try? abre(d, k, r) { try pon(x, u, k2, r) } else { try crudo(d, u) } } }      // lo alterado sigue alterado
        limpiar() } }
    private static func archivos(_ u: URL) -> [String] {
        (FileManager.default.enumerator(atPath: u.path)?.compactMap { $0 as? String } ?? []).filter { r in var d: ObjCBool = false; return !r.split(separator: "/").contains { $0.hasPrefix(".") } && FileManager.default.fileExists(atPath: u.appendingPathComponent(r).path, isDirectory: &d) && !d.boolValue } }
    private static func estrena(_ c: String?, limpiar lim: Bool, _ llena: (URL, SymmetricKey) throws -> Void) throws {
        var l = Llave(caja: "caja-" + UUID().uuidString); let k = SymmetricKey(size: .bits256), b = k.withUnsafeBytes { Data($0) }, u = GUARDADO.appendingPathComponent(l.caja), fm = FileManager.default
        l.limpiar = lim
        do {
            try fm.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); try llena(u, k)
            let i = u.appendingPathComponent("indice"); if !fm.fileExists(atPath: i.path) { try pon(JSONEncoder().encode(Set(archivos(u.resolvingSymlinksInPath()).filter(enIndice))), i, k, "indice") }
            if let c { let s = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }; l.sal = s; l.vueltas = VUELTAS; l.envuelta = try AES.GCM.seal(b, using: deriva(c, s, VUELTAS), authenticating: Data(("llave " + l.caja).utf8)).combined! } else { l.clave = b }
            try crudo(JSONEncoder().encode(l), archivo)
        } catch { try? fm.removeItem(at: u); throw error }
        llave = l; clave = k }

    // MARK: arranque
    /// Lee la llave. Si es la primera vez, estrena la caja y mete en ella lo que guardaron sin cifrar las versiones anteriores a la 1.2.5.
    static func arrancar() throws -> Estado { try seguido {
        if FileManager.default.fileExists(atPath: archivo.path) {
            guard let l = try? JSONDecoder().decode(Llave.self, from: Data(contentsOf: archivo)), l.caja.hasPrefix("caja-"), !l.caja.contains("/"), l.clave?.count == 32 || l.envuelta != nil,
                  FileManager.default.fileExists(atPath: GUARDADO.appendingPathComponent(l.caja + "/indice").path) else { return .danada }      // también si es una llave antigua: su caja ya no está
            llave = l; if l.envuelta != nil { clave = nil; return .bloqueada }
            clave = SymmetricKey(data: l.clave!); limpiar(); return .abierta }
        let L = (try? FileManager.default.contentsOfDirectory(atPath: GUARDADO.path)) ?? []
        if !L.contains(where: suelto), L.contains(where: { $0.hasPrefix("caja-") && archivos(GUARDADO.appendingPathComponent($0).resolvingSymlinksInPath()).contains(where: enIndice) }) { return .danada }      // falta la llave
        try estrena(nil, limpiar: true, migra); limpiar(); return .abierta } }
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
        for n in (try? fm.contentsOfDirectory(atPath: GUARDADO.path)) ?? [] where (n.hasPrefix("caja-") && n != l.caja) || (l.limpiar && suelto(n)) { try? fm.removeItem(at: GUARDADO.appendingPathComponent(n)) }
        if l.limpiar { l.limpiar = false; if (try? crudo(JSONEncoder().encode(l), archivo)) != nil { llave = l } } }
    /// Contraseña olvidada o llave dañada: se borra todo lo guardado y se empieza de cero
    static func vaciar() throws { try seguido { try estrena(nil, limpiar: true) { _, _ in }; limpiar() } }
}
struct Alterado: LocalizedError { var errorDescription: String? { "Se ha modificado desde fuera de la aplicación y no se va a usar." } }

/// Estado de la aplicación para las pantallas
@MainActor final class Cerrojo: ObservableObject {
    enum Paso: Equatable { case preparando, abierta, bloqueada, danada, error(String) }
    static let uno = Cerrojo()
    @Published var paso = Paso.preparando
    @Published var conClave = false
    @Published var ocupada = false      // leyendo o guardando: no se puede bloquear a medias
    struct Opciones: Codable, Equatable { var bloqueo = 10, minimo = 0 }      // minutos sin usarla para bloquearse (0: nunca) y horas mínimas de voluntarios
    @Published var opciones = Opciones() { didSet { if opciones != oldValue, paso == .abierta, !cargando { try? Caja.escribe("ajustes", JSONEncoder().encode(opciones)) } } }
    private var cargando = false, ultima = Date(), raton = NSPoint.zero, oye: Any?, reloj: Timer?
    private func abierta() { cargando = true; opciones = (try? Caja.lee("ajustes")).flatMap { $0 }.flatMap { try? JSONDecoder().decode(Opciones.self, from: $0) } ?? Opciones(); cargando = false; ultima = Date(); vigilar(); paso = .abierta }
    // Bloqueo automático. Va por la hora del reloj: si el Mac ha estado dormido, también cuenta.
    private func vigilar() { guard reloj == nil else { return }
        oye = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .mouseMoved, .leftMouseDragged]) { [weak self] e in MainActor.assumeIsolated { self?.uso(Date()) }; return e }
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { guard let s = self else { return }; let p = NSEvent.mouseLocation, mueve = NSApp.isActive && p != s.raton; s.raton = p; if mueve || s.ocupada { s.uso(Date()) } else { s.caduca(Date()) } } }; RunLoop.main.add(t, forMode: .common); reloj = t }
    /// true si ya ha pasado el tiempo; entonces se bloquea
    @discardableResult func caduca(_ d: Date) -> Bool { guard paso == .abierta, conClave, !ocupada, opciones.bloqueo > 0, d.timeIntervalSince(ultima) >= Double(opciones.bloqueo*60) else { return false }; bloquear(); return true }
    func uso(_ d: Date) { if !caduca(d) { ultima = d } }
    func arrancar() async {
        paso = .preparando
        let r = await Task.detached { Result { try Caja.arrancar() } }.value
        switch r { case .success(.abierta): conClave = Caja.conClave; abierta(); case .success(.bloqueada): paso = .bloqueada; case .success(.danada): paso = .danada
        case .failure(let e): paso = .error(e.localizedDescription) }
        conClave = Caja.conClave }
    func abrir(_ c: String) async -> Bool { let ok = await Task.detached { Caja.abrir(c) }.value; if ok { abierta() }; return ok }
    func bloquear() { guard conClave, !ocupada else { return }; Caja.bloquear(); paso = .bloqueada }
    /// Devuelve el error, o nil si ha ido bien
    func poner(_ nueva: String?, actual: String) async -> String? {
        let hay = conClave; ocupada = true; defer { ocupada = false }
        let r: String? = await Task.detached { if hay && !Caja.vale(actual) { return "La contraseña actual no es correcta." }; do { try Caja.ponerClave(nueva); return nil } catch { return "No se ha podido cambiar: \(error.localizedDescription) Todo sigue como estaba." } }.value
        conClave = Caja.conClave; ultima = Date(); return r }
    func vaciar() async -> String? { do { try Caja.vaciar(); conClave = false; abierta(); return nil } catch { return error.localizedDescription } }
}

struct Bloqueo: View { @ObservedObject var C = Cerrojo.uno; @State var clave = ""; @State private var error = ""; @State private var mirando = false; @State private var olvido = false; @FocusState private var foco: Bool
    var body: some View {
        VStack(spacing: 14) {
            Logo(alto: 230).padding(.bottom, 10)
            switch C.paso {
            case .preparando: titulo("Abriendo…"); ProgressView().controlSize(.small); nota("La primera vez se protegen los archivos ya guardados y puede tardar unos segundos.")
            case .error(let t): titulo("No se han podido proteger los archivos guardados"); nota(t + " No se ha borrado nada."); Button("Volver a intentarlo") { Task { await C.arrancar() } }.buttonStyle(Boton(lleno: true))
            case .danada: titulo("No se puede abrir lo que hay guardado"); nota("El archivo con la llave falta, está dañado o se ha modificado desde fuera."); Button("Borrar lo guardado y empezar de cero…") { olvido = true }.buttonStyle(Boton(rojo: true))
            default:
                titulo("Escribe la contraseña")
                HStack(spacing: 10) { SecureField("Contraseña", text: $clave).textFieldStyle(.roundedBorder).frame(width: 260).focused($foco).onSubmit(entrar); Button("Entrar", action: entrar).buttonStyle(Boton(lleno: true)).disabled(clave.isEmpty || mirando) }.font(.system(size: 15*ESC))
                Button("He olvidado la contraseña") { olvido = true }.buttonStyle(.plain).foregroundColor(AZUL).padding(.top, 4)
            }
            Text(error.isEmpty ? " " : error).foregroundColor(ROJO)
        }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity).onAppear { foco = true }
        .alert("¿Borrar lo guardado y empezar de cero?", isPresented: $olvido) { Button("Borrar todo", role: .destructive) { Task { error = await C.vaciar() ?? ""; clave = "" } }; Button("Cancelar", role: .cancel) {} } message: { Text("La contraseña no se puede recuperar. Se borran las copias de los partes, el histórico y las cifras corregidas a mano. Tus carpetas originales, tu Excel y las memorias ya guardadas no se tocan.") } }
    func titulo(_ t: String) -> some View { Text(t).font(.system(size: 24*ESC, weight: .semibold)).foregroundColor(AZUL).multilineTextAlignment(.center) }
    func nota(_ t: String) -> some View { Text(t).font(.system(size: 14*ESC)).foregroundColor(GRIS).multilineTextAlignment(.center).frame(maxWidth: 480).fixedSize(horizontal: false, vertical: true) }
    func entrar() { guard !clave.isEmpty, !mirando else { return }; mirando = true; let c = clave; Task { let ok = await C.abrir(c); mirando = false; error = ok ? "" : "La contraseña no es correcta."; clave = ""; if !ok { foco = true } } } }

struct Contrasena: View { @ObservedObject var C = Cerrojo.uno; var quitar: Bool; var cerrar: () -> Void
    @State private var actual = ""; @State private var a = ""; @State private var b = ""; @State private var error = ""; @State private var espera = false
    var body: some View { let hay = C.conClave
        VStack(alignment: .leading, spacing: 12) {
            Logo(alto: 64); Text(quitar ? "Quitar la contraseña" : hay ? "Cambiar la contraseña" : "Poner una contraseña").font(.system(size: 17*ESC, weight: .bold))
            Text(quitar ? "La aplicación se abrirá sin preguntar. Los archivos seguirán cifrados, pero la clave quedará guardada en este Mac." : "Se pedirá cada vez que se abra la aplicación. Apúntala en un sitio seguro: si se olvida, no se puede recuperar y habrá que volver a meter las carpetas y el histórico.").foregroundColor(GRIS).fixedSize(horizontal: false, vertical: true)
            if hay { SecureField("Contraseña actual", text: $actual) }
            if !quitar { SecureField("Contraseña nueva (al menos \(Caja.MINIMO) caracteres)", text: $a); SecureField("Repite la contraseña nueva", text: $b) }
            if !error.isEmpty { Text(error).foregroundColor(ROJO).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 0)
            HStack { if espera { ProgressView().controlSize(.small); Text("Volviendo a cifrar los archivos…").foregroundColor(GRIS) }; Spacer(); Button("Cancelar", action: cerrar).buttonStyle(Boton()).keyboardShortcut(.cancelAction); Button(quitar ? "Quitar" : "Guardar", action: guarda).buttonStyle(Boton(lleno: true)).keyboardShortcut(.defaultAction) }.disabled(espera)
        }.textFieldStyle(.roundedBorder).padding(20).font(.system(size: 13*ESC)).frame(width: 520*ESC, height: (370)*ESC).background(Color.white).foregroundColor(TINTA).interactiveDismissDisabled(espera) }
    func guarda() {
        if !quitar { if a.count < Caja.MINIMO { error = "La contraseña nueva tiene que tener al menos \(Caja.MINIMO) caracteres."; return }; if a != b { error = "Las dos contraseñas nuevas no coinciden."; return } }
        error = ""; espera = true; let n = quitar ? nil : a; Task { let e = await C.poner(n, actual: actual); espera = false; if let e { error = e } else { cerrar() } } } }

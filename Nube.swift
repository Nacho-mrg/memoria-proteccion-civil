import Foundation
import CryptoKit

// Lo que se guarda en Firebase (Realtime Database): permisos, centro de formación y copia cifrada de partes e histórico. En Windows, windows/nube.js: cambiar los dos a la vez.
// Quién puede leer y escribir cada cosa lo deciden las reglas (recursos/reglas-firebase.json), no la aplicación. El reparto de los datos está explicado en nube.js.
struct Acceso: Codable, Equatable { var uid = "", admin = false, partes = false, formacion = false, cursos = false, copia = false; var notas: Bool? = nil, altas: Bool? = nil, inventario: Bool? = nil, editaInv: Bool? = nil, pedidos: Bool? = nil, gestor: Bool? = nil, error: String? = nil, sinRed: Bool? = nil }
struct Persona: Identifiable, Equatable { var uid: String, correo: String, visto: Double?, yo: Bool, partes: Bool, formacion: Bool, cursos: Bool, notas: Bool, altas = false, inventario = false, editaInv = false, pedidos = false, todos = false, gestor = false, admin = false, bloqueo = Preso.no; enum Preso { case no, si, libre }; var id: String { uid }; static let NUEVA = Persona(uid: "", correo: "", visto: nil, yo: false, partes: false, formacion: true, cursos: false, notas: false); var algo: Bool { todos || partes || formacion || cursos || notas || altas || inventario || editaInv || pedidos || gestor } }
struct Material: Identifiable, Equatable { var id: String, nombre: String, bytes: Int }
struct Tema: Identifiable, Equatable { var id: String, mes: String, titulo: String, creado: Double, preguntas: Int, hecho: Bool, archivos: [Material], tipo = "", oculto = false }
/// Asignaturas y años. Sanitaria y Emergencias son fijas: los temas sin tipo son sanitarios
struct Asignatura: Identifiable, Equatable { var id: String, nombre: String; var propia: Bool { !["", "emergencias"].contains(id) }; var de: String { id == "" ? "sanitaria" : id == "emergencias" ? "de emergencias" : "de \(nombre)" } }
struct Plan: Equatable { var asignaturas = [Asignatura(id: "", nombre: "Sanitaria"), Asignatura(id: "emergencias", nombre: "Emergencias")], anios: [Int] = [] }
struct Pregunta: Codable, Equatable { var p: String, r: [String] }
struct Borrador: Equatable, Identifiable { var id = UUID(), p = "", r = ["", "", ""], ok = -1 }
struct Examen { var preguntas: [Pregunta] = [], soluciones: [Int]?, respuestas: [Int]?, bloqueado = false }
/// Lo que ha contestado una persona. fallos: número de cada pregunta mal contestada
struct Resultado: Identifiable { var id: String, correo: String, fecha: Double, respuestas: [Int], fallos: [Int], total: Int; var aciertos: Int { total - fallos.count }; var nota: Double { 10*Double(aciertos)/Double(max(1, total)) } }
struct Grupo: Identifiable { var tema: Tema, preguntas: [Pregunta], soluciones: [Int], lista: [Resultado]; var id: String { tema.id } }
enum Sobra: Hashable { case archivo(String, String), copia(String, String) }
struct Manifiesto: Codable { struct A: Codable { var ruta: String, sha: String, bytes: Int }; var tipo: String, nombre: String, anio: Int?, fecha: String, archivos: [A] }
struct Copia: Identifiable { var uid: String, idc: String, correo: String, m: Manifiesto?; var id: String { uid + "/" + idc }; var bytes: Int { m?.archivos.reduce(0) { $0 + $1.bytes } ?? 0 } }
struct EstadoCopia { var activa = false, clave = false, formacion = 0, partes = 0, comun = 0; var total: Int { formacion + partes + comun } }

/// Cifrado de la copia: X25519 y AES-GCM, igual que en Windows. El código que se apunta es la propia clave con dos bytes de comprobación
enum Sello {
    typealias Privada = Curve25519.KeyAgreement.PrivateKey; typealias Publica = Curve25519.KeyAgreement.PublicKey
    private static func mezcla(_ a: Privada, _ b: Publica, _ sal: Data) throws -> SymmetricKey { try a.sharedSecretFromKeyAgreement(with: b).hkdfDerivedSymmetricKey(using: SHA256.self, salt: sal, sharedInfo: Data("memoria-copia".utf8), outputByteCount: 32) }
    static func sella(_ d: Data, _ p: Publica, _ que: String) throws -> Data { let e = Privada(), ep = e.publicKey.rawRepresentation; return try ep + AES.GCM.seal(d, using: mezcla(e, p, ep + p.rawRepresentation), authenticating: Data(que.utf8)).combined! }
    static func abre(_ b: Data, _ k: Privada, _ que: String) throws -> Data { let b = Data(b); guard b.count > 60 else { throw Fallo("La copia está dañada.") }; let ep = Data(b.prefix(32))
        do { return try AES.GCM.open(AES.GCM.SealedBox(combined: Data(b.dropFirst(32))), using: mezcla(k, Publica(rawRepresentation: ep), ep + k.publicKey.rawRepresentation), authenticating: Data(que.utf8)) } catch { throw Fallo("La copia está dañada o es de otra clave.") } }
    private static let B32 = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
    static func codigo(_ k: Privada) -> String { let p = k.rawRepresentation, b = p + Data(SHA256.hash(data: p)).prefix(2); var n = 0, v = 0, o: [Character] = []
        for x in b { v = v << 8 | Int(x); n += 8; while n >= 5 { o.append(B32[v >> (n-5) & 31]); n -= 5; v &= (1 << n) - 1 } }; if n > 0 { o.append(B32[v << (5-n) & 31]) }
        return stride(from: 0, to: o.count, by: 5).map { String(o[$0..<min($0+5, o.count)]) }.joined(separator: "-") }
    static func lee(_ c: String) -> Privada? { var n = 0, v = 0, o = Data(); for x in c.uppercased() where !x.isWhitespace && x != "-" { guard let i = B32.firstIndex(of: x) else { return nil }; v = v << 5 | i; n += 5; if n >= 8 { o.append(UInt8(v >> (n-8) & 255)); n -= 8; v &= (1 << n) - 1 } }
        guard o.count == 34, Data(SHA256.hash(data: o.prefix(32))).prefix(2) == o.suffix(2) else { return nil }; return try? Privada(rawRepresentation: o.prefix(32)) }
}
func sha256(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
/// Nombre de archivo sin rutas ni caracteres raros
func limpiaNombre(_ n: String) -> String { var b = n.replacingOccurrences(of: "\\", with: "/").split(separator: "/").last.map(String.init) ?? ""; b = String(b.map { "<>:\"|?*".contains($0) || ($0.asciiValue ?? 32) < 32 ? "_" : $0 }); if b.hasPrefix(".") { b = "_" + b.drop { $0 == "." } }; return b.isEmpty ? "archivo" : String(b.suffix(150)) }

final class Nube: @unchecked Sendable {
    struct Malo: LocalizedError { var texto: String; var negado = false; var red = false; var errorDescription: String? { texto } }
    static let TROZO = 6_000_000, MAXIMO = 60_000_000, CUPO = 1_000_000_000, AVISO = 600_000_000, SIN = "No tienes permiso para hacer esto.", REGLAS = "Firebase no lo acepta. El administrador tiene que poner antes las reglas de esta versión.", RED = "No se ha podido conectar. Comprueba la conexión a internet."
    static let EXTENSIONES = ["pdf", "doc", "docx", "ppt", "pptx", "xls", "xlsx", "odt", "odp", "ods", "txt", "jpg", "jpeg", "png"], TEMPORAL = FileManager.default.temporaryDirectory.appendingPathComponent("memoria-formacion")
    let cuenta: Cuenta; private let cerrojo = NSLock(); private var marcha = false, yo = Acceso()
    init(_ c: Cuenta) { cuenta = c }
    private func conCerrojo<T>(_ f: () -> T) -> T { cerrojo.lock(); defer { cerrojo.unlock() }; return f() }
    var mio: Acceso { conCerrojo { yo } }
    func uid() throws -> String { guard Caja.abierta, let u = Caja.uid else { throw Malo(texto: "La aplicación está bloqueada.") }; return u }
    static func vale(_ i: String) -> Bool { Caja.uidBueno(i) }
    @discardableResult private func id(_ i: String) throws -> String { guard Self.vale(i) else { throw Malo(texto: "Identificador desconocido.") }; return i }
    static func nuevoId() -> String { SymmetricKey(size: .bits256).withUnsafeBytes { $0.prefix(9).map { String(format: "%02x", $0) }.joined() } }
    static let YANO = "Este test ya no está disponible. Pulsa «Recargar»."
    static let HORA: [String: Any] = [".sv": "timestamp"]

    @discardableResult func llama(_ metodo: String, _ ruta: String, _ x: Any? = nil, _ plazo: Double = 20) async throws -> Any? {
        let t = try await cuenta.permiso(), ok = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._")); guard let u = URL(string: "\(cuenta.datos)/\(ruta).json?auth=\(t.addingPercentEncoding(withAllowedCharacters: ok) ?? "")") else { throw Malo(texto: "Dirección desconocida.") }
        var q = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: plazo); q.httpMethod = metodo; if let x { q.httpBody = try JSONSerialization.data(withJSONObject: x, options: .fragmentsAllowed); q.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let z = URLSession(configuration: .ephemeral); defer { z.finishTasksAndInvalidate() }; guard let (d, r) = try? await z.data(for: q), let n = (r as? HTTPURLResponse)?.statusCode else { throw Malo(texto: Self.RED, red: true) }
        if n == 401 || n == 403 { throw Malo(texto: Self.SIN, negado: true) }; if n != 200 { throw Malo(texto: n == 400 ? "Firebase no ha aceptado los datos." : "Firebase ha respondido con un error (\(n)). Vuelve a probar en un rato.", red: n >= 500) }
        guard let j = try? JSONSerialization.jsonObject(with: d, options: .fragmentsAllowed) else { throw Malo(texto: Self.RED, red: true) }; return j is NSNull ? nil : j }
    typealias D = [String: Any]
    func lee(_ r: String) async throws -> Any? { try await llama("GET", r) }
    func mapa(_ r: String) async throws -> D { try await lee(r) as? D ?? [:] }
    /// Lo mismo, pero sin error si no hay permiso
    func si(_ r: String) async throws -> (Bool, Any?) { do { return (true, try await lee(r)) } catch let e as Malo where e.negado { return (false, nil) } }
    func junto(_ x: D) async throws { try await llama("PATCH", "", x) }
    func n(_ x: Any?) -> Double? { (x as? NSNumber)?.doubleValue }
    func trozos(_ b: Data) -> [String] { stride(from: 0, to: b.count, by: Self.TROZO).map { b.subdata(in: $0..<min($0 + Self.TROZO, b.count)).base64EncodedString() } }
    private static func json<T: Encodable>(_ x: T) -> String { (try? JSONEncoder().encode(x)).map { String(decoding: $0, as: UTF8.self) } ?? "" }
    private static func de<T: Decodable>(_ s: Any?, _ t: T.Type) -> T? { (s as? String).flatMap { try? JSONDecoder().decode(t, from: Data($0.utf8)) } }

    // MARK: permisos. Sin conexión valen los últimos que se comprobaron
    func acceso() async -> Acceso { let u = Caja.uid ?? ""
        do { _ = try uid(); let (propio, x) = try await si("accesos/\(u)"); guard propio else { throw Malo(texto: "El administrador todavía no ha puesto en Firebase las reglas de esta versión.") }; let (admin, a) = try await si("admin"), y = x as? D ?? [:]
            let ficha: D = ["correo": Caja.correo.lowercased(), "visto": Self.HORA]; do { try await llama("PUT", "personas/\(u)", admin ? ficha.merging(["admin": true]) { a, _ in a } : ficha) } catch let e as Malo where !e.red { if admin { do { try await llama("PUT", "personas/\(u)", ficha) } catch let e as Malo where !e.red {} } }
            cuenta.prepara()
            // «todos» y «gestor» valen por cualquier permiso, también por los que se añadan: en las reglas, igual
            let t = admin || y["todos"] as? Bool == true || y["gestor"] as? Bool == true, si = { (k: String) in t || y[k] as? Bool == true }
            let r = Acceso(uid: u, admin: admin, partes: si("partes"), formacion: si("formacion") || si("cursos") || si("notas"), cursos: si("cursos"), copia: (a as? D)?["publica"] != nil, notas: si("notas"), altas: si("altas"), inventario: si("inventario") || si("editaInv"), editaInv: si("editaInv"), pedidos: si("pedidos"), gestor: admin || y["gestor"] as? Bool == true)
            conCerrojo { yo = r }; if Caja.uid == u { try Caja.escribe("acceso", JSONEncoder().encode(r)); if !r.partes { olvida() }; if r.inventario != true { for c in Clase.allCases { Caja.borra(c.copia) } } }; return r
        } catch { if (error as? Malo)?.red == true || (error as? Cuenta.Malo)?.red == true, var g = (try? Caja.lee("acceso")).flatMap({ $0 }).flatMap({ try? JSONDecoder().decode(Acceso.self, from: $0) }), g.uid == u { conCerrojo { yo = g }; g.sinRed = true; return g }
            return Acceso(uid: u, error: error.localizedDescription) } }
    /// Equipos que han gastado los intentos del PIN. Desbloqueado vale un día; lo hacen cumplir las reglas
    private func presos(_ x: Any?) -> (todos: Int, si: [String]) { let l = (x as? D ?? [:]).filter { ($0.value as? D)?["fecha"] != nil }; return (l.count, l.filter { !((n(($0.value as? D)?["libre"]) ?? 0) > Date().timeIntervalSince1970*1000 - 864e5) }.map(\.key)) }
    func desbloquea(_ u: String) async throws { let l = presos(try await lee("bloqueos/\(id(u))")).si; if l.isEmpty { throw Malo(texto: "Ya no está bloqueada. Pulsa «Recargar».") }
        do { try await junto(Dictionary(uniqueKeysWithValues: l.map { ("bloqueos/\(u)/\($0)/libre", Self.HORA as Any) })) } catch let e as Malo where e.negado && !mio.admin { throw Malo(texto: "Esa cuenta solo la desbloquea el administrador.") } }
    func gente() async throws -> [Persona] { let q = try await si("bloqueos").1 as? D ?? [:];  let p = try await mapa("personas"), a = try await mapa("accesos"), u = try uid(); var z: [String: String] = [:]; for case let x as D in (try await si("altas").1 as? D ?? [:]).values { if let i = x["uid"] as? String, Self.vale(i) { z[i] = x["correo"] as? String } }
        return Set(p.keys).union(a.keys).union(z.keys).filter { (p[$0] as? D)?["baja"] as? Bool != true }.map { i in let x = p[i] as? D, y = a[i] as? D ?? [:]; return Persona(uid: i, correo: x?["correo"] as? String ?? z[i] ?? i, visto: n(x?["visto"]), yo: i == u, partes: y["partes"] as? Bool ?? false, formacion: y["formacion"] as? Bool ?? false, cursos: y["cursos"] as? Bool ?? false, notas: y["notas"] as? Bool ?? false, altas: y["altas"] as? Bool ?? false, inventario: y["inventario"] as? Bool ?? false, editaInv: y["editaInv"] as? Bool ?? false, pedidos: y["pedidos"] as? Bool ?? false, todos: y["todos"] as? Bool ?? false, gestor: y["gestor"] as? Bool ?? false, admin: x?["admin"] as? Bool ?? false, bloqueo: { $0.si.isEmpty ? $0.todos > 0 ? .libre : .no : .si }(presos(q[i]))) }.sorted { $0.correo < $1.correo } }
    func ponAcceso(_ p: Persona) async throws { var x = ["partes": p.partes, "formacion": p.formacion, "cursos": p.cursos]; if p.notas { x["notas"] = true }; if p.altas { x["altas"] = true }; if p.inventario { x["inventario"] = true }; if p.editaInv { x["editaInv"] = true }; if p.pedidos { x["pedidos"] = true }; if p.todos { x["todos"] = true }; if p.gestor { x["gestor"] = true }
        do { try await llama("PUT", "accesos/\(id(p.uid))", x) } catch let e as Malo where e.negado && (mio.admin ? p.notas || p.altas || p.inventario || p.editaInv || p.pedidos || p.todos || p.gestor : mio.gestor == true) { throw Malo(texto: mio.admin ? Self.REGLAS : "Los permisos de esa persona solo los cambia el administrador.") } }

    // MARK: formación
    func ocupado() async throws -> (formacion: Int, partes: Int, comun: Int) { let t = try await si("temas").1 as? D ?? [:], s = try await si("subidos").1 as? D ?? [:], c = try await si("comun/subidos").1 as? D ?? [:]
        let f = t.values.reduce(0.0) { r, x in r + (((x as? D)?["archivos"] as? D)?.values.reduce(0.0) { $0 + (n(($1 as? D)?["bytes"]) ?? 0) } ?? 0) }, suma = { (l: D) in l.values.reduce(0.0) { $0 + (self.n(($1 as? D)?["bytes"]) ?? 0) } }; return (Int((f*1.34).rounded()), Int((suma(s)*1.34).rounded()), Int((suma(c)*1.34).rounded())) }
    func cabe(_ b: Int) async throws { let o = try await ocupado(); if Double(o.formacion + o.partes + o.comun) + Double(b)*1.34 > Double(Self.CUPO)*0.95 { throw Malo(texto: "No queda sitio en Firebase para esto. El plan gratuito llega a 1 GB.") } }
    func temas() async throws -> [Tema] { let u = try uid(), t = try await mapa("temas"), m = try await mapa("resultados/\(u)")
        return t.compactMap { i, v in guard Self.vale(i), let x = v as? D, let mes = x["mes"] as? String, mes.hay(#"^20\d\d-(0[1-9]|1[0-2])$"#), let ti = x["titulo"] as? String else { return nil }
            let a = (x["archivos"] as? D ?? [:]).compactMap { k, y -> Material? in guard Self.vale(k), let y = y as? D, let nom = y["nombre"] as? String else { return nil }; return Material(id: k, nombre: limpiaNombre(nom), bytes: Int(n(y["bytes"]) ?? 0)) }.sorted { $0.nombre.localizedStandardCompare($1.nombre) == .orderedAscending }
            let oculto = x["oculto"] as? Bool == true, ve = !oculto || mio.cursos || mio.notas == true || m[i] != nil
            return Tema(id: i, mes: mes, titulo: ti, creado: n(x["creado"]) ?? 0, preguntas: ve ? Int(n(x["preguntas"]) ?? 0) : 0, hecho: m[i] != nil, archivos: a, tipo: x["tipo"] as? String ?? "", oculto: oculto) }.sorted { $0.creado < $1.creado } }
    private func titulo(_ t: String) throws -> String { let t = String(t.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)); if t.isEmpty { throw Malo(texto: "Escribe el nombre del tema.") }; return t }
    private func escribe(_ r: String, _ x: Any) async throws { do { try await llama("PUT", r, x) } catch let e as Malo where e.negado && mio.cursos { throw Malo(texto: Self.REGLAS) } }
    func plan() async throws -> Plan { let x: D; do { x = try await mapa("catalogo") } catch let e as Malo where e.negado && mio.formacion { throw Malo(texto: Self.REGLAS) }
        var p = Plan(); p.asignaturas += (x["asignaturas"] as? D ?? [:]).compactMap { i, v in Self.vale(i) ? (v as? String).map { Asignatura(id: i, nombre: $0) } : nil }.sorted { $0.nombre.localizedStandardCompare($1.nombre) == .orderedAscending }; p.anios = (x["anios"] as? D ?? [:]).keys.compactMap { Int($0) }.filter { $0 > 2000 }; return p }
    func ponAsignatura(_ i: String, _ t: String) async throws { let t = String(t.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60)); if t.isEmpty { throw Malo(texto: "Escribe el nombre de la asignatura.") }
        if try await plan().asignaturas.contains(where: { $0.id != i && $0.nombre.compare(t, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) { throw Malo(texto: "Ya hay una asignatura «\(t)».") }; try await escribe("catalogo/asignaturas/\(id(i.isEmpty ? Self.nuevoId() : i))", t) }
    func quitaAsignatura(_ i: String) async throws { try id(i); if try await mapa("temas").values.contains(where: { ($0 as? D)?["tipo"] as? String == i }) { throw Malo(texto: "Esa asignatura tiene temas. Bórralos antes de quitarla.") }; try await escribe("catalogo/asignaturas/\(i)", NSNull()) }
    func ponAnio(_ a: Int, _ si: Bool) async throws { guard 2000...2099 ~= a else { throw Malo(texto: "Año desconocido.") }; try await escribe("catalogo/anios/\(a)", si ? true : NSNull()) }
    @discardableResult func creaTema(_ mes: String, _ t: String, tipo: String = "") async throws -> String { let i = Self.nuevoId(); var x: D = ["mes": mes, "titulo": try titulo(t), "autor": try uid(), "creado": Int(Date().timeIntervalSince1970*1000)]; if !tipo.isEmpty { x["tipo"] = tipo }; try await llama("PUT", "temas/\(i)", x); return i }
    func cambiaTema(_ i: String, _ t: String) async throws { try await llama("PUT", "temas/\(id(i))/titulo", titulo(t)) }
    /// Oculto: nadie lo ve ni lo puede hacer hasta que se muestre otra vez. Lo hacen cumplir las reglas
    func ocultaTest(_ i: String, _ si: Bool) async throws { try id(i); do { try await llama("PUT", "temas/\(i)/oculto", si ? true : NSNull()) } catch let e as Malo where e.negado && mio.cursos { throw Malo(texto: Self.REGLAS) } }
    /// Quien sube cursos no puede leer las notas: las quita a ciegas, a todas las personas que han entrado alguna vez
    private func sinRespuestas(_ i: String) async throws -> D { let (ve, r) = try await si("resultados"), l = ve ? (r as? D ?? [:]).filter { ($0.value as? D)?[i] != nil }.map(\.key) : Array((try await si("personas").1 as? D ?? [:]).keys); var x: D = ["respondidos/\(i)": NSNull()]; for u in l { x["resultados/\(u)/\(i)"] = NSNull() }; return x }
    private func quita(_ x: D) async throws { do { try await junto(x) } catch let e as Malo where e.negado && mio.cursos { throw Malo(texto: Self.REGLAS) } }
    /// El test con sus notas; el tema y el material se quedan
    func borraTest(_ i: String) async throws { try id(i); try await quita(["preguntas/\(i)": NSNull(), "soluciones/\(i)": NSNull(), "temas/\(i)/preguntas": 0, "temas/\(i)/oculto": NSNull()].merging(try await sinRespuestas(i)) { a, _ in a }) }
    func borraTema(_ i: String) async throws { try id(i); var x: D = [:]; for k in ["temas", "archivos", "preguntas", "soluciones"] { x["\(k)/\(i)"] = NSNull() }; x.merge(try await sinRespuestas(i)) { a, _ in a }; try await quita(x) }
    func subeArchivo(_ i: String, _ u: URL, _ avance: @escaping @Sendable (String, Double) -> Void = { _, _ in }) async throws { try id(i); let nom = limpiaNombre(u.lastPathComponent.precomposedStringWithCanonicalMapping)
        guard Self.EXTENSIONES.contains(u.pathExtension.lowercased()) else { throw Malo(texto: "«\(nom)» no se puede subir. Valen PDF, Word, PowerPoint, Excel, OpenDocument, texto e imágenes.") }
        let t = try u.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0; if t > Self.MAXIMO { throw Malo(texto: "«\(nom)» ocupa más de 60 MB.") }; if t == 0 { throw Malo(texto: "«\(nom)» está vacío.") }; try await cabe(t)
        let b = try Data(contentsOf: u), a = Self.nuevoId(), l = trozos(b)
        do { for (k, x) in l.enumerated() { avance(nom, Double(k)/Double(l.count)); try await llama("PUT", "archivos/\(i)/\(a)/\(k)", x, 180) }; try await llama("PUT", "temas/\(i)/archivos/\(a)", ["nombre": nom, "bytes": b.count, "sha": sha256(b), "trozos": l.count] as D) } catch { try? await llama("PUT", "archivos/\(i)/\(a)", NSNull()); throw error } }
    func borraArchivo(_ i: String, _ a: String) async throws { try await junto(["temas/\(id(i))/archivos/\(id(a))": NSNull(), "archivos/\(i)/\(a)": NSNull()]) }
    private func cuerpo(_ i: String, _ a: String) async throws -> (String, Data) { guard let f = try await lee("temas/\(id(i))/archivos/\(id(a))") as? D, let nom = (f["nombre"] as? String).map(limpiaNombre) else { throw Malo(texto: "Ese archivo ya no está.") }
        guard Self.EXTENSIONES.contains((nom as NSString).pathExtension.lowercased()) else { throw Malo(texto: "Ese tipo de archivo no se abre desde aquí.") }
        var b = Data(); for k in 0..<max(0, min(100, Int(n(f["trozos"]) ?? 0))) { guard let s = try await llama("GET", "archivos/\(i)/\(a)/\(k)", nil, 180) as? String, let x = Data(base64Encoded: s) else { break }; b += x }
        guard sha256(b) == f["sha"] as? String else { throw Malo(texto: "El archivo ha llegado dañado. Vuelve a probar.") }; return (nom, b) }
    func apuntes(_ i: String, _ a: String) async throws -> [Bloque] { try LectorWord.lee(await cuerpo(i, a).1) }
    func bajaArchivo(_ i: String, _ a: String) async throws -> URL { let (nom, b) = try await cuerpo(i, a), d = Self.TEMPORAL.appendingPathComponent(a), p = d.appendingPathComponent(nom); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); try b.write(to: p); return p }

    // MARK: test. Las respuestas correctas no se pueden leer hasta haberlo hecho
    func test(_ i: String) async throws -> Examen { try id(i); let u = try uid(), (ve, p) = try await si("preguntas/\(i)"); if !ve { throw Malo(texto: Self.YANO) }; let s = try await si("soluciones/\(i)").1, r = try await lee("resultados/\(u)/\(i)") as? D, b = mio.cursos ? try await si("respondidos/\(i)").1 != nil : false
        return Examen(preguntas: Self.de(p, [Pregunta].self) ?? [], soluciones: Self.de(s, [Int].self), respuestas: Self.de(r?["respuestas"], [Int].self), bloqueado: b) }
    func guardaTest(_ i: String, _ l: [Borrador]) async throws { try id(i); let q = try l.enumerated().map { k, x -> Pregunta in let p = x.p.trimmingCharacters(in: .whitespacesAndNewlines), r = x.r.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if p.isEmpty { throw Malo(texto: "Falta el texto de la pregunta \(k+1).") }; if r.count < 2 || r.contains("") { throw Malo(texto: "La pregunta \(k+1) tiene respuestas vacías.") }; if Set(r).count < r.count { throw Malo(texto: "La pregunta \(k+1) tiene dos respuestas iguales.") }; if !r.indices.contains(x.ok) { throw Malo(texto: "Marca la respuesta correcta de la pregunta \(k+1).") }; return Pregunta(p: p, r: r) }
        if try await si("respondidos/\(i)").1 != nil { throw Malo(texto: "Ya hay quien ha hecho este test. Para cambiarlo, borra antes el test y créalo de nuevo.") }
        try await junto(["preguntas/\(i)": q.isEmpty ? NSNull() : Self.json(q), "soluciones/\(i)": q.isEmpty ? NSNull() : Self.json(l.map(\.ok)), "temas/\(i)/preguntas": q.count]) }
    func enviaTest(_ i: String, _ r: [Int]) async throws -> Examen { let t = try await test(i); if t.respuestas != nil { throw Malo(texto: "Ya habías hecho este test.") }
        guard r.count == t.preguntas.count, zip(r, t.preguntas).allSatisfy({ $1.r.indices.contains($0) }) else { throw Malo(texto: "El test ha cambiado o falta alguna respuesta. Vuelve a abrirlo.") }
        do { try await junto(["resultados/\(uid())/\(i)": ["respuestas": Self.json(r), "fecha": Self.HORA] as D, "respondidos/\(i)": true]) } catch let e as Malo where e.negado { throw Malo(texto: Self.YANO) }; return try await test(i) }
    func resultados(_ l: [Tema]) async throws -> [Grupo] { let r = try await mapa("resultados"), p = try await mapa("personas"); var o: [Grupo] = []
        for t in l { try id(t.id); let q = Self.de(try await lee("preguntas/\(t.id)"), [Pregunta].self) ?? [], ok = Self.de(try await lee("soluciones/\(t.id)"), [Int].self) ?? []
            o.append(Grupo(tema: t, preguntas: q, soluciones: ok, lista: r.compactMap { u, l in guard let x = (l as? D)?[t.id] as? D else { return nil }; let y = Self.de(x["respuestas"], [Int].self) ?? []; return Resultado(id: u, correo: (p[u] as? D)?["correo"] as? String ?? u, fecha: n(x["fecha"]) ?? 0, respuestas: y, fallos: ok.indices.filter { !y.indices.contains($0) || y[$0] != ok[$0] }.map { $0 + 1 }, total: ok.count) }.sorted { $0.correo < $1.correo })) }
        return o }
    func reinicia(_ i: String) async throws { try await junto(sinRespuestas(id(i))) }

    // MARK: copia cifrada de partes e histórico
    private struct Clave: Codable { var privada: Data }
    private func privada() -> Sello.Privada? { (try? Caja.lee("copia")).flatMap { $0 }.flatMap { try? JSONDecoder().decode(Clave.self, from: $0) }.flatMap { try? Sello.Privada(rawRepresentation: $0.privada) } }
    private func exige() throws -> Sello.Privada { guard let k = privada() else { throw Malo(texto: "Escribe antes la clave de la copia.") }; return k }
    private func publica() async throws -> Sello.Publica? { (try await lee("admin/publica") as? String).flatMap { Data(base64Encoded: $0) }.flatMap { try? Sello.Publica(rawRepresentation: $0) } }
    private func guarda(_ k: Sello.Privada) throws { try Caja.escribe("copia", JSONEncoder().encode(Clave(privada: k.rawRepresentation))) }
    func copia() async throws -> EstadoCopia { let p = try await publica(), o = try await ocupado(); return EstadoCopia(activa: p != nil, clave: p != nil && privada()?.publicKey.rawRepresentation == p?.rawRepresentation, formacion: o.formacion, partes: o.partes, comun: o.comun) }
    func activaCopia() async throws -> String { if try await publica() != nil { throw Malo(texto: "La copia ya está activada.") }; let k = Sello.Privada(); try guarda(k); try await llama("PUT", "admin/publica", k.publicKey.rawRepresentation.base64EncodedString()); return Sello.codigo(k) }
    func verClave() throws -> String { Sello.codigo(try exige()) }
    func meteClave(_ c: String) async throws { let p = try await publica(); guard let k = Sello.lee(c), let p, k.publicKey.rawRepresentation == p.rawRepresentation else { throw Malo(texto: "Esa no es la clave de la copia.") }; try guarda(k) }
    private struct Subidas: Codable { var clave: String, carpetas: [String: Bool] = [:], historico: String? = nil }
    struct Excel: Codable { var nombre: String, fecha: String }
    private struct Corte: Error {}
    private func sube(_ b: Data, _ p: Sello.Publica, _ hay: inout Set<String>) async throws -> String { let h = sha256(b); if hay.contains(h) { return h }; try await cabe(b.count); let l = trozos(try Sello.sella(b, p, "parte " + h))
        do { for (k, x) in l.enumerated() { try await llama("PUT", "partes/\(h)/\(k)", x, 180) }; try await llama("PUT", "subidos/\(h)", ["bytes": b.count, "fecha": Int(Date().timeIntervalSince1970*1000)]) } catch let e as Malo where e.negado { if try await lee("subidos/\(h)") == nil { throw e } }      // si otro equipo acaba de subir ese mismo parte, vale el suyo
        hay.insert(h); return h }
    /// Sube lo que falte. Se puede cortar en cualquier momento: la próxima vez sigue por donde iba
    /// true si ya había una subida en marcha y hay que volver a probar luego
    @discardableResult func sincroniza(_ avance: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) async throws -> Bool { guard mio.partes else { return false }; guard conCerrojo({ let v = marcha; marcha = true; return !v }) else { return true }; defer { conCerrojo { marcha = false } }
        let u = try uid(); func mismo() throws { if Caja.uid != u || !Caja.abierta { throw Corte() } }
        do { guard let p = try await publica() else { return false }; let c = p.rawRepresentation.base64EncodedString(); var g = (try Caja.lee("subidas")).flatMap { try? JSONDecoder().decode(Subidas.self, from: $0) } ?? Subidas(clave: c); if g.clave != c { g = Subidas(clave: c) }
            let falta = Almacen.lista().filter { g.carpetas[$0.id] == nil && ($0.nube == nil || $0.propia == true) }, x = try Caja.lee("excel"), hx = x.map(sha256), total = falta.reduce(0) { $0 + ($1.archivos?.count ?? 0) } + (hx != nil && hx != g.historico ? 1 : 0); if total == 0 { return false }
            var hay = Set(try await mapa("subidos").keys), k = 0; let iso = ISO8601DateFormatter()
            func manda(_ m: Manifiesto, _ i: String) async throws { try mismo(); try await llama("PUT", "carpetas/\(u)/\(i)", Sello.sella(JSONEncoder().encode(m), p, "carpeta \(u)/\(i)").base64EncodedString(), 180); try mismo() }
            for f in falta { var l: [Manifiesto.A] = []; for (j, r) in (f.archivos ?? []).enumerated() { try mismo(); guard let b = try Caja.lee(Almacen.ruta(f, "\(j)")) else { throw Alterado() }; l.append(.init(ruta: r, sha: try await sube(b, p, &hay), bytes: b.count)); k += 1; avance(k, total) }
                try await manda(Manifiesto(tipo: "partes", nombre: f.nombre, anio: f.anio, fecha: iso.string(from: f.fecha), archivos: l), String(sha256(Data(f.origen.utf8)).prefix(24))); g.carpetas[f.id] = true; try Caja.escribe("subidas", JSONEncoder().encode(g)) }
            if let x, let hx, hx != g.historico { try mismo(); let e = (try Caja.lee("excelNombre")).flatMap { try? JSONDecoder().decode(Excel.self, from: $0) } ?? Excel(nombre: "historico.xlsx", fecha: iso.string(from: Date())); _ = try await sube(x, p, &hay)
                try await manda(Manifiesto(tipo: "historico", nombre: e.nombre, anio: nil, fecha: e.fecha, archivos: [.init(ruta: e.nombre, sha: hx, bytes: x.count)]), "h" + hx.prefix(23)); g.historico = hx; try Caja.escribe("subidas", JSONEncoder().encode(g)); k += 1; avance(k, total) }
        } catch is Corte {} catch { if Caja.abierta, Caja.uid == u { throw error } }; return false }
    func copias() async throws -> [Copia] { let k = try exige(), c = try await mapa("carpetas"), p = try await mapa("personas")
        return c.flatMap { u, l in (l as? D ?? [:]).map { i, t in Copia(uid: u, idc: i, correo: (p[u] as? D)?["correo"] as? String ?? u, m: (t as? String).flatMap { Data(base64Encoded: $0) }.flatMap { try? Sello.abre($0, k, "carpeta \(u)/\(i)") }.flatMap { try? JSONDecoder().decode(Manifiesto.self, from: $0) }) } }.sorted { ($0.correo, $1.m?.fecha ?? "") < ($1.correo, $0.m?.fecha ?? "") } }
    func bajaCopia(_ c: Copia, _ dir: URL, _ avance: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) async throws -> URL { let k = try exige(), fm = FileManager.default; guard let m = c.m else { throw Malo(texto: "La copia está dañada.") }; var b = limpiaNombre(m.nombre); if b.lowercased().hasSuffix(".xlsx") { b = String(b.dropLast(5)) }
        var i = 1, d = dir; repeat { d = dir.appendingPathComponent("\(b) (copia\(i > 1 ? " \(i)" : ""))"); i += 1 } while fm.fileExists(atPath: d.path); try fm.createDirectory(at: d, withIntermediateDirectories: false)
        for (j, a) in m.archivos.enumerated() { let r = a.ruta.split { $0 == "/" || $0 == "\\" }.map(String.init).filter { $0 != "." && $0 != ".." }.map(limpiaNombre); guard let nom = r.last, a.sha.hay("^[0-9a-f]{64}$") else { throw Malo(texto: "La copia está dañada.") }
            let x = try await llama("GET", "partes/\(a.sha)", nil, 180), l = x as? [Any] ?? (x as? D).map { y in y.keys.sorted { (Int($0) ?? 0) < (Int($1) ?? 0) }.map { y[$0]! } } ?? []; if l.isEmpty { throw Malo(texto: "Falta «\(nom)» en la copia. Se ha guardado lo anterior en \(d.path).") }
            let q = try Sello.abre(l.reduce(Data()) { $0 + (($1 as? String).flatMap { Data(base64Encoded: $0) } ?? Data()) }, k, "parte " + a.sha); guard sha256(q) == a.sha else { throw Malo(texto: "La copia está dañada.") }
            let f = r.reduce(d) { $0.appendingPathComponent($1) }; try fm.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true); try q.write(to: f, options: .withoutOverwriting); avance(j + 1, m.archivos.count) }
        return d }
    /// Borra una copia y los partes que ya no usa ninguna otra. Lo suelto de hace menos de dos días se respeta: puede ser de una subida a medias
    func borraCopia(_ c: Copia) async throws { let l = try await copias(), ruta = "carpetas/\(try id(c.uid))/\(try id(c.idc))"; if l.contains(where: { $0.m == nil && $0.id != c.id }) { try await llama("PUT", ruta, NSNull()); return }
        let queda = Set(l.filter { $0.id != c.id }.flatMap { $0.m?.archivos.map(\.sha) ?? [] }), suyos = Set(l.first { $0.id == c.id }?.m?.archivos.map(\.sha) ?? []); var x: D = [ruta: NSNull()], ahora = Date().timeIntervalSince1970*1000; ahora -= 1728e5
        for (h, s) in try await mapa("subidos") where !queda.contains(h) && (suyos.contains(h) || (n((s as? D)?["fecha"]) ?? .infinity) < ahora) { x["subidos/\(h)"] = NSNull(); x["partes/\(h)"] = NSNull() }; try await junto(x) }
    /// Limpieza: material y copias elegidos uno a uno. Si algo falla, lo anterior ya está borrado y se dice
    func borraVarios(_ l: [Sobra], _ avance: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) async throws { var n = 0
        for x in l { do { switch x { case .archivo(let t, let a): try await borraArchivo(t, a); case .copia(let u, let i): try await borraCopia(Copia(uid: u, idc: i, correo: "", m: nil)) } } catch { throw n > 0 ? Malo(texto: "Se ha borrado \(n) de \(l.count). \(error.localizedDescription)") : error }; n += 1; avance(n, l.count) } }
}

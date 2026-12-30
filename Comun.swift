import Foundation
import CryptoKit

// Partes e histórico compartidos en Firebase: los sube y los cambia el administrador, y los abre quien tiene permiso de partes. En Windows, windows/comun.js, donde se explica el reparto: cambiar los dos a la vez.
struct Comun: Identifiable, Equatable { var id: String, nombre = "", anio: Int? = nil, fecha = "", v = "", n = 0, bytes = 0, aqui: String? = nil, danada = false; var esHist: Bool { id == "historico" }; var dia: String { fecha.prefix(10).split(separator: "-").reversed().joined(separator: "/") } }
struct ParteComun: Identifiable, Equatable { var ruta: String, carpeta: String, nombre: String, bytes: Int; var id: String { ruta } }
struct Creada: Equatable { var correo: String, clave: String; var sinPermisos = false }

extension Nube {
    struct Indice: Codable { var tipo: String, nombre: String, anio: Int?, archivos: [Manifiesto.A], v: String? = nil, fecha: String? = nil }
    static let DANADA = "Lo que hay en la nube está dañado. Avisa al administrador.", YA_NO = "Eso ya no está en la nube.", NO_ESTA = "Ese archivo ya no está."
    private static func cifra(_ d: Data, _ k: SymmetricKey, _ que: String) throws -> Data { try AES.GCM.seal(d, using: k, authenticating: Data(que.utf8)).combined! }
    private static func descifra(_ b: Data, _ k: SymmetricKey, _ que: String) throws -> Data { do { return try AES.GCM.open(AES.GCM.SealedBox(combined: b), using: k, authenticating: Data(que.utf8)) } catch { throw Malo(texto: DANADA) } }
    /// Varias a la vez, y en cuanto una falla no se empieza ninguna más
    private static func aLaVez<T: Sendable>(_ l: [T], _ f: @escaping @Sendable (T) async throws -> Void) async throws { try await withThrowingTaskGroup(of: Void.self) { g in var i = l.makeIterator(); for _ in 0..<4 { if let x = i.next() { g.addTask { try await f(x) } } }; while try await g.next() != nil { if let x = i.next() { g.addTask { try await f(x) } } } } }
    private static func buena(_ id: String) -> Bool { id.hay(#"^(p20\d\d|historico)$"#) }
    private func soloAdmin() throws { if !mio.admin { throw Malo(texto: "Esto solo lo cambia el administrador.") } }
    private func reglas<T>(_ f: () async throws -> T) async throws -> T { do { return try await f() } catch let e as Malo where e.negado && mio.partes { throw Malo(texto: Self.REGLAS) } }
    private func claveComun(crea: Bool = false) async throws -> SymmetricKey { _ = try uid(); var t = try await lee("comun/clave") as? String
        if t == nil && crea { let n = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }; try await reglas { _ = try await llama("PUT", "comun/clave", n.base64EncodedString()) }; t = try await lee("comun/clave") as? String }
        guard let t, let d = Data(base64Encoded: t), d.count == 32 else { throw Malo(texto: Self.DANADA) }; return SymmetricKey(data: d) }
    private func abreIndice(_ t: Any?, _ k: SymmetricKey, _ id: String) throws -> Indice { guard let s = t as? String, let b = Data(base64Encoded: s), let m = try? JSONDecoder().decode(Indice.self, from: Self.descifra(b, k, "carpeta " + id)), m.archivos.allSatisfy({ $0.sha.hay("^[0-9a-f]{64}$") }) else { throw Malo(texto: Self.DANADA) }; return m }
    private func indice(_ id: String) async throws -> (Indice, SymmetricKey) { guard Self.buena(id) else { throw Malo(texto: "Carpeta desconocida.") }; guard let t = try await reglas({ try await lee("comun/carpetas/\(id)") }) else { throw Malo(texto: Self.YA_NO) }; let k = try await claveComun(); return (try abreIndice(t, k, id), k) }
    private func siEsta(_ id: String) async throws -> Indice? { do { return try await indice(id).0 } catch let e as Malo where e.texto == Self.YA_NO { return nil } }
    @discardableResult private func ponIndice(_ id: String, _ m: Indice) async throws -> String { var x = m; x.v = Self.nuevoId(); x.fecha = ISO8601DateFormatter().string(from: Date()); let t = try Self.cifra(JSONEncoder().encode(x), try await claveComun(crea: true), "carpeta " + id).base64EncodedString(); try await reglas { _ = try await llama("PUT", "comun/carpetas/\(id)", t, 180) }; return x.v! }
    private func bajadas() -> [Ficha] { Almacen.lista().filter { $0.nube != nil && $0.propia != true } }
    /// Lo bajado en este equipo cuando se pierde el permiso o el administrador lo borra. Lo propio no se toca
    func olvida() { bajadas().forEach(Almacen.quita); Caja.borra("bajando"); quitaHist() }
    private func quitaHist() { guard Self.histNube != nil else { return }; if ((try? Caja.lee("excel")) ?? nil) == nil { Caja.borra("historico") }; Caja.borra("histNube") }
    static var histNube: String? { ((try? Caja.lee("histNube")) ?? nil).map { String(decoding: $0, as: UTF8.self) } }

    /// Lo que hay en la nube. aqui: la carpeta de este equipo que ya es igual
    func comunes() async throws -> [Comun] { guard mio.partes else { return [] }; let u = try uid(), (ve, c) = try await si("comun/carpetas"); guard ve else { return [] }; let l = (c as? D ?? [:]).filter { Self.buena($0.key) }, k = l.isEmpty ? nil : try await claveComun(); guard Caja.uid == u else { return [] }
        for f in bajadas() where l[f.nube!] == nil { Almacen.quita(f) }; if l["historico"] == nil { quitaHist() }; let aqui = Almacen.lista(), h = Self.histNube
        return l.map { id, t in guard let m = try? abreIndice(t, k!, id) else { return Comun(id: id, danada: true) }; return Comun(id: id, nombre: m.nombre, anio: m.anio, fecha: m.fecha ?? "", v: m.v ?? "", n: m.archivos.count, bytes: m.archivos.reduce(0) { $0 + $1.bytes }, aqui: id == "historico" ? (h == m.v ? id : nil) : aqui.first { $0.nube == id && $0.v == m.v }?.id) }.sorted { $0.id > $1.id } }
    /// Sube lo que falte de la lista. Si se corta, la próxima vez sigue por donde iba
    private func subeComunes(_ l: [(String, @Sendable () throws -> Data)], _ avance: @escaping @Sendable (Int, Int) -> Void) async throws -> [Manifiesto.A] { let k = try await claveComun(crea: true), hay = Set(try await mapa("comun/subidos").keys); var o: [Manifiesto.A] = [], F: [(String, Int, @Sendable () throws -> Data)] = [], vistos = hay
        for (r, saca) in l { let (h, n) = try autoreleasepool { let b = try saca(); return (sha256(b), b.count) }; o.append(.init(ruta: r, sha: h, bytes: n)); if vistos.insert(h).inserted { F.append((h, n, saca)) } }
        try await cabe(F.reduce(0) { $0 + $1.1 }); let cuenta = Cuantos(), total = F.count; avance(0, total)
        try await Self.aLaVez(F) { h, n, saca in _ = try self.uid(); let t = self.trozos(try Self.cifra(saca(), k, "parte " + h)); for (i, x) in t.enumerated() { try await self.reglas { _ = try await self.llama("PUT", "comun/partes/\(h)/\(i)", x, 180) } }; try await self.llama("PUT", "comun/subidos/\(h)", ["bytes": n, "fecha": Int(Date().timeIntervalSince1970*1000)]); avance(cuenta.uno(), total) }; return o }
    /// Borra los archivos que ya no usa nadie. Lo suelto de hace menos de dos días se respeta: puede ser de una subida a medias
    private func limpiaComun(_ quitados: Set<String>) async throws { let k = try await claveComun(); var usa = Set<String>(); for (i, t) in try await mapa("comun/carpetas") { usa.formUnion(try abreIndice(t, k, i).archivos.map(\.sha)) }; let viejo = Date().timeIntervalSince1970*1000 - 1728e5, l = try await mapa("comun/subidos").filter { h, s in !usa.contains(h) && (quitados.contains(h) || (n((s as? D)?["fecha"]) ?? .infinity) < viejo) }.map(\.key)
        for i in stride(from: 0, to: l.count, by: 25) { var x: D = [:]; for h in l[i..<min(i + 25, l.count)] { x["comun/partes/\(h)"] = NSNull(); x["comun/subidos/\(h)"] = NSNull() }; try await junto(x) } }
    private func suyos(_ m: Indice?) -> Set<String> { Set(m?.archivos.map(\.sha) ?? []) }
    /// Una carpeta guardada en este equipo pasa a ser la de su año en la nube
    func subeComun(_ f: Ficha, _ avance: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) async throws { try soloAdmin(); try Almacen.comprueba(f); let id = "p\(f.anio)"; guard Self.buena(id) else { throw Malo(texto: "No se sabe de qué año es esa carpeta.") }; let antes = try await siEsta(id)
        let l = try await subeComunes((f.archivos ?? []).enumerated().map { i, r in (r, { guard let b = try Caja.lee(Almacen.ruta(f, "\(i)")) else { throw Alterado() }; return b }) }, avance), v = try await ponIndice(id, Indice(tipo: "partes", nombre: f.nombre, anio: f.anio, archivos: l))
        var g = f; g.propia = f.nube != nil && f.propia != true ? nil : true; g.nube = id; g.v = v; g.shas = l.map(\.sha); try Caja.escribe(Almacen.ruta(f, "ficha"), JSONEncoder().encode(g)); try await limpiaComun(suyos(antes)) }
    func subeHistorico(_ u: URL, _ avance: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) async throws { try soloAdmin(); let antes = try await siEsta("historico"), nom = limpiaNombre(u.lastPathComponent.precomposedStringWithCanonicalMapping), b = try Data(contentsOf: u); try await ponIndice("historico", Indice(tipo: "historico", nombre: nom, anio: nil, archivos: try await subeComunes([(nom, { b })], avance))); try await limpiaComun(suyos(antes)) }
    func borraComun(_ id: String) async throws { try soloAdmin(); guard Self.buena(id) else { throw Malo(texto: "Carpeta desconocida.") }; var m: Indice?; do { m = try await indice(id).0 } catch let e as Malo where e.texto == Self.DANADA {}; try await llama("PUT", "comun/carpetas/\(id)", NSNull()); try await limpiaComun(suyos(m)) }

    // MARK: cambios sueltos en un año
    private static func partes(_ r: String) -> (String, String) { let l = r.split(separator: "/", omittingEmptySubsequences: false); return (l.dropLast().joined(separator: "/"), String(l.last ?? "")) }
    private static func une(_ d: String, _ n: String) -> String { d.isEmpty ? n : d + "/" + n }
    private static func igual(_ a: String, _ b: String) -> Bool { a.precomposedStringWithCanonicalMapping.lowercased() == b.precomposedStringWithCanonicalMapping.lowercased() }
    func archivosComun(_ id: String) async throws -> [ParteComun] { try await indice(id).0.archivos.map { a in let (c, n) = Self.partes(a.ruta); return ParteComun(ruta: a.ruta, carpeta: c, nombre: n, bytes: a.bytes) }.sorted { $0.ruta.localizedStandardCompare($1.ruta) == .orderedAscending } }
    func quitaComun(_ id: String, _ ruta: String) async throws { try soloAdmin(); var m = try await indice(id).0; guard let i = m.archivos.firstIndex(where: { $0.ruta == ruta }) else { throw Malo(texto: Self.NO_ESTA) }; if m.archivos.count == 1 { throw Malo(texto: "Es el único archivo. Para quitarlo, borra la carpeta entera de la nube.") }; let a = m.archivos.remove(at: i); try await ponIndice(id, m); try await limpiaComun([a.sha]) }
    func renombraComun(_ id: String, _ ruta: String, _ nuevo: String) async throws { try soloAdmin(); var n = nuevo.trimmingCharacters(in: .whitespacesAndNewlines); var m = try await indice(id).0; guard let i = m.archivos.firstIndex(where: { $0.ruta == ruta }) else { throw Malo(texto: Self.NO_ESTA) }; if n.isEmpty { throw Malo(texto: "Escribe el nombre.") }
        let e = (ruta as NSString).pathExtension; if !e.isEmpty && !n.lowercased().hasSuffix("." + e.lowercased()) { n += "." + e }; n = limpiaNombre(n); let r = Self.une(Self.partes(ruta).0, n); if m.archivos.enumerated().contains(where: { $0 != i && Self.igual($1.ruta, r) }) { throw Malo(texto: "Ya hay un archivo que se llama «\(n)» en esa carpeta.") }; m.archivos[i].ruta = r; try await ponIndice(id, m) }
    /// Si ya hay uno con el mismo nombre en esa carpeta, lo sustituye
    func anadeComun(_ id: String, _ carpeta: String, _ l: [URL], _ avance: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) async throws -> (n: Int, cambiados: Int) { try soloAdmin(); if l.contains(where: { $0.pathExtension.lowercased() != "pdf" }) { throw Malo(texto: "Los partes tienen que ser PDF.") }
        let d = carpeta.split { $0 == "/" || $0 == "\\" }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0 != "." && $0 != ".." }.map(limpiaNombre).joined(separator: "/"); var m = try await indice(id).0
        let x = try await subeComunes(l.map { u in (Self.une(d, limpiaNombre(u.lastPathComponent.precomposedStringWithCanonicalMapping)), { try Data(contentsOf: u) }) }, avance), fuera = m.archivos.filter { a in x.contains { Self.igual($0.ruta, a.ruta) } }
        m.archivos = m.archivos.filter { a in !fuera.contains { $0.ruta == a.ruta } } + x; try await ponIndice(id, m); try await limpiaComun(Set(fuera.map(\.sha))); return (x.count, fuera.count) }
    private func baja(_ a: Manifiesto.A, _ k: SymmetricKey) async throws -> Data { let x = try await llama("GET", "comun/partes/\(a.sha)", nil, 180), l = x as? [Any] ?? (x as? D).map { y in y.keys.sorted { (Int($0) ?? 0) < (Int($1) ?? 0) }.map { y[$0]! } } ?? []
        let b = try Self.descifra(l.reduce(Data()) { $0 + (($1 as? String).flatMap { Data(base64Encoded: $0) } ?? Data()) }, k, "parte " + a.sha); guard sha256(b) == a.sha else { throw Malo(texto: Self.DANADA) }; return b }
    private static func aTemporal(_ ruta: String, _ b: Data) throws -> URL { let d = TEMPORAL.appendingPathComponent(nuevoId()), p = d.appendingPathComponent(limpiaNombre(partes(ruta).1)); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); try b.write(to: p); return p }
    func abreComun(_ id: String, _ ruta: String) async throws -> URL { let (m, k) = try await indice(id); guard let a = m.archivos.first(where: { $0.ruta == ruta }) else { throw Malo(texto: Self.NO_ESTA) }; return try Self.aTemporal(ruta, try await baja(a, k)) }
    /// Un parte de una carpeta bajada, que no tiene original en este equipo
    static func parteLocal(_ f: Ficha, _ ruta: String) throws -> URL { guard let i = f.archivos?.firstIndex(of: ruta), let b = try Caja.lee(Almacen.ruta(f, "\(i)")) else { throw Malo(texto: "Ese parte ya no está.") }; return try aTemporal(ruta, b) }

    /// Baja un año a este equipo, o solo lo que haya cambiado. Lo que ya ha llegado se guarda aparte hasta tenerlo todo
    func traeComun(_ id: String, _ avance: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) async throws -> Ficha { let u = try uid(), (m, k) = try await indice(id), F = Almacen.lista().filter { $0.nube == id }; if let f = F.first(where: { $0.v == m.v }) { return f }
        @Sendable func mismo() throws { if Caja.uid != u || !Caja.abierta { throw Malo(texto: "La aplicación está bloqueada.") } }
        var deAqui: [String: String] = [:]; for f in F { for (i, s) in (f.shas ?? []).enumerated() { deAqui[s] = Almacen.ruta(f, "\(i)") } }; let donde = deAqui
        @Sendable func hay(_ s: String) -> Data? { for r in [donde[s], "bajando/" + s] { if let r, let b = (try? Caja.lee(r)) ?? nil, sha256(b) == s { return b } }; return nil }
        var vistos = Set<String>(); let falta = m.archivos.filter { a in vistos.insert(a.sha).inserted && autoreleasepool { hay(a.sha) == nil } }, total = falta.count, c = Cuantos(); avance(0, total)
        try await Self.aLaVez(falta) { a in try mismo(); let b = try await self.baja(a, k); try mismo(); try Caja.escribe("bajando/" + a.sha, b); avance(c.uno(), total) }; try mismo()
        var f = Ficha(id: UUID().uuidString, nombre: m.nombre, anio: m.anio ?? 0, nPDF: m.archivos.filter { $0.ruta.lowercased().hasSuffix(".pdf") }.count, fecha: Date(), origen: "nube:" + id, archivos: m.archivos.map(\.ruta)); f.nube = id; f.v = m.v; f.shas = m.archivos.map(\.sha)
        do { for (i, a) in m.archivos.enumerated() { try autoreleasepool { guard let b = hay(a.sha) else { throw Malo(texto: Self.DANADA) }; try Caja.escribe(Almacen.ruta(f, "\(i)"), b) } }; try Caja.escribe(Almacen.ruta(f, "ficha"), JSONEncoder().encode(f)) } catch { Almacen.quita(f); throw error }
        F.filter { $0.propia != true }.forEach(Almacen.quita); Caja.borra("bajando"); return f }
    func historicoComun() async throws -> (nombre: String, v: String, b: Data) { let (m, k) = try await indice("historico"); guard let a = m.archivos.first else { throw Malo(texto: Self.DANADA) }; return (m.nombre, m.v ?? "", try await baja(a, k)) }

    // MARK: cuentas nuevas. Todas empiezan con la misma contraseña y la aplicación obliga a cambiarla la primera vez
    private static func elCorreo(_ c: String) throws -> String { let c = c.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(); guard c.count <= 200, c.hay(#"^[^\s@#$\[\]/]+@[^\s@#$\[\]/]+\.[^\s@#$\[\]/]+$"#) else { throw Malo(texto: "Ese correo no es válido.") }; return c }
    private func anotaAlta(_ correo: String, _ u: String) async throws { let k = correo.replacingOccurrences(of: ".", with: ",").addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_,@"))) ?? ""; try await llama("PUT", "altas/\(k)", ["correo": correo, "uid": u, "por": uid(), "fecha": Self.HORA] as D) }
    /// clave vacía: ya había una cuenta con ese correo, y el administrador puede autorizarla
    /// p: sus permisos, además de «Formación», que la tienen todos. Quien solo crea usuarios no puede dar más
    func creaUsuario(_ c: String, _ p: Persona = .NUEVA) async throws -> Creada { let correo = try Self.elCorreo(c), puede = mio.altas == true; guard try await si("altas").0 else { throw Malo(texto: puede ? Self.REGLAS : Self.SIN) }; guard puede else { throw Malo(texto: Self.SIN) }
        let clave = Cuenta.INICIAL, r: (uid: String, quita: () async -> Void); do { r = try await cuenta.alta(correo, clave) } catch let e as Cuenta.Malo where e.codigo == "EMAIL_EXISTS" { if mio.admin { return Creada(correo: correo, clave: "") }; throw Malo(texto: "Ya hay una cuenta con ese correo. Si esa persona no puede entrar, tiene que autorizarla el administrador.") }
        do { try await anotaAlta(correo, r.uid) } catch { await r.quita(); if (error as? Malo)?.negado == true, !mio.admin { throw Malo(texto: "Ese correo ya estuvo dado de alta. Tiene que crearlo el administrador.") }; throw error }
        do { if mio.gestor == true { var p = p; p.uid = r.uid; p.formacion = true; try await ponAcceso(p) } else { try await llama("PUT", "accesos/\(r.uid)/formacion", true) } } catch { return Creada(correo: correo, clave: clave, sinPermisos: true) }; return Creada(correo: correo, clave: clave) }
    /// Cuenta que ya existía en Firebase (creada en la consola). Solo el administrador
    func autorizaUsuario(_ c: String) async throws { try await anotaAlta(Self.elCorreo(c), "") }
}
private final class Cuantos: @unchecked Sendable { private var n = 0; private let c = NSLock(); func uno() -> Int { c.lock(); defer { c.unlock() }; n += 1; return n } }

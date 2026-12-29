import SwiftUI
import UniformTypeIdentifiers

// Inventario sanitario: lee el Excel, lo enseña y lo guarda en este equipo o en Firebase. En Windows, windows/inventario.js y el final de nube.js: cambiar los dos a la vez
/// Mes 1 a 12. d = 0 es «ese mes»: vale hasta su último día. En Excel, el día 1 se usa para decir el mes
struct Caduca: Equatable { var a: Int, m: Int, d: Int
    var texto: String { d > 0 ? String(format: "%02d/%02d/%d", d, m, a) : String(format: "%02d/%d", m, a) }; var orden: Int { a*10000 + m*100 + (d > 0 ? d : 31) }
    var fin: Int { d > 0 ? dias(a, m, d) : m == 12 ? dias(a+1, 1, 1) - 1 : dias(a, m+1, 1) - 1 }
    static func lee(_ t: String) -> Caduca? { let t = t.limpio
        func f(_ a: String, _ m: String, _ d: String) -> Caduca? { guard var a = Int(a), let m = Int(m), let d = Int(d) else { return nil }; if a < 100 { a += 2000 }; return (1990..<2100).contains(a) && (1...12).contains(m) && d <= 31 ? Caduca(a: a, m: m, d: d) : nil }
        if let x = Double(t), x >= 20000, x < 80000 { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; let e = c.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: (x.rounded(.down) - 25569)*86400)); return Caduca(a: e.year!, m: e.month!, d: e.day! == 1 ? 0 : e.day!) }
        if t.hay(#"^20\d\d$"#) { return Caduca(a: Int(t)!, m: 12, d: 0) }
        if let g = t.grupos(#"^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4}|\d\d)$"#).first { return f(g[3], g[2], g[1]) }
        if let g = t.grupos(#"^(\d{4})-(\d{1,2})(?:-(\d{1,2}))?"#).first { return f(g[1], g[2], g[3].isEmpty ? "0" : g[3]) }
        if let g = t.grupos(#"^(\d{1,2})[/.-](\d{4}|\d\d)$"#).first { return f(g[2], g[1], "0") }
        return nil } }
struct Articulo: Identifiable { var id = 0, cat = "", nombre = "", n: Double?, txt = "", cad: Caduca?, cadTxt = "", urge = false, mas: [(String, String)] = []
    enum Estado { case bien, cad, pronto }; static let PRONTO = 90
    /// Caducado, o le quedan tres meses o menos
    func estado(_ hoy: Date = Date()) -> Estado { guard let c = cad else { return .bien }; let h = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: hoy), q = c.fin - dias(h.year!, h.month!, h.day!); return q < 0 ? .cad : q <= Self.PRONTO ? .pronto : .bien } }
struct Inventario { var grupos: [String], lista: [Articulo]; var extras: [String] { var l: [String] = []; for x in lista { for m in x.mas where !l.contains(m.0) { l.append(m.0) } }; return l } }
/// Nombres de las hojas y sus archivos, en su orden
private final class Indice: NSObject, XMLParserDelegate { var hojas: [(String, String)] = [], rels: [String: String] = [:]
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) { if e == "sheet" { hojas.append((a["name"] ?? "", a["r:id"] ?? "")) } else if e == "Relationship" { rels[a["Id"] ?? ""] = (a["Target"] ?? "").replacingOccurrences(of: #"^/?(xl/)?"#, with: "", options: .regularExpression) } }
    static func lee(_ d: Data?) -> Indice { let h = Indice(); if let d { let p = XMLParser(data: d); p.delegate = h; p.parse() }; return h } }
/// Cada hoja puede tener varias tablas, una al lado de otra o una debajo de otra, con su título encima. Cada tabla es un grupo
func leerInventario(_ d: Data) throws -> Inventario {
    enum Que: Equatable { case nombre, n, cad, urge, cat, otra(String) }; final class Tabla { var ini = 0, cols: [(Int, Que)] = [], cat = ""; init(_ i: Int) { ini = i; cols = [(i, .nombre)] } }
    let COLS: [(Que, String)] = [(.nombre, #"^(material|articulo|producto|nombre|descripcion|concepto|elemento)"#), (.n, #"^(unidad|cantidad|cant\b|uds?\b|stock|existencia|numero|total)"#), (.cad, "caduc|vencim"), (.urge, "^(urge|reponer|pedir)"), (.cat, "^(categoria|familia|grupo|seccion)")]
    func deCol(_ t: String) -> Que? { let x = t.llano.limpio; return COLS.first { x.hay($0.1) }?.0 }; func letra(_ c: String) -> Int { c.unicodeScalars.reduce(0) { $0*26 + Int($1.value) - 64 } }
    let z = abrirZip(d) { $0.hay(#"^xl/(workbook\.xml|sharedStrings\.xml|_rels/workbook\.xml\.rels|worksheets/[^/]+\.xml)$"#) }, S = z["xl/sharedStrings.xml"].map { Hoja.lee($0).textos } ?? [], R = Indice.lee(z["xl/_rels/workbook.xml.rels"]).rels
    var H = Indice.lee(z["xl/workbook.xml"]).hojas.compactMap { n, r in R[r].flatMap { z["xl/" + $0] }.map { (n, $0) } }; if H.isEmpty { H = z.filter { $0.key.hasPrefix("xl/worksheets/") }.sorted { $0.key < $1.key }.map { ("", $0.value) } }
    var L: [Articulo] = []
    for (nombre, hoja) in H { var T: [Tabla] = [], antes: [Int: String] = [:], deAntes = 0
        for fila in Hoja.lee(hoja, S, errores: false).filas { var f: [Int: String] = [:]; for (c, t) in fila { let x = t.limpio; if !x.isEmpty { f[letra(c)] = x } }; if f.isEmpty { continue }; let C = f.sorted { $0.key < $1.key }.map { ($0.key, $0.value, deCol($0.value)) }
            if C.contains(where: { $0.2 == .nombre }), C.contains(where: { $0.2 != nil && $0.2 != .nombre }) { T = []; for (c, t, q) in C { if q == .nombre, T.last.map({ $0.cols.count > 1 }) ?? true { T.append(Tabla(c)); continue }; guard let u = T.last else { continue }; if let q, !u.cols.contains(where: { $0.1 == q }) { u.cols.append((c, q)) } else { u.cols.append((c, .otra(t))) } }
                for (c, t, q) in C where c < T[0].ini { T[0].cols.append((c, q.flatMap { q in T[0].cols.contains { $0.1 == q } ? nil : q } ?? .otra(t))) }      // lo que va antes del nombre es de la primera
                let ult = L.suffix(deAntes); L.removeLast(deAntes); L += ult.filter { !$0.txt.isEmpty || !$0.cadTxt.isEmpty || $0.urge || !$0.mas.isEmpty }; deAntes = 0      // la fila de encima era el título, no un material
                for (i, x) in T.enumerated() { let fin = i + 1 < T.count ? T[i+1].ini : Int.max, a = antes.filter { $0.key >= (i > 0 ? x.ini : 0) && $0.key < fin }; x.cat = a.count == 1 ? a.first!.value : nombre.isEmpty || nombre.lowercased().hay(#"^(hoja|sheet)\s*\d*$"#) ? "Material" : nombre }; antes = [:]; continue }
            antes = f; deAntes = 0; for x in T { var o = Articulo(id: L.count, cat: x.cat)
                for (c, q) in x.cols { guard let v = f[c] else { continue }; switch q {
                    case .nombre: o.nombre = v; case .cat: o.cat = v; case .urge: o.urge = v.llano.hay("^(si|s|x|1|urge|urgente|true)$"); case .otra(let t): o.mas.append((t, v))
                    case .cad: o.cad = Caduca.lee(v); o.cadTxt = o.cad?.texto ?? v
                    case .n: if let y = Double(v.replacingOccurrences(of: ",", with: ".")), y.isFinite { o.n = (y*100).rounded()/100; o.txt = o.n!.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "es"))) } else { o.txt = v } } }
                if o.nombre.isEmpty || o.nombre.llano.hay(#"^total\b"#) { continue }; L.append(o); deAntes += 1 } } }
    if L.isEmpty { throw Fallo("No se reconoce ese Excel. Tiene que haber una fila de títulos con «Material» y, al lado, «Unidad», «Caducidad» o «Urge».") }; for i in L.indices { L[i].id = i }; var G: [String] = []; for x in L where !G.contains(x.cat) { G.append(x.cat) }; return Inventario(grupos: G, lista: L) }

// MARK: dónde se guarda. inv: el de este equipo; invNube: lo último visto de la nube, para tenerlo sin conexión
struct Libro: Codable { var nombre: String, fecha: Double, b: Data }
extension Nube {
    private func deCaja(_ n: String) -> Libro? { ((try? Caja.lee(n)) ?? nil).flatMap { try? JSONDecoder().decode(Libro.self, from: $0) } }
    private func manda() throws { if !mio.admin { throw Malo(texto: "Esto solo lo hace el administrador.") } }
    func inventario() async throws -> (local: Libro?, nube: Libro?, error: String?) { let u = try uid(); guard mio.inventario == true else { return (nil, nil, nil) }; var x = deCaja("invNube"), mal: String?
        do { let f = n(try await lee("inventario/fecha")); guard try uid() == u else { return (nil, nil, nil) }
            if f == nil { Caja.borra("invNube"); x = nil } else if x?.fecha != f { let d = try await llama("GET", "inventario", nil, 180) as? D ?? [:]; guard try uid() == u else { return (nil, nil, nil) }; let y = Libro(nombre: (d["nombre"] as? String ?? "").limpio, fecha: n(d["fecha"]) ?? 0, b: Data(base64Encoded: d["datos"] as? String ?? "") ?? Data()); try Caja.escribe("invNube", JSONEncoder().encode(y)); x = y }
        } catch let e as Malo { if e.negado { x = nil; mal = Self.REGLAS } else if x == nil { mal = e.texto } }
        return (deCaja("inv"), x, mal) }
    func guardaInventario(_ u: URL) throws { guard mio.inventario == true else { throw Malo(texto: Self.SIN) }; let b = try Data(contentsOf: u); if b.count > 5_000_000 { throw Malo(texto: "Ese Excel ocupa más de 5 MB.") }; try Caja.escribe("inv", JSONEncoder().encode(Libro(nombre: u.lastPathComponent.precomposedStringWithCanonicalMapping.limpio, fecha: (Date().timeIntervalSince1970*1000).rounded(), b: b))) }
    func quitaInventario() { Caja.borra("inv") }
    /// Subirlo lo pasa del equipo a la nube, y al quitarlo de la nube se queda en este equipo
    func subeInventario() async throws { try manda(); guard let x = deCaja("inv") else { throw Malo(texto: "Elige antes el Excel.") }; try await cabe(x.b.count); do { try await llama("PUT", "inventario", ["nombre": String(x.nombre.prefix(200)), "fecha": Self.HORA, "datos": x.b.base64EncodedString()] as D, 180) } catch let e as Malo where e.negado { throw Malo(texto: Self.REGLAS) }; Caja.borra("inv") }
    func bajaInventario() async throws { try manda(); let x = try await inventario().nube; try await llama("PUT", "inventario", NSNull()); if let x, deCaja("inv") == nil { try Caja.escribe("inv", JSONEncoder().encode(x)) }; Caja.borra("invNube") }
    /// Quita de la lista a quien ya no tiene cuenta en Firebase. Sus notas de los test se quedan, con su correo
    func limpiaGente() async throws -> [String] { guard mio.admin else { return [] }; let p = try await mapa("personas"), g = try await gente(), z = try await mapa("altas"), yo = Caja.correo.lowercased(), otros = g.filter { !$0.yo && !$0.admin && $0.correo.contains("@") }
        func alta(_ c: String) -> String { c.replacingOccurrences(of: ".", with: ",") }; let sueltas = z.values.compactMap { x -> String? in guard let x = x as? D, let c = x["correo"] as? String, (x["uid"] as? String ?? "").isEmpty, c != yo, !otros.contains(where: { $0.correo == c }) else { return nil }; return c }
        let correos = Set(otros.map(\.correo) + sueltas).sorted(); if correos.isEmpty { return [] }; let fuera = Set(try await cuenta.borradas(correos, propio: Caja.correo)); var x: D = [:], quitados = Set<String>()
        for y in otros { let iguales = otros.filter { $0.correo == y.correo }, u = (z[alta(y.correo)] as? D)?["uid"] as? String, vale = iguales.first { $0.uid == u } ?? iguales.max { ($0.visto ?? 0) < ($1.visto ?? 0) }      // el mismo correo dos veces: la cuenta se borró y se volvió a crear
            if !fuera.contains(y.correo), vale?.uid == y.uid { continue }; x["accesos/\(y.uid)"] = NSNull(); x["pines/\(y.uid)"] = NSNull(); if p[y.uid] != nil { x["personas/\(y.uid)/baja"] = true }; quitados.insert(y.correo) }
        for c in fuera where z[alta(c)] != nil { x["altas/\(alta(c))"] = NSNull() }; if !x.isEmpty { do { try await junto(x) } catch let e as Malo where e.negado { throw Malo(texto: Self.REGLAS) } }; return quitados.sorted() }
}

// MARK: pantalla
struct Existencias { enum Donde: String, CaseIterable { case nube = "En la nube", local = "En este equipo" }; enum Filtro: String, CaseIterable { case todo = "Todo", cad = "Caducado", pronto = "Caduca en 3 meses", urge = "Urge" }; enum Orden: String, CaseIterable { case excel = "Orden del Excel", nombre = "Por nombre", cad = "Lo que antes caduca", n = "Lo que menos queda" }
    var hay: [Donde: (nombre: String, fecha: Double, i: Inventario)] = [:], fuente: Donde?, grupo = "", filtro = Filtro.todo, busca = "", orden = Orden.excel, sel: Int?
    var ve: (nombre: String, fecha: Double, i: Inventario)? { fuente.flatMap { hay[$0] } }
    static func pasa(_ x: Articulo, _ f: Filtro) -> Bool { switch f { case .todo: true; case .urge: x.urge; case .cad: x.estado() == .cad; case .pronto: x.estado() == .pronto } }
    /// Lo del grupo elegido que coincide con lo buscado, sin distinguir tildes
    var base: [Articulo] { let q = busca.llano.limpio; return (ve?.i.lista ?? []).filter { x in (grupo.isEmpty || x.cat == grupo) && (q.isEmpty || "\(x.nombre) \(x.cat) \(x.mas.map(\.1).joined(separator: " "))".llano.contains(q)) } }
    var lista: [Articulo] { let l = base.filter { Self.pasa($0, filtro) }; func por(_ f: (Articulo) -> Double) -> [Articulo] { l.sorted { (f($0), Double($0.id)) < (f($1), Double($1.id)) } }
        switch orden { case .excel: return l; case .nombre: return l.sorted { $0.nombre.localizedStandardCompare($1.nombre) == .orderedAscending }; case .cad: return por { Double($0.cad?.orden ?? 99999999) }; case .n: return por { $0.n ?? 1e12 } } } }
extension Centro {
    func abreInventario(_ f: Existencias.Filtro = .todo) { donde = .inventario; inv.filtro = f; haz("Cargando…") { try await self.cargaInventario(); return "" } }
    func cargaInventario() async throws { let r = try await nube.inventario(); guard donde == .inventario else { return }; inv.hay = [:]; inv.sel = nil; var mal = r.error; for (k, l) in [(Existencias.Donde.local, r.local), (.nube, r.nube)] { if let l { do { inv.hay[k] = (l.nombre, l.fecha, try leerInventario(l.b)) } catch { mal = mal ?? error.localizedDescription } } }
        if inv.ve == nil { inv.fuente = inv.hay[.nube] != nil && (acc?.admin != true || inv.hay[.local] == nil) ? .nube : inv.hay[.local] != nil ? .local : nil }; if inv.ve?.i.grupos.contains(inv.grupo) != true { inv.grupo = "" }; if let mal { throw Fallo(mal) } }
    func mete(_ u: URL) { haz("Leyendo el Excel…") { _ = try leerInventario(Data(contentsOf: u)); try self.nube.guardaInventario(u); self.inv = Existencias(hay: self.inv.hay, fuente: .local, orden: self.inv.orden); try await self.cargaInventario(); return "Guardado en este equipo." } }
    func eligeYMete() { if let u = eligeInv() { mete(u) } }
    func subeInv() { let ya = inv.hay[.nube] != nil; duda = Duda(t: ya ? "¿Cambiar el inventario de la nube?" : "¿Subir el inventario a la nube?", p: "Lo podrá ver quien tenga «Inventario sanitario».\(ya ? " Sustituye al que hay ahora." : "")", b: "Subir", rojo: false) { self.haz("Subiendo…") { try await self.nube.subeInventario(); self.inv.fuente = .nube; try await self.cargaInventario(); return "Subido a la nube." } } }
    func bajaInv() { duda = Duda(t: "¿Quitar el inventario de la nube?", p: "Los demás dejarán de verlo. Una copia se queda en este equipo.", b: "Quitar") { self.haz("Quitando…") { try await self.nube.bajaInventario(); self.inv.fuente = nil; try await self.cargaInventario(); return "Ya no está en la nube." } } }
    func quitaInv() { duda = Duda(t: "¿Quitar este inventario de la aplicación?", p: "Se borra la copia guardada en este equipo. Tu Excel no se toca.", b: "Quitar") { self.haz("Quitando…") { self.nube.quitaInventario(); self.inv.fuente = nil; try await self.cargaInventario(); return "" } } }
    func pon(_ d: Existencias.Donde) { inv.fuente = d; inv.sel = nil; if inv.ve?.i.grupos.contains(inv.grupo) != true { inv.grupo = "" } }
}
/// Botones pegados: se elige uno
struct Segmento<T: Hashable>: View { var ops: [(T, String)], si: T, no: Set<T> = [], f: (T) -> Void
    var body: some View { HStack(spacing: 0) { ForEach(ops.indices, id: \.self) { i in let (v, t) = ops[i]; if i > 0 { Color(0x9fb0cf).frame(width: 1) }
        Button { f(v) } label: { Text(t).fixedSize().padding(.horizontal, 10*ESC).padding(.vertical, 5*ESC).foregroundColor(v == si ? .white : AZUL).opacity(no.contains(v) ? 0.45 : 1).background(v == si ? AZUL : .white).contentShape(Rectangle()) }.buttonStyle(.plain).disabled(no.contains(v)).accessibilityAddTraits(v == si ? .isSelected : []) } }.fixedSize().clipShape(RoundedRectangle(cornerRadius: 7)).overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(0x9fb0cf))) } }
struct Ficha2: View { var t: String, si: Bool, f: () -> Void      // filtro suelto
    var body: some View { Button(action: f) { Text(t).fixedSize().padding(.horizontal, 10*ESC).padding(.vertical, 4*ESC).foregroundColor(si ? .white : AZUL).background(RoundedRectangle(cornerRadius: 7).fill(si ? AZUL : .white)).overlay(RoundedRectangle(cornerRadius: 7).stroke(si ? AZUL : Color(0x9fb0cf))).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(si ? .isSelected : []) } }
struct VistaInventario: View { @ObservedObject var C = Centro.uno
    var admin: Bool { C.acc?.admin == true }
    var body: some View { Marco(t: "Inventario") { if C.inv.ve != nil { mandos } } lista: { if let v = C.inv.ve { renglones(v.i) } } dentro: { VStack(alignment: .leading, spacing: 0) {
        if let v = C.inv.ve { let p = Text("\(v.nombre), \(C.inv.fuente == .nube ? "en la nube" : "solo en este equipo") desde el \(diaDe(v.fecha))").foregroundColor(GRIS)
            ViewThatFits(in: .horizontal) { HStack(spacing: 16) { p.fixedSize(); Spacer(minLength: 0); botones }; VStack(alignment: .leading, spacing: 10) { p.fixedSize(horizontal: false, vertical: true); botones }.frame(maxWidth: .infinity, alignment: .leading) }.padding(.horizontal, 30).padding(.vertical, 14); LINEA.frame(height: 1)
            Hueco { if let x = v.i.lista.first(where: { $0.id == C.inv.sel }), C.inv.lista.contains(where: { $0.id == x.id }) { ficha(x) } else { resumen(v.i) } }.id("\(C.inv.sel ?? -1)\(C.inv.fuente == .nube)") } else if !C.espera { Hueco { vacio } } } } }
    @ViewBuilder var botones: some View { HStack(spacing: 8) { let i = C.inv; if i.hay.count == 2, let f = i.fuente { Segmento(ops: Existencias.Donde.allCases.map { ($0, $0.rawValue) }, si: f) { C.pon($0) } }
        if admin && i.fuente == .local { Button("Subir a la nube…") { C.subeInv() }.buttonStyle(Boton(lleno: true)) }; if admin && i.fuente == .nube { Button("Quitar de la nube…") { C.bajaInv() }.buttonStyle(Boton()) }; if i.fuente == .local { Button("Quitar…") { C.quitaInv() }.buttonStyle(Boton()) }; Button(admin ? "Cambiar Excel…" : "Abrir otro Excel…") { C.eligeYMete() }.buttonStyle(Boton()) }.fixedSize() }
    var vacio: some View { VStack(alignment: .leading, spacing: 10) { Text("Todavía no hay inventario").font(.system(size: 16*ESC, weight: .semibold)); Text(admin ? "Elige el Excel y se verá ordenado por grupos, con buscador y con lo caducado a la vista. Después decides si lo subes a la nube." : "El administrador no ha subido ninguno. Puedes abrir un Excel tuyo: se queda solo en este equipo.").foregroundColor(GRIS).fixedSize(horizontal: false, vertical: true); Button("Elegir Excel…") { C.eligeYMete() }.buttonStyle(Boton(lleno: true)) }.frame(maxWidth: 520*ESC, alignment: .leading).padding(.vertical, 24) }
    var mandos: some View { let b = C.inv.base, F = Existencias.Filtro.allCases; func f(_ x: Existencias.Filtro) -> some View { Ficha2(t: "\(x.rawValue) \(b.filter { Existencias.pasa($0, x) }.count)", si: C.inv.filtro == x) { C.inv.filtro = x } }
        return VStack(alignment: .leading, spacing: 10) { TextField("Buscar material", text: $C.inv.busca).textFieldStyle(.roundedBorder).font(.system(size: 14*ESC))
            VStack(alignment: .leading, spacing: 6) { HStack(spacing: 6) { f(F[0]); f(F[1]); f(F[3]) }; f(F[2]) }
            HStack(spacing: 8) { Picker("Grupo", selection: Binding(get: { C.inv.grupo }, set: { C.inv.grupo = $0; C.inv.sel = nil })) { ForEach([""] + (C.inv.ve?.i.grupos ?? []), id: \.self) { Text($0.isEmpty ? "Todos los grupos" : $0).tag($0) } }.labelsHidden().frame(maxWidth: .infinity); Picker("Orden", selection: $C.inv.orden) { ForEach(Existencias.Orden.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.labelsHidden().frame(maxWidth: .infinity) } } }
    static func uds(_ x: Articulo) -> String { x.n != nil ? "\(x.txt) \(x.n == 1 ? "unidad" : "unidades")" : x.txt.isEmpty ? "Sin cantidad" : x.txt }
    /// Los materiales, por grupos mientras no se ordenen ni se elija uno
    func renglones(_ I: Inventario) -> some View { let l = C.inv.lista, juntos = C.inv.orden == .excel && C.inv.grupo.isEmpty, uno = { (x: Articulo) in let e = x.estado(); return EnLista(t: x.nombre, p: (juntos || !C.inv.grupo.isEmpty ? "" : "\(x.cat), ") + Self.uds(x), si: C.inv.sel == x.id, e: e == .cad ? "Caducado" : e == .pronto ? "Caduca pronto" : x.urge ? "Urge" : "", c: e == .cad ? .mal : .ojo) { C.inv.sel = x.id } }
        return ScrollView { LazyVStack(alignment: .leading, spacing: 0) { EnLista(t: "Resumen", p: plural(I.lista.count, "material", "materiales"), si: !l.contains { $0.id == C.inv.sel }) { C.inv.sel = nil }
            if l.isEmpty { Text(C.inv.busca.limpio.isEmpty ? "No hay nada en este grupo con ese filtro." : "No hay nada que coincida con «\(C.inv.busca.limpio)».").foregroundColor(GRIS).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16).padding(.vertical, 14) }
            if juntos { ForEach(I.grupos.filter { g in l.contains { $0.cat == g } }, id: \.self) { g in Text(g).font(.system(size: 13*ESC, weight: .semibold)).foregroundColor(GRIS).padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 6); ForEach(l.filter { $0.cat == g }) { uno($0) } } } else { ForEach(l) { uno($0) } } } } }
    @ViewBuilder func ficha(_ x: Articulo) -> some View { let e = x.estado(); grande(x.nombre); Text(x.cat).foregroundColor(GRIS)
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 12*ESC) { dato("Unidades") { Text(x.txt.isEmpty ? "Sin cantidad" : x.txt).font(.system(size: 26*ESC, weight: .semibold)) }; dato("Caducidad") { Text(x.cadTxt.isEmpty ? "Sin fecha" : x.cadTxt) }
            if x.cad != nil { dato("Estado") { Estado(t: e == .cad ? "Caducado" : e == .pronto ? "Caduca en 3 meses o menos" : "En fecha", c: e == .cad ? .mal : e == .pronto ? .ojo : .bien) } }
            dato("Reponer") { Text(x.urge ? "Urge" : "No está marcado").fontWeight(x.urge ? .semibold : .regular).foregroundColor(x.urge ? OJO : TINTA) }; ForEach(x.mas.indices, id: \.self) { i in dato(x.mas[i].0) { Text(x.mas[i].1).fixedSize(horizontal: false, vertical: true) } } }.textSelection(.enabled).padding(.top, 10) }
    func dato<V: View>(_ t: String, @ViewBuilder _ v: () -> V) -> some View { GridRow { Text(t).foregroundColor(GRIS).frame(width: 140*ESC, alignment: .leading); v() } }
    /// Sin ningún material elegido: cuántos hay en cada grupo. Cada cifra filtra la lista
    @ViewBuilder func resumen(_ I: Inventario) -> some View { grande("Resumen del inventario"); Text("Pulsa una cifra para ver esos materiales en la lista, o elige uno para ver su ficha.").foregroundColor(GRIS).fixedSize(horizontal: false, vertical: true)
        Grid(alignment: .leading, horizontalSpacing: 20*ESC, verticalSpacing: 9*ESC) { GridRow { ForEach(["Grupo", "Materiales", "Caducado", "En 3 meses", "Urge"], id: \.self) { Text($0).font(.system(size: 12*ESC, weight: .semibold)).foregroundColor(GRIS).fixedSize() } }
            ForEach(I.grupos + [""], id: \.self) { g in LINEA.frame(height: 1).gridCellUnsizedAxes(.horizontal); GridRow { Text(g.isEmpty ? "Total" : g).fontWeight(g.isEmpty ? .semibold : .regular); cifra(I, g, .todo, AZUL); cifra(I, g, .cad, ROJO); cifra(I, g, .pronto, OJO); cifra(I, g, .urge, OJO) } } }.frame(maxWidth: 760*ESC, alignment: .leading).padding(.top, 8) }
    @ViewBuilder func cifra(_ I: Inventario, _ g: String, _ f: Existencias.Filtro, _ c: Color) -> some View { let n = I.lista.filter { (g.isEmpty || $0.cat == g) && Existencias.pasa($0, f) }.count
        if n > 0 { Button { C.inv.grupo = g; C.inv.filtro = f; C.inv.busca = "" } label: { Text("\(n)").fontWeight(.semibold).foregroundColor(c).padding(.trailing, 12).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("\(n) en \(g.isEmpty ? "todo el inventario" : g)") } else { Text("") } }
}

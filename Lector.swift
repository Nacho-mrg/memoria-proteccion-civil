import PDFKit
import Vision
import AppKit
import CryptoKit

let MES = ["","Enero","Febrero","Marzo","Abril","Mayo","Junio","Julio","Agosto","Septiembre","Octubre","Noviembre","Diciembre"]

// MARK: utilidades de texto
extension String {
    var llano: String { folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es")).lowercased() }
    var limpio: String { split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }
    func grupos(_ p: String) -> [[String]] {
        let r = try! NSRegularExpression(pattern: p, options: [.caseInsensitive]); let n = self as NSString
        return r.matches(in: self, range: NSRange(location: 0, length: n.length)).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : n.substring(with: m.range(at: $0)) } }
    }
    func hay(_ p: String) -> Bool { range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
    func cambia(_ p: String, _ s: String) -> String { replacingOccurrences(of: p, with: s, options: [.regularExpression, .caseInsensitive]) }
}

// MARK: lectura de PDF
struct Campo { var p: Int, x: Double, y: Double, v: String }
struct Parte {
    var ruta: String, nombre: String, carpeta: String
    var campos: [Campo] = [], texto = "", ocr = false, tipo = ""
    var huella = ""
    func en(_ p: Int, _ x: ClosedRange<Double>, _ y: ClosedRange<Double>) -> String {
        campos.filter { $0.p == p && x.contains($0.x) && y.contains($0.y) }
            .sorted { ($0.y, -$0.x) > ($1.y, -$1.x) }.map(\.v).joined(separator: "\n")
    }
}

/// Un parte: su ruta dentro de la carpeta del año y cómo leerlo (de la carpeta original o de la copia cifrada)
struct Fuente { var rel: String; var datos: () -> Data? }
func leerPDF(_ f: Fuente) -> Parte? {
    guard let c = f.datos(), let d = PDFDocument(data: c), let pag = d.page(at: 0) else { return nil }
    let rel = f.rel, nombre = ((rel as NSString).lastPathComponent as NSString).deletingPathExtension
    var r = Parte(ruta: rel, nombre: nombre, carpeta: rel.split(separator: "/").dropLast().last.map(String.init) ?? "")
    for i in 0..<d.pageCount {
        guard let p = d.page(at: i) else { continue }
        r.texto += (p.string ?? "") + "\n"
        for a in p.annotations where a.type == "Widget" && a.widgetFieldType != .button {
            let v = (a.widgetStringValue ?? "").replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            if !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { r.campos.append(Campo(p: i+1, x: a.bounds.minX, y: a.bounds.minY, v: v)) }
        }
        // las casillas solo cuentan para distinguir copias exactas
    }
    if r.campos.isEmpty && r.texto.limpio.count < 60 {      // parte escaneado: reconocimiento de texto del propio Mac
        r.ocr = true
        let b = pag.bounds(for: .mediaBox)
        let im = pag.thumbnail(of: NSSize(width: b.width*3, height: b.height*3), for: .mediaBox)
        if let cg = im.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let q = VNRecognizeTextRequest(); q.recognitionLanguages = ["es-ES"]; q.usesLanguageCorrection = false
            try? VNImageRequestHandler(cgImage: cg).perform([q])
            for o in q.results ?? [] { if let t = o.topCandidates(1).first {
                r.campos.append(Campo(p: 1, x: o.boundingBox.minX*595, y: o.boundingBox.minY*842, v: t.string)); r.texto += t.string + "\n" } }
        }
    }
    let n = (nombre + " " + r.texto).llano
    if n.contains("parte de actividad") || nombre.llano.hasPrefix("actividad") { r.tipo = "actividad" }
    else if n.contains("motivo de intervencion") || nombre.llano.hasPrefix("asistencial") { r.tipo = "asistencial" }
    else if n.contains("botiquin") || n.contains("revision general") { r.tipo = "revision" }
    let s = r.campos.map { "\($0.p),\(Int($0.x)),\(Int($0.y)),\($0.v)" }.sorted().joined(separator: "|")
    r.huella = r.tipo + SHA256.hash(data: Data(s.utf8)).description
    return r
}

// MARK: indicativos, horas y fechas
func indicativos(_ s: String) -> [String] {
    s.grupos(#"(?<![A-Za-z])(DELTA|VICTOR|ECO|[DVE])[\s\-_]*(\d{1,2})(?![\d:])"#).map { g in
        String(g[1].uppercased().first!) + "-" + String(format: "%02d", Int(g[2])!) }
}
func persona(_ id: String) -> String { String(id.suffix(2)) }   // el número identifica a la persona aunque cambie V/D/E
func horas(_ s: String) -> [Double] {
    s.cambia("(?<![A-Za-z])O(?=\\d:)", "0").grupos(#"(?<!\d)(\d{1,2})['´]?\s*[:;.,]\s*(\d{1,2})(?!\d)"#).compactMap { g in
        guard let h = Double(g[1]), let m = Double(g[2]), h <= 24, m < 60 else { return nil }
        return h == 23 && m == 59 ? 24 : h + m/60 }
}
/// Columna de horas; las comillas (") repiten la hora anterior.
func columna(_ s: String) -> (h: [Double], comillas: Bool) {
    var o: [Double] = [], c = false
    for l in s.components(separatedBy: "\n") {
        if let h = horas(l).first { o.append(h) } else if l.contains("\"") || l.contains("”"), let u = o.last { o.append(u); c = true }
    }
    return (o, c)
}
struct Fecha { var a: Int?; var m: Int; var d: Int? }
func fecha(_ t: String) -> Fecha? {
    let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
    func ok(_ a: Int?, _ m: Int?, _ d: Int?) -> Fecha? {
        guard let m, let d, (1...12).contains(m), (1...31).contains(d) else { return nil }
        return Fecha(a: a.map { $0 < 100 ? 2000+$0 : $0 }, m: m, d: d) }
    if let g = s.grupos(#"(\d{4})[/\-. ](\d{1,2})[/\-. ](\d{1,2})"#).first, let f = ok(Int(g[1]), Int(g[2]), Int(g[3])) { return f }
    if let g = s.grupos(#"(\d{1,2})[/\-. ](\d{1,2})[/\-. ](\d{2,4})"#).first, let f = ok(Int(g[3]), Int(g[2]), Int(g[1])) { return f }
    if let g = s.grupos(#"(\d{1,2})/(\d{1,2})"#).first, let f = ok(nil, Int(g[2]), Int(g[1])) { return f }
    return fechaJunta(s)
}
func fechaJunta(_ s: String) -> Fecha? {   // 20260314, 2026066, 260317
    for g in s.grupos(#"\d{6,}"#) {
        var c = Array(g[0]); if c.count == 9 && c[6] == "0" { c.remove(at: 6) }      // 202605024 -> 20260524
        func n(_ a: Int, _ b: Int) -> Int { b <= c.count ? Int(String(c[a..<b])) ?? 0 : 0 }
        for (a, m, d) in [(n(0,4), n(4,6), c.count == 7 ? n(6,7) : n(6,8)), (2000+n(0,2), n(2,4), n(4,6))]
            where (2015...2099).contains(a) && (1...12).contains(m) && (1...31).contains(d) { return Fecha(a: a, m: m, d: d) }
    }
    return nil
}
/// Los asistenciales se numeran año + mes + nº de parte del mes (20260503, 202605112): del nombre solo valen año y mes
func fechaNombre(_ p: Parte) -> Fecha? {
    if p.tipo == "asistencial", let g = p.nombre.grupos(#"(?<!\d)(20\d\d)(0[1-9]|1[0-2])\d{1,3}(?!\d)"#).first { return Fecha(a: Int(g[1]), m: Int(g[2])!, d: nil) }
    return fechaJunta(p.nombre)
}
func mesCarpeta(_ s: String) -> Int? {
    let t = s.llano
    if let i = MES.indices.dropFirst().first(where: { t.contains(MES[$0].llano) || ($0 == 9 && t.contains("setiembre")) }) { return i }
    if let g = t.grupos(#"^\s*(\d{1,2})(?!\d)"#).first, let n = Int(g[1]), (1...12).contains(n) { return n }
    return nil
}

// MARK: datos
struct Turno: Codable { var id: String, ini: Double, fin: Double }
struct Servicio: Codable {
    var mes: Int; var dia: Int?; var clase: String, titulo: String, notas = "", turnos: [Turno] = [], ids: [String] = []
    var ini: Double?; var fin: Double?; var origen: [String], sinParte = false
    var nHist: Int? = nil, hHist: Double? = nil      // asistentes y horas del histórico, si está
    var van: [String]? = nil, dura: Double? = nil      // servicio del histórico: quién consta que fue y cuánto duró
    var horas: Double { hHist ?? turnos.reduce(0) { $0 + $1.fin - $1.ini } }
    var gente: Int { nHist ?? Set(ids.map(persona)).count }
}
struct Intervencion: Codable { var mes: Int; var dia: Int?; var hora: Double?; var cat: String; var motivo: String; var origen: [String]; var paciente: String; var lugar: String
    var sanitaria: Bool { SANIT.contains(cat) } }
struct Incidencia: Codable { var mes: Int; var dia: Int?; var veh: String, texto: String, origen: String, clave: String }
let C_ = "Caídas y traumatismos", SI = "Síncopes y mareos", ET = "Intoxicaciones etílicas", TR = "Accidentes de tráfico", OT = "Otras asistencias"
let IN = "Incendios", NU = "Avisos nulos", EL = "Elementos caídos y vía pública", VE = "Tráfico y vehículos", OG = "Otras generales"
let SANIT: Set<String> = [C_, SI, ET, TR, OT]
struct Revision: Codable { var mes: Int; var dia: Int?; var veh: String, origen: String }
struct Aviso: Codable { var origen: String, texto: String }
struct Analisis: Codable {
    var anio = 0, servicios: [Servicio] = [], intervenciones: [Intervencion] = [], incidencias: [Incidencia] = [], avisos: [Aviso] = []
    var nPDF = 0, mesesConPartes: Set<Int> = [], revisiones: [Revision] = []
    var extra: [Extra]? = nil, cruce: Cruce? = nil      // lo que aporta el histórico
}

func analizar(_ raiz: URL, progreso: @escaping (Double) -> Void = { _ in }) -> Analisis {
    var urls: [URL] = []
    if let e = FileManager.default.enumerator(at: raiz, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
        for case let u as URL in e where u.pathExtension.lowercased() == "pdf" { urls.append(u) } }
    let base = raiz.resolvingSymlinksInPath()
    return analizar(urls.map { $0.resolvingSymlinksInPath() }.map { u in Fuente(rel: u.path.replacingOccurrences(of: base.path + "/", with: "")) { try? Data(contentsOf: u) } }, progreso: progreso)
}
func analizar(_ fuentes: [Fuente], progreso: @escaping (Double) -> Void = { _ in }) -> Analisis {
    var A = Analisis(); let urls = fuentes.sorted { $0.rel.localizedStandardCompare($1.rel) == .orderedAscending }
    A.nPDF = urls.count
    var partes: [Parte] = [], vistas: [String: String] = [:]
    // lectura en paralelo; el recuento se hace después, siempre en el mismo orden
    var leidos = [Parte?](repeating: nil, count: urls.count), hechos = 0
    let cerrojo = NSLock(), hilos = min(6, max(2, ProcessInfo.processInfo.activeProcessorCount - 2))
    DispatchQueue.concurrentPerform(iterations: hilos) { h in
        for i in stride(from: h, to: urls.count, by: hilos) {
            let p = autoreleasepool { leerPDF(urls[i]) }
            cerrojo.lock(); leidos[i] = p; hechos += 1; let n = hechos; cerrojo.unlock(); progreso(Double(n)/Double(urls.count))
        } }
    for (i, u) in urls.enumerated() {
        do {
            if let p = leidos[i] {
                if p.tipo.isEmpty { A.avisos.append(Aviso(origen: p.ruta, texto: "No es un parte reconocible: no se ha contado.")) }
                else if p.campos.isEmpty && p.tipo != "revision" { A.avisos.append(Aviso(origen: p.ruta, texto: "El parte está en blanco: no se ha contado.")) }
                else if let v = vistas[p.huella], !p.campos.isEmpty { A.avisos.append(Aviso(origen: p.ruta, texto: "Copia exacta de \(v): se cuenta una sola vez.")) }
                else { vistas[p.huella] = p.ruta; partes.append(p) }
            } else { A.avisos.append(Aviso(origen: (u.rel as NSString).lastPathComponent, texto: "No se ha podido abrir el PDF.")) }
        }
    }
    var anios: [Int: Int] = [:]
    func situar(_ p: Parte, _ escrito: String) -> (Int, Int?)? {
        let porCarpeta = p.ruta.split(separator: "/").dropLast().reversed().lazy.compactMap { mesCarpeta(String($0)) }.first
        let mc = porCarpeta ?? fechaNombre(p)?.m        // sin carpeta de mes, manda el mes del nombre del archivo
        let por = porCarpeta != nil ? "por la carpeta" : "por el nombre del archivo"
        let fe = fecha(escrito), fn = p.tipo == "asistencial" ? nil : fechaJunta(p.nombre)
        for f in [fe, fn, fechaNombre(p)] { if let a = f?.a, (2015...2099).contains(a) { anios[a, default: 0] += 1; break } }
        if p.ocr, let f = fn { return (f.m, f.d) }
        if let f = fe, f.m == mc || mc == nil || fn?.m == f.m {
            if let n = fn, n.m == f.m, n.d != f.d { A.avisos.append(Aviso(origen: p.ruta, texto: "El parte dice día \(f.d ?? 0) y el nombre del archivo día \(n.d ?? 0): se usa el del parte.")) }
            return (f.m, f.d) }
        if let f = fn { if fe != nil { A.avisos.append(Aviso(origen: p.ruta, texto: "La fecha escrita (\(escrito.limpio)) no encaja con \(porCarpeta != nil ? "la carpeta" : "el nombre del archivo"); se usa la del nombre del archivo.")) }; return (f.m, f.d) }
        if let mc {
            if fe != nil { A.avisos.append(Aviso(origen: p.ruta, texto: "La fecha escrita (\(escrito.limpio)) no es de \(MES[mc].lowercased()); se cuenta en ese mes \(por).")) }
            else { A.avisos.append(Aviso(origen: p.ruta, texto: "Sin fecha legible; se cuenta en \(MES[mc].lowercased()) \(por).")) }
            return (mc, fe?.d) }
        A.avisos.append(Aviso(origen: p.ruta, texto: "No se puede saber de qué mes es: no se ha contado.")); return nil
    }
    struct Rastro { var mes: Int, dia: Int; var hora: Double?; var revision = false; var titulo: String, ids: [String], origen: String }
    var rastros: [Rastro] = []
    for p in partes {
        switch p.tipo {
        case "actividad":
            var s = leerActividad(p, &A.avisos)
            guard let (m, d) = situar(p, s.1) else { continue }
            s.0.mes = m; s.0.dia = d; A.mesesConPartes.insert(m)
            // dos versiones del mismo parte (p. ej. "(1)"): se queda la más completa
            if let j = A.servicios.firstIndex(where: { $0.mes == m && $0.dia == d && $0.ini == s.0.ini && $0.ids.first.map(persona) == s.0.ids.first.map(persona) }) {
                A.avisos.append(Aviso(origen: p.ruta, texto: "Mismo servicio que \(A.servicios[j].origen[0]): se cuenta una vez, con la versión más completa."))
                if s.0.horas > A.servicios[j].horas { s.0.origen += A.servicios[j].origen; A.servicios[j] = s.0 } else { A.servicios[j].origen += s.0.origen }
            } else { A.servicios.append(s.0) }
            A.incidencias += incidenciasDeServicio(s.0, p)
        case "asistencial":
            let mot = p.en(1, 185...200, 545...560).limpio, val = p.en(2, 65...80, 440...500).limpio
            let esc = p.en(1, 220...236, 618...636), hs = horas(p.en(1, 340...356, 618...636)).first ?? p.en(1, 340...356, 618...636).grupos(#"^\s*(\d{1,2})\s*[ap]?\.?m"#).first.flatMap { Double($0[1]) }
            let inter = p.en(1, 65...80, 575...600), tit = p.en(1, 110...130, 618...632)
            if mot.isEmpty && val.isEmpty { A.avisos.append(Aviso(origen: p.ruta, texto: "Parte asistencial sin motivo ni valoración: no se ha contado.")); continue }
            guard let (m, d) = situar(p, esc) else { continue }
            A.mesesConPartes.insert(m)
            let pac = p.en(1, 170...300, 512...532).llano.cambia("[^a-z]", "")
            let v = Intervencion(mes: m, dia: d, hora: hs, cat: categoria(mot, val, pac.count > 2), motivo: mot, origen: [p.ruta], paciente: pac, lugar: p.en(1, 265...290, 575...600).llano.limpio)
            if let j = A.intervenciones.firstIndex(where: { mismaIntervencion($0, v) }) {
                A.avisos.append(Aviso(origen: p.ruta, texto: "Misma intervención que \(A.intervenciones[j].origen[0]): se cuenta una vez."))
                A.intervenciones[j].origen.append(p.ruta)
            } else {
                A.intervenciones.append(v)
                if mot.isEmpty { A.avisos.append(Aviso(origen: p.ruta, texto: "Sin motivo escrito; clasificada como «\(v.cat)» por la valoración.")) }
            }
            if let d { rastros.append(Rastro(mes: m, dia: d, hora: hs, titulo: tit.limpio, ids: indicativos(inter), origen: p.ruta)) }
        default:
            let arriba = p.campos.filter { $0.p == 1 && $0.y > 630 && $0.y < 670 }
            let fs = p.ocr ? "" : arriba.filter { (225...255).contains($0.x) }.map(\.v).joined(), hs = arriba.filter { $0.x > 340 && $0.x < 420 }.map(\.v).joined()
            let tit = arriba.filter { $0.x < 100 }.map(\.v).joined(separator: " ").cambia("SERVICIO:?|BOTIQUIN:?", "").limpio
            guard let (m, d) = situar(p, fs) else { continue }
            A.mesesConPartes.insert(m); A.revisiones.append(Revision(mes: m, dia: d, veh: vehiculo(p), origen: p.ruta))
            let firmas = p.campos.filter { $0.x > 195 && $0.x < 330 && $0.y > 120 && $0.y < 185 && $0.v.count < 40 }.map(\.v).joined(separator: " ")
            if let d { rastros.append(Rastro(mes: m, dia: d, hora: horas(hs).first, revision: true, titulo: tit, ids: indicativos(firmas), origen: p.ruta)) }
            let obs = p.ocr ? "" : p.campos.filter { ($0.y < 30 && $0.x < 200) || ($0.x > 200 && $0.x < 215 && $0.y > 170 && $0.y < 200) }.map(\.v).joined(separator: "\n")
            if let i = incidenciaRevision(obs, vehiculo(p), m, d, p.ruta) { A.incidencias.append(i) }
        }
    }
    // servicios de los que no hay parte de actividad, pero sí asistencial o revisión de vehículo
    func cubierto(_ r: Rastro, _ todos: [Servicio], _ ayer: [Servicio]) -> Bool {
        // una guardia con otra gente a la vez que un evento es otro servicio
        let quien = Set(r.ids.map(persona))
        let hoy = todos.filter { s in !(s.clase == "E" && r.titulo.llano.contains("guardia") && !quien.isEmpty && quien.isDisjoint(with: s.ids.map(persona))) }
        guard let t = r.hora else { return !hoy.isEmpty }
        for s in hoy { guard let a = s.ini else { return true }; if t >= a-2 && t <= (s.fin ?? a+6)+2 { return true }; if s.clase == "N" && t < 7 { return true } }
        for s in ayer { if let f = s.fin, t+24 <= f+2 { return true } }
        return false
    }
    let conParte = A.servicios; var sueltos: [String: [Rastro]] = [:]
    func turnoDe(_ r: Rastro) -> String? {
        if let t = r.hora, t < 7 { return "N" }
        let l = r.titulo.llano
        if l.contains("tarde") { return "T" }; if l.contains("manan") { return "M" }; if l.contains("noche") || l.contains("noct") { return "N" }
        guard let t = r.hora else { return r.titulo.isEmpty ? nil : "M" }
        return t < 15 ? "M" : t < 21.5 ? "T" : "N"
    }
    for r in rastros {
        let hoy = conParte.filter { $0.mes == r.mes && $0.dia == r.dia }
        let ayer = conParte.filter { $0.mes == r.mes && $0.dia == r.dia-1 }
        if cubierto(r, hoy, ayer) { continue }
        if r.revision, hoy.contains(where: { $0.clase != "E" }) { A.avisos.append(Aviso(origen: r.origen, texto: "Revisión fuera del horario del parte de actividad de ese día: no se cuenta como otro servicio.")); continue }
        guard let t = turnoDe(r) else { A.avisos.append(Aviso(origen: r.origen, texto: "Revisión de un día sin parte de actividad y sin turno: no se cuenta como servicio.")); continue }
        sueltos[String(format: "%02d-%02d-%@", r.mes, r.dia, t == "N" ? "N" : "D"), default: []].append(r)
    }
    for (k, g) in sueltos.sorted(by: { $0.key < $1.key }) {
        let ts = Set(g.compactMap(turnoDe)), cl = k.hasSuffix("N") ? "N" : ts.count > 1 ? "D" : ts.first!
        let tit = g.map(\.titulo).max { especial($0).count < especial($1).count } ?? ""
        A.servicios.append(Servicio(mes: g[0].mes, dia: g[0].dia, clase: cl, titulo: tit, ids: Array(Set(g.flatMap(\.ids))).sorted(), origen: g.map(\.origen), sinParte: true))
        A.avisos.append(Aviso(origen: g[0].origen, texto: "No hay parte de actividad del \(g[0].dia)/\(g[0].mes) (\(NOMBRE[cl]!.lowercased())): cuenta como servicio, pero sin horas."))
    }
    for i in A.servicios where i.ocrDudoso { A.avisos.append(Aviso(origen: i.origen[0], texto: "Parte escaneado, leído por reconocimiento de texto: \(i.gente) \(i.gente == 1 ? "voluntario" : "voluntarios") y \(fmt(i.horas)) horas. Compruébalo.")) }
    A.servicios.sort { ($0.mes, $0.dia ?? 0, $0.ini ?? 0) < ($1.mes, $1.dia ?? 0, $1.ini ?? 0) }
    A.intervenciones.sort { ($0.mes, $0.dia ?? 0, $0.hora ?? 0) < ($1.mes, $1.dia ?? 0, $1.hora ?? 0) }
    var ya = Set<String>()
    A.incidencias = A.incidencias.sorted { ($0.mes, $0.dia ?? 0) < ($1.mes, $1.dia ?? 0) }.filter { ya.insert("\($0.mes)\($0.veh)\($0.clave)").inserted }
    A.anio = anios.max { $0.value < $1.value }?.key ?? Calendar.current.component(.year, from: Date())
    return A
}
extension Servicio { var ocrDudoso: Bool { notas.hasPrefix("\u{1}") } }
let NOMBRE = ["M": "Guardia de mañana", "T": "Guardia de tarde", "D": "Guardia de mañana y tarde", "N": "Guardia de noche", "E": "Preventivo o evento"]
func fmt(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(format: "%.1f", (d*10).rounded()/10).replacingOccurrences(of: ".", with: ",") }

// MARK: parte de actividad
func leerActividad(_ p: Parte, _ av: inout [Aviso]) -> (Servicio, String) {
    typealias J = (id: String, i: Double?, f: Double?)
    var jefes: [J] = [], filas: [J] = [], tit = "", fec = "", obs = "", raro = false, comillas = false
    func jefe(_ a: String, _ b: String, _ c: String) {
        if let i = indicativos(a).first { var f = horas(c).first; let h = horas(b).first; if f == h { f = nil }; jefes.append((i, h, f)) }
        else if horas(b).first != nil, jefes.isEmpty, horas(c).first != nil { jefes.append(("", horas(b).first, horas(c).first)) } }
    if p.ocr {
        let L = p.campos.sorted { $0.y > $1.y }
        for c in L where c.y > 615 && c.y < 640 && (c.v.hay("SERVICIO:") || !c.v.hay("FECHA")) { tit += c.v.cambia("^.*SERVICIO:", "") }
        for y in [583.0...600.0, 570.0...582.9] {
            let z = L.filter { y.contains($0.y) }
            jefe(z.filter { $0.x < 190 }.map(\.v).joined(separator: " ").cambia("INDICATIVO", ""), z.filter { $0.x >= 190 && $0.x < 310 }.map(\.v).joined(separator: " "), z.filter { $0.x >= 310 }.map(\.v).joined(separator: " ")) }
        let z = L.filter { $0.y > 312 && $0.y < 432 }
        func col(_ x: Range<Double>, _ x2: Range<Double>, _ x3: Range<Double>) {
            let a = z.filter { x.contains($0.x) }.flatMap { indicativos($0.v.cambia("INDICATIVO", "")) }
            let b = z.filter { x2.contains($0.x) }.flatMap { horas($0.v) }, c = z.filter { x3.contains($0.x) }.flatMap { horas($0.v) }
            if a.count != b.count || a.count != c.count { raro = raro || !a.isEmpty }
            for (i, id) in a.enumerated() { filas.append((id, i < b.count ? b[i] : nil, i < c.count ? c[i] : nil)) } }
        col(60..<150, 150..<225, 225..<300); col(300..<390, 390..<466, 466..<560)
        obs = L.filter { $0.y < 238 && $0.x < 200 && !$0.v.hay("OBSERVACIONES") }.map(\.v).joined(separator: "\n")
    } else {
        tit = p.en(1, 290...310, 598...610); fec = p.en(1, 100...118, 598...610); obs = p.en(1, 70...85, 5...20)
        for y in [564.0...575.0, 545.0...560.0] { jefe(p.en(1, 118...130, y), p.en(1, 252...266, y), p.en(1, 370...382, y)) }
        if p.campos.contains(where: { $0.x > 60 && $0.x < 75 && $0.y > 300 && $0.y < 400 }) {          // plantilla con desplegables
            for (a, b, c) in [(68.0, 171.0, 226.0), (255.0, 349.0, 403.0)] {
                for y in [397.0, 384.5, 371.5, 358, 345, 331, 319.5, 306] {
                    if let id = indicativos(p.en(1, a-4...a+4, y-4...y+4)).first {
                        filas.append((id, horas(p.en(1, b-4...b+4, y-4...y+4)).first, horas(p.en(1, c-4...c+4, y-4...y+4)).first)) } } }
        } else {                                                                                      // plantilla con columnas de texto
            for (a, b, c) in [(117.0, 195.0, 268.0), (366.0, 441.0, 523.0)] {
                let y = 285.0...300.0, ids = indicativos(p.en(1, a-6...a+6, y))
                var (i, k1) = columna(p.en(1, b-6...b+6, y)), (f, k2) = columna(p.en(1, c-6...c+6, y))
                if ids.isEmpty { continue }
                comillas = comillas || k1 || k2
                if i.isEmpty != f.isEmpty {     // solo hay una columna escrita: ¿son horas de inicio o de fin?
                    let u = i + f, ref = jefes.first?.i ?? 0, ult = jefes.compactMap(\.f).max() ?? 24
                    let sonInicio = u.allSatisfy { $0 <= ref } || (f.isEmpty && u.max()! < ult)
                    if sonInicio { i = u; f = [] } else { f = u; i = [] }
                    raro = true }
                for (q, h) in [(0, i), (1, f)] where !h.isEmpty && h.count != ids.count {
                    if Set(h).count == 1 { if q == 0 { i = Array(repeating: h[0], count: ids.count) } else { f = Array(repeating: h[0], count: ids.count) } } else { raro = true } }
                for (n, id) in ids.enumerated() { filas.append((id, n < i.count ? i[n] : nil, n < f.count ? f[n] : nil)) }
            }
        }
    }
    let ini = jefes.compactMap(\.i).min() ?? filas.compactMap(\.i).min()
    func tras(_ f: Double?, _ i: Double?) -> Double? { guard let f, let i else { return f }; return f == i ? nil : f < i ? f+24 : f }
    var fin = jefes.compactMap { tras($0.f, $0.i ?? ini) }.max()
    if fin == nil { fin = filas.compactMap { tras($0.f, $0.i ?? ini) }.max() }
    var s = Servicio(mes: 0, dia: nil, clase: "", titulo: tit.limpio, notas: obs, ini: ini, fin: fin, origen: [p.ruta])
    var hechos = Set<String>(), completa = false
    let enLista = Set(filas.map { persona($0.id) })
    for (n, r) in (jefes.filter { !$0.id.isEmpty } + filas).enumerated() {
        let esJefe = n < jefes.filter { !$0.id.isEmpty }.count
        s.ids.append(r.id)
        if esJefe && enLista.contains(persona(r.id)) { continue }        // sus horas están en la lista de voluntarios
        if !hechos.insert(persona(r.id)).inserted { continue }
        if r.i == nil || r.f == nil { completa = true }
        if let a = r.i ?? ini, var b = tras(r.f, a) ?? fin { if b <= a { b = max(fin ?? a, a) }; if b-a <= 24 { s.turnos.append(Turno(id: r.id, ini: a, fin: b)) } }
    }
    if let x = s.turnos.map(\.fin).max(), let f = fin { fin = max(f, x); s.fin = fin }
    // tipo de servicio
    let l = tit.llano
    let dura = (fin ?? 0) - (ini ?? 0)
    if !l.limpio.isEmpty && !l.hay("gua?r?dia") { s.clase = "E" }
    else if let a = ini, let b = fin { s.clase = a < 6 || a >= 21 ? "N" : a >= 14 ? "T" : (b <= 17.5 && dura <= 9) ? "M" : "D" }
    else { s.clase = l.contains("tarde") ? "T" : l.contains("noche") || l.contains("noct") ? "N" : "M" }
    if s.ids.isEmpty { av.append(Aviso(origen: p.ruta, texto: "No se ha leído ningún voluntario.")) }
    if fin == nil { av.append(Aviso(origen: p.ruta, texto: "Sin hora final: cuenta como servicio, con 0 horas.")) }
    else if comillas { av.append(Aviso(origen: p.ruta, texto: "Horas con comillas (\"): se ha repetido la hora de arriba. Compruébalas.")) }
    else if raro || completa { av.append(Aviso(origen: p.ruta, texto: "Horas incompletas de algún voluntario: se ha usado el horario del jefe de guardia (\(fmt(s.horas)) horas en total).")) }
    if p.ocr { s.notas = "\u{1}" + s.notas }
    return (s, fec)
}

// MARK: asistenciales
func mismaIntervencion(_ a: Intervencion, _ b: Intervencion) -> Bool {
    guard a.mes == b.mes, a.dia == b.dia, a.hora != nil, a.hora == b.hora else { return false }
    if a.paciente.count > 2 && b.paciente.count > 2 { return a.paciente == b.paciente || a.paciente.contains(b.paciente) || b.paciente.contains(a.paciente) || distancia(a.paciente, b.paciente) <= 3 }
    if a.paciente.count > 2 || b.paciente.count > 2 { return false }
    return a.motivo.llano.limpio == b.motivo.llano.limpio || (!a.lugar.isEmpty && a.lugar == b.lugar)
}
func distancia(_ a: String, _ b: String) -> Int {
    let x = Array(a), y = Array(b); var d = Array(0...y.count)
    for i in 1...max(x.count, 1) where i <= x.count { var p = d[0]; d[0] = i
        for j in 1...max(y.count, 1) where j <= y.count { let t = d[j]; d[j] = min(d[j]+1, d[j-1]+1, p + (x[i-1] == y[j-1] ? 0 : 1)); p = t } }
    return d[y.count]
}
func categoria(_ mot: String, _ val: String, _ pac: Bool) -> String {
    let m = mot.llano, v = val.llano, t = m.limpio.isEmpty ? v : m
    if !pac && (m + " " + v).hay("quema controlada|aviso falso|falsa alarma|falso aviso|direccion era falsa|no habia nadie|no hay nadie|nadie se encuentra|negativ|no apreciamos|no se aprecia|no hay contenedor|anulan|anulad|todo controlado|nos desactiva|coche averiado") { return NU }
    if t.hay("atropello|accidente|colision|choque|vuelco|salida de (la )?via|salido de (la )?via") { return pac || v.hay("consciente|ctes|constantes") ? TR : VE }
    if t.hay("incendi|ardiendo|fuego|\\bquema|fogata|chimenea|humo") && !t.hay("quemadura|intoxic") { return IN }
    if t.hay("cable|farola|vallado|teja|tendido|alcantarilla|arbol|\\brama|cornisa|canalon|cartel") { return EL }
    if t.hay("cuneta|vehiculo averiado|corte de trafico|balizamiento") { return VE }
    if t.hay("fuga|olor a gas|ganado|animal|mochila|forestal|apertura de puerta|inundaci") { return OG }
    if t.hay("etilic|ebri[oa]|alcohol|embriag") { return ET }
    if t.hay("sincop|mare[oa]|lipotimia|desmayo|desvanec") { return SI }
    if t.hay("caid|golpe|\\bcorte|herid|fractur|esguince|esquince|lesion|trauma|cristal|contusi|agresi|torced|luxaci|quemadura") { return C_ }
    return pac ? OT : OG
}

// MARK: vehículos
func vehiculo(_ p: Parte) -> String {
    if let g = p.texto.grupos(#"VEHICULO:\s*(ALFA|TANGO|[AMRT])[-\s]*([0O]?\d?)"#).first(where: { !$0[2].isEmpty }) { return normVeh(g[1], g[2]) }
    if let g = p.nombre.grupos(#"([AMRT])[-\s]*(\d{1,2}?)\D*20\d{6}"#).first { return normVeh(g[1], g[2]) }
    return "vehículo"
}
func normVeh(_ l: String, _ n: String) -> String {
    let c = String(l.uppercased().first!), k = Int(n.replacingOccurrences(of: "O", with: "0")) ?? 0
    return c == "A" || c == "T" ? c + "-" + String(format: "%02d", k == 0 ? 2 : k) : "\(c)-\(k)"
}
let AVERIA: [(String, String)] = [("itv", "paso de la ITV"), ("presion baja|baja presion", "presión de ruedas"), ("rueda|neumatic|pincha", "ruedas"), ("\\bluz|\\bluces|estrobo|foco|faro\\b", "luces"), ("abolla|aranaz|chapa|retrovisor|parabrisas", "carrocería"),
    ("embrague|motor|freno|aceite|bateria|marcha|averia|no arranca", "mecánica"), ("sirena", "sirena"), ("\\bolor", "olor anómalo"), ("deterior|\\brot[oa]\\b|no funciona", "desperfecto")]
func frases(_ s: String) -> [String] { s.cambia(#"\.(\s|$)"#, "\n").components(separatedBy: "\n").map(\.limpio).filter { !$0.isEmpty } }
func incidenciaRevision(_ obs: String, _ veh: String, _ m: Int, _ d: Int?, _ o: String) -> Incidencia? {
    var clave: String?, buenas: [String] = []
    let juntas = obs.components(separatedBy: "\n").count > 1 && !obs.contains(". ") ? [obs.limpio] : []
    let f = frases(obs), lista = f.contains { l in AVERIA.contains { l.llano.hay($0.0) } } ? f : juntas
    for x in lista {
        let l = x.llano
        if l.hay("glucometr|termometr|pilas|linterna|canula|esfing|suero|guedel|compresa|\\bdesa\\b|reponer|repone|torniquete") { continue }
        if let k = AVERIA.first(where: { l.hay($0.0) }) { clave = clave ?? k.1; buenas.append(x) }
    }
    guard let clave else { return nil }
    return Incidencia(mes: m, dia: d, veh: veh, texto: frase(buenas.joined(separator: "; ")), origen: o, clave: clave)
}
func incidenciasDeServicio(_ s: Servicio, _ p: Parte) -> [Incidencia] {
    var ult: String?, o: [Incidencia] = []
    for f in frases(s.notas) {
        let v = f.grupos(#"(?<![A-Za-z])(ALFA|MIKE|ROMEO|TANGO|[AMRT])[-\s]*(\d{1,2})(?!\d)"#).last.map { normVeh($0[1], $0[2]) }
        let l = f.llano; ult = v ?? ult
        if let k = AVERIA.first(where: { l.hay($0.0) && l.hay("itv|\\bluz|\\bluces|abolla|averia|pincha|no funciona") }), let u = ult {
            o.append(Incidencia(mes: s.mes, dia: s.dia, veh: u, texto: k.0 == "itv" ? "Paso de la ITV" : k.1 == "luces" ? "Fallo de luces" : k.1 == "carrocería" ? "Desperfecto en la carrocería durante un servicio" : "Avería (\(k.1))", origen: p.ruta, clave: k.1)) }
    }
    return o
}

// MARK: redacción
let PUEBLOS = ["Alpedrete","Becerril","Cercedilla","Navalcarnero","Los Molinos","Moralzarzal","Collado Mediano","Collado Villalba","Collado","Móstoles","Rozas","Puerto Real","Navacerrada","Galapagar","El Escorial","Torrelodones","Villalba","San Lorenzo","Cerceda","Manzanares","Tres Cantos","Colmenar Viejo","El Boalo","Mataelpino","El Espinar","Rivas Vaciamadrid","Villarejo de Salvanés","Getafe"]
func frase(_ s: String) -> String {
    var t = s.limpio; let letras = t.filter(\.isLetter)
    if letras.filter(\.isUppercase).count > letras.count*6/10 { t = t.lowercased() }
    for p in PUEBLOS + ["Guadarrama","San Juan","Pilar","Domingo de Ramos","Dolores","Carnaval","Cáritas","Navidad","Reyes","Semana Santa","Agustinos","La Inmaculada","Villa de Guadarrama","IFISE","ACAR","ITV","La Jarosa","Policía Local"] {
        let q = p.llano.map { ["a": "[aá]", "e": "[eé]", "i": "[ií]", "o": "[oó]", "u": "[uú]"][$0] ?? String($0) }.joined()
        t = t.replacingOccurrences(of: "(?<![\\p{L}])\(q)(?![\\p{L}])", with: p, options: [.regularExpression, .caseInsensitive]) }
    for (a, b) in [("caida","caída"),("vehiculo","vehículo"),("electrico","eléctrico"),("transito","tránsito"),("arbol","árbol"),("caritas","Cáritas"),("sincope","síncope")] { t = t.replacingOccurrences(of: a, with: b, options: .caseInsensitive) }
    t = t.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:+/-"))
    return t.prefix(1).uppercased() + t.dropFirst()
}
/// Lo que queda del título al quitar "guardia ordinaria de mañana…"
func especial(_ t: String) -> String {
    let r = t.cambia(#"(?<![\p{L}])(gua?r?dia|ordinaria|orinaria|ordimaria|ordinari\p{L}*|nocturna|ma(ñ|n)ana(ña)?|manana|tarde|rarde|noche|fin de semana|lunes|martes|mi[eé]rcoles|jueves(?!\s+santo)|viernes(?!\s+santo)|s[aá]bado(?!\s+santo)|domingo(?!\s+de\s+ramos)|20\d\d|deportivo|JD|SA|concentraci[oó]n)(?![\p{L}])"#, " ").limpio
    return r.cambia(#"^([\s/+,.\-]|(de|y|del|la|a|e)(?=\s|$))+|([\s/+,.\-]|\s(de|y|del|la))+$"#, "").cambia(#"\s*/\s*"#, " / ").limpio
}
func anonimo(_ s: String) -> String {      // V-10 y V-14 -> 2 voluntarios
    let id = #"(?<![A-Za-z])(?:DELTA|VICTOR|ECO|[DVE])[\s\-_]*\d{1,2}-?(?!\d)"#
    let r = try! NSRegularExpression(pattern: "\(id)(?:(?:\\s*,\\s*|\\s+y\\s+|\\s+)\(id))*", options: [.caseInsensitive]); var o = s
    for m in r.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
        let q = Range(m.range, in: s)!, n = Set(indicativos(String(s[q])).map(persona)).count
        o.replaceSubrange(Range(m.range, in: o)!, with: n == 1 ? "un voluntario" : "\(n) voluntarios") }
    return o
}
func notasUtiles(_ s: String) -> [String] {
    frases(s.replacingOccurrences(of: "\u{1}", with: "")).filter { let l = $0.llano
        return l.hay("cubr|cubiert|preventiv|curso|encierr|carrera|procesi|desfile|cabalgata|botellas|prueba|marcha|pasacalles|elecciones|desplaza|se dirigen|romeria|hoguera")
            && !l.hay("paciente|intoxic|personal|abandona|llamada|conductor|dotacion|\\bjd\\b|jefe|incendio|itv") }.filter { $0.split(separator: " ").count > 2 }.map { frase(anonimo($0)) }
}

import Foundation
import Compression

// Histórico de servicios de la aplicación de la agrupación (Excel). En Windows, lo mismo está en windows/historico.js: cambiar los dos a la vez.
struct Fila: Codable, Equatable {
    var id: String, a: Int, mes: Int, dia: Int, ini: Double, dur: Double, clase: String, titulo: String, n: Int, san: Int, gen: Int, inc: Int, aviso: String?
    var fecha: Int { a*10000 + mes*100 + dia }
}
struct Historico: Codable { var archivo: String, fecha: Date, filas: [Fila]
    var anios: [Int] { Array(Set(filas.map(\.a))).sorted(by: >) } }
struct Extra: Codable { var mes: Int, san: Int, gen: Int, inc: Int }
struct Cruce: Codable { var servicios: Int, comunes: Int, soloPartes: Int, conPartes: Bool, anterior: Anterior?
    var antMeses: [Anterior?], vacios: [Int], excluidos: Bool }      // año anterior mes a mes; servicios sin ningún asistente, por meses, y si se han dejado fuera

// MARK: lectura del Excel
/// Lee un ZIP (los .xlsx y .docx lo son). quiere: qué archivos interesan
func abrirZip(_ d: Data, _ quiere: (String) -> Bool) -> [String: Data] {
    let b = [UInt8](d); var o: [String: Data] = [:], queda = 300_000_000
    func n(_ i: Int, _ k: Int) -> Int { i >= 0 && i+k <= b.count ? (0..<k).reduce(0) { $0 | Int(b[i+$1]) << (8*$1) } : 0 }
    guard b.count > 22, let f = stride(from: b.count-22, through: max(0, b.count-65557), by: -1).first(where: { n($0, 4) == 0x06054b50 }) else { return o }
    var p = n(f+16, 4)
    for _ in 0..<n(f+10, 2) where n(p, 4) == 0x02014b50 {
        let met = n(p+10, 2), c = n(p+20, 4), t = n(p+24, 4), l = n(p+28, 2), loc = n(p+42, 4)
        let i = loc + 30 + n(loc+26, 2) + n(loc+28, 2)
        if p+46+l <= b.count, i+c <= b.count, t < min(200_000_000, queda), let nom = String(bytes: b[(p+46)..<(p+46+l)], encoding: .utf8), quiere(nom) { queda -= max(t, c)
            if met == 0 { o[nom] = Data(b[i..<(i+c)]) }
            else if met == 8, t > 0 { var s = [UInt8](repeating: 0, count: t)
                let r = b.withUnsafeBufferPointer { compression_decode_buffer(&s, t, $0.baseAddress! + i, c, nil, COMPRESSION_ZLIB) }; if r == t { o[nom] = Data(s) } } }
        p += 46 + l + n(p+30, 2) + n(p+32, 2) }
    return o
}
final class Hoja: NSObject, XMLParserDelegate {      // sirve para las celdas y para los textos compartidos
    var filas: [[String: String]] = [], textos: [String] = [], cadenas: [String] = [], fila: [String: String] = [:], col = "", tipo = "", t = "", dentro = false, errores = true
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
        switch e { case "row": fila = [:]; case "c": col = (a["r"] ?? "").filter(\.isLetter); tipo = a["t"] ?? ""; t = ""; case "si": t = ""; case "v", "t": dentro = true; case "rPh": dentro = false; default: break } }
    func parser(_ p: XMLParser, foundCharacters s: String) { if dentro { t += s } }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        switch e { case "v", "t": dentro = false; case "si": textos.append(t); case "row": filas.append(fila)
        case "c": fila[col] = tipo == "e" && !errores ? "" : tipo == "s" ? Int(t).flatMap { cadenas.indices.contains($0) ? cadenas[$0] : nil } ?? "" : t
        default: break } }
    static func lee(_ d: Data, _ c: [String] = [], errores: Bool = true) -> Hoja { let h = Hoja(), p = XMLParser(data: d); h.cadenas = c; h.errores = errores; p.delegate = h; p.parse(); return h }
}
/// Minutos desde el 1/1/1970, tanto si es texto (2026-03-07 09:00) como si es una fecha de Excel
func minutos(_ s: String) -> Int? {
    if let g = s.grupos(#"^\s*(\d{4})-(\d\d)-(\d\d)(?:[ T](\d\d):(\d\d))?"#).first, let a = Int(g[1]), let m = Int(g[2]), let d = Int(g[3]), (1...12).contains(m), (1...31).contains(d) {
        return dias(a, m, d)*1440 + (Int(g[4]) ?? 0)*60 + (Int(g[5]) ?? 0) }
    if let x = Double(s), x > 36000, x < 80000 { return Int(((x - 25569)*1440).rounded()) }
    return nil
}
func dias(_ a: Int, _ m: Int, _ d: Int) -> Int { let y = m <= 2 ? a-1 : a, e = y/400, r = y - e*400, q = (153*(m + (m > 2 ? -3 : 9)) + 2)/5 + d - 1; return e*146097 + r*365 + r/4 - r/100 + q - 719468 }
func leerHistorico(_ d: Data, _ nombre: String) throws -> Historico {
    let z = abrirZip(d) { $0.hasPrefix("xl/") }, malo = Fallo("Ese Excel no es el histórico de servicios: tiene que ser el que exporta la aplicación, con las columnas «fecha», «tipo», «hora_inicio», «hora_fin» y «total_asistentes».")
    guard let x = z["xl/worksheets/sheet1.xml"] ?? z.filter({ $0.key.hasPrefix("xl/worksheets/") && $0.key.hasSuffix(".xml") }).min(by: { $0.key < $1.key })?.value else { throw malo }
    let h = Hoja.lee(x, z["xl/sharedStrings.xml"].map { Hoja.lee($0).textos } ?? []).filas
    guard let c0 = h.first else { throw malo }
    var col: [String: String] = [:]; for (k, v) in c0 { col[v.llano.limpio] = k }
    guard ["fecha", "tipo", "hora_inicio", "hora_fin", "total_asistentes"].allSatisfy({ col[$0] != nil }) else { throw malo }
    var F: [Fila] = [], ids = Set<String>()
    for (i, f) in h.dropFirst().enumerated() {
        func v(_ k: String) -> String { col[k].flatMap { f[$0] }?.limpio ?? "" }
        func n(_ k: String) -> Int { max(0, Int(Double(v(k)) ?? 0)) }
        guard let fe = minutos(v("fecha")), let hi = minutos(v("hora_inicio")), let hf = minutos(v("hora_fin")) else { continue }
        let id = v("id").isEmpty ? "fila \(i+2)" : v("id"); if !ids.insert(id).inserted { continue }
        let base = minutos(v("hora_base")) ?? hi, g = Hoja.dia(fe/1440), tipo = v("tipo").llano; var dur = Double(hf - base)/60, aviso: String?
        // horas imposibles: fin anterior al inicio o varios días seguidos
        if dur <= 0 || dur > 30 { let x = fmt(dur); dur = dur.truncatingRemainder(dividingBy: 24); if dur <= 0 { dur += 24 }; aviso = "Las horas de inicio y fin dan \(x) horas: se cuentan \(fmt(dur)). Corrígelo en la aplicación." }
        else if dur > 16 { aviso = "Dura \(fmt(dur)) horas. Compruébalo." }
        let ini = Double(base - fe/1440*1440)/60, loc = v("localidad"), tit = v("titulo")
        let cl = !tipo.hasPrefix("guardia") ? "E" : tipo.contains("tarde") ? "T" : tipo.contains("noche") ? "N" : tipo.contains("manana") ? "M" : ini < 6 || ini >= 21 ? "N" : ini >= 14 ? "T" : "M"
        let fuera = cl == "E" && !loc.isEmpty && !loc.llano.contains("guadarrama") && !loc.hay(#"\d"#) && !tit.llano.contains(loc.llano)
        F.append(Fila(id: id, a: g.0, mes: g.1, dia: g.2, ini: ini, dur: dur, clase: cl, titulo: fuera ? "\(tit) (\(loc.lowercased().capitalized))" : tit, n: n("total_asistentes"), san: n("total_asistencias_sanitarias"), gen: n("total_intervenciones"), inc: n("total_incidencias"), aviso: aviso)) }
    guard !F.isEmpty else { throw Fallo("Ese Excel no tiene ningún servicio.") }
    return Historico(archivo: nombre, fecha: Date(), filas: F.sorted { ($0.fecha, $0.ini, $0.id) < ($1.fecha, $1.ini, $1.id) })
}
private extension Hoja { static func dia(_ z0: Int) -> (Int, Int, Int) {       // días desde 1970 -> año, mes, día
    let z = z0 + 719468, e = z/146097, r = z - e*146097, y = (r - r/1460 + r/36524 - r/146096)/365, q = r - (365*y + y/4 - y/100), m = (5*q + 2)/153, d = q - (153*m + 2)/5 + 1, mm = m < 10 ? m+3 : m-9
    return (y + e*400 + (mm <= 2 ? 1 : 0), mm, d) } }

// MARK: guardado
extension Historico {
    /// nil si no hay; si se ha tocado desde fuera, da error
    static func cargar() throws -> Historico? { try Caja.lee("historico").map { try JSONDecoder().decode(Historico.self, from: $0) } }
    /// El Excel nuevo sustituye al anterior en las fechas que abarca; lo que quede fuera se conserva
    static func meter(_ u: URL) throws -> Historico {
        let h = try mezclar(leerHistorico(Data(contentsOf: u), u.lastPathComponent))
        try Caja.escribe("historico", JSONEncoder().encode(h)); try Caja.escribe("excel", Data(contentsOf: u)); try Caja.escribe("excelNombre", JSONEncoder().encode(Nube.Excel(nombre: u.lastPathComponent, fecha: ISO8601DateFormatter().string(from: Date())))); return h }
    /// El que comparte el administrador: se añade al que haya, y se apunta la versión para no repetirlo
    static func meterNube(_ x: (nombre: String, v: String, b: Data)) throws -> Historico { let h = try mezclar(leerHistorico(x.b, x.nombre)); try Caja.escribe("historico", JSONEncoder().encode(h)); try Caja.escribe("histNube", Data(x.v.utf8)); return h }
    private static func mezclar(_ n: Historico) throws -> Historico { var h = n; let a = h.filas.first!.fecha, b = h.filas.last!.fecha, ids = Set(h.filas.map(\.id))
        if let v = try? cargar() { h.filas = (h.filas + v.filas.filter { ($0.fecha < a || $0.fecha > b) && !ids.contains($0.id) }).sorted { ($0.fecha, $0.ini, $0.id) < ($1.fecha, $1.ini, $1.id) } }
        return h }
    static func quitar() { for n in ["historico", "excel", "excelNombre", "histNube"] { Caja.borra(n) } }
    /// Totales de un año, o de un mes. El año, solo si están los doce meses
    func totales(_ a: Int, _ m: Int? = nil, excluir: Bool) -> Anterior? {
        let t = filas.filter { $0.a == a && (m == nil || $0.mes == m) }, f = excluir ? t.filter { $0.n > 0 } : t; guard Set(t.map(\.mes)).count == (m == nil ? 12 : 1) else { return nil }
        return Anterior(servicios: f.count, horas: Int(f.reduce(0) { $0 + $1.dur*Double($1.n) }.rounded()), san: f.map(\.san).reduce(0, +), gen: f.map(\.gen).reduce(0, +), inc: f.map(\.inc).reduce(0, +)) }
}

// MARK: cruce con los partes
/// Los servicios los pone el histórico. Un parte que coincide en día y hora no suma otra vez: aporta voluntarios, motivos e incidencias.
/// excluir: deja fuera los servicios del histórico en los que no consta ningún asistente ni hay papeles en la carpeta
func combinar(_ P: Analisis, _ h: Historico?, excluir: Bool = false) -> Analisis {
    guard let h, case let F = h.filas.filter({ $0.a == P.anio }), !F.isEmpty else { return P }
    var A = P, L = F.map { f in Servicio(mes: f.mes, dia: f.dia, clase: f.clase, titulo: f.titulo, ini: f.ini, fin: f.ini + f.dur, origen: ["Histórico nº \(f.id)"], nHist: f.n, hHist: Double(f.n)*f.dur, van: [], dura: f.dur) }
    var conActa = Set<Int>(), otros: [Servicio] = [], nuevos: [Aviso] = [], callar = Set<String>(), porDia: [Int: [Int]] = [:]
    for (i, f) in F.enumerated() { porDia[f.fecha, default: []].append(i); if let x = f.aviso { nuevos.append(Aviso(origen: L[i].origen[0], texto: "\(f.dia)/\(f.mes), «\(f.titulo)». \(x)")) } }
    for i in F.indices.dropFirst() where F[..<i].contains(where: { $0.fecha == F[i].fecha && $0.ini == F[i].ini && $0.dur == F[i].dur && $0.titulo.llano == F[i].titulo.llano }) {
        nuevos.append(Aviso(origen: L[i].origen[0], texto: "\(F[i].dia)/\(F[i].mes), «\(F[i].titulo)». Está dos veces en el histórico con las mismas horas y se cuentan las dos. Si es un error, bórralo en la aplicación.")) }
    let turno: [String: (Double, Double)] = ["M": (9, 15), "T": (15, 21), "D": (9, 21), "N": (21, 33), "E": (0, 24)]
    for s in P.servicios {
        guard let d = s.dia else { otros.append(s); continue }
        let (a, b) = s.ini.map { ($0, max(s.fin ?? $0+6, $0+0.5)) } ?? turno[s.clase]!, hoy = porDia[P.anio*10000 + s.mes*100 + d] ?? []
        var c: [(Int, Double)] = []
        func mira(_ i: Int, _ mas: Double) { let o = min(b+mas, F[i].ini + F[i].dur) - max(a+mas, F[i].ini); if o >= 1 || (o > 0 && o >= min(b-a, F[i].dur)/2) { c.append((i, o)) } }
        hoy.forEach { mira($0, 0) }
        let y = dias(P.anio, s.mes, d) - 1           // la madrugada puede ser del servicio de la noche anterior
        for i in F.indices where dias(F[i].a, F[i].mes, F[i].dia) == y { if s.clase == "N" && s.ini == nil && F[i].ini + F[i].dur > 24.5 { c.append((i, 6)) } else { mira(i, 24) } }
        if c.isEmpty && s.sinParte { c = hoy.map { ($0, 0) } }       // solo hay una revisión o un asistencial: basta con que sea el mismo día
        if c.isEmpty { otros.append(s); nuevos.append(Aviso(origen: s.origen[0], texto: "El servicio del \(d)/\(s.mes) (\(NOMBRE[s.clase]!.lowercased())) no está en el histórico: se añade con los datos del parte.")); continue }
        if s.sinParte { callar.formUnion(s.origen) } else { conActa.formUnion(c.map(\.0)) }
        let misma = { (i: Int) in F[i].clase == s.clase || (s.clase == "D" && "MT".contains(F[i].clase)) }
        let j = c.max { (misma($0.0) ? 1 : 0, $0.1, -$0.0) < (misma($1.0) ? 1 : 0, $1.1, -$1.0) }!.0
        let hs = c.reduce(0) { $0 + L[$1.0].horas }
        L[j].ids += s.ids.filter { !L[j].ids.contains($0) }; L[j].origen += s.origen
        // quién estuvo en cada servicio del histórico, para las horas de cada voluntario. Un parte de día completo cubre la guardia de mañana y la de tarde
        func apunta(_ i: Int, _ id: String) { if !L[i].van!.contains(where: { persona($0) == persona(id) }) { L[i].van!.append(id) } }
        if s.sinParte { if c.count == 1 || (c[0].1 > 0 && s.clase != "E") { s.ids.forEach { apunta(j, $0) } } }        // revisión o asistencial: si ese día hay varios servicios y no se sabe la hora, no se reparte
        else { for id in s.ids { let t = s.turnos.filter { persona($0.id) == persona(id) }
            func coincide(_ i: Int) -> Bool { let ini = F[i].ini, fin = F[i].ini + F[i].dur, pide = min(1.0, F[i].dur/2)
                for x in t { for m in [0.0, 24.0] { let o: Double = min(x.fin + m, fin) - max(x.ini + m, ini); if o >= pide { return true } } }; return t.isEmpty }
            let va = c.map(\.0).filter(coincide)
            (va.isEmpty ? [j] : va).forEach { apunta($0, id) } } }
        if !hoy.contains(where: { F[$0].clase == "E" }) { L[j].notas += (L[j].notas.isEmpty ? "" : "\n") + s.notas.replacingOccurrences(of: "\u{1}", with: "") }
        if hs == 0 && s.horas > 0 { L[j].nHist = s.gente; L[j].hHist = s.horas; nuevos.append(Aviso(origen: L[j].origen[0], texto: "El histórico no tiene asistentes el \(d)/\(s.mes): se usan los del parte.")) }
        else if s.horas > hs*1.5 && s.horas - hs > 6 { nuevos.append(Aviso(origen: s.origen[0], texto: "El parte del \(d)/\(s.mes) suma \(fmt(s.horas)) horas y el histórico \(fmt(hs)): se usa el histórico. Compruébalo.")) }
        if s.clase != "E" && !s.sinParte && c.allSatisfy({ F[$0.0].clase == "E" }) { nuevos.append(Aviso(origen: s.origen[0], texto: "El histórico no tiene esa guardia del \(d)/\(s.mes), solo un evento a la misma hora: se cuentan como un único servicio.")) }
    }
    // guardias del histórico sin parte de actividad; los meses de los que no hay ningún parte no se miran
    for i in L.indices where L[i].clase != "E" && !conActa.contains(i) && P.mesesConPartes.contains(L[i].mes) { L[i].sinParte = true }
    // intervenciones e incidencias: solo se añade lo que falte en los partes
    A.extra = (1...12).map { m in
        var san = 0, gen = 0; let I = P.intervenciones.filter { $0.mes == m }, M = F.filter { $0.mes == m }
        for d in Set(M.map(\.dia)).sorted() { let f = M.filter { $0.dia == d }, hs = f.map(\.san).reduce(0, +), hg = f.map(\.gen).reduce(0, +), p = I.filter { $0.dia == d }, ps = p.filter(\.sanitaria).count
            let falta = max(0, hs + hg - p.count), s = min(falta, max(0, hs - ps)); san += s; gen += falta - s }
        var sobra = I.filter { $0.dia == nil }.count; let q = min(sobra, gen); gen -= q; sobra -= q; san -= min(sobra, san)      // las de día desconocido pueden ser esas mismas
        return Extra(mes: m, san: san, gen: gen, inc: max(0, M.map(\.inc).reduce(0, +) - P.incidencias.filter { $0.mes == m }.count)) }
    A.avisos = nuevos + P.avisos.filter { !(callar.contains($0.origen) && $0.texto.hasPrefix("No hay parte de actividad del")) }
    A.servicios = (L + otros).sorted { ($0.mes, $0.dia ?? 0, $0.ini ?? 0) < ($1.mes, $1.dia ?? 0, $1.ini ?? 0) }
    let vacio = { (s: Servicio) in s.nHist == 0 && s.origen.count == 1 }, vacios = (1...12).map { m in A.servicios.filter { $0.mes == m && vacio($0) }.count }
    if excluir { A.servicios.removeAll(where: vacio) }
    A.cruce = Cruce(servicios: L.count, comunes: P.servicios.count - otros.count, soloPartes: otros.count, conPartes: P.nPDF > 0, anterior: h.totales(P.anio - 1, excluir: excluir), antMeses: (1...12).map { h.totales(P.anio - 1, $0, excluir: excluir) }, vacios: vacios, excluidos: excluir)
    return A
}
/// Totales del año anterior: los escritos a mano y, si faltan, los del histórico
func anterior(_ A: Analisis, _ man: Manual) -> Anterior? {
    let h = A.cruce?.anterior, m = man.anterior; if h == nil { return m }
    return Anterior(servicios: m?.servicios ?? h?.servicios, horas: m?.horas ?? h?.horas, san: m?.san ?? h?.san, gen: m?.gen ?? h?.gen, inc: m?.inc ?? h?.inc)
}

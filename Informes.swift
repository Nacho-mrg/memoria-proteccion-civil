import AppKit
import PDFKit

// Avisos, voluntarios, vehículos, informes de un periodo y PDF. En Windows, lo mismo está en windows/informes.js y windows/papel.js: cambiar los dos a la vez.

// MARK: periodos
struct Periodo: Hashable {
    var meses: ClosedRange<Int>, nombre: String      // "enero", "primer trimestre"; vacío: todo el año
    static let anual = Periodo(meses: 1...12, nombre: "")
    static let mes = (1...12).map { Periodo(meses: $0...$0, nombre: MES[$0].lowercased()) }
    static let trimestre = ["primer", "segundo", "tercer", "cuarto"].enumerated().map { Periodo(meses: $0*3+1...$0*3+3, nombre: "\($1) trimestre") }
    static let semestre = ["primer", "segundo"].enumerated().map { Periodo(meses: $0*6+1...$0*6+6, nombre: "\($1) semestre") }
    var esAnual: Bool { nombre.isEmpty }
    var unMes: Bool { meses.count == 1 }
    var titulo: String { nombre.prefix(1).uppercased() + nombre.dropFirst() }
    func frase(_ a: Int) -> String { esAnual ? "el año \(a)" : unMes ? "el mes de \(nombre) de \(a)" : "el \(nombre) de \(a)" }
}
/// Solo lo que cae en esos meses. El año anterior se compara con los mismos meses, si están en el histórico.
func recorta(_ A: Analisis, _ p: Periodo) -> Analisis {
    if p.esAnual { return A }
    var B = A; let si = { (m: Int) in p.meses.contains(m) }, M = mesesDeAvisos(A)
    B.servicios = A.servicios.filter { si($0.mes) }; B.intervenciones = A.intervenciones.filter { si($0.mes) }; B.incidencias = A.incidencias.filter { si($0.mes) }; B.revisiones = A.revisiones.filter { si($0.mes) }
    B.extra = A.extra?.filter { si($0.mes) }; B.avisos = zip(A.avisos, M).filter { $0.1.map(si) ?? true }.map(\.0)
    if let c = A.cruce { let a = p.meses.compactMap { c.antMeses[$0-1] }, s = { (k: KeyPath<Anterior, Int?>) in a.reduce(0) { $0 + ($1[keyPath: k] ?? 0) } }
        B.cruce!.vacios = c.vacios.enumerated().map { si($0.offset+1) ? $0.element : 0 }
        B.cruce!.anterior = a.count == p.meses.count ? Anterior(servicios: s(\.servicios), horas: s(\.horas), san: s(\.san), gen: s(\.gen), inc: s(\.inc)) : nil }
    return B }
func recorta(_ m: Manual, _ p: Periodo) -> Manual { p.esAnual ? m : Manual(meses: m.meses.filter { Int($0.key).map(p.meses.contains) ?? false }, anterior: nil, sinGente: m.sinGente) }

// MARK: avisos
let TIPOS = ["Sin contar", "Horas", "Duplicados", "Histórico", "Fechas", "Lectura", "Falta el parte"]
func tipo(_ a: Aviso) -> Int {
    for (i, p) in ["No es un parte|en blanco|No se ha podido abrir|No se puede saber|sin motivo ni valoración", "Las horas de inicio|Dura [0-9]|Horas incompletas|Horas con comillas|Sin hora final", "Copia exacta|Mismo servicio que|Misma intervención|Está dos veces", "histórico", "fecha|dice día", "escaneado|ningún voluntario|Sin motivo escrito"].enumerated() where a.texto.range(of: p, options: .regularExpression) != nil { return i }
    return 6 }
func clave(_ a: Aviso) -> String { a.origen + "\n" + a.texto }
/// De qué mes es cada aviso: por el parte al que se refiere o por la fecha que cita. nil: no se sabe
func mesesDeAvisos(_ A: Analisis) -> [Int?] {
    var M: [String: Int] = [:]; for s in A.servicios { for o in s.origen { M[o] = s.mes } }; for s in A.intervenciones { for o in s.origen { M[o] = s.mes } }; for s in A.incidencias { M[s.origen] = s.mes }; for s in A.revisiones { M[s.origen] = s.mes }
    return A.avisos.map { a in M[a.origen] ?? a.texto.grupos(#"(?:^|del )\d{1,2}/(\d{1,2})(?!\d)"#).first.flatMap { Int($0[1]) } } }

/// S: el parte es de una asistencia sanitaria; G: de una intervención general; vacío: ninguna de las dos (actividad, revisiones, histórico)
func claseDeAvisos(_ A: Analisis) -> [String] { var M: [String: String] = [:]; for i in A.intervenciones { for o in i.origen { M[o] = i.sanitaria ? "S" : "G" } }
    return A.avisos.map { a in M[a.origen] ?? a.texto.grupos(#"^Copia exacta de (.+): se cuenta una sola vez"#).first.flatMap { M[$0[1]] } ?? "" } }

// MARK: voluntarios
/// guardias y eventos llevan la estimación ya redondeada; horas, por mes; partes y estimadas suman total
struct Voluntario: Identifiable { var id: String, guardias = 0, eventos = 0, horas = [Double](repeating: 0, count: 12), mes = 0, dia = 0, total = 0.0, partes = 0.0; var estimadas: Double { total - partes }; var servicios: Int { guardias + eventos } }
/// La guardia de mañana va de 9:00 a 15:00 y la de tarde de 15:00 a 21:00: 6 horas cada una, y un día completo son dos guardias.
let HORARIO: [String: (Double, Double)] = ["M": (9, 15), "T": (15, 21)]
/// Con histórico: cada servicio suyo en el que un papel de la carpeta dice que esa persona estuvo, con la duración del servicio. Sin histórico: lo que pone el parte.
func asistencias(_ s: Servicio) -> [(id: String, clase: String, h: Double)] {
    let horas = { (c: String) in HORARIO[c].map { $0.1 - $0.0 } }; if let v = s.van { return v.map { ($0, s.clase, horas(s.clase) ?? s.dura ?? 0) } }
    if s.sinParte { return [] }; var vistos = Set<String>(), r: [(id: String, clase: String, h: Double)] = []
    for id in s.ids where vistos.insert(persona(id)).inserted { let t = s.turnos.filter { persona($0.id) == persona(id) }
        if s.clase == "E" || s.clase == "N" { r.append((id, s.clase, t.reduce(0) { $0 + $1.fin - $1.ini })); continue }; if s.clase != "D" { r.append((id, s.clase, horas(s.clase) ?? 0)); continue }
        let c = ["M", "T"].filter { c in t.isEmpty || t.contains { min($0.fin, HORARIO[c]!.1) - max($0.ini, HORARIO[c]!.0) >= 1 } }; for x in c.isEmpty ? ["M"] : c { r.append((id, x, horas(x)!)) } }
    return r }
/// Lo que consta en el histórico y lo que tiene nombre
func conNombre(_ A: Analisis) -> (con: Int, total: Int)? { A.cruce == nil ? nil : A.servicios.reduce((0, 0)) { let n = asistencias($1).count; return ($0.0 + n, $0.1 + ($1.van == nil ? n : max(n, $1.nHist ?? 0))) } }
/// Con menos de 1 de cada 5 asistencias con nombre no se puede estimar el resto
func estimable(_ A: Analisis) -> Bool { conNombre(A).map { $0.con > 0 && $0.con*5 >= $0.total } ?? false }
func voluntarios(_ A: Analisis) -> [Voluntario] {
    struct Cuenta { var g = 0.0, e = 0.0, partes = 0.0, w = 0.0, horas = [Double](repeating: 0, count: 12), mes = 0, dia = 0 }
    var V: [String: Cuenta] = [:], Q: [String] = [], formas: [String: [String: Int]] = [:]; let est = estimable(A)
    for s in A.servicios { for x in asistencias(s) { let q = persona(x.id); formas[q, default: [:]][x.id, default: 0] += 1; if V[q] == nil { Q.append(q) }; var v = V[q] ?? Cuenta()
        if x.clase == "E" { v.e += 1 } else { v.g += 1 }; v.horas[s.mes-1] += x.h; v.partes += x.h; if (s.mes, s.dia ?? 0) > (v.mes, v.dia) { v.mes = s.mes; v.dia = s.dia ?? 0 }; V[q] = v } }
    // estimación: los asistentes sin nombre de cada servicio se reparten entre los demás voluntarios según las veces que constan, sin pasar de una por persona
    if est { for q in Q { V[q]!.w = V[q]!.g + V[q]!.e }
        for s in A.servicios { guard let van = s.van else { continue }; let ya = Set(van.map(persona)); var C = Q.filter { !ya.contains($0) }, f = Double(min((s.nHist ?? 0) - ya.count, C.count)); let h = HORARIO[s.clase].map { $0.1 - $0.0 } ?? s.dura ?? 0
            func da(_ q: String, _ p: Double) { if s.clase == "E" { V[q]!.e += p } else { V[q]!.g += p }; V[q]!.horas[s.mes-1] += p*h }
            while f > 1e-9 && !C.isEmpty { let k = f / C.reduce(0) { $0 + V[$1]!.w }, L = C.filter { k*V[$0]!.w >= 1 }; if L.isEmpty { C.forEach { da($0, k*V[$0]!.w) }; break }; L.forEach { da($0, 1) }; f -= Double(L.count); C.removeAll { L.contains($0) } } } }
    return Q.map { q in let v = V[q]!, t = v.horas.reduce(0, +), total = est ? t.rounded() : t, n = Int((v.g + v.e).rounded()), g = min(n, Int(v.g.rounded()))
        return Voluntario(id: formas[q]!.max { ($0.value, $1.key) < ($1.value, $0.key) }!.key, guardias: g, eventos: n - g, horas: v.horas, mes: v.mes, dia: v.dia, total: total, partes: est ? min(total, v.partes.rounded()) : t) }.sorted { ($0.total, $1.id) > ($1.total, $0.id) } }
func textoVoluntarios(_ A: Analisis) -> String {
    let fin = " Cada guardia de mañana (9:00 a 15:00) o de tarde (15:00 a 21:00) cuenta 6 horas."
    guard let c = conNombre(A) else { return "Sale de los \(A.servicios.filter { !$0.sinParte }.count) partes de actividad de la carpeta. Con el histórico se pueden estimar también las horas de los servicios sin parte." + fin }
    return "De las \(miles(c.total)) asistencias del año, \(miles(c.con)) tienen nombre en los partes de la carpeta. " + (estimable(A) ? "El histórico no dice quién fue a las demás: se reparten entre los voluntarios según lo que va cada uno, y salen como «estimadas». El total es aproximado." : "Son muy pocas para estimar las demás: mete más partes.") + fin }
func excelVoluntarios(_ A: Analisis, _ minimo: Int) -> Data {
    let V = voluntarios(A), e = estimable(A), r = { (x: Double) in Celda.n((x*10).rounded()/10) }
    let anchos: [Int] = [14,12,14,12,12] + (e ? [16,18] : []) + [16] + (minimo > 0 ? [16] : []), cab: [String] = ["Indicativo","Guardias","Preventivos","Servicios","Horas"] + (e ? ["Horas en partes","Horas estimadas"] : []) + ["Último en partes"] + (minimo > 0 ? ["Menos de \(minimo) h"] : [])
    let filas: [[Celda]] = V.map { v in var f: [Celda] = [.s(v.id), .n(Double(v.guardias)), .n(Double(v.eventos)), .n(Double(v.servicios)), r(v.total)]; if e { f += [r(v.partes), r(v.estimadas)] }; f.append(.s(corta(v.mes, v.dia))); if minimo > 0 { f.append(.s(v.total < Double(minimo) ? "Sí" : "")) }; return f }
    return libro([("Voluntarios", anchos, cab, filas), ("Horas por mes", [14] + Array(repeating: 11, count: 13), ["Indicativo"] + MES.dropFirst() + ["Total"], V.map { [.s($0.id)] + $0.horas.map(r) + [r($0.total)] }), ("Cómo se calcula", [150], ["Cómo se calcula"], [[.s(textoVoluntarios(A))]])]) }
func corta(_ m: Int, _ d: Int?) -> String { "\(d.flatMap { $0 > 0 ? String(format: "%02d", $0) : nil } ?? "?")/\(String(format: "%02d", m))" }

// MARK: vehículos
struct Vehiculo: Identifiable { var id: String, rev = [Int](repeating: 0, count: 12), ultima: Revision? = nil, inc: [Incidencia] = []; var n: Int { rev.reduce(0, +) } }
func vehiculos(_ A: Analisis) -> [Vehiculo] {
    var V: [String: Vehiculo] = [:]; let nom = { (v: String) in v == "vehículo" ? "Sin identificar" : v }
    for r in A.revisiones { let k = nom(r.veh); var v = V[k] ?? Vehiculo(id: k); v.rev[r.mes-1] += 1; if let u = v.ultima, (u.mes, u.dia ?? 0) >= (r.mes, r.dia ?? 0) {} else { v.ultima = r }; V[k] = v }
    for i in A.incidencias { V[nom(i.veh), default: Vehiculo(id: nom(i.veh))].inc.append(i) }
    return V.values.sorted { ($0.id == "Sin identificar" ? 1 : 0, $0.id) < ($1.id == "Sin identificar" ? 1 : 0, $1.id) } }

// MARK: PDF. Las mismas piezas que el Word, colocadas en páginas A4
enum Pieza { case p(String, String?, Double, Bool, Double, Bool), h(String, Int, String?, Bool), img(Data, Double, Double), tab([[String]], [Int]), fila([String], [Int], Bool), toc(String, String, Double), hueco(Double) }
func generarPDF(_ d: Doc, _ cabecera: String) -> Data {
    let W = 595.28, H = 841.89, mx = 56.7, arriba = 65.0, abajo = H - 56.7, an = W - 2*mx, gris = NSColor(white: 0, alpha: 1)
    func letra(_ t: Double, _ b: Bool = false, _ i: Bool = false) -> NSFont { let f = NSFont(name: b ? "TrebuchetMS-Bold" : i ? "TrebuchetMS-Italic" : "TrebuchetMS", size: t) ?? .systemFont(ofSize: t); return f }
    func rico(_ t: String, _ tam: Double, _ c: NSColor = gris, b: Bool = false, i: Bool = false, al: NSTextAlignment = .natural) -> NSAttributedString {
        let e = NSMutableParagraphStyle(); e.lineHeightMultiple = 1.1; e.alignment = al; let o = NSMutableAttributedString()
        var r = t[...]; func pon(_ s: String, _ n: Bool, _ hl: Bool = false) { var a: [NSAttributedString.Key: Any] = [.font: letra(tam, n, i), .foregroundColor: c, .paragraphStyle: e]; if hl { a[.backgroundColor] = NSColor.yellow }; o.append(NSAttributedString(string: s, attributes: a)) }
        while let a = r.range(of: #"\*\*.+?\*\*|\[\[.+?\]\]"#, options: .regularExpression) { pon(String(r[..<a.lowerBound]), b); let m = String(r[a]), x = String(m.dropFirst(2).dropLast(2)); m.hasPrefix("**") ? pon(x, true) : pon("[\(x)]", b, true); r = r[a.upperBound...] }
        pon(String(r), b); return o }
    func alto(_ s: NSAttributedString, _ w: Double) -> Double { ceil(s.boundingRect(with: NSSize(width: w, height: 1e5), options: [.usesLineFragmentOrigin, .usesFontLeading]).height) }
    struct Hoja { var alto: Double, antes = 0.0, despues = 0.0, nueva = false, junto = false, marca: String? = nil, pinta: (Double) -> Void }
    func texto(_ s: NSAttributedString, _ x: Double, _ y: Double, _ w: Double) { s.draw(with: NSRect(x: x, y: y, width: w, height: 1e4), options: [.usesLineFragmentOrigin, .usesFontLeading]) }
    var paginas: [String: Int] = [:], sitio: [String: Double] = [:], enlaces: [(Int, NSRect, String)] = [], pag = 0
    let azul = NSColor(red: 0x0D/255.0, green: 0x45/255.0, blue: 0x60/255.0, alpha: 1), azul2 = NSColor(red: 0x14/255.0, green: 0x5E/255.0, blue: 0x82/255.0, alpha: 1)
    let L: [Hoja] = d.piezas.map { z in switch z {
        case .hueco(let h): return Hoja(alto: h) { _ in }
        case .p(let t, let e, let tam, let nueva, let antes, let junto):
            if e == "ListBullet" { let s = rico(t, tam); return Hoja(alto: alto(s, an-36), despues: 1.5, nueva: nueva) { y in texto(rico("•", tam), mx+18, y, 18); texto(s, mx+36, y, an-36) } }
            let s = e == "Portada" ? rico(t, 36, azul2, al: .center) : rico(t, tam)
            return Hoja(alto: t.isEmpty ? 2 : alto(s, an), antes: antes, despues: e == "Portada" ? 3 : 5, nueva: nueva, junto: junto) { texto(s, mx, $0, an) }
        case .h(let t, let n, let k, let nueva): let s = rico(t, [0, 18, 13, 11][n], azul, i: n == 3); return Hoja(alto: alto(s, an), antes: [0, 18, 10, 7][n], despues: [0, 6, 4, 3][n], nueva: nueva, junto: true, marca: k) { texto(s, mx, $0, an) }
        case .img(let g, let cm, let antes): guard let i = NSImage(data: g), let r = i.representations.first, r.pixelsWide > 0 else { return Hoja(alto: 0) { _ in } }; let w = cm*28.3465, h = w*Double(r.pixelsHigh)/Double(r.pixelsWide)
            return Hoja(alto: h, antes: antes, despues: 4) { y in i.draw(in: NSRect(x: (W-w)/2, y: y, width: w, height: h), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue]) }
        case .tab(let F, let ws): let fila = 15.0, w = ws.map { Double($0)/20 }, tw = w.reduce(0, +)
            return Hoja(alto: fila*Double(F.count), despues: 8) { y in NSColor(red: 0xB9/255.0, green: 0xC9/255.0, blue: 0xA6/255.0, alpha: 1).setFill()
                for k in 0...F.count { NSRect(x: mx, y: y+fila*Double(k), width: tw+0.5, height: 0.5).fill() }; var x = mx; for k in 0...w.count { NSRect(x: x, y: y, width: 0.5, height: fila*Double(F.count)).fill(); if k < w.count { x += w[k] } }
                for (i, f) in F.enumerated() { var x = mx; for (j, c) in f.enumerated() { texto(rico(c, 10, b: i == 0 || f[0] == "Total", al: j == 0 ? .left : .right), x+5.4, y+fila*Double(i)+1, w[j]-10.8); x += w[j] } } }
        case .fila(let f, let ws, let b): let w = ws.map { Double($0)/20 }, s = f.enumerated().map { rico($1, 10, b: b, al: $0 == 0 ? .left : .right) }, h = 4 + (s.indices.map { alto(s[$0], w[$0]-10.8) }.max() ?? 0)      // una sola, tan alta como pida su texto
            return Hoja(alto: h, junto: b) { y in NSColor(red: 0xB9/255.0, green: 0xC9/255.0, blue: 0xA6/255.0, alpha: 1).setFill(); for q in [y, y+h] { NSRect(x: mx, y: q, width: w.reduce(0, +)+0.5, height: 0.5).fill() }
                var x = mx; for k in 0...w.count { NSRect(x: x, y: y, width: 0.5, height: h).fill(); if k < w.count { x += w[k] } }; x = mx; for k in w.indices { texto(s[k], x+5.4, y+2, w[k]-10.8); x += w[k] } }
        case .toc(let t, let k, let ind): return Hoja(alto: 14, antes: 1.5, despues: 2.5) { y in
            let a = rico(t, 11), n = rico("\(paginas[k] ?? 1)", 11), nw = Double(n.size().width), x0 = mx+ind+Double(a.size().width)+4, x1 = mx+an-nw-4, p = rico(".", 11), pw = max(1, Double(p.size().width))
            texto(a, mx+ind, y, an); texto(n, mx+an-nw-1, y, nw+2); if x1 > x0 { texto(rico(String(repeating: ".", count: Int((x1-x0)/pw)), 11, al: .right), x0, y, x1-x0) }
            enlaces.append((pag, NSRect(x: mx+ind, y: y, width: an-ind, height: 15), k)) }
    } }
    // reparto en páginas: los títulos no se quedan solos al final
    var donde: [(Int, Double)] = [], y = 34.0
    for (i, h) in L.enumerated() {
        var pide = h.antes + h.alto, k = i; while L[k].junto, k+1 < L.count { k += 1; pide += L[k-1].despues + L[k].antes + L[k].alto }
        if h.nueva || (y + h.antes + h.alto > abajo) || (h.junto && y + pide > abajo && pide < abajo - arriba) { pag += 1; y = arriba } else { y += h.antes }
        donde.append((pag, y)); if let m = h.marca { paginas[m] = pag; sitio[m] = y }; y += h.alto + h.despues }
    let datos = NSMutableData(), total = pag; var caja = CGRect(x: 0, y: 0, width: W, height: H)
    guard let cons = CGDataConsumer(data: datos), let c = CGContext(consumer: cons, mediaBox: &caja, [kCGPDFContextTitle: cabecera, kCGPDFContextCreator: "PC Plataforma"] as CFDictionary) else { return Data() }
    let marca = NSImage(data: recurso("marca.png"))
    for q in 0...total { pag = q; c.beginPDFPage(nil); c.translateBy(x: 0, y: H); c.scaleBy(x: 1, y: -1); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        if q > 0 {
            if let m = marca, let r = m.representations.first { let w = 14.5*28.3465, h = w*Double(r.pixelsHigh)/Double(max(1, r.pixelsWide)); m.draw(in: NSRect(x: (W-w)/2, y: (H-h)/2, width: w, height: h), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
            texto(rico(cabecera, 11), mx, 30, an); texto(rico("pág. \(q)", 11), mx, H-39, an) }
        for (i, h) in L.enumerated() where donde[i].0 == q { h.pinta(donde[i].1) }
        NSGraphicsContext.restoreGraphicsState(); c.endPDFPage() }
    c.closePDF()
    // el índice lleva a cada apartado, y también sale en el lateral del visor
    guard let P = PDFDocument(data: datos as Data) else { return datos as Data }
    let destino = { (k: String) -> PDFDestination? in paginas[k].flatMap { P.page(at: $0) }.map { PDFDestination(page: $0, at: NSPoint(x: 0, y: H - (sitio[k] ?? 0) + 20)) } }
    let raiz = PDFOutline()
    for z in d.piezas { if case .toc(let t, let k, _) = z, let x = destino(k) { let o = PDFOutline(); o.label = t; o.destination = x; raiz.insertChild(o, at: raiz.numberOfChildren) } }; P.outlineRoot = raiz
    for (q, r, k) in enlaces { guard let g = P.page(at: q), let x = destino(k) else { continue }; let a = PDFAnnotation(bounds: NSRect(x: r.minX, y: H-r.maxY, width: r.width, height: r.height), forType: .link, withProperties: nil); a.action = PDFActionGoTo(destination: x); g.addAnnotation(a) }
    return P.dataRepresentation() ?? datos as Data
}

import AppKit

// MARK: datos que se pueden corregir a mano
struct MesManual: Codable, Equatable { var M: Int?, T: Int?, D: Int?, N: Int?, E: Int?, horas: Int?, vol: Int?, san: Int?, gen: Int?, inc: Int?, texto: String? }
struct Anterior: Codable, Equatable { var servicios: Int?, horas: Int?, san: Int?, gen: Int?, inc: Int? }
struct Manual: Codable, Equatable { var meses: [String: MesManual] = [:]; var anterior: Anterior? = nil; var sinGente: Bool? = nil }      // sinGente: no contar los servicios sin asistentes
struct MesDatos {
    var t: [String: Int] = [:], horas = 0, vol = 0, san = 0, gen = 0, inc = 0, volMin = false
    var n: Int { t.values.reduce(0, +) }
    var vacio: Bool { n + horas + san + gen + inc == 0 }
}
func calcular(_ A: Analisis, _ m: Int) -> MesDatos {
    let s = A.servicios.filter { $0.mes == m }, i = A.intervenciones.filter { $0.mes == m }
    var r = MesDatos(); for x in s { r.t[x.clase, default: 0] += 1 }
    r.horas = Int(s.reduce(0) { $0 + $1.horas }.rounded()); r.vol = Set(s.flatMap(\.ids).map(persona)).count
    r.san = i.filter(\.sanitaria).count; r.gen = i.count - r.san; r.inc = A.incidencias.filter { $0.mes == m }.count
    if A.cruce != nil { let mx = s.map(\.gente).max() ?? 0; r.vol = max(r.vol, mx); r.volMin = s.contains { ($0.nHist ?? 0) > 0 && $0.ids.isEmpty } }      // el histórico no dice quién fue
    if let x = A.extra?.first(where: { $0.mes == m }) { r.san += x.san; r.gen += x.gen; r.inc += x.inc }
    return r
}
func final(_ A: Analisis, _ m: Int, _ man: Manual) -> MesDatos {
    var r = calcular(A, m); guard let o = man.meses["\(m)"] else { return r }
    for (k, v) in [("M", o.M), ("T", o.T), ("D", o.D), ("N", o.N), ("E", o.E)] { if let v { r.t[k] = v } }
    r.horas = o.horas ?? r.horas; r.volMin = r.volMin && o.vol == nil; r.vol = o.vol ?? r.vol; r.san = o.san ?? r.san; r.gen = o.gen ?? r.gen; r.inc = o.inc ?? r.inc
    return r
}

// MARK: ZIP sin compresión (docx y xlsx son ZIP)
struct Zip {
    private var d = Data(), dir = Data(), n = 0
    private static let tabla: [UInt32] = (0..<256).map { i in (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1 } }
    private func campos(_ x: [(Int, Int)]) -> Data {      // enteros little-endian: (valor, bytes)
        var o = Data(); for (v, b) in x { for i in 0..<b { o.append(UInt8((v >> (8*i)) & 255)) } }; return o }
    mutating func add(_ nombre: String, _ c: Data) {
        var k: UInt32 = 0xFFFFFFFF; for b in c { k = Zip.tabla[Int((k ^ UInt32(b)) & 255)] ^ (k >> 8) }; let crc = Int(k ^ 0xFFFFFFFF)
        let nm = Data(nombre.utf8), com = campos([(20,2),(0x800,2),(0,2),(0,2),(0x5C21,2),(crc,4),(c.count,4),(c.count,4),(nm.count,2),(0,2)])
        dir.append(campos([(0x02014b50,4),(20,2)])); dir.append(com); dir.append(campos([(0,2),(0,2),(0,2),(0,4),(d.count,4)])); dir.append(nm)
        d.append(campos([(0x04034b50,4)])); d.append(com); d.append(nm); d.append(c); n += 1
    }
    mutating func add(_ nombre: String, _ s: String) { add(nombre, Data(s.utf8)) }
    var datos: Data { var o = d; o.append(dir); o.append(campos([(0x06054b50,4),(0,4),(n,2),(n,2),(dir.count,4),(d.count,4),(0,2)])); return o }
}
func esc(_ s: String) -> String {
    String(s.unicodeScalars.filter { $0.value >= 32 || $0 == "\n" || $0 == "\t" }.map(Character.init)).replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;") }
func miles(_ n: Int) -> String { let s = String(n); var o = ""; for (i, c) in s.enumerated() { if i > 0 && (s.count-i) % 3 == 0 { o += "." }; o.append(c) }; return o }
func lista(_ x: [String]) -> String { 
    guard x.count > 1, let u = x.last else { return x.first ?? "" }
    let l = u.replacingOccurrences(of: "*", with: "").llano
    return x.dropLast().joined(separator: ", ") + (l.hay("^h?i(?!e)") ? " e " : " y ") + u }
func num(_ n: Int, _ s: String, _ p: String) -> String { "**\(n) \(n == 1 ? s : p)**" }

// MARK: Word
func png(_ i: NSImage) -> Data? { i.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }?.representation(using: .png, properties: [:]) }
let RECURSOS: URL = { let b = Bundle.main.resourceURL ?? URL(fileURLWithPath: "."); return FileManager.default.fileExists(atPath: b.appendingPathComponent("logo.png").path) ? b : URL(fileURLWithPath: FileManager.default.currentDirectoryPath + "/recursos") }()
func recurso(_ n: String) -> Data { (try? Data(contentsOf: RECURSOS.appendingPathComponent(n))) ?? Data() }

final class Doc {
    var body = "", media: [(String, Data)] = [], id = 10, piezas: [Pieza] = []      // piezas: lo mismo, para el PDF
    var y = 0.0, pag = 0, marcas: [String: Int] = [:]          // maquetación estimada, para numerar el índice
    let alto = 720.0, ancho = 482.0
    let letra = NSFont(name: "Trebuchet MS", size: 10) ?? .systemFont(ofSize: 10)
    func avanza(_ h: Double, nueva: Bool = false, junto: Double = 0) { if nueva || y + h + junto > alto { pag += 1; y = h } else { y += h } }
    func altura(_ t: String, _ tam: Double, _ w: Double, _ linea: Double = 1.1) -> Double {
        let f = NSFont(name: letra.fontName, size: tam) ?? letra
        let s = NSAttributedString(string: t.isEmpty ? " " : t, attributes: [.font: f])
        let r = s.boundingRect(with: NSSize(width: w, height: 1e5), options: [.usesLineFragmentOrigin, .usesFontLeading])
        return (r.height / Double(f.boundingRectForFont.height > 0 ? f.ascender - f.descender + f.leading : 1)).rounded() * tam * 1.161 * linea
    }
    func run(_ t: String, b: Bool = false, sz: Int? = nil, hl: Bool = false) -> String {
        "<w:r><w:rPr>\(b ? "<w:b/>" : "")\(sz.map { "<w:sz w:val=\"\($0)\"/><w:szCs w:val=\"\($0)\"/>" } ?? "")\(hl ? "<w:highlight w:val=\"yellow\"/>" : "")</w:rPr><w:t xml:space=\"preserve\">\(esc(t))</w:t></w:r>" }
    func rico(_ t: String, sz: Int? = nil) -> String {
        var o = "", r = t[...]
        while let a = r.range(of: #"\*\*.+?\*\*|\[\[.+?\]\]"#, options: .regularExpression) {
            if a.lowerBound > r.startIndex { o += run(String(r[..<a.lowerBound]), sz: sz) }
            let m = String(r[a]); let dentro = String(m.dropFirst(2).dropLast(2))
            o += m.hasPrefix("**") ? run(dentro, b: true, sz: sz) : run("[" + dentro + "]", sz: sz, hl: true); r = r[a.upperBound...] }
        return o + (r.isEmpty ? "" : run(String(r), sz: sz)) }
    func P(_ t: String, estilo: String? = nil, ppr: String = "", sz: Int? = nil, nueva: Bool = false) {
        piezas.append(.p(t, estilo, Double(sz ?? 20)/2, nueva, ppr.contains("w:before=\"900\"") ? 45 : 0, ppr.contains("keepNext")))
        body += "<w:p><w:pPr>\(estilo.map { "<w:pStyle w:val=\"\($0)\"/>" } ?? "")\(nueva ? "<w:pageBreakBefore/>" : "")\(ppr)</w:pPr>\(rico(t, sz: sz))</w:p>"
        let lim = t.replacingOccurrences(of: "**", with: "")
        avanza(altura(lim, Double(sz ?? 20)/2, estilo == "ListBullet" ? ancho-36 : ancho) + (estilo == "ListBullet" ? 1.5 : 5), nueva: nueva) }
    func H(_ t: String, _ n: Int, _ marca: String? = nil, nueva: Bool = false) {
        id += 1; piezas.append(.h(t, n, marca, nueva))
        body += "<w:p><w:pPr><w:pStyle w:val=\"Heading\(n)\"/>\(nueva ? "<w:pageBreakBefore/>" : "")</w:pPr>\(marca.map { "<w:bookmarkStart w:id=\"\(id)\" w:name=\"\($0)\"/>" } ?? "")\(run(t))\(marca != nil ? "<w:bookmarkEnd w:id=\"\(id)\"/>" : "")</w:p>"
        avanza([0, 47, 31, 24][n], nueva: nueva, junto: 30); if let marca { marcas[marca] = pag } }
    func grafico(_ d: Data, _ cm: Double, _ alt: String) -> (Int, Int, String) {
        let r = NSBitmapImageRep(data: d); let w = r?.pixelsWide ?? 1, h = r?.pixelsHigh ?? 1; id += 1
        let cx = Int(cm*360000), cy = cx*h/w
        return (cx, cy, "<a:graphic xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\"><a:graphicData uri=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><pic:pic xmlns:pic=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><pic:nvPicPr><pic:cNvPr id=\"\(id)\" name=\"\(esc(alt))\"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed=\"@@\"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"\(cx)\" cy=\"\(cy)\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic>") }
    func IMG(_ d: Data, _ cm: Double, _ alt: String, antes: Int = 60) {
        guard !d.isEmpty else { return }
        let (cx, cy, g) = grafico(d, cm, alt); media.append(("img\(media.count+1).png", d)); piezas.append(.img(d, cm, Double(antes)/20))
        body += "<w:p><w:pPr><w:spacing w:before=\"\(antes)\" w:after=\"80\" w:line=\"240\" w:lineRule=\"auto\"/><w:jc w:val=\"center\"/></w:pPr><w:r><w:drawing><wp:inline distT=\"0\" distB=\"0\" distL=\"0\" distR=\"0\"><wp:extent cx=\"\(cx)\" cy=\"\(cy)\"/><wp:docPr id=\"\(id)\" name=\"\(esc(alt))\" descr=\"\(esc(alt))\"/>\(g.replacingOccurrences(of: "@@", with: "rI\(media.count)"))</wp:inline></w:drawing></w:r></w:p>"
        avanza(Double(cy)/12700 + Double(antes)/20 + 7) }
    func TAB(_ filas: [[String]], _ ws: [Int]) {
        piezas.append(.tab(filas, ws))
        let bd = ["top","left","bottom","right","insideH","insideV"].map { "<w:\($0) w:val=\"single\" w:sz=\"4\" w:color=\"B9C9A6\"/>" }.joined()
        var x = "<w:tbl><w:tblPr><w:tblW w:w=\"\(ws.reduce(0,+))\" w:type=\"dxa\"/><w:tblBorders>\(bd)</w:tblBorders><w:tblLayout w:type=\"fixed\"/></w:tblPr><w:tblGrid>\(ws.map { "<w:gridCol w:w=\"\($0)\"/>" }.joined())</w:tblGrid>"
        for (i, f) in filas.enumerated() {
            x += "<w:tr><w:trPr><w:cantSplit/></w:trPr>"
            for (j, c) in f.enumerated() { x += "<w:tc><w:tcPr><w:tcW w:w=\"\(ws[j])\" w:type=\"dxa\"/></w:tcPr><w:p><w:pPr>\(i < filas.count-1 ? "<w:keepNext/>" : "")<w:spacing w:before=\"20\" w:after=\"20\" w:line=\"240\" w:lineRule=\"auto\"/><w:jc w:val=\"\(j == 0 ? "left" : "right")\"/></w:pPr>\(run(c, b: i == 0 || f[0] == "Total"))</w:p></w:tc>" }
            x += "</w:tr>" }
        body += x + "</w:tbl>"; avanza(Double(filas.count)*14.1); P("", ppr: "<w:spacing w:after=\"60\"/>") }
}
/// Barras horizontales, como en la memoria
func barras(_ d: [(String, Int)], _ titulo: String) -> Data {
    let v = d.filter { $0.1 > 0 }, w = 610.0, fila = 34.0, h = 58 + fila*Double(v.count), k = 2.5
    guard let mx = v.map(\.1).max(), let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w*k), pixelsHigh: Int(h*k), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return Data() }
    r.size = NSSize(width: w, height: h)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    NSColor.white.setFill(); NSRect(x: 0, y: 0, width: w, height: h).fill()
    func f(_ s: Double) -> [NSAttributedString.Key: Any] { [.font: NSFont(name: "Trebuchet MS", size: s) ?? .systemFont(ofSize: s), .foregroundColor: NSColor(white: 0.25, alpha: 1)] }
    let t = titulo as NSString, ts = t.size(withAttributes: f(15)); t.draw(at: NSPoint(x: (w-ts.width)/2, y: h-28), withAttributes: f(15))
    let izq = (v.map { ($0.0 as NSString).size(withAttributes: f(12.5)).width }.max() ?? 0) + 20
    for (i, e) in v.enumerated() {
        let y = h - 44 - fila*Double(i+1) + 6, s = (e.0 as NSString).size(withAttributes: f(12.5))
        (e.0 as NSString).draw(at: NSPoint(x: izq-10-s.width, y: y+(22-s.height)/2), withAttributes: f(12.5))
        let L = (w-izq-60)*Double(e.1)/Double(mx); NSColor(red: 0.424, green: 0.557, blue: 0.922, alpha: 1).setFill(); NSRect(x: izq, y: y, width: L, height: 22).fill()
        (miles(e.1) as NSString).draw(at: NSPoint(x: izq+L+6, y: y+(22-s.height)/2), withAttributes: f(12.5)) }
    NSColor(white: 0.73, alpha: 1).setFill(); NSRect(x: izq-1, y: 10, width: 1, height: h-50).fill()
    NSGraphicsContext.restoreGraphicsState()
    return r.representation(using: .png, properties: [:]) ?? Data()
}

let ORDEN = ["M","T","D","N","E"]
/// La memoria en Word y en PDF: del año entero o de un periodo
func generarWord(_ A: Analisis, _ man: Manual, _ anio: Int, portada: Data?, _ per: Periodo = .anual) -> (word: Data, pdf: Data) {
    var indice: [String: Int] = [:], doc = Doc(); let A = recorta(A, per), man = recorta(man, per)
    for _ in 0..<2 { doc = componer(A, man, anio, portada, indice, per); indice = doc.marcas }     // 1ª pasada: páginas; 2ª: índice
    let cab = per.esAnual ? "Memoria de Protección Civil Guadarrama \(anio)" : "Informe de Protección Civil Guadarrama, \(per.nombre) de \(anio)"
    return (empaquetar(doc, cab), generarPDF(doc, cab))
}
private func componer(_ A: Analisis, _ man: Manual, _ anio: Int, _ portada: Data?, _ PG: [String: Int], _ per: Periodo) -> Doc {
    let d = Doc(), F = (0...12).map { $0 == 0 ? MesDatos() : final(A, $0, man) }, MM = Array(per.meses), el = per.frase(anio)
    let vacios = MM.filter { F[$0].vacio }, hi = A.cruce != nil, los = hi ? "datos" : "partes"
    // portada
    d.body += "<w:p><w:pPr><w:spacing w:before=\"600\"/></w:pPr></w:p>"; d.piezas.append(.hueco(42))
    d.IMG(recurso("logo.png"), 9.5, "Escudo de Protección Civil Guadarrama")
    var foto = recurso("foto.png")
    if let i = portada.flatMap({ NSImage(data: $0) }), let p = png(i) { foto = p }
    d.IMG(foto, 10.2, "Foto de portada", antes: 200)
    d.P(per.esAnual ? "Memoria Servicios" : "Informe Servicios", estilo: "Portada", ppr: "<w:spacing w:before=\"900\"/>"); d.P(per.esAnual ? "Protección Civil \(anio)" : "\(per.titulo) de \(anio)", estilo: "Portada")
    d.pag = 0
    // índice
    d.H("Contenido", 1, nueva: true)
    func toc(_ t: String, _ k: String, _ ind: Int = 0) {
        d.piezas.append(.toc(t, k, Double(ind)/20)); d.body += "<w:p><w:pPr><w:tabs><w:tab w:val=\"right\" w:leader=\"dot\" w:pos=\"9630\"/></w:tabs><w:spacing w:before=\"30\" w:after=\"50\"/><w:ind w:left=\"\(ind)\"/></w:pPr><w:hyperlink w:anchor=\"\(k)\">\(d.run(t, sz: 22))<w:r><w:tab/></w:r>\(d.run("\(PG[k] ?? 1)", sz: 22))</w:hyperlink></w:p>"; d.avanza(18) }
    toc("1.  Presentación", "s1"); toc("2.  Datos \(per.esAnual ? "Anuales" : "Totales") de los Servicios y Preventivos", "s2"); toc("3.  Datos Mensuales de los Servicios y Preventivos", "s3")
    for m in MM { toc(MES[m], "m\(m)", 280) }
    d.H("1. Presentación", 1, "s1")
    for t in ["La presente memoria recoge aquellos datos relativos a los servicios realizados durante \(el) de servicios ordinarios y preventivos tanto en la localidad de Guadarrama como en otras localidades. Para ello, se adjuntarán tablas y gráficos para aclarar datos y mostrar de una manera más visual los datos que se van a exponer en todo el documento.",
        "El objetivo de esta memoria es exponer, de una manera visual y objetiva, la importancia y la relevancia de la agrupación de voluntarios de Protección Civil Guadarrama como servicio público que garantiza una respuesta rápida ante los diferentes tipos de emergencias y catástrofes habidas en el municipio de índole natural o provocadas por la actuación humana.",
        "Los datos que se reflejan en este documento expresan la información de una manera \(per.esAnual ? "anual" : "global") y mensual, teniendo como finalidad reflejar la actividad realizada con una visión de los servicios realizados."] { d.P(t) }
    d.P("Los datos que se van a exponer son:", nueva: true)
    for t in ["**Servicios realizados dentro del municipio**: Dentro de esta categoría se encuentran tanto los eventos realizados a petición de la administración, como los servicios de guardia ordinaria.",
        "**Servicios preventivos**: en esta categoría se engloban tanto los preventivos realizados en nuestro municipio como los realizados en colaboración con las agrupaciones de protección civil de otras localidades.",
        "**Información sobre las intervenciones realizadas**. Este punto engloba tanto las intervenciones sanitarias como las generales (incendios, actuaciones en apoyo a Policía Local o incidentes por viento, entre otros). Cabe destacar que se hablará también de intervenciones realizadas en los preventivos de otras localidades.",
        "En este apartado se incluye la categoría “avisos nulos”, en donde se recogen todas las llamadas recibidas en donde finalmente no se ha realizado ninguna intervención o no ha hecho falta nuestra presencia; como quemas controladas.",
        "También hablaremos de las incidencias de los vehículos que se han producido durante \(el)."] { d.P(t) }
    // datos anuales
    d.H("Datos \(per.esAnual ? "Anuales" : "Totales") de los Servicios y Preventivos", 2, "s2")
    let TS = F.map(\.n).reduce(0,+), TH = F.map(\.horas).reduce(0,+), TA = F.map(\.san).reduce(0,+), TG = F.map(\.gen).reduce(0,+), TI = F.map(\.inc).reduce(0,+)
    func top(_ v: (Int) -> Int) -> [Int] { MM.filter { v($0) > 0 }.sorted { v($0) > v($1) } }
    let ts = top { F[$0].n }
    var t = "En \(el) se han realizado un total de **\(miles(TS))** servicios. De estos servicios, se han realizado un total de **\(miles(TH))** horas aproximadamente gracias a la implicación de los voluntarios."
    if ts.count > 1 { t += " Cabe destacar que los meses con más servicios realizados son **\(MES[ts[0]].lowercased())**, con **\(F[ts[0]].n)** servicios, y **\(MES[ts[1]].lowercased())**, con **\(F[ts[1]].n)**." }
    d.P(t)
    let marca = { (m: Int) in MES[m] + (vacios.contains(m) ? "*" : "") }
    d.TAB([["Mes","Nº Servicios","Nº Horas"]] + MM.map { [marca($0), "\(F[$0].n)", miles(F[$0].horas)] } + [["Total", miles(TS), miles(TH)]], [2200,1700,1700])
    if !vacios.isEmpty { d.P("* Sin \(los)\(hi ? "" : " archivados") de \(lista(vacios.map { MES[$0].lowercased() })).", sz: 17) }
    let sin = A.servicios.filter { $0.sinParte && $0.hHist == nil && man.meses["\($0.mes)"]?.M == nil }.count
    d.P((hi ? "Los servicios y las horas proceden del histórico de la aplicación de la agrupación (asistentes por duración de cada servicio)\(A.cruce!.conPartes ? ", completado con los partes archivados sin contar dos veces los que coinciden" : "")." : "Las horas son la suma de las horas de cada voluntario que figuran en los partes de actividad.") + (sin > 0 ? " \(sin == 1 ? "Un servicio sin parte de actividad, contabilizado" : "Los \(sin) servicios sin parte de actividad, contabilizados") a partir de los partes asistenciales y de las revisiones de vehículos, no \(sin == 1 ? "suma" : "suman") horas." : "") + textoVacios(A), sz: 17)
    if MM.count > 1 { d.IMG(barras(MM.map { (MES[$0], F[$0].n) }, "Nº de servicios por mes"), 14, "Número de servicios por mes") }
    d.P("Así mismo durante \(per.esAnual ? "el \(anio)" : el) se realizaron un total de **\(TA+TG)** intervenciones de las cuales **\(TA)** fueron de carácter sanitario y **\(TG)** de carácter general. Paralelamente, se han registrado un total de **\(TI)** incidencias de vehículos.", ppr: "<w:keepNext/>")
    d.TAB([["","Intervención Sanitaria","Intervención General","Incidencias"]] + MM.map { [marca($0), "\(F[$0].san)", "\(F[$0].gen)", "\(F[$0].inc)"] } + [["Total","\(TA)","\(TG)","\(TI)"]], [2000,2300,2200,1500])
    let cont = Dictionary(grouping: A.intervenciones, by: \.cat).mapValues(\.count)
    func ranking(_ san: Bool) -> [String] { cont.filter { SANIT.contains($0.key) == san }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(3).map { "**\($0.key.lowercased()) (\($0.value))**" } }
    let ng = A.intervenciones.filter { !$0.sanitaria }.count, ns = A.intervenciones.count - ng
    if ng > 0 { d.P("De las \(ng) intervenciones generales con parte asistencial, las más frecuentes fueron: \(lista(ranking(false))).") }
    if ns > 0 { d.P("En cuanto a las \(ns) intervenciones sanitarias con parte asistencial, las más frecuentes fueron: \(lista(ranking(true))).") }
    let ti = top { F[$0].san + F[$0].gen }
    if MM.count > 1, let a = ti.first { let x = F[a].san + F[a].gen, ig = ti.filter { F[$0].san + F[$0].gen == x }
        d.P(ig.count == 1 ? "Así mismo el mes con más intervenciones realizadas fue **\(MES[a].lowercased())**, con \(x)." : "Así mismo los meses con más intervenciones realizadas fueron \(lista(ig.sorted().map { "**\(MES[$0].lowercased())**" })), con \(x) intervenciones cada uno.") }
    if !cont.isEmpty { d.IMG(barras(cont.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { ($0.key, $0.value) }, "Intervenciones por categoría"), 14, "Intervenciones por categoría") }
    if let a = anterior(A, man) {
        func dif(_ n: Int, _ v: Int?, _ s: String) -> String? { v.map { n == $0 ? "los mismos \(s)" : "**\(miles(abs(n-$0)))** \(s) \(n < $0 ? "menos" : "más")" } }
        let x = [dif(TS, a.servicios, "servicios"), dif(TH, a.horas, "horas"), a.san != nil && a.gen != nil ? dif(TA+TG, a.san!+a.gen!, "intervenciones") : nil, dif(TI, a.inc, "incidencias de vehículos")].compactMap { $0 }
        if !x.isEmpty { d.P("Respecto al \(per.esAnual ? "año \(anio-1)" : "mismo periodo de \(anio-1)"), se han registrado \(lista(x)). " + (man.anterior == nil ? "Los datos de \(anio-1) proceden del histórico." : "La comparación depende de los \(hi ? "datos" : "partes que estén") archivados en cada año.")) } }
    // meses
    for m in MM {
        let r = F[m], S = A.servicios.filter { $0.mes == m }, I = A.intervenciones.filter { $0.mes == m }, V = A.incidencias.filter { $0.mes == m }, o = man.meses["\(m)"]
        if m == MM[0] { d.H("Datos Mensuales de los Servicios y Preventivos.", 2, "s3", nueva: true) }
        d.H(MES[m], 2, "m\(m)", nueva: m > MM[0])
        let aMano = o?.M != nil || o?.D != nil || o?.T != nil      // servicios puestos a mano
        let propio = (o?.texto ?? "").components(separatedBy: "\n").map(\.limpio).filter { !$0.isEmpty }
        if r.vacio && propio.isEmpty { d.P("[[PENDIENTE: no hay \(hi ? "datos de \(MES[m].lowercased())" : "partes de \(MES[m].lowercased()) en la carpeta")]]"); continue }
        // destacados
        var dest: [String] = [], textos = "", porTexto: [(x: String, dias: [Int], gente: Int)] = []
        for s in S {
            let e = especial(s.titulo), n = notasUtiles(s.notas); if e.count < 3 && n.isEmpty { continue }
            var x = e.count < 3 ? "" : frase(e); for q in n where !x.llano.contains(q.llano) { x += (x.isEmpty ? "" : ". ") + q }
            textos += " " + x.llano
            if let k = porTexto.firstIndex(where: { $0.x.llano == x.llano }) { if !porTexto[k].dias.contains(s.dia ?? 0) { porTexto[k].dias.append(s.dia ?? 0) } } else { porTexto.append((x, [s.dia ?? 0], s.gente)) } }
        for e in porTexto {
            if e.dias.count > 1 { dest.append("**Días \(lista(e.dias.map(String.init))):** \(e.x).") }
            else { dest.append("**Día \(e.dias[0]):** \(e.x)" + (e.gente > 0 ? " (\(e.gente) \(e.gente == 1 ? "voluntario" : "voluntarios"))." : ".")) } }
        d.P("Durante este mes se han realizado tipos de servicios diferentes:")
        let guardias = r.n - (r.t["E"] ?? 0), todo = textos + " " + propio.joined(separator: " ").llano
        var tipos: [String] = []; if guardias > 0 { tipos.append("Guardias ordinarias.") }
        if (r.t["E"] ?? 0) > 0 || !dest.isEmpty { tipos.append("Preventivos y eventos.") }
        if todo.hay("curso|formaci|ifise") { tipos.append("Formación.") }
        if PUEBLOS.contains(where: { todo.contains($0.llano) }) || todo.contains("otra agrupacion") { tipos.append("Apoyo a otras agrupaciones.") }
        for x in tipos { d.P(x, estilo: "ListBullet") }
        d.P("En este mes se han contabilizado un total de \(num(r.n, "servicio", "servicios"))" + (r.vol > 0 && !(aMano && o?.vol == nil) ? ", con \(r.volMin ? "al menos " : "")\(num(r.vol, "voluntario activo", "voluntarios activos"))" : "") + (r.horas > 0 ? " y un total de **\(miles(r.horas)) horas** de servicio." : "."))
        if aMano && o?.horas == nil && r.horas > 0 && !hi { d.P("Las horas corresponden solo a los partes de actividad archivados de este mes.", sz: 17) }
        let nom = ["M": "de **mañana**", "T": "de **tarde**", "D": "de día completo (**mañana y tarde**)", "N": "de **noche**"]
        let g = ["M","T","D","N"].filter { (r.t[$0] ?? 0) > 0 }.map { "**\(r.t[$0]!)** \(nom[$0]!)" }, e = r.t["E"] ?? 0
        if guardias > 0 { d.P("De ellos, **\(guardias)** \(guardias == 1 ? "ha sido una guardia" : "han sido guardias"): \(lista(g))." + (e == 0 ? "" : e == 1 ? " El servicio restante fue un preventivo o evento." : " Los **\(e)** servicios restantes fueron preventivos y otros servicios.")) }
        d.IMG(barras(ORDEN.map { ($0 == "E" ? "Preventivos y otros" : NOMBRE[$0]!, r.t[$0] ?? 0) }, "Nº de servicios por tipo"), 12, "Servicios de \(MES[m].lowercased()) por tipo")
        d.H("Servicios destacados", 3)
        for x in propio { d.P(x) }
        for x in dest { d.P(x, estilo: "ListBullet") }
        if propio.isEmpty && dest.isEmpty { d.P("En los \(los) de este mes solo constan guardias ordinarias.") }
        if let mx = S.max(by: { $0.gente < $1.gente }), mx.gente > 4 { d.P("El servicio con más participación fue el del día \(mx.dia ?? 0), con \(mx.gente) voluntarios.") }
        let ti = r.san + r.gen
        d.P(ti == 0 ? "En los \(los) de este mes no constan intervenciones." : "Respecto a las intervenciones, este mes se \(ti == 1 ? "realizó" : "realizaron") un total de \(num(ti, "intervención", "intervenciones")): \(num(r.san, "sanitaria", "sanitarias")) y \(num(r.gen, "general", "generales")).")
        let c = Dictionary(grouping: I, by: \.cat).mapValues(\.count).sorted { ($0.value, $1.key) > ($1.value, $0.key) }
        let cs = c.filter { SANIT.contains($0.key) }; if !cs.isEmpty { d.P("\(r.san > cs.map(\.value).reduce(0, +) && hi ? "Las sanitarias con parte asistencial" : "Las sanitarias") se debieron a: \(lista(cs.map { "\($0.key.lowercased()) (\($0.value))" })).") }
        // solo se citan motivos de avisos sin paciente
        var veces: [String] = []; for i in I where !i.sanitaria && i.cat != NU {
            let x = i.paciente.count > 2 || i.motivo.count < 4 || i.motivo.count > 60 ? [IN: "incendio", EL: "elemento caído en la vía pública", VE: "incidencia de tráfico", OG: "otro aviso"][i.cat] ?? i.cat : i.motivo; let y = frase(x.lowercased()); veces.append(y.prefix(1).lowercased() + y.dropFirst() + (i.dia.map { " (día \($0))" } ?? "")) }
        let nu = I.filter { $0.cat == NU }.count
        if !veces.isEmpty || nu > 0 { d.P("En cuanto a las generales\(hi && r.gen > I.filter { !$0.sanitaria }.count ? " con parte asistencial" : ""), " + (veces.isEmpty ? "" : "se acudió por: \(lista(veces))") + (nu == 0 ? "." : (veces.isEmpty ? "hubo " : ". Hubo además ") + num(nu, "aviso nulo", "avisos nulos") + ".")) }
        if I.count > 1 { d.IMG(barras(c.map { ($0.key, $0.value) }, "Intervenciones por categoría"), 12, "Intervenciones de \(MES[m].lowercased()) por categoría") }
        if r.inc == 0 { d.P("En los \(los) de este mes no constan incidencias de vehículos.") }
        else { d.P("Durante este mes \(r.inc == 1 ? "consta" : "constan") \(num(r.inc, "incidencia", "incidencias")) de vehículos" + (V.isEmpty ? "." : ":")); for v in V { d.P("\(v.veh): \(v.texto.prefix(1).lowercased() + v.texto.dropFirst())" + (v.dia.map { " (día \($0))." } ?? "."), estilo: "ListBullet") } }
    }
    return d
}
func textoVacios(_ A: Analisis) -> String { guard let c = A.cruce, c.excluidos, case let n = c.vacios.reduce(0, +), n > 0 else { return "" }
    return n == 1 ? " No se cuenta un servicio del histórico en el que no consta ningún asistente." : " No se cuentan \(n) servicios del histórico en los que no consta ningún asistente." }
private func empaquetar(_ d: Doc, _ cabecera: String) -> Data {
    let X = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>", O = "http://schemas.openxmlformats.org/"
    let NS = "xmlns:w=\"\(O)wordprocessingml/2006/main\" xmlns:r=\"\(O)officeDocument/2006/relationships\" xmlns:wp=\"\(O)drawingml/2006/wordprocessingDrawing\""
    func st(_ i: String, _ n: String, _ p: String, _ r: String) -> String { "<w:style w:type=\"paragraph\" w:styleId=\"\(i)\"><w:name w:val=\"\(n)\"/><w:basedOn w:val=\"Normal\"/><w:next w:val=\"Normal\"/><w:qFormat/><w:pPr>\(p)</w:pPr><w:rPr>\(r)</w:rPr></w:style>" }
    func h(_ n: Int, _ a: Int, _ b: Int, _ s: Int, _ x: String = "") -> String { st("Heading\(n)", "heading \(n)", "<w:keepNext/><w:spacing w:before=\"\(a)\" w:after=\"\(b)\"/><w:outlineLvl w:val=\"\(n-1)\"/>", "\(x)<w:color w:val=\"0D4560\"/><w:sz w:val=\"\(s)\"/><w:szCs w:val=\"\(s)\"/>") }
    let fu = "<w:rFonts w:ascii=\"Trebuchet MS\" w:hAnsi=\"Trebuchet MS\" w:eastAsia=\"Trebuchet MS\" w:cs=\"Trebuchet MS\"/>"
    let estilos = "\(X)<w:styles \(NS)><w:docDefaults><w:rPrDefault><w:rPr>\(fu)<w:sz w:val=\"20\"/><w:szCs w:val=\"20\"/><w:lang w:val=\"es-ES\"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after=\"100\" w:line=\"264\" w:lineRule=\"auto\"/></w:pPr></w:pPrDefault></w:docDefaults><w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"Normal\"/><w:qFormat/></w:style>" + h(1, 360, 120, 36) + h(2, 200, 80, 26) + h(3, 140, 60, 22, "<w:i/>") + st("Portada", "Portada", "<w:spacing w:after=\"60\"/><w:jc w:val=\"center\"/>", "<w:color w:val=\"145E82\"/><w:sz w:val=\"72\"/><w:szCs w:val=\"72\"/>") + st("ListBullet", "List Bullet", "<w:numPr><w:ilvl w:val=\"0\"/><w:numId w:val=\"1\"/></w:numPr><w:spacing w:after=\"30\"/>", "") + "</w:styles>"
    let nume = "\(X)<w:numbering \(NS)><w:abstractNum w:abstractNumId=\"0\"><w:multiLevelType w:val=\"hybridMultilevel\"/><w:lvl w:ilvl=\"0\"><w:start w:val=\"1\"/><w:numFmt w:val=\"bullet\"/><w:lvlText w:val=\"•\"/><w:lvlJc w:val=\"left\"/><w:pPr><w:ind w:left=\"720\" w:hanging=\"360\"/></w:pPr></w:lvl></w:abstractNum><w:num w:numId=\"1\"><w:abstractNumId w:val=\"0\"/></w:num></w:numbering>"
    let marca = recurso("marca.png"), (cx, cy, g) = d.grafico(marca, 14.5, "Marca de agua")
    let ancla = "<w:r><w:drawing><wp:anchor distT=\"0\" distB=\"0\" distL=\"0\" distR=\"0\" simplePos=\"0\" relativeHeight=\"1\" behindDoc=\"1\" locked=\"0\" layoutInCell=\"1\" allowOverlap=\"1\"><wp:simplePos x=\"0\" y=\"0\"/><wp:positionH relativeFrom=\"page\"><wp:align>center</wp:align></wp:positionH><wp:positionV relativeFrom=\"page\"><wp:align>center</wp:align></wp:positionV><wp:extent cx=\"\(cx)\" cy=\"\(cy)\"/><wp:effectExtent l=\"0\" t=\"0\" r=\"0\" b=\"0\"/><wp:wrapNone/><wp:docPr id=\"\(d.id)\" name=\"Marca de agua\" descr=\"Marca de agua\"/><wp:cNvGraphicFramePr/>\(g.replacingOccurrences(of: "@@", with: "rW"))</wp:anchor></w:drawing></w:r>"
    func fld(_ t: String) -> String { "<w:r><w:fldChar w:fldCharType=\"\(t)\"/></w:r>" }
    let cab = "\(X)<w:hdr \(NS)><w:p>\(ancla)\(d.run(cabecera, sz: 22))</w:p></w:hdr>"
    let pie = "\(X)<w:ftr \(NS)><w:p>\(d.run("pág. ", sz: 22))\(fld("begin"))<w:r><w:instrText xml:space=\"preserve\"> PAGE </w:instrText></w:r>\(fld("separate"))\(d.run("1", sz: 22))\(fld("end"))</w:p></w:ftr>"
    let doc = "\(X)<w:document \(NS)><w:body>\(d.body)<w:sectPr><w:headerReference w:type=\"default\" r:id=\"rH\"/><w:footerReference w:type=\"default\" r:id=\"rF\"/><w:pgSz w:w=\"11906\" w:h=\"16838\"/><w:pgMar w:top=\"1300\" w:right=\"1134\" w:bottom=\"1134\" w:left=\"1134\" w:header=\"600\" w:footer=\"500\" w:gutter=\"0\"/><w:pgNumType w:start=\"0\"/><w:titlePg/></w:sectPr></w:body></w:document>"
    let RH = "\(X)<Relationships xmlns=\"\(O)package/2006/relationships\">"
    func rel(_ i: String, _ t: String, _ x: String) -> String { "<Relationship Id=\"\(i)\" Type=\"\(O)officeDocument/2006/relationships/\(t)\" Target=\"\(x)\"/>" }
    var z = Zip()
    z.add("[Content_Types].xml", "\(X)<Types xmlns=\"\(O)package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Default Extension=\"png\" ContentType=\"image/png\"/>" + [("document","document.main"),("styles","styles"),("numbering","numbering"),("header1","header"),("footer1","footer")].map { "<Override PartName=\"/word/\($0.0).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.\($0.1)+xml\"/>" }.joined() + "</Types>")
    z.add("_rels/.rels", RH + rel("r1", "officeDocument", "word/document.xml") + "</Relationships>")
    z.add("word/document.xml", doc); z.add("word/styles.xml", estilos); z.add("word/numbering.xml", nume); z.add("word/header1.xml", cab); z.add("word/footer1.xml", pie)
    z.add("word/_rels/document.xml.rels", RH + rel("rS","styles","styles.xml") + rel("rN","numbering","numbering.xml") + rel("rH","header","header1.xml") + rel("rF","footer","footer1.xml") + d.media.enumerated().map { rel("rI\($0.offset+1)", "image", "media/\($0.element.0)") }.joined() + "</Relationships>")
    z.add("word/_rels/header1.xml.rels", RH + rel("rW", "image", "media/marca.png") + "</Relationships>")
    z.add("word/media/marca.png", marca); for (n, x) in d.media { z.add("word/media/\(n)", x) }
    return z.datos
}

// MARK: Excel de control
func nota(_ A: Analisis, _ s: Servicio) -> String {
    let f = A.cruce == nil ? "" : s.nHist == nil ? "Solo en los partes" : s.origen.count > 1 ? "Histórico y partes" : "Solo en el histórico"
    return [f, s.sinParte ? "Sin parte de actividad" : ""].filter { !$0.isEmpty }.joined(separator: ". ") }
enum Celda { case s(String), n(Double) }
typealias Hojas = [(String, [Int], [String], [[Celda]])]
func generarExcel(_ A: Analisis, _ man: Manual, _ per: Periodo = .anual, revisados: Set<String> = []) -> Data {
    let A = recorta(A, per), man = recorta(man, per); typealias V = Celda
    func f(_ m: Int, _ d: Int?) -> V { .s(d.map { String(format: "%02d/%02d", $0, m) } ?? "?/\(String(format: "%02d", m))") }
    var hojas: Hojas = []
    hojas.append(("Servicios", [9,26,40,10,46,12,26,60], ["Fecha","Tipo","Denominación","Personas","Indicativos","Horas","Nota","Archivos"], A.servicios.map { s in
        [f(s.mes, s.dia), .s(NOMBRE[s.clase]!), .s(s.titulo), .n(Double(s.gente)), .s(s.turnos.isEmpty ? s.ids.joined(separator: ", ") : s.turnos.map { "\($0.id) (\(fmt($0.fin-$0.ini)) h)" }.joined(separator: ", ")), .n((s.horas*100).rounded()/100), .s(nota(A, s)), .s(s.origen.joined(separator: "\n"))] }))
    hojas.append(("Intervenciones", [9,12,32,70], ["Fecha","Tipo","Categoría","Archivos"], A.intervenciones.map { [f($0.mes, $0.dia), .s($0.sanitaria ? "Sanitaria" : "General"), .s($0.cat), .s($0.origen.joined(separator: "\n"))] }))
    if let e = A.extra { for x in e { for (k, n) in [("Sanitaria", x.san), ("General", x.gen)] where n > 0 { hojas[1].3.append([f(x.mes, nil), .s(k), .s(n == 1 ? "1 sin detalle" : "\(n) sin detalle"), .s("Solo en el histórico")]) } } }
    hojas.append(("Incidencias vehículos", [9,10,70,50], ["Fecha","Vehículo","Incidencia","Archivo"], A.incidencias.map { [f($0.mes, $0.dia), .s($0.veh), .s($0.texto), .s($0.origen)] }))
    if let e = A.extra { for x in e where x.inc > 0 { hojas[2].3.append([f(x.mes, nil), .s(""), .s(x.inc == 1 ? "1 sin detalle" : "\(x.inc) sin detalle"), .s("Solo en el histórico")]) } }
    var av = A.avisos.map { [V.s(TIPOS[tipo($0)]), .s($0.origen), .s($0.texto), .s(revisados.contains(clave($0)) ? "Sí" : "")] }
    for m in 1...12 { if let o = man.meses["\(m)"], o != MesManual() { av.insert([.s("A mano"), .s(MES[m]), .s("Hay datos o texto puestos a mano en el programa; mandan sobre los de los partes\(A.cruce == nil ? "" : " y el histórico")."), .s("")], at: 0) } }
    hojas.append(("A revisar", [16,55,100,11], ["Tipo","Archivo","Qué revisar","Revisado"], av))
    hojas.append(("Vehículos", [18] + per.meses.map { _ in 11 } + [12,14,12], ["Vehículo"] + per.meses.map { MES[$0] } + ["Revisiones","Última","Incidencias"], vehiculos(A).map { v in [.s(v.id)] + per.meses.map { .n(Double(v.rev[$0-1])) } + [.n(Double(v.n)), .s(v.ultima.map { corta($0.mes, $0.dia) } ?? ""), .n(Double(v.inc.count))] }))
    return libro(hojas)
}
func libro(_ hojas: Hojas) -> Data {
    let LETRA = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)
    let X = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>", O = "http://schemas.openxmlformats.org/", N = "xmlns=\"\(O)spreadsheetml/2006/main\""
    var z = Zip()
    z.add("[Content_Types].xml", "\(X)<Types xmlns=\"\(O)package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/><Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/>" + hojas.indices.map { "<Override PartName=\"/xl/worksheets/sheet\($0+1).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>" }.joined() + "</Types>")
    z.add("_rels/.rels", "\(X)<Relationships xmlns=\"\(O)package/2006/relationships\"><Relationship Id=\"r1\" Type=\"\(O)officeDocument/2006/relationships/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>")
    z.add("xl/workbook.xml", "\(X)<workbook \(N) xmlns:r=\"\(O)officeDocument/2006/relationships\"><sheets>" + hojas.enumerated().map { "<sheet name=\"\($0.element.0)\" sheetId=\"\($0.offset+1)\" r:id=\"r\($0.offset+1)\"/>" }.joined() + "</sheets></workbook>")
    z.add("xl/_rels/workbook.xml.rels", "\(X)<Relationships xmlns=\"\(O)package/2006/relationships\">" + hojas.indices.map { "<Relationship Id=\"r\($0+1)\" Type=\"\(O)officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet\($0+1).xml\"/>" }.joined() + "<Relationship Id=\"rS\" Type=\"\(O)officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/></Relationships>")
    z.add("xl/styles.xml", "\(X)<styleSheet \(N)><fonts count=\"2\"><font><sz val=\"11\"/><name val=\"Calibri\"/></font><font><b/><sz val=\"11\"/><color rgb=\"FFFFFFFF\"/><name val=\"Calibri\"/></font></fonts><fills count=\"3\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill><fill><patternFill patternType=\"solid\"><fgColor rgb=\"FF145E82\"/></patternFill></fill></fills><borders count=\"1\"><border/></borders><cellStyleXfs count=\"1\"><xf/></cellStyleXfs><cellXfs count=\"2\"><xf applyAlignment=\"1\"><alignment vertical=\"top\" wrapText=\"1\"/></xf><xf fontId=\"1\" fillId=\"2\" applyFont=\"1\" applyFill=\"1\"/></cellXfs></styleSheet>")
    for (i, h) in hojas.enumerated() {
        func celda(_ v: Celda, _ r: Int, _ c: Int, _ s: Int) -> String { let ref = "\(LETRA[c])\(r)"
            switch v { case .n(let x): return "<c r=\"\(ref)\" s=\"\(s)\"><v>\(x)</v></c>"; case .s(let x): return "<c r=\"\(ref)\" s=\"\(s)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(esc(x))</t></is></c>" } }
        let filas: [[Celda]] = [h.2.map { Celda.s($0) }] + h.3
        var cols = "", datos = ""
        for (n, w) in h.1.enumerated() { cols += "<col min=\"\(n+1)\" max=\"\(n+1)\" width=\"\(w)\" customWidth=\"1\"/>" }
        for (r, fila) in filas.enumerated() { datos += "<row r=\"\(r+1)\">"; for (c, v) in fila.enumerated() { datos += celda(v, r+1, c, r == 0 ? 1 : 0) }; datos += "</row>" }
        let ultima = LETRA[h.2.count-1]
        var x = "\(X)<worksheet \(N)><sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews>"
        x += "<cols>\(cols)</cols><sheetData>\(datos)</sheetData><autoFilter ref=\"A1:\(ultima)\(filas.count)\"/></worksheet>"
        z.add("xl/worksheets/sheet\(i+1).xml", x)
    }
    return z.datos
}

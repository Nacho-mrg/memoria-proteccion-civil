import SwiftUI

// Los apuntes en Word (.docx), escritos en el propio tema. En Windows, windows/apuntes.js: cambiar los dos a la vez. Lo que hace cada parte está explicado allí.
struct Trozo: Equatable { var t = "", b = false, i = false, u = false, s = false, alt = 0, c: String?, h: String?, z: Double?, url: String?
    func igual(_ o: Trozo) -> Bool { var a = self; a.t = o.t; return a == o } }
struct Parrafo { var nivel = 0; var marca: String? = nil; var sangria = 0; var alin = ""; var t: [Trozo] }
struct CeldaW { var n: Int, fondo: String?, b: [Bloque] }
enum Bloque { case p(Parrafo), img(NSImage, Double?, String, String), tab([Double], [[CeldaW]]), aviso(String) }

/// Un XML en forma de árbol. Los atributos r: (relaciones) van aparte
final class Nodo { let n: String, a: [String: String], r: [String: String]; private(set) var h: [Nodo] = [], t = ""; private(set) weak var padre: Nodo?
    init(_ n: String, _ x: [String: String]) { self.n = n; var a: [String: String] = [:], r: [String: String] = [:]; for (k, v) in x { let p = k.split(separator: ":"); if p.count == 2, p[0] == "r" { r[String(p[1])] = v } else { a[String(p.last ?? "")] = v } }; self.a = a; self.r = r }
    subscript(_ k: String) -> Nodo? { h.first { $0.n == k } }
    func dentro(_ k: String) -> [Nodo] { h.flatMap { ($0.n == k ? [$0] : []) + $0.dentro(k) } }
    var texto: String { t + h.map(\.texto).joined() }
    private final class Lector: NSObject, XMLParserDelegate { var raiz: Nodo?, pila: [Nodo] = []
        func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) { let x = Nodo(e, a); if let u = pila.last { u.h.append(x); x.padre = u } else { raiz = x }; pila.append(x); if pila.count > 400 { p.abortParsing() } }
        func parser(_ p: XMLParser, foundCharacters s: String) { pila.last?.t += s }
        func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) { pila.removeLast() } }
    static func lee(_ d: Data?) -> Nodo? { guard let d else { return nil }; let l = Lector(), p = XMLParser(data: d); p.shouldProcessNamespaces = true; p.delegate = l; return p.parse() ? l.raiz : nil } }
func luz(_ c: String) -> Double { let n = Int(c, radix: 16) ?? 0; return (Double(n >> 16 & 255)*0.299 + Double(n >> 8 & 255)*0.587 + Double(n & 255)*0.114)/255 }

private struct Letra { var b, i, u, s, v, M: Bool?, alt: Int?, c, h: String?, z: Double?
    func con(_ o: Letra) -> Letra { Letra(b: o.b ?? b, i: o.i ?? i, u: o.u ?? u, s: o.s ?? s, v: o.v ?? v, M: o.M ?? M, alt: o.alt ?? alt, c: o.c ?? c, h: o.h ?? h, z: o.z ?? z) } }
private struct Estilo { var nombre = "", de: String?, nivel: Int?, num: String?, numN: String?, alin: String?, r = Letra() }
final class LectorWord {
    static let MALO = "No se puede leer este Word. Descárgalo para abrirlo.", NOVISTA = "Aquí hay una imagen o un gráfico que solo se ve en Word. Descarga el documento para verlo."
    private static let NO: Set = ["0", "false", "off", "none"], RESALTE = ["yellow": "ffff00", "green": "00ff00", "cyan": "00ffff", "magenta": "ff00ff", "blue": "0000ff", "red": "ff0000", "darkBlue": "000080", "darkCyan": "008080", "darkGreen": "008000", "darkMagenta": "800080", "darkRed": "800000", "darkYellow": "808000", "darkGray": "808080", "lightGray": "c0c0c0", "black": "000000"]
    private let z: [String: Data]; private var est: [String: Estilo] = [:], hechos: [String: Estilo] = [:], base = 22.0, normal = "", rel: [String: [String: String]] = [:], notas: [(String, String)] = [], parte = "document"
    private struct Nivel { var f: String, t: String, desde: Int }; private var abs: [String: [Int: Nivel]] = [:], nums: [String: (a: String, o: [Int: Int])] = [:], puestos: Set<String> = [], van: [String: [Int: Int]] = [:]
    static func lee(_ d: Data) throws -> [Bloque] { let z = abrirZip(d) { $0.hay(#"^word/(document|styles|numbering|footnotes|endnotes)\.xml$|^word/_rels/(document|footnotes|endnotes)\.xml\.rels$|^word/media/"#) }; guard let c = Nodo.lee(z["word/document.xml"])?["body"] else { throw Fallo(MALO) }; return LectorWord(z).todo(c) }
    private static func si(_ n: Nodo?, _ k: String) -> Bool? { n?[k].map { !NO.contains($0.a["val"] ?? "") } }
    private static func hex(_ c: String?) -> String? { c.flatMap { $0.hay("^[0-9a-fA-F]{6}$") ? $0.lowercased() : nil } }
    private static func letra(_ r: Nodo?) -> Letra { guard let r else { return Letra() }; let v = r["vertAlign"]?.a["val"], z = Double(r["sz"]?.a["val"] ?? "") ?? 0
        return Letra(b: si(r, "b"), i: si(r, "i"), u: si(r, "u"), s: si(r, "strike") ?? si(r, "dstrike"), v: si(r, "vanish"), M: si(r, "caps"), alt: v.map { $0 == "superscript" ? 1 : $0 == "subscript" ? -1 : 0 }, c: r["color"].map { hex($0.a["val"]) ?? "" }, h: (r["highlight"]?.a["val"]).map { RESALTE[$0] ?? "" }, z: z > 0 ? z : nil) }
    private init(_ z: [String: Data]) { self.z = z
        if let r = Nodo.lee(z["word/styles.xml"]) { if let x = Double(r["docDefaults"]?["rPrDefault"]?["rPr"]?["sz"]?.a["val"] ?? ""), x > 0 { base = x }
            for s in r.h where s.n == "style" { let p = s["pPr"], id = s.a["styleId"] ?? "", num = p?["numPr"]; est[id] = Estilo(nombre: (s["name"]?.a["val"] ?? "").lowercased(), de: s["basedOn"]?.a["val"], nivel: (p?["outlineLvl"]?.a["val"]).flatMap { Int($0) }, num: num?["numId"]?.a["val"], numN: num?["ilvl"]?.a["val"], alin: p?["jc"]?.a["val"], r: Self.letra(s["rPr"])); if s.a["type"] == "paragraph" && s.a["default"] == "1" { normal = id } } }
        if let x = estilo(normal).r.z { base = x }
        for a in Nodo.lee(z["word/numbering.xml"])?.h ?? [] { if a.n == "abstractNum" { var o: [Int: Nivel] = [:]; for l in a.h where l.n == "lvl" { o[Int(l.a["ilvl"] ?? "") ?? 0] = Nivel(f: l["numFmt"]?.a["val"] ?? "decimal", t: l["lvlText"]?.a["val"] ?? "", desde: Int(l["start"]?.a["val"] ?? "") ?? 1) }; abs[a.a["abstractNumId"] ?? ""] = o }
            else if a.n == "num" { var o: [Int: Int] = [:]; for x in a.h where x.n == "lvlOverride" { if let v = (x["startOverride"]?.a["val"]).flatMap({ Int($0) }) { o[Int(x.a["ilvl"] ?? "") ?? 0] = v } }; nums[a.a["numId"] ?? ""] = (a["abstractNumId"]?.a["val"] ?? "", o) } } }
    private func estilo(_ id: String) -> Estilo { if let e = hechos[id] { return e }; var l: [Estilo] = [], k: String? = id; while let x = k.flatMap({ est[$0] }), l.count < 20 { l.insert(x, at: 0); k = x.de }
        var o = Estilo(nombre: est[id]?.nombre ?? ""); for x in l { if let v = x.nivel { o.nivel = v }; if let v = x.alin { o.alin = v }; o.num = x.num ?? o.num; o.numN = x.numN ?? o.numN; o.r = o.r.con(x.r); if let g = x.nombre.grupos("^(?:heading|título|titulo) ([1-9])$").first { o.nivel = (Int(g[1]) ?? 1) - 1 }; if ["title", "título", "titulo"].contains(x.nombre) { o.nivel = 0 } }; hechos[id] = o; return o }
    private static func cifra(_ n: Int, _ f: String?) -> String { let l = n > 0 ? String(repeating: Character(UnicodeScalar(UInt8(97 + (n-1) % 26))), count: (n-1)/26 + 1) : ""
        func romano() -> String { var n = n, o = ""; for (v, t) in [(1000, "m"), (900, "cm"), (500, "d"), (400, "cd"), (100, "c"), (90, "xc"), (50, "l"), (40, "xl"), (10, "x"), (9, "ix"), (5, "v"), (4, "iv"), (1, "i")] { while n >= v { o += t; n -= v } }; return o }
        switch f { case "lowerLetter": return l; case "upperLetter": return l.uppercased(); case "lowerRoman": return romano(); case "upperRoman": return romano().uppercased(); case "decimalZero": return n < 10 ? "0\(n)" : "\(n)"; case "none": return ""; default: return "\(n)" } }
    private func marca(_ id: String, _ n: Int) -> String? { guard let x = nums[id], let L = abs[x.a], let l = L[n] else { return nil }; var v = van[x.a] ?? [:]; if puestos.insert(id).inserted { for (k, d) in x.o { v[k] = d - 1 } }
        v[n] = (v[n] ?? l.desde - 1) + 1; v = v.filter { $0.key <= n }; van[x.a] = v; if l.f == "bullet" { return "•" }
        var o = "", c = Array(l.t)[...]; while let y = c.popFirst() { if y == "%", let d = c.first?.wholeNumberValue { c.removeFirst(); o += Self.cifra(v[d-1] ?? L[d-1]?.desde ?? 1, L[d-1]?.f) } else { o.append(y) } }; return o.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func destino(_ id: String?) -> String { guard let id else { return "" }; if rel[parte] == nil { var o: [String: String] = [:]; for x in Nodo.lee(z["word/_rels/\(parte).xml.rels"])?.h ?? [] { o[x.a["Id"] ?? ""] = x.a["Target"] ?? "" }; rel[parte] = o }; return rel[parte]?[id] ?? "" }
    private func dibujo(_ n: Nodo) -> [Bloque] { var o: [Bloque] = []
        for c in n.dentro("txbxContent") { var p = c.padre, anidado = false; while let q = p, q !== n { if q.n == "txbxContent" || q.n == "Fallback" { anidado = true }; p = q.padre }; if !anidado { o += bloques(c) } }
        let ex = Double(n.dentro("extent").first?.a["cx"] ?? ""), alt = n.dentro("docPr").first?.a["descr"] ?? ""; var otra = !(n.dentro("chart") + n.dentro("relIds")).isEmpty
        for b in n.dentro("blip") + n.dentro("imagedata") { var d = destino(b.r["embed"] ?? b.r["id"]); if d.hasPrefix("/word/") { d = String(d.dropFirst(6)) }
            if d.lowercased().hay(#"\.(png|jpe?g|gif|bmp)$"#), let i = z["word/" + d].flatMap({ NSImage(data: $0) }) { o.append(.img(i, b.n == "blip" ? ex.map { ($0/3600).rounded()/100 } : nil, alt, "")) } else { otra = true } }
        if otra { o.append(.aviso(Self.NOVISTA)) }; return o }
    private func parrafo(_ p: Nodo, _ o: inout [Bloque]) { let pp = p["pPr"], E = estilo(pp?["pStyle"]?.a["val"] ?? normal); if E.nombre.hay(#"^(toc|tdc) \d"#) { return }
        let nivel = (pp?["outlineLvl"]?.a["val"]).flatMap { Int($0) } ?? E.nivel ?? -1, h = nivel >= 0 && nivel < 9 ? min(nivel, 2) + 1 : 0, dn = pp?["numPr"], num = dn?["numId"]?.a["val"] ?? E.num, nn = Int(dn?["ilvl"]?.a["val"] ?? E.numN ?? "0") ?? 0, jc = pp?["jc"]?.a["val"] ?? E.alin, alin = jc == "center" ? "center" : jc == "right" || jc == "end" ? "right" : ""
        var T: [Trozo] = [], primero = true, sueltos: [Bloque] = [], sale: [Bloque] = []
        func echa() { defer { T = [] }; guard T.contains(where: { $0.t.contains { !$0.isWhitespace } }) else { return }; let m = primero && num != nil && num != "0" ? marca(num!, nn) : nil
            while T[0].t.hasPrefix("\n") { T[0].t.removeFirst() }; while let c = T[T.count-1].t.last, c.isWhitespace { T[T.count-1].t.removeLast() }
            sale.append(.p(Parrafo(nivel: h, marca: m?.isEmpty == true ? nil : m, sangria: m == nil ? 0 : nn, alin: alin, t: T.filter { !$0.t.isEmpty }))); primero = false }
        func pon(_ t: String, _ f: Letra, _ url: String?) { if t.isEmpty || f.v == true { return }; func lleno(_ s: String?) -> String? { s?.isEmpty == false ? s : nil }
            let x = Trozo(t: f.M == true ? t.uppercased() : t, b: h == 0 && f.b == true, i: f.i == true, u: f.u == true && url == nil, s: f.s == true, alt: f.alt ?? 0, c: h == 0 ? lleno(f.c) : nil, h: lleno(f.h), z: h == 0 ? f.z.flatMap { $0 == base ? nil : (min(2, max(0.8, $0/base))*100).rounded()/100 } : nil, url: url)
            if let a = T.last, a.igual(x) { T[T.count-1].t += x.t } else { T.append(x) } }
        func tramo(_ r: Nodo, _ url: String?) { let rp = r["rPr"]; var f = E.r; if let c = rp?["rStyle"]?.a["val"] { f = f.con(estilo(c).r) }; f = f.con(Self.letra(rp))
            func cada(_ n: Nodo) { switch n.n { case "t": pon(n.texto, f, url); case "tab": pon("\t", f, url); case "br": pon(["page", "column"].contains(n.a["type"] ?? "") ? "" : "\n", f, url); case "cr": pon("\n", f, url); case "noBreakHyphen": pon("‑", f, url)
                case "sym": pon(["F0FC": "✓", "F0FE": "☑", "F0A8": "☐", "F0E0": "→"][(n.a["char"] ?? "").uppercased()] ?? "•", f, url)
                case "AlternateContent": (n["Choice"] ?? n["Fallback"])?.h.forEach(cada)
                case "drawing", "pict", "object": let l = dibujo(n); if l.contains(where: { if case .img = $0 { return true }; return false }) { echa(); sale += l.map { if case .img(let i, let c, let t, _) = $0 { return .img(i, c, t, alin) }; return $0 } } else { sueltos += l }
                case "footnoteReference", "endnoteReference": if parte == "document" { notas.append((String(n.n.dropLast(9)), n.a["id"] ?? "")); pon("\(notas.count)", Letra(alt: 1), nil) }
                default: break } }
            r.h.forEach(cada) }
        func anda(_ n: Nodo, _ url: String?) { for x in n.h { switch x.n { case "r": tramo(x, url); case "hyperlink": let u = destino(x.r["id"]); anda(x, u.lowercased().hay("^(https?://|mailto:)") ? u : url); case "sdt": if let c = x["sdtContent"] { anda(c, url) }
            case "ins", "moveTo", "smartTag", "fldSimple", "customXml", "dir", "bdo": anda(x, url); case "oMath", "oMathPara": pon(x.dentro("t").map(\.texto).joined(), Letra(i: true), url); default: break } } }
        anda(p, nil); echa(); o += sale + sueltos }
    private func tabla(_ t: Nodo, _ o: inout [Bloque]) { var F: [[CeldaW]] = []
        func anda(_ n: Nodo, _ q: String, _ f: (Nodo) -> Void) { for x in n.h { if x.n == q { f(x) } else if ["sdt", "sdtContent", "customXml", "ins"].contains(x.n) { anda(x, q, f) } } }
        anda(t, "tr") { r in var f: [CeldaW] = []; anda(r, "tc") { c in let p = c["tcPr"], v = p?["vMerge"]; f.append(CeldaW(n: max(1, Int(p?["gridSpan"]?.a["val"] ?? "") ?? 1), fondo: Self.hex(p?["shd"]?.a["fill"]), b: v != nil && v?.a["val"] != "restart" ? [] : bloques(c))) }; if !f.isEmpty { F.append(f) } }; if F.isEmpty { return }
        let k = F.map { $0.reduce(0) { $0 + $1.n } }.max()!; var w = (t["tblGrid"]?.h ?? []).map { Double($0.a["w"] ?? "") ?? 0 }; if w.count != k || w.contains(where: { $0 <= 0 }) { w = Array(repeating: 1, count: k) }; let s = w.reduce(0, +); o.append(.tab(w.map { ($0/s*1000).rounded()/1000 }, F)) }
    private func bloques(_ n: Nodo) -> [Bloque] { var o: [Bloque] = []; for x in n.h { switch x.n { case "p": parrafo(x, &o); case "tbl": tabla(x, &o); case "sdt": if let c = x["sdtContent"] { o += bloques(c) }; case "ins", "moveTo", "customXml": o += bloques(x); default: break } }; return o }
    private func todo(_ c: Nodo) -> [Bloque] { var o = bloques(c); if notas.isEmpty { return o }; o.append(.p(Parrafo(nivel: 3, t: [Trozo(t: "Notas")]))); let D = ["footnote": Nodo.lee(z["word/footnotes.xml"]), "endnote": Nodo.lee(z["word/endnotes.xml"])]
        for (k, (g, i)) in notas.enumerated() { parte = g + "s"; var b = D[g]??.h.first { $0.a["id"] == i }.map(bloques) ?? []; if case .p(var p)? = b.first, p.marca == nil { p.marca = "\(k+1)."; p.t[0].t = String(p.t[0].t.drop { $0.isWhitespace }); b[0] = .p(p) }; o += b }; return o }
}

/// Una fila de tabla: reparte el ancho según las columnas del documento y todas las celdas miden lo que la más alta
private struct Renglon: Layout { var w: [Double]
    func alto(_ a: CGFloat, _ s: Subviews) -> CGFloat { zip(s, w).map { $0.sizeThatFits(ProposedViewSize(width: a*$1, height: nil)).height }.max() ?? 0 }
    func sizeThatFits(proposal p: ProposedViewSize, subviews s: Subviews, cache: inout ()) -> CGSize { let a = p.replacingUnspecifiedDimensions(by: CGSize(width: 600, height: 0)).width; return CGSize(width: a, height: alto(a, s)) }
    func placeSubviews(in r: CGRect, proposal: ProposedViewSize, subviews s: Subviews, cache: inout ()) { var x = r.minX; for (v, k) in zip(s, w) { v.place(at: CGPoint(x: x, y: r.minY), proposal: ProposedViewSize(width: r.width*k, height: r.height)); x += r.width*k } } }
struct VistaApuntes: View { var l: [Bloque], oscuro = false, junto = false
    var body: some View { VStack(alignment: .leading, spacing: 9) { if l.isEmpty && !junto { Text("Este documento no tiene texto.").foregroundColor(GRIS) }; ForEach(l.indices, id: \.self) { uno(l[$0]) } }.frame(maxWidth: .infinity, alignment: .leading) }
    func lado(_ a: String) -> Alignment { a == "center" ? .center : a == "right" ? .trailing : .leading }
    func uno(_ b: Bloque) -> AnyView { switch b {
        case .aviso(let t): return AnyView(Text(t).font(.system(size: 13*ESC)).foregroundColor(GRIS).fixedSize(horizontal: false, vertical: true))
        case .img(let i, let c, let alt, let a): return AnyView(Image(nsImage: i).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: c.map { $0*37.8 } ?? i.size.width).accessibilityLabel(alt.isEmpty ? "Imagen" : alt).frame(maxWidth: .infinity, alignment: lado(a)).padding(.vertical, 4))
        case .tab(let w, let F): return AnyView(VStack(spacing: 0) { ForEach(F.indices, id: \.self) { i in fila(w, F[i]) } }.overlay(Rectangle().strokeBorder(BORDE, lineWidth: 1)).padding(.vertical, 4))
        case .p(let p): let t = Text(p.t.reduce(into: AttributedString()) { $0 += trozo($1, p.nivel) }).lineSpacing(3).multilineTextAlignment(p.alin == "center" ? .center : p.alin == "right" ? .trailing : .leading).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: lado(p.alin))
            if let m = p.marca { return AnyView(HStack(alignment: .firstTextBaseline, spacing: 8) { Text(m).font(letra(p.nivel, 1)).foregroundColor(p.nivel > 0 ? AZUL : oscuro ? .white : TINTA).frame(minWidth: 16*ESC, alignment: .trailing); t }.padding(.leading, CGFloat(p.sangria)*22).padding(.bottom, -4)) }
            return AnyView(t.padding(.top, p.nivel > 0 ? 8 : 0).accessibilityAddTraits(p.nivel > 0 ? .isHeader : [])) } }
    private var BORDE: Color { Color(0xc3cde0) }
    func fila(_ w: [Double], _ f: [CeldaW]) -> some View { var k = 0; let a = f.map { c -> Double in let s = w[min(k, w.count)..<min(k + c.n, w.count)].reduce(0, +); k += c.n; return s }
        return Renglon(w: a) { ForEach(f.indices, id: \.self) { j in let c = f[j], o = c.fondo.map { luz($0) < 0.45 } ?? false; VistaApuntes(l: c.b, oscuro: o, junto: true).padding(.horizontal, 9).padding(.vertical, 6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(c.fondo.map { Color(Int($0, radix: 16) ?? 0) } ?? .clear).overlay(Rectangle().strokeBorder(BORDE, lineWidth: 0.5)) } } }
    func letra(_ n: Int, _ z: Double) -> Font { n > 0 ? .system(size: [0, 19, 16, 14][n]*ESC, weight: .semibold) : .system(size: 14*ESC*z) }
    func trozo(_ x: Trozo, _ n: Int) -> AttributedString { var a = AttributedString(x.t); let z = (x.z ?? 1)*(x.alt != 0 ? 0.75 : 1); var f = letra(n, z); if x.b { f = f.weight(.semibold) }; if x.i { f = f.italic() }; a.font = f; a.foregroundColor = n > 0 ? AZUL : oscuro ? .white : TINTA
        if x.alt != 0 { a.baselineOffset = x.alt > 0 ? 5*ESC : -3*ESC }; if x.s { a.strikethroughStyle = .single }; if x.u { a.underlineStyle = .single }
        if let h = x.h { a.backgroundColor = Color(Int(h, radix: 16) ?? 0); a.foregroundColor = luz(h) < 0.45 ? .white : TINTA }
        if let c = x.c, x.url == nil, x.h != nil ? Swift.abs(luz(c) - luz(x.h!)) > 0.35 : oscuro ? luz(c) > 0.6 : luz(c) < 0.7 { a.foregroundColor = Color(Int(c, radix: 16) ?? 0) }
        if let u = x.url.flatMap(URL.init(string:)) { a.link = u; a.foregroundColor = AZUL; a.underlineStyle = .single }; return a }
}

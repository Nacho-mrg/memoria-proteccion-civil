import SwiftUI
import UniformTypeIdentifiers

let GUARDADO = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Memoria PC Guadarrama")
func cargarManual(_ anio: Int) throws -> Manual { try Caja.lee("datos_\(anio)").map { try JSONDecoder().decode(Manual.self, from: $0) } ?? Manual() }
func guardarManual(_ m: Manual, _ anio: Int) throws { try Caja.escribe("datos_\(anio)", JSONEncoder().encode(m)) }
/// La portada que haya en la carpeta del año
func portadaDe(_ c: URL) -> Data? { (try? FileManager.default.contentsOfDirectory(atPath: c.path))?.first { PORTADAS.contains($0.lowercased()) }.flatMap { try? Data(contentsOf: c.appendingPathComponent($0)) } }
/// Nunca pisa un archivo: añade (2), (3)… Los que van juntos llevan el mismo número
func libres(_ dir: URL, _ l: [(String, String)]) -> [URL] {
    var n = 1; while true { let u = l.map { dir.appendingPathComponent("\($0.0)\(n > 1 ? " (\(n))" : "").\($0.1)") }; if !u.contains(where: { FileManager.default.fileExists(atPath: $0.path) }) { return u }; n += 1 } }
struct Hecho { var word: URL, pdf: URL, excel: URL }

final class Modelo: ObservableObject {
    @Published var carpeta: URL?
    @Published var A: Analisis?
    @Published var delante = false       // se está viendo la memoria; si no, espera en el menú
    @Published var man = Manual()
    @Published var avance = 0.0
    @Published var ocupado = false
    @Published var error = ""
    @Published var word: URL?
    @Published var pdf: URL?
    @Published var excel: URL?
    @Published var informe: Hecho?       // el último informe de un periodo
    @Published var revisados: Set<String> = []
    @Published var guardadas: [Ficha] = []
    @Published var alteradas = 0
    @Published var nube: [Comun] = []       // lo que comparte el administrador
    @Published var bajando = false
    private var deNube: Ficha?       // lo que se ve es una carpeta bajada: no hay original en este equipo
    /// Las que no salen ya en la lista de la nube
    var locales: [Ficha] { guardadas.filter { f in !nube.contains { $0.id == f.nube && ($0.v == f.v || f.propia != true) } } }
    @Published var hist: Historico?
    @Published var histAlterado = false
    private var portada: () -> Data? = { nil }
    var leida: Analisis?       // lo leído de los partes, sin el histórico
    var destino: URL?       // dónde se guardan el Word y el Excel; nil: se pregunta
    var cambiado: Bool { word != nil && usado != man }
    private var usado = Manual()
    private var de: String?      // de qué cuenta es lo que se ve
    @MainActor func entra() { if de != Cerrojo.uno.uid { A = nil; leida = nil; man = Manual(); usado = Manual(); carpeta = nil; destino = nil; portada = { nil }; word = nil; pdf = nil; excel = nil; informe = nil; revisados = []; error = ""; nube = [] }; de = Cerrojo.uno.uid; Centro.uno.alCambiar = { [weak self] in await self?.miraNube() }; recargar() }
    /// Lo compartido: la lista, y el histórico, que se añade solo cada vez que cambia
    @MainActor func miraNube() async { let u = Cerrojo.uno.uid, F = Centro.uno; func sigue() -> Bool { Cerrojo.uno.paso == .abierta && Cerrojo.uno.uid == u }; guard F.acc?.partes == true else { nube = []; A = nil; return recargar() }
        let l = (try? await F.nube.comunes()) ?? []; guard sigue() else { return }; nube = l.filter { !$0.danada }; recargar(); guard nube.contains(where: { $0.esHist && $0.aqui == nil }), !histAlterado, !ocupado, let x = try? await F.nube.historicoComun(), sigue(), !ocupado else { return }
        do { hist = try Historico.meterNube(x); recombinar() } catch { self.error = "No se ha podido usar el histórico de la nube. \(error.localizedDescription)" } }
    @MainActor func abrir(_ x: Comun) { guard !ocupado else { return }; let u = Cerrojo.uno.uid; error = ""; avance = 0; ocupado = true; bajando = true; ocupa(true)
        Task { let r: Result<Ficha, Error>; do { r = .success(try await Centro.uno.nube.traeComun(x.id) { n, t in DispatchQueue.main.async { if self.bajando { self.avance = Double(n)/Double(max(1, t)) } } }) } catch { r = .failure(error) }; ocupado = false; bajando = false; ocupa(false); guard Cerrojo.uno.paso == .abierta, Cerrojo.uno.uid == u else { return }
            recargar(); switch r { case .success(let f): if let i = nube.firstIndex(where: { $0.id == x.id }) { nube[i].aqui = f.id; nube[i].v = f.v ?? "" }; abrir(f); case .failure(let e): error = e.localizedDescription } } }
    func recargar() { guardadas = Almacen.lista(); alteradas = Almacen.alteradas().count; do { hist = try Historico.cargar(); histAlterado = false } catch { hist = nil; histAlterado = true } }
    @MainActor private func ocupa(_ si: Bool) { Cerrojo.uno.ocupada = si }
    @MainActor func abrir(_ u: URL) {
        var dir: ObjCBool = false
        guard !ocupado, Cerrojo.uno.paso == .abierta, Centro.uno.acc?.partes == true, Centro.uno.donde == .inicio else { return }
        if u.pathExtension.lowercased() == "xlsx" { meterHistorico(u); return }
        guard FileManager.default.fileExists(atPath: u.path, isDirectory: &dir), dir.boolValue else { informe = nil; error = "Eso no es una carpeta ni un Excel. Arrastra la carpeta del año con los partes dentro o el histórico en Excel."; return }
        leer(u, { p in (analizar(u, progreso: p), false) }, portada: { portadaDe(u) }, destino: u.deletingLastPathComponent()) { a in
            do { try Almacen.guarda(u, a) } catch { DispatchQueue.main.async { self.error = "Los partes se han leído, pero no se ha podido guardar la copia de la carpeta: \(error.localizedDescription)" } }
            DispatchQueue.main.async { self.recargar(); Centro.uno.copia() } }
    }
    /// Abre una carpeta guardada. Si la leyó esta misma versión, no hace falta volver a leer los partes.
    @MainActor func abrir(_ f: Ficha) {
        guard !ocupado else { return }
        let suya = f.origen.hasPrefix("nube:"), d = URL(fileURLWithPath: f.origen).deletingLastPathComponent(), hay = !suya && FileManager.default.fileExists(atPath: d.path)
        leer(URL(fileURLWithPath: f.origen), { p in try Almacen.comprueba(f); if let l = Almacen.lectura(f) { return (l, true) }; return (analizar(Almacen.fuentes(f), progreso: p), false) }, portada: { Almacen.portada(f) }, destino: hay ? d : nil) { Almacen.guardaLectura(f, $0) }; if suya { deNube = f }
    }
    @MainActor func meterHistorico(_ u: URL) {
        do { hist = try Historico.meter(u); histAlterado = false; error = ""; recombinar(); Centro.uno.copia() } catch { self.error = "No se ha añadido el histórico. " + error.localizedDescription } }
    func quitarHistorico() { Historico.quitar(); hist = nil; histAlterado = false; error = ""; recombinar() }
    func quitarAlteradas() { Almacen.quitaAlteradas(); recargar() }
    private func recombinar() { if A != nil, let l = leida { A = combinar(l, hist, excluir: man.sinGente == true) } }
    /// Contar o no los servicios del histórico en los que no consta ningún asistente
    func contarVacios(_ si: Bool) { man.sinGente = si ? nil : true; recombinar() }
    func revisa(_ l: [Aviso], _ si: Bool) { guard let a = A?.anio else { return }; for x in l { if si { revisados.insert(clave(x)) } else { revisados.remove(clave(x)) } }
        do { try Caja.escribe("revisados_\(a)", JSONEncoder().encode(revisados.sorted())) } catch { self.error = "No se ha podido apuntar lo revisado: \(error.localizedDescription)" } }
    func abrirParte(_ rel: String) { if let f = deNube { do { error = ""; NSWorkspace.shared.open(try Nube.parteLocal(f, rel)) } catch { self.error = error.localizedDescription }; return }; guard let c = carpeta else { return }; let u = c.appendingPathComponent(rel)
        if FileManager.default.fileExists(atPath: u.path) { error = ""; NSWorkspace.shared.open(u) } else { error = "Ese parte ya no está en la carpeta original (\(c.path))." } }
    /// Memoria de un año solo con el histórico, sin carpeta de partes
    func abrir(anio: Int) { guard !ocupado else { return }; var a = Analisis(); a.anio = anio; carpeta = nil; portada = { nil }; destino = nil; error = ""; word = nil; pdf = nil; excel = nil; poner(a) }
    private func poner(_ a: Analisis) { leida = a; do { man = try cargarManual(a.anio) } catch { man = Manual(); self.error = "Las cifras corregidas a mano de \(a.anio) se han modificado desde fuera de la aplicación y no se usan. Vuelve a escribirlas." }; usado = man; informe = nil
        revisados = Set((try? Caja.lee("revisados_\(a.anio)")).flatMap { $0 }.flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []); A = combinar(a, hist, excluir: man.sinGente == true); delante = true }
    func quitar(_ f: Ficha) { Almacen.quita(f); error = ""; recargar() }
    /// lee devuelve lo leído y si ya estaba guardado
    @MainActor private func leer(_ u: URL, _ lee: @escaping (@escaping (Double) -> Void) throws -> (Analisis, Bool), portada p: @escaping () -> Data?, destino d: URL?, despues: @escaping (Analisis) -> Void) {
        carpeta = u; deNube = nil; portada = p; destino = d; error = ""; word = nil; pdf = nil; excel = nil; A = nil
        ocupado = true; avance = 0; ocupa(true)
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Result { try lee { p in DispatchQueue.main.async { self.avance = p } } }
            DispatchQueue.main.async {
                self.ocupado = false
                guard case .success((let a, let ya)) = r else { self.ocupa(false); if case .failure(let e) = r { self.error = e.localizedDescription }; return }
                if a.servicios.isEmpty && a.intervenciones.isEmpty { self.ocupa(false); self.error = a.nPDF == 0 ? "No hay ningún PDF en esa carpeta (o macOS no ha dado permiso para leerla)." : "Hay \(a.nPDF) PDF, pero ninguno es un parte reconocible."; return }
                self.poner(a)
                if ya { self.ocupa(false); return }
                DispatchQueue.global(qos: .utility).async { despues(a); DispatchQueue.main.async { self.ocupa(false) } } } }
    }
    /// Pregunta dónde y no pisa nada. Devuelve la carpeta elegida
    private func elige(_ t: String) -> URL? { let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.message = t; p.prompt = "Guardar aquí"; return p.runModal() == .OK ? p.url : nil }
    @MainActor func guardarVoluntarios() { guard let A = A else { return }; let d = excelVoluntarios(A, Cerrojo.uno.opciones.minimo)
        guard let c = elige("Elige dónde guardar el Excel de voluntarios. Lleva datos personales.") else { return }
        do { let u = libres(c, [("Voluntarios \(A.anio)", "xlsx")])[0]; try d.write(to: u); error = ""; NSWorkspace.shared.activateFileViewerSelecting([u]) } catch { self.error = "No se ha podido guardar: \(error.localizedDescription)" } }
    func generar(_ per: Periodo = .anual) {
        guard let A else { return }
        let w = generarWord(A, man, A.anio, portada: portada(), per), x = generarExcel(A, man, per, revisados: revisados), n = per.esAnual ? "\(A.anio)" : "\(per.nombre) \(A.anio)"
        func escribir(_ d: URL) throws {
            let u = libres(d, [("\(per.esAnual ? "Memoria" : "Informe") \(n)", "docx"), ("\(per.esAnual ? "Memoria" : "Informe") \(n)", "pdf"), ("Control de datos \(n)", "xlsx")])
            try w.word.write(to: u[0]); try w.pdf.write(to: u[1]); try x.write(to: u[2]); if per.esAnual { word = u[0]; pdf = u[1]; excel = u[2] } else { informe = Hecho(word: u[0], pdf: u[1], excel: u[2]) } }
        do { guard let d = destino else { throw Fallo("") }; try escribir(d) } catch {
            let d = elige(carpeta == nil ? "Elige dónde guardar la memoria." : destino == nil ? "La carpeta original ya no está donde estaba. Elige dónde guardar la memoria." : "No se puede guardar junto a la carpeta. Elige dónde guardar la memoria.")
            guard let d else { self.error = "La memoria no se ha guardado."; return }
            do { try escribir(d) } catch { self.error = "No se ha podido guardar: \(error.localizedDescription)"; return } }
        do { try guardarManual(man, A.anio); error = "" } catch { self.error = "La memoria se ha guardado, pero no las cifras corregidas a mano: \(error.localizedDescription)" }; if per.esAnual { usado = man }
    }
}

/// Guardias de las que hay asistencial o revisión de vehículo, pero no parte de actividad
func sinActa(_ A: Analisis, _ m: Int? = nil) -> [Servicio] { A.servicios.filter { $0.sinParte && $0.clase != "E" && (m == nil || $0.mes == m) } }
func textoSinActa(_ n: Int) -> String { n == 0 ? "Todas las guardias detectadas tienen su parte de actividad" : n == 1 ? "1 guardia sin parte de actividad de voluntarios" : "\(n) guardias sin parte de actividad de voluntarios" }
func lineaSinActa(_ s: Servicio) -> String { "\(String(format: "%02d/%02d", s.dia ?? 0, s.mes)) · \(NOMBRE[s.clase] ?? "") · consta en \(s.origen.joined(separator: ", "))" }
// let NOTA_SIN_ACTA = "Se detectan porque ese día hay un parte asistencial o una revisión de vehículo. Si de una guardia no hay ningún papel en la carpeta, no puede aparecer aquí."
struct Casilla: View {
    let calc: Int; @Binding var v: Int?; @State private var t = ""
    var body: some View {
        TextField("\(calc)", text: $t).textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 56*ESC).foregroundColor(Color(0xa34a00))
            .onAppear { t = v.map(String.init) ?? "" }
            .onChange(of: t) { n in let c = n.filter(\.isNumber); if c != n { t = c }; v = Int(c) }
    }
}
extension Color { init(_ h: Int) { self.init(red: Double(h >> 16 & 255)/255, green: Double(h >> 8 & 255)/255, blue: Double(h & 255)/255) } }
/// En ventanas grandes todo crece en proporción, en vez de quedarse pequeño en medio de la pantalla (en Windows, windows/main.js)
var ESC: CGFloat = 1
func escala(_ t: CGSize) -> CGFloat { (20 * min(1.8, max(1, min(t.width / 1400, t.height / 1000)))).rounded(.down) / 20 }
let AZUL = Color(0x1a3f94), AZUL2 = AZUL, NARANJA = Color(0xf7901e), FALTA = NARANJA, EVENTO = Color(0x5f8fe0), TINTA = Color(0x1c2433), GRIS = Color(0x5b6475), HIELO = Color(0xf2f4f8), LINEA = Color(0xdfe3ea), ROJO = Color(0xb3261e)
struct Logo: View { var alto: CGFloat; var body: some View { if let i = NSImage(contentsOf: RECURSOS.appendingPathComponent("logo-app.png")) { Image(nsImage: i).resizable().interpolation(.high).scaledToFit().frame(height: alto*ESC).accessibilityLabel("Protección Civil Guadarrama") } } }
var PANEL: some View { RoundedRectangle(cornerRadius: 10).strokeBorder(LINEA) }
struct Boton: ButtonStyle { var lleno = false; var rojo = false; @State private var sobre = false; @Environment(\.isEnabled) var activo
    func makeBody(configuration c: Configuration) -> some View { c.label.padding(.horizontal, 14*ESC).padding(.vertical, 7*ESC).foregroundColor(lleno ? .white : rojo ? ROJO : AZUL)
        .background(RoundedRectangle(cornerRadius: 7).fill(lleno ? (sobre && activo ? Color(0x12306f) : AZUL) : sobre && activo ? HIELO : .white)).overlay(RoundedRectangle(cornerRadius: 7).stroke(lleno ? AZUL : rojo ? ROJO : Color(0x9fb0cf))).opacity(!activo ? 0.5 : c.isPressed ? 0.75 : 1).contentShape(Rectangle()).onHover { sobre = $0 } } }
func plural(_ n: Int, _ u: String, _ v: String) -> String { "\(n) \(n == 1 ? u : v)" }
func describe(_ s: Servicio) -> String { "\(s.titulo.isEmpty ? NOMBRE[s.clase]! : s.titulo): " + (s.sinParte && s.hHist == nil ? "falta el parte de actividad" : "\(plural(s.gente, "voluntario", "voluntarios")), \(fmt(s.horas)) horas\(s.sinParte ? ", falta el parte de actividad" : "")") }

struct Cuadrante: View { let A: Analisis; @State private var sel = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 2) { Color.clear.frame(width: 84*ESC, height: 16*ESC); ForEach(1...31, id: \.self) { Text("\($0)").font(.system(size: 11*ESC)).foregroundColor(GRIS).frame(maxWidth: .infinity) } }
            ForEach(1...12, id: \.self) { m in fila(m) }
            Text(sel.isEmpty ? "Pulsa un día para ver sus servicios." : sel).frame(maxWidth: .infinity, minHeight: 42*ESC, alignment: .topLeading).padding(.top, 8).textSelection(.enabled)
        } }
    func fila(_ m: Int) -> some View {
        let S = A.servicios.filter { $0.mes == m }, nd = Calendar(identifier: .gregorian).range(of: .day, in: .month, for: DateComponents(calendar: Calendar(identifier: .gregorian), year: A.anio, month: m, day: 1).date!)!.count
        return HStack(spacing: 2) { Text(MES[m]).font(.system(size: 13*ESC)).foregroundColor(S.isEmpty ? GRIS : TINTA).frame(width: 84*ESC, alignment: .leading)
            ForEach(1...31, id: \.self) { d in celda(m, d, S.filter { $0.dia == d }).opacity(d > nd ? 0 : 1) } } }
    @ViewBuilder func celda(_ m: Int, _ d: Int, _ s: [Servicio]) -> some View {
        let f = RoundedRectangle(cornerRadius: 3)
        if s.isEmpty { f.fill(HIELO).frame(maxWidth: .infinity).frame(height: 21*ESC) } else {
            let falta = s.contains { $0.sinParte }, t = "\(d) de \(MES[m].lowercased())\n" + s.map(describe).joined(separator: "\n")
            Button { sel = sel == t ? "" : t } label: {
                f.fill(falta ? .white : s.contains { $0.clase == "E" } ? EVENTO : AZUL2).overlay(f.strokeBorder(falta ? FALTA : .clear, lineWidth: 3))
                    .overlay(Text(s.count > 1 ? "\(s.count)" : "").font(.system(size: 11*ESC, weight: .semibold)).foregroundColor(falta ? TINTA : s.contains { $0.clase == "E" } ? Color(0x0b1c42) : .white))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(sel == t ? TINTA : .clear, lineWidth: 2.5).padding(-2)).frame(maxWidth: .infinity).frame(height: 21*ESC).contentShape(Rectangle())
            }.buttonStyle(.plain).help(t).accessibilityLabel(t) } }
}
struct Vista: View {
    @StateObject var M = Modelo(); @ObservedObject var C = Cerrojo.uno; @ObservedObject var F = Centro.uno; var suelta = false; @State private var encima = false; @State private var mesTexto = 1; @State var pestana = 0; @State private var quitar: Ficha?; @State private var quitarH = false; @State private var medida = 0; @State private var periodo = false
    func campo(_ m: Int, _ k: WritableKeyPath<MesManual, Int?>) -> Binding<Int?> {
        Binding(get: { M.man.meses["\(m)"]?[keyPath: k] }, set: { var x = M.man.meses["\(m)"] ?? MesManual(); x[keyPath: k] = $0; M.man.meses["\(m)"] = x == MesManual() ? nil : x }) }
    func ant(_ k: WritableKeyPath<Anterior, Int?>) -> Binding<Int?> {
        Binding(get: { M.man.anterior?[keyPath: k] }, set: { var x = M.man.anterior ?? Anterior(); x[keyPath: k] = $0; M.man.anterior = x == Anterior() ? nil : x }) }
    var texto: Binding<String> { Binding(get: { M.man.meses["\(mesTexto)"]?.texto ?? "" }, set: { var x = M.man.meses["\(mesTexto)"] ?? MesManual(); x.texto = $0.isEmpty ? nil : $0; M.man.meses["\(mesTexto)"] = x == MesManual() ? nil : x }) }
    @State private var ancho = false      // caben dos columnas
    var body: some View {
        GeometryReader { g in let e = escala(g.size), _ = (ESC = e), mem = M.A != nil && M.delante && F.donde == .inicio && F.acc?.partes == true, dentro = C.paso == .abierta || suelta; HStack(spacing: 0) { if dentro && !mem { Lateral(M: M).id(e) }; VStack(spacing: 0) { Group {
            if C.paso != .abierta && !suelta { Bloqueo() } else if F.donde == .formacion { VistaFormacion() } else if F.donde == .inventario { VistaInventario() } else if F.donde == .pedidos { VistaPedidos() } else if F.donde == .admin { VistaAdmin() } else if mem, let A = M.A { resultado(A) } else { inicio } }.id(e)
            Pie(esc: e, completo: mem)
        } }.font(.system(size: 13*e)).onAppear { ancho = g.size.width / e >= 1280 }.onChange(of: g.size) { ancho = $0.width / escala($0) >= 1280 } }.frame(minWidth: 940, minHeight: 640).background(Color.white).foregroundColor(TINTA).preferredColorScheme(.light)
        .onDrop(of: [.fileURL], isTargeted: $encima) { p in
            _ = p.first?.loadObject(ofClass: URL.self) { u, _ in if let u { DispatchQueue.main.async { if F.donde == .inventario { if EXCEL.contains(u.pathExtension.lowercased()) { F.mete(u) } } else { M.abrir(u) } } } }; return true }
        .onOpenURL { M.abrir($0) }
        .task { if !suelta, C.paso == .preparando { await C.arrancar() } }
        .onChange(of: C.paso) { p in if p == .abierta { M.entra(); Task { await F.comprueba() } } else { periodo = false; quitar = nil; quitarH = false; F.cierraDialogos() } }
        .alert("Firebase se está llenando", isPresented: $F.avisaLleno) { Button("Elegir qué borrar") { F.abreLimpieza() }; Button("Más tarde", role: .cancel) {} } message: { Text("Ya hay \((F.lleno ?? 0)/1_000_000) MB guardados y el plan gratuito llega a 1 GB. Puedes elegir qué borrar y qué dejar.") }
        .sheet(isPresented: $periodo) { Informe(M: M, cerrar: { periodo = false }, per: ultimo) }
    }
    /// El último mes con datos
    var ultimo: Periodo { Periodo.mes[((1...12).last { m in M.A.map { !final($0, m, M.man).vacio } ?? false } ?? 1) - 1] }
    /// Inicio: a la izquierda, lo que hay que atender; a la derecha, la memoria
    var inicio: some View { let a = F.acc, partes = a?.partes == true, pend = a?.formacion == true || a?.inventario == true
        return GeometryReader { g in let w = min(g.size.width - 60, 1240*ESC), dos = partes && pend, uno = min(w, 760*ESC); ScrollView { VStack(alignment: .leading, spacing: 0) {
            Text("Inicio").font(.system(size: 21*ESC, weight: .semibold)).accessibilityAddTraits(.isHeader); Text(hoy).foregroundColor(GRIS).padding(.top, 2)
            if let a { if a.error != nil || !partes && !pend { VStack(alignment: .leading, spacing: 10) { Text(a.error ?? (a.gestor == true ? "Puedes dar permisos a otras personas en «Personas»." : a.altas == true ? "Puedes crear usuarios en «Personas»." : a.pedidos == true ? "Tienes la lista de lo que se quiere comprar en «Pedidos»." : "Tu cuenta todavía no tiene acceso a nada. Pídeselo a quien administra la aplicación.")).foregroundColor(GRIS).fixedSize(horizontal: false, vertical: true); Button("Volver a comprobar") { Task { await F.comprueba() } }.buttonStyle(Boton()) }.padding(.top, 18) } } else { Text("Abriendo…").foregroundColor(GRIS).padding(.top, 18) }
            HStack(alignment: .top, spacing: 36) { if pend { pendiente.frame(width: dos ? (w - 36)/2.25 : uno) }; if partes { memoria.frame(width: dos ? (w - 36)*1.25/2.25 : uno) } }.padding(.top, 22)
        }.padding(.horizontal, 30).padding(.top, 26).padding(.bottom, 30).frame(maxWidth: .infinity, alignment: .leading) } } }
    var hoy: String { let t = Date().formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Locale(identifier: "es_ES"))); return t.prefix(1).uppercased() + t.dropFirst() }
    var pendiente: some View { VStack(alignment: .leading, spacing: 0) { titulo("Pendiente").padding(.bottom, 6)
        ForEach(F.pendiente) { x in Button { F.va(x) } label: { VStack(spacing: 0) { HStack(spacing: 14) { VStack(alignment: .leading, spacing: 1) { Text(x.t).fontWeight(.semibold); Text(x.p).font(.system(size: 12.5*ESC)).foregroundColor(GRIS) }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0); Estado(t: x.e, c: x.c) }.padding(.vertical, 11*ESC).padding(.trailing, 8); LINEA.frame(height: 1) }.contentShape(Rectangle()) }.buttonStyle(.plain).disabled(F.espera) }
        if let t = F.sinMirar ?? (F.pendiente.isEmpty ? "No tienes nada pendiente." : nil) { Text(t).foregroundColor(GRIS).fixedSize(horizontal: false, vertical: true).padding(.vertical, 10) } }.frame(maxWidth: .infinity, alignment: .leading) }
    /// La carpeta del año, lo de la nube, lo guardado y el histórico
    var memoria: some View { VStack(alignment: .leading, spacing: 0) { titulo("Memoria anual").padding(.bottom, 12)
        VStack(alignment: .leading, spacing: 6) { Text(M.bajando ? "Descargando los partes…" : M.ocupado ? "Leyendo los partes…" : "Arrastra aquí la carpeta del año").font(.system(size: 16*ESC, weight: .semibold))
            if M.ocupado { HStack(spacing: 12) { GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(LINEA); Capsule().fill(NARANJA).frame(width: g.size.width*M.avance).animation(.linear(duration: 0.25), value: M.avance) } }.frame(height: 6*ESC); Text("\(Int(M.avance*100)) %").monospacedDigit().frame(width: 44*ESC, alignment: .leading) }.padding(.vertical, 6) } else {
                nota("Vale con los partes ordenados por meses o todos sueltos. Después podrás guardar la memoria en Word y con su Excel de control.")
                HStack(spacing: 8) { Button("Elegir carpeta…", action: elegir).buttonStyle(Boton(lleno: true)); if M.hist == nil { Button("Añadir histórico en Excel…", action: elegirHistorico).buttonStyle(Boton()) } }.fixedSize().padding(.top, 6) }
        }.padding(.horizontal, 20).padding(.vertical, 18).frame(maxWidth: .infinity, alignment: .leading).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(encima ? NARANJA : Color(0xb4bfd2), style: StrokeStyle(lineWidth: 1.5, dash: encima ? [] : [5, 4])))
        if !M.error.isEmpty { Text(M.error).foregroundColor(ROJO).fixedSize(horizontal: false, vertical: true).padding(.top, 10) }
        if !M.ocupado {
            if M.alteradas > 0 { alterado(M.alteradas == 1 ? "Una carpeta guardada se ha modificado desde fuera de la aplicación y no se usa." : "\(M.alteradas) carpetas guardadas se han modificado desde fuera de la aplicación y no se usan.", M.quitarAlteradas) }
            if M.histAlterado { alterado("El histórico se ha modificado desde fuera de la aplicación y no se usa. Quítalo y vuelve a añadir el Excel.", M.quitarHistorico) }
            if !partesNube.isEmpty { enNube.padding(.top, 22) }; if !M.locales.isEmpty { lista.padding(.top, 22) }; if let h = M.hist { historico(h).padding(.top, 22) } } }.frame(maxWidth: .infinity, alignment: .leading) }
    func nota(_ t: String) -> some View { Text(t).foregroundColor(GRIS).fixedSize(horizontal: false, vertical: true) }
    func parte(_ t: String) -> some View { Text(t).font(.system(size: 15*ESC, weight: .semibold)) }
    func alterado(_ t: String, _ f: @escaping () -> Void) -> some View { HStack(spacing: 12) { NARANJA.frame(width: 4); Text(t).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0); Button("Quitar", action: f).buttonStyle(Boton()) }.fixedSize(horizontal: false, vertical: true).padding(.top, 12) }
    var partesNube: [Comun] { M.nube.filter { !$0.esHist } }
    func ficha(_ t: String, _ p: String, _ ayuda: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { HStack { VStack(alignment: .leading, spacing: 1) { Text(t).fontWeight(.semibold); Text(p).font(.system(size: 12.5*ESC)).foregroundColor(GRIS) }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0) }.contentShape(Rectangle()) }.buttonStyle(.plain).help(ayuda) }
    var enNube: some View { VStack(alignment: .leading, spacing: 4) { parte("En la nube"); nota("Los partes que comparte el administrador. Se descargan al abrirlos y quedan cifrados en este equipo.")
        ForEach(partesNube) { x in HStack(spacing: 8) { ficha(x.nombre, "Partes de \(String(x.anio ?? 0)), \(plural(x.n, "archivo", "archivos")). Último cambio, \(x.dia). \(x.aqui != nil ? "Ya está en este equipo." : M.guardadas.contains { $0.nube == x.id } ? "Hay cambios por descargar." : "Sin descargar.")", "") { M.abrir(x) }; Button("Abrir") { M.abrir(x) }.buttonStyle(Boton()) }.padding(.vertical, 8*ESC); LINEA.frame(height: 1) } } }
    var lista: some View { VStack(alignment: .leading, spacing: 4) { parte("Carpetas guardadas"); nota("Se abren desde la copia que hay en la aplicación. Si has añadido partes, vuelve a meter la carpeta para actualizarla.")
        ForEach(M.locales) { f in HStack(spacing: 8) { ficha(f.nombre, "Memoria de \(String(f.anio)), \(plural(f.nPDF, "PDF", "PDF")). Guardada el \(f.fecha.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(Locale(identifier: "es"))))", f.origen) { M.abrir(f) }; Button("Abrir") { M.abrir(f) }.buttonStyle(Boton()); Button("Quitar") { quitar = f }.buttonStyle(Boton()) }.padding(.vertical, 8*ESC); LINEA.frame(height: 1) } }
        .alert("¿Quitar «\(quitar?.nombre ?? "")» de la aplicación?", isPresented: Binding(get: { quitar != nil }, set: { if !$0 { quitar = nil } }), presenting: quitar) { f in Button("Quitar", role: .destructive) { M.quitar(f) }; Button("Cancelar", role: .cancel) {} } message: { _ in Text("Se borra la copia guardada aquí. La carpeta original no se toca.") } }
    func historico(_ h: Historico) -> some View { VStack(alignment: .leading, spacing: 4) { parte("Histórico de la aplicación"); nota("Completa la memoria de cada carpeta sin contar dos veces lo que ya está en los partes.")
        VStack(alignment: .leading, spacing: 1) { Text("\(miles(h.filas.count)) servicios, de \(String(h.anios.last!)) a \(String(h.anios.first!))").fontWeight(.semibold); Text("Añadido el \(h.fecha.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(Locale(identifier: "es"))))").font(.system(size: 12.5*ESC)).foregroundColor(GRIS) }.help(h.archivo).padding(.top, 8*ESC)
        HStack(spacing: 8) { Menu("Memoria sin partes") { ForEach(h.anios, id: \.self) { a in Button("Año \(String(a))") { M.abrir(anio: a) } } }.fixedSize().help("Hace la memoria de un año solo con el histórico"); Button("Actualizar…", action: elegirHistorico).buttonStyle(Boton()); Button("Quitar") { quitarH = true }.buttonStyle(Boton()) }.padding(.vertical, 6*ESC); LINEA.frame(height: 1) }
        .alert("¿Quitar el histórico de la aplicación?", isPresented: $quitarH) { Button("Quitar", role: .destructive) { M.quitarHistorico() }; Button("Cancelar", role: .cancel) {} } message: { Text("Se borra la copia guardada aquí. Tu Excel no se toca.") } }
    func elegirHistorico() { let p = NSOpenPanel(); p.canChooseFiles = true; p.allowedContentTypes = [UTType(filenameExtension: "xlsx") ?? .data]; p.prompt = "Usar este histórico"; if p.runModal() == .OK, let u = p.url { M.meterHistorico(u) } }
    func elegir() { let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.prompt = "Usar esta carpeta"; if p.runModal() == .OK, let u = p.url { M.abrir(u) } }
    func cifra(_ n: Int, _ t: String, _ p: String, _ alerta: Bool = false, primera: Bool = false) -> some View {
        HStack(spacing: 0) {
            if !primera { (alerta ? NARANJA : LINEA).frame(width: alerta ? 4 : 1).padding(.trailing, 16) }
            VStack(alignment: .leading, spacing: 1) { Text(miles(n)).font(.system(size: 30*ESC, weight: .semibold)).foregroundColor(alerta ? Color(0xa85400) : AZUL); Text(t); Text(p.isEmpty ? " " : p).font(.system(size: 12*ESC)).underline(alerta).foregroundColor(alerta ? AZUL : GRIS) }.lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 8)
        }.frame(maxWidth: .infinity).contentShape(Rectangle()) }
    func pesta(_ i: Int, _ t: String) -> some View { Button { pestana = i } label: { Text(t).fontWeight(pestana == i ? .semibold : .regular).foregroundColor(pestana == i ? AZUL : GRIS).padding(.vertical, 9).overlay(alignment: .bottom) { Rectangle().fill(pestana == i ? NARANJA : .clear).frame(height: 3) }.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(pestana == i ? .isSelected : []) }
    func resultado(_ A: Analisis) -> some View {
        let F = (1...12).map { final(A, $0, M.man) }, T = { (f: (MesDatos) -> Int) in F.map(f).reduce(0, +) }, falta = sinActa(A), san = T { $0.san }, gen = T { $0.gen }, pend = A.avisos.filter { !M.revisados.contains(clave($0)) }.count
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Logo(alto: 78).padding(.trailing, 6)
                VStack(alignment: .leading, spacing: 2) { Text(M.word == nil ? "Memoria \(String(A.anio))" : "Memoria \(String(A.anio)) guardada").font(.system(size: 25*ESC, weight: .bold)).foregroundColor(AZUL); Text(M.word?.path ?? "Sin guardar todavía. " + (M.destino.map { "El Word, el PDF y el Excel irán a \($0.path)" } ?? "Al guardar podrás elegir dónde.")).font(.system(size: 12*ESC)).foregroundColor(GRIS).textSelection(.enabled).lineLimit(2); if let c = A.cruce { Text(fuente(c)).font(.system(size: 12*ESC)).foregroundColor(GRIS).fixedSize(horizontal: false, vertical: true) } }
                Spacer(minLength: 10)
                VStack(alignment: .trailing, spacing: 8) { HStack(spacing: 8) {
                if M.word == nil { Button("Guardar memoria") { M.generar() }.buttonStyle(Boton(lleno: true)) } else {
                Button("Abrir Word") { if let u = M.word { NSWorkspace.shared.open(u) } }.buttonStyle(Boton(lleno: true)).keyboardShortcut(.defaultAction)
                Button("Abrir PDF") { if let u = M.pdf { NSWorkspace.shared.open(u) } }.buttonStyle(Boton()).disabled(M.pdf == nil)
                Button("Abrir Excel") { if let u = M.excel { NSWorkspace.shared.open(u) } }.buttonStyle(Boton()).disabled(M.excel == nil)
                Button("Ver en Finder") { if let u = M.word { NSWorkspace.shared.activateFileViewerSelecting([u]) } }.buttonStyle(Boton()) } }
                HStack(spacing: 8) { Button("Informe de un periodo…") { M.error = ""; M.informe = nil; periodo = true }.buttonStyle(Boton()); Button("‹ Atrás") { M.delante = false; Centro.uno.miraPendiente() }.help("Volver al inicio").buttonStyle(Boton()) } }.fixedSize()
            }.fixedSize(horizontal: false, vertical: true)
            if !M.error.isEmpty { Text(M.error).foregroundColor(ROJO).padding(.top, 8) }
            HStack(spacing: 0) {
                cifra(T { $0.n }, "Servicios", "\(T { $0.t["E"] ?? 0 }) preventivos o eventos", primera: true); cifra(T { $0.horas }, "Horas de voluntarios", ""); cifra(san+gen, "Intervenciones", "\(san) sanitarias y \(gen) generales"); cifra(T { $0.inc }, "Incidencias de vehículos", "")
                Button { pestana = 1 } label: { cifra(falta.count, "Guardias sin parte", falta.isEmpty ? "Todo al día" : "Ver cuáles", !falta.isEmpty) }.buttonStyle(.plain)
            }.fixedSize(horizontal: false, vertical: true).padding(.vertical, 12*ESC).padding(.leading, 20).padding(.trailing, 8).overlay(PANEL).padding(.top, 14).padding(.bottom, 8)
            HStack(spacing: 22) { pesta(0, "El año"); pesta(1, "Guardias sin parte" + (falta.isEmpty ? "" : " (\(falta.count))")); pesta(2, "Avisos" + (pend == 0 ? "" : " (\(pend))")); pesta(3, "Voluntarios"); pesta(4, "Vehículos"); pesta(5, "Corregir datos") }
            LINEA.frame(height: 1)
            ScrollView { Group { switch pestana { case 0: anio(A, F); case 1: faltan(A); case 2: Avisos(M: M, A: A); case 3: Personas(M: M, A: A); case 4: Parque(M: M, A: A); default: datos(A, F) } }.padding(.vertical, 14).padding(.trailing, 12).frame(maxWidth: .infinity, alignment: .leading) }
            if M.cambiado { LINEA.frame(height: 1); HStack { Text("Hay cambios sin pasar a la memoria").fontWeight(.semibold).foregroundColor(Color(0xa34a00)); Spacer(); Button("Volver a guardar") { M.generar() }.buttonStyle(Boton(lleno: true)) }.padding(.vertical, 10) }
        }.frame(maxWidth: 1480*ESC).padding(.horizontal, 24).padding(.top, 16).frame(maxWidth: .infinity).id(M.carpeta)
    }
    func fuente(_ c: Cruce) -> String { let n = c.vacios.reduce(0, +); return (!c.conPartes ? "Solo con el histórico: \(plural(c.servicios, "servicio", "servicios"))." : "Histórico: \(plural(c.servicios, "servicio", "servicios")). De los partes, \(c.comunes) ya estaban en él y no se repiten; \(c.soloPartes == 1 ? "se añade 1 que faltaba" : "se añaden \(c.soloPartes) que faltaban").") + (c.excluidos && n > 0 ? " Sin contar \(n) sin asistentes." : "") }
    func titulo(_ t: String) -> some View { Text(t).font(.system(size: 16*ESC, weight: .semibold)) }
    func leyenda(_ t: String, _ c: Color, _ hueco: Bool = false) -> some View { HStack(spacing: 6) { RoundedRectangle(cornerRadius: 3).fill(hueco ? .white : c).overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(c, lineWidth: 3)).frame(width: 13*ESC, height: 13*ESC); Text(t) } }
    func anio(_ A: Analisis, _ F: [MesDatos]) -> some View {
        let v = F.map { medida == 0 ? $0.n : medida == 1 ? $0.horas : $0.san + $0.gen }, mx = Double(max(1, v.max() ?? 1))
        let q = Dictionary(grouping: A.intervenciones, by: \.cat).mapValues(\.count).sorted { ($0.value, $1.key) > ($1.value, $0.key) }, m2 = Double(q.first?.value ?? 1)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) { titulo("Cuadrante"); Spacer(); leyenda("Guardia", AZUL2); leyenda("Preventivo o evento", EVENTO); leyenda("Guardia sin parte", FALTA, true) }
            Cuadrante(A: A)
            HStack(alignment: .top, spacing: 34) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack { titulo(["Servicios", "Horas", "Intervenciones"][medida] + " por mes"); Spacer(); Picker("Qué mostrar por meses", selection: $medida) { Text("Servicios").tag(0); Text("Horas").tag(1); Text("Intervenciones").tag(2) }.pickerStyle(.segmented).labelsHidden().fixedSize() }
                    HStack(alignment: .bottom, spacing: 8) { ForEach(0..<12, id: \.self) { i in VStack(spacing: 3) { Text(v[i] > 0 ? miles(v[i]) : " "); UnevenBar().fill(AZUL2).frame(maxWidth: 34*ESC).frame(height: 118*ESC*Double(v[i])/mx); LINEA.frame(height: 1).padding(.horizontal, -4); Text(MES[i+1].prefix(3)).foregroundColor(GRIS) }.font(.system(size: 12*ESC)).frame(maxWidth: .infinity).contentShape(Rectangle())
                        .help("\(MES[i+1])\n\(F[i].n) servicios, \(miles(F[i].horas)) horas\n\(F[i].san) intervenciones sanitarias y \(F[i].gen) generales") } }.frame(height: 170*ESC, alignment: .bottom)
                }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 10) {
                    titulo("Motivos de las intervenciones").frame(minHeight: 24)
                    if q.isEmpty { Text("No constan motivos en los partes.") }
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6*ESC) { ForEach(q, id: \.key) { k, n in GridRow { Text(k); HStack(spacing: 7) { UnevenBar(lado: true).fill(AZUL2).frame(width: max(2, (ancho ? 240 : 130)*ESC*Double(n)/m2), height: 14*ESC); Text("\(n)").fixedSize() }.fixedSize() } } }.font(.system(size: 13*ESC))
                    if let e = A.extra, case let n = e.reduce(0, { $0 + $1.san + $1.gen }), n > 0 { Text(n == 1 ? "Hay 1 más en el histórico, sin motivo." : "Hay \(n) más en el histórico, sin motivo.").font(.system(size: 12*ESC)).foregroundColor(GRIS) }
                }.fixedSize(horizontal: true, vertical: false)
            }.padding(.top, 6)
        }
    }
    func textoFaltan(_ A: Analisis, _ G: [Servicio]) -> String {
        !A.cruce!.conPartes ? "Esta memoria sale solo del histórico. Para saber de qué guardias falta el parte, mete la carpeta del año." :
        (G.isEmpty ? "Todas las guardias tienen su parte de actividad en la carpeta." : "Estas guardias no tienen parte de actividad en la carpeta. Si están en el histórico, sus horas sí se cuentan.") + " Los meses de los que no hay ningún parte no se miran." }
    func faltan(_ A: Analisis) -> some View {
        let G = sinActa(A)
        return VStack(alignment: .leading, spacing: 10) {
            if G.isEmpty && A.cruce?.conPartes != false { HStack(spacing: 10) { Image(systemName: "checkmark.circle").font(.system(size: 24*ESC)); Text("Todo al día").font(.system(size: 17*ESC, weight: .semibold)) }.foregroundColor(AZUL) }
            Text(A.cruce != nil ? textoFaltan(A, G) : (G.isEmpty ? "Todas las guardias detectadas tienen su parte de actividad." : "De estas guardias hay algún parte asistencial o una revisión de vehículo, pero no el parte de actividad de voluntarios. Por eso cuentan como servicio, pero con 0 horas.") + " Si de una guardia no hay ningún papel en la carpeta, no puede aparecer aquí.").fixedSize(horizontal: false, vertical: true)
            ForEach(1...12, id: \.self) { m in let g = sinActa(A, m)
                if !g.isEmpty { LINEA.frame(height: 1); HStack(alignment: .top, spacing: 0) { Text("\(MES[m]) (\(g.count))").font(.system(size: 15*ESC, weight: .semibold)).frame(width: 150*ESC, alignment: .leading)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250*ESC), spacing: 20, alignment: .topLeading)], alignment: .leading, spacing: 10) { ForEach(Array(g.enumerated()), id: \.offset) { _, s in VStack(alignment: .leading, spacing: 1) { Text("Día \(s.dia ?? 0): \(NOMBRE[s.clase]!.lowercased())"); Text("Consta en " + s.origen.map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")).font(.system(size: 12*ESC)).foregroundColor(GRIS).textSelection(.enabled) } } } } } }
        }
    }
    func datos(_ A: Analisis, _ F: [MesDatos]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Para corregir una cifra, escríbela en su casilla (en naranja) y guarda la memoria; si la dejas vacía, se usa la \(A.cruce == nil ? "de los partes" : "calculada"), en gris.").foregroundColor(GRIS).fixedSize(horizontal: false, vertical: true)
            if let c = A.cruce, case let n = c.vacios.reduce(0, +), n > 0 { VStack(alignment: .leading, spacing: 2) { Toggle(n == 1 ? "Contar el servicio del histórico que no tiene ningún asistente" : "Contar los \(n) servicios del histórico que no tienen ningún asistente", isOn: Binding(get: { M.man.sinGente != true }, set: { M.contarVacios($0) })).toggleStyle(.checkbox); Text("Suman como servicio, pero con 0 horas. Si los quitas, tampoco cuentan los del año anterior al comparar.").font(.system(size: 12*ESC)).foregroundColor(GRIS).padding(.leading, 20) } }
            (ancho ? AnyLayout(HStackLayout(alignment: .top, spacing: 48)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 18))) {
            Grid(alignment: .trailing, horizontalSpacing: 10*ESC, verticalSpacing: 5*ESC) {
                        GridRow { Text("Mes").gridColumnAlignment(.leading); ForEach(["Mañana","Tarde","Mañ.+tarde","Noche","Eventos","Servicios","Horas","Volunt.","Sanit.","General.","Incid.","Sin parte"], id: \.self) { Text($0) } }.font(.system(size: 11*ESC, weight: .semibold))
                        ForEach(1...12, id: \.self) { m in let c = calcular(A, m)
                            GridRow {
                                Text(MES[m]).foregroundColor(F[m-1].vacio ? .red : .primary)
                                Casilla(calc: c.t["M"] ?? 0, v: campo(m, \.M)); Casilla(calc: c.t["T"] ?? 0, v: campo(m, \.T)); Casilla(calc: c.t["D"] ?? 0, v: campo(m, \.D)); Casilla(calc: c.t["N"] ?? 0, v: campo(m, \.N)); Casilla(calc: c.t["E"] ?? 0, v: campo(m, \.E))
                                Text("\(F[m-1].n)").bold()
                                Group { Casilla(calc: c.horas, v: campo(m, \.horas)); Casilla(calc: c.vol, v: campo(m, \.vol)); Casilla(calc: c.san, v: campo(m, \.san)); Casilla(calc: c.gen, v: campo(m, \.gen)); Casilla(calc: c.inc, v: campo(m, \.inc)) }
                                Text("\(sinActa(A, m).count)").foregroundColor(sinActa(A, m).isEmpty ? .secondary : .red)
                            } }
                        GridRow { Text("Total"); ForEach(ORDEN, id: \.self) { k in Text("\(F.map { $0.t[k] ?? 0 }.reduce(0,+))") }; Text("\(F.map(\.n).reduce(0,+))"); Text(miles(F.map(\.horas).reduce(0,+))); Text(""); Text("\(F.map(\.san).reduce(0,+))"); Text("\(F.map(\.gen).reduce(0,+))"); Text("\(F.map(\.inc).reduce(0,+))"); Text("\(sinActa(A).count)") }.bold()
                    }.fixedSize()
                    VStack(alignment: .leading, spacing: 10) { Text("Totales de \(String(A.anio-1)) para comparar (opcional)").font(.system(size: 13*ESC))
                        HStack(spacing: 12) { ForEach([("Servicios", \Anterior.servicios), ("Horas", \Anterior.horas), ("Sanit.", \Anterior.san), ("General.", \Anterior.gen), ("Incid.", \Anterior.inc)], id: \.0) { n, k in VStack(alignment: .leading, spacing: 3) { Text(n).font(.system(size: 12*ESC)).foregroundColor(GRIS); Casilla(calc: A.cruce?.anterior?[keyPath: k] ?? 0, v: ant(k)) } } }
                    HStack { Text("Texto propio en «Servicios destacados» de").font(.system(size: 13*ESC)); Picker("", selection: $mesTexto) { ForEach(1...12, id: \.self) { Text(MES[$0]).tag($0) } }.labelsHidden().frame(width: 130*ESC) }.padding(.top, 8)
                    TextEditor(text: texto).font(.system(size: 13*ESC)).frame(height: (ancho ? 180 : 80)*ESC).overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(0xc3cde0))) } }
        }
    }
}
let MARINO = Color(0x16264f), OJO = Color(0x94500a), BIEN = Color(0x23714a), FONDO = Color(0xf5f6f9)
/// Un punto de color con su texto
struct Estado: View { enum Clase { case mal, ojo, bien, nada }; var t: String, c: Clase
    var body: some View { HStack(spacing: 6) { Circle().fill(c == .mal ? ROJO : c == .ojo ? NARANJA : c == .bien ? BIEN : Color(0xaab3c2)).frame(width: 8*ESC, height: 8*ESC); Text(t).foregroundColor(c == .mal ? ROJO : c == .ojo ? OJO : c == .bien ? BIEN : TINTA) }.font(.system(size: 12.5*ESC)).fixedSize() } }
/// El menú de la izquierda: lo que puede usar cada persona (en Windows, #menu)
struct Lateral: View { @ObservedObject var M: Modelo; @ObservedObject var F = Centro.uno; @ObservedObject var C = Cerrojo.uno
    var body: some View { let a = F.acc; VStack(spacing: 0) {
        Logo(alto: 36).padding(5).frame(width: 60*ESC).background(RoundedRectangle(cornerRadius: 8).fill(.white)).padding(.top, 14).padding(.bottom, 14)
        Group { boton("Inicio", "house", F.donde == .inicio) { if F.donde == .inicio { F.miraPendiente() } else { F.inicio() }; M.delante = false }
            if let x = M.A, a?.partes == true, !M.ocupado { boton("Memoria \(String(x.anio))", "doc.text", false) { F.sal { F.limpia(); F.donde = .inicio; M.delante = true } } }
            if a?.formacion == true { boton("Formación", "book", F.donde == .formacion) { if F.donde != .formacion { F.sal { F.limpia(); F.abreFormacion() } } } }
            if a?.inventario == true { boton("Inventario", "cross.case", F.donde == .inventario) { if F.donde != .inventario { F.sal { F.limpia(); F.abreInventario() } } } }
            if a?.pedidos == true { boton("Pedidos", "cart", F.donde == .pedidos) { if F.donde != .pedidos { F.sal { F.limpia(); F.abrePedidos() } } } }
            if a?.gestor == true || a?.altas == true { boton("Personas", "person", F.donde == .admin) { F.abreAdmin() } } }.disabled(F.espera)
        Spacer(minLength: 8); boton("Ajustes", nil, false) { F.verAjustes = true }; boton("Bloquear", nil, false) { C.bloquear() }.disabled(C.ocupada).help("Pide el PIN para volver a entrar")
    }.padding(.bottom, 8).frame(width: 92*ESC).frame(maxHeight: .infinity).background(MARINO).accessibilityElement(children: .contain).accessibilityLabel("Menú principal") }
    func boton(_ t: String, _ i: String?, _ si: Bool, _ f: @escaping () -> Void) -> some View { Button(action: f) { VStack(spacing: 4) { if let i { Image(systemName: i).font(.system(size: 18*ESC)).frame(height: 22*ESC) }; Text(t).font(.system(size: 12.5*ESC, weight: si ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.85) }.padding(.vertical, 9*ESC).frame(maxWidth: .infinity) }.buttonStyle(DelMenu(si: si)).accessibilityAddTraits(si ? .isSelected : []) } }
private struct DelMenu: ButtonStyle { var si: Bool; @State private var sobre = false; @Environment(\.isEnabled) var activo
    func makeBody(configuration c: Configuration) -> some View { c.label.foregroundColor(si || sobre && activo ? .white : Color(0xc9d3ec)).background(Color.white.opacity(si ? 0.12 : sobre && activo ? 0.07 : 0)).overlay(alignment: .leading) { (si ? NARANJA : .clear).frame(width: 3) }.opacity(activo ? 1 : 0.55).contentShape(Rectangle()).onHover { sobre = $0 } } }
struct UnevenBar: Shape { var lado = false      // redondeada solo en el extremo del dato
    func path(in r: CGRect) -> Path { let k = min(4, r.width/2, r.height); guard k > 0 else { return Path() }
        var p = Path(roundedRect: r, cornerRadius: k); p.addRect(lado ? CGRect(x: r.minX, y: r.minY, width: r.width-k, height: r.height) : CGRect(x: r.minX, y: r.minY+k, width: r.width, height: r.height-k)); return p } }
struct Principal: App {
    var body: some Scene { WindowGroup("PC Plataforma") { Vista() }.defaultSize(width: 1080, height: 860).commands { CommandGroup(replacing: .newItem) {} } }
}
#if PRUEBAS      // consola y capturas: solo al compilar con -D PRUEBAS. La aplicación publicada siempre pide la cuenta
@MainActor func fotos(_ c: URL, _ dir: String) {
    let arg = CommandLine.arguments, H = arg.firstIndex(of: "--historico").flatMap { try? leerHistorico(Data(contentsOf: URL(fileURLWithPath: arg[$0+1])), "historico.xlsx") }, P = analizar(c) { _ in }, A = combinar(P, H); if arg.contains("--minimo") { Cerrojo.uno.opciones.minimo = 40 }
    Centro.uno.acc = Acceso(admin: true, partes: true, formacion: true, cursos: true, notas: true, inventario: true, gestor: true)
    let ficha = { (n: String, i: Int) in Ficha(id: "\(i)", nombre: n, anio: 2027 - i, nPDF: 377 - 9*i, fecha: Date(), origen: "/" + n) }
    for (n, w, h) in [("m6", 1080.0, 860.0), ("m7", 940, 640), ("m8", 520, 440), ("m9", 520, 440), ("m0", 1080.0, 860.0), ("m1", 1080, 860), ("m2", 1080, 860), ("m3", 1080, 860), ("m4", 940, 640), ("m5", 1080, 1300), ("c1", 940, 640), ("c2", 940, 640), ("c3", 520, 370), ("c4", 940, 640), ("g1", 1728, 1080), ("g2", 1728, 1080), ("g3", 1728, 1080), ("g6", 1728, 1080), ("x1", 2560, 1410), ("x6", 2560, 1410), ("t2", 1080, 860), ("t3", 1080, 860), ("t4", 1080, 860), ("t5", 940, 640), ("u2", 1728, 1080), ("u3", 1728, 1080), ("u4", 1728, 1080), ("p9", 520, 360)] {
        let k = n.last!, G = n.hasPrefix("g") || n.hasPrefix("x"); let M = Modelo(); M.hist = (G && k == "6") || n == "m6" || n == "m7" ? H : nil; M.guardadas = n == "m6" || (G && k == "6") ? [ficha("2027", 0), ficha("2026", 1)] : n == "m7" ? (0..<6).map { ficha("\(2027 - $0)", $0) } : []; if n == "c4" { M.alteradas = 1; M.histAlterado = true }; let N = n.hasPrefix("t") || n.hasPrefix("u") || n == "p9"; if N || (G && k != "6") || n.hasPrefix("m") && n < "m6" && n != "m0" { M.A = A; M.leida = P; if n != "m2" { M.word = c.deletingLastPathComponent().appendingPathComponent("Memoria \(A.anio).docx"); M.pdf = M.word; M.excel = M.word }; M.carpeta = c }
        if n.hasPrefix("c") { Cerrojo.uno.paso = n == "c2" ? .crearPin : ProcessInfo.processInfo.environment["PASO"] == "pin" ? .pin : .entrar; Cerrojo.uno.va.correo = "ana@prueba.test" }
        let v = NSHostingView(rootView: n == "c3" ? AnyView(Cambio(pin: true, cerrar: { _ in })) : n == "m8" || n == "m9" ? AnyView(Ajustes(cerrar: {}, seguro: n == "m9")) : n == "p9" ? AnyView(Informe(M: M, cerrar: {}, per: Periodo.trimestre[0])) : AnyView(Vista(M: M, suelta: n != "c1" && n != "c2", pestana: N ? Int(String(k))! : k == "2" && !n.hasPrefix("c") ? 1 : k == "3" && !n.hasPrefix("c") ? 5 : 0))); let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: [.titled], backing: .buffered, defer: false)
        win.contentView = v; v.frame = NSRect(x: 0, y: 0, width: w, height: h); v.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        if let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(n).png")) } }
    exit(0)
}
#endif
@main struct Arranque {
    static func main() {
        let a = CommandLine.arguments
        #if PRUEBAS
        if a.count >= 4, a[1] == "--consola" {       // para probar sin ventana
            func op(_ k: String) -> String? { a.firstIndex(of: k).map { a[$0+1] } }
            var P = Analisis(); if let y = op("--anio") { P.anio = Int(y)! } else { P = analizar(URL(fileURLWithPath: a[2])) }
            let r = combinar(P, try! op("--historico").map { try leerHistorico(Data(contentsOf: URL(fileURLWithPath: $0)), "historico.xlsx") }, excluir: a.contains("--sin-vacios")), man = Manual(sinGente: a.contains("--sin-vacios") ? true : nil), per = op("--periodo").map { q in (Periodo.mes + Periodo.trimestre + Periodo.semestre).first { $0.nombre == q }! } ?? .anual, o = URL(fileURLWithPath: a[3])
            if let c = r.cruce { print("cruce", c.servicios, c.comunes, c.soloPartes, "anterior", c.anterior.map { "\($0.servicios!) \($0.horas!) \($0.san!) \($0.gen!) \($0.inc!)" } ?? "-") }
            print("año", r.anio, "pdf", r.nPDF, "avisos", r.avisos.count)
            for m in 1...12 { let c = calcular(r, m), f = final(r, m, man); print(m, "calc n\(c.n) \(ORDEN.map { "\($0)\(c.t[$0] ?? 0)" }.joined(separator: " ")) h\(c.horas) v\(c.vol) s\(c.san) g\(c.gen) i\(c.inc) | final n\(f.n) h\(f.horas) s\(f.san) g\(f.gen) i\(f.inc)") }
            print("sin acta \(sinActa(r).count)"); for s in sinActa(r) { print("SA", lineaSinActa(s)) }
            print("tipos", TIPOS.indices.map { i in "\(r.avisos.filter { tipo($0) == i }.count)" }.joined(separator: " "), "sin mes", mesesDeAvisos(r).filter { $0 == nil }.count, "vacíos", r.cruce?.vacios.map(String.init).joined(separator: " ") ?? "-")
            if let c = conNombre(r) { print("NOMBRE", c.con, c.total) }; for v in voluntarios(r) { print("VOL", v.id, v.guardias, v.eventos, fmt(v.total), fmt(v.partes), corta(v.mes, v.dia)) }; for v in vehiculos(r) { print("VEH", v.id, v.rev.map(String.init).joined(separator: ","), v.ultima.map { corta($0.mes, $0.dia) } ?? "-", v.inc.count) }
            let w = generarWord(r, man, r.anio, portada: portadaDe(URL(fileURLWithPath: a[2])), per); try! w.word.write(to: o.appendingPathComponent("prueba.docx")); try! w.pdf.write(to: o.appendingPathComponent("prueba.pdf")); try! excelVoluntarios(r, 40).write(to: o.appendingPathComponent("voluntarios.xlsx"))
            try! generarExcel(r, man, per).write(to: o.appendingPathComponent("prueba.xlsx")); return
        } else if a.count >= 4, a[1] == "--foto" {       // capturas de la ventana para revisar el diseño
            Task { @MainActor in fotos(URL(fileURLWithPath: a[2]), a[3]) }; NSApplication.shared.setActivationPolicy(.prohibited); NSApplication.shared.run(); return
        }
        #endif
        if a.contains("--actualizar") {       // busca e instala sin ventana
            Task { @MainActor in let u = Actualizador(); await u.buscar(); print(VERSION, u.paso, u.nueva?.version ?? "-"); if u.paso == .hay { await u.instalar(); print(u.paso) }; exit(0) }
            RunLoop.main.run()
        } else { renombrar(); Principal.main() }
    }
}

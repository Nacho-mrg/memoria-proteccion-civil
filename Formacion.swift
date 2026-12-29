import SwiftUI
import UniformTypeIdentifiers

// Centro de formación y administración: lo que se ve (en Windows, windows/formacion.js; los textos, iguales). Los datos los lleva Nube.swift
@MainActor final class Centro: ObservableObject {
    static let uno = Centro()
    enum Donde { case inicio, formacion, admin }
    enum Modo { case mes, editar, hacer, hecho, notas, detalle }
    struct Duda: Identifiable { let id = UUID(); var t: String, p: String, b: String, f: () -> Void }
    @Published var acc: Acceso?      // nil: todavía sin comprobar
    @Published var donde = Donde.inicio
    @Published var temas: [Tema] = []; @Published var anio = 0; @Published var mes = ""; @Published var tema: Tema?; @Published var modo = Modo.mes; @Published var borrador: [Borrador] = []; @Published var marcadas: [Int?] = []; @Published var examen = Examen(); @Published var notas: [Grupo] = []; @Published var mirando: (g: Grupo, x: Resultado)?
    /// Los Word se leen en el propio tema: se bajan de uno en uno y se quedan en memoria hasta salir
    enum Leido { case cargando, listo([Bloque]), mal(String) }; @Published var apuntes: [String: Leido] = [:]; @Published var plegados: Set<String> = []; private var cola: Task<Void, Never>?
    @Published var gente: [Persona] = []; @Published var estado: EstadoCopia?; @Published var copias: [Copia] = []; @Published var limpiando = false; @Published var sobran: Set<Sobra> = []; @Published var lleno: Int?; @Published var avisaLleno = false; @Published var recargando = false
    @Published var aviso = ""; @Published var mal = false; @Published var espera = false; @Published var subiendo = ""; @Published var duda: Duda?; @Published var clave: String?
    let nube = Nube(Cerrojo.uno.cuenta); private var original: [Borrador] = [], de: String?, turno = 0, avisado = false
    // los paneles del sistema; las pruebas ponen los suyos
    var eligeArchivos: () -> [URL] = { let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = false; p.allowedContentTypes = Nube.EXTENSIONES.compactMap { UTType(filenameExtension: $0) }; p.prompt = "Subir"; return p.runModal() == .OK ? p.urls : [] }
    var eligeCarpeta: () -> URL? = { let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.message = "Elige dónde guardar la copia."; p.prompt = "Guardar aquí"; return p.runModal() == .OK ? p.url : nil }
    var eligePDF: (String) -> URL? = { let p = NSSavePanel(); p.allowedContentTypes = [.pdf]; p.nameFieldStringValue = $0 + ".pdf"; p.canCreateDirectories = true; return p.runModal() == .OK ? p.url : nil }
    var eligeDestino: (String) -> URL? = { let p = NSSavePanel(); p.nameFieldStringValue = $0; p.canCreateDirectories = true; p.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first; p.prompt = "Descargar"; return p.runModal() == .OK ? p.url : nil }
    var ensena: (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
    var abre: (URL) -> Bool = { NSWorkspace.shared.open($0) }

    func dice(_ t: String, _ m: Bool = false) { aviso = t; mal = m }
    /// Una cosa cada vez: mientras se espera, los botones de esa pantalla no hacen nada y la aplicación no se bloquea
    func haz(_ t: String, _ f: @escaping @MainActor () async throws -> String) { Task { await hazlo(t, f) } }
    func hazlo(_ t: String, _ f: @MainActor () async throws -> String) async { guard !espera else { return }; let n = turno; espera = true; Cerrojo.uno.ocupada = true; dice(t); defer { espera = false; Cerrojo.uno.ocupada = false }
        do { let r = try await f(); if n == turno { dice(r) } } catch { if n == turno { dice(error.localizedDescription, true) } } }
    /// Al entrar, cada hora y al pulsar «Volver a comprobar»
    func comprueba() async { let u = Cerrojo.uno.uid; if de != u { limpia(); acc = nil; donde = .inicio; subiendo = ""; de = u }; let r = await nube.acceso(); guard Cerrojo.uno.paso == .abierta, Cerrojo.uno.uid == u else { return }
        acc = r; if donde == .formacion && !r.formacion || donde == .admin && r.gestor != true { limpia(); donde = .inicio }; copia(); await espacio() }
    /// Aviso de espacio, solo para el administrador: una vez cada vez que se abre la aplicación, y mientras dure, en el pie
    private func espacio() async { guard acc?.admin == true else { lleno = nil; return }; let u = de; guard let o = try? await nube.ocupado(), de == u, Cerrojo.uno.paso == .abierta else { return }; let n = o.formacion + o.partes; lleno = n >= Nube.AVISO ? n : nil; if lleno != nil && !avisado { avisado = true; avisaLleno = true } }
    /// Vuelve a mirar los permisos y lo que se esté viendo, sin cerrar la aplicación
    func recarga() async { guard !recargando, !Cerrojo.uno.ocupada else { return }; recargando = true; defer { recargando = false }; await Cerrojo.uno.revisar(); guard Cerrojo.uno.paso == .abierta else { return }
        if donde == .admin { limpiando = false; sobran = []; await hazlo("Cargando…") { try await self.cargaAdmin(); return "" } } else if donde == .formacion && modo == .mes { await hazlo("Cargando…") { try await self.carga(); return "" } } }
    func copia() { guard acc?.partes == true else { return }; let n = nube
        Task { do { while try await n.sincroniza({ k, t in Task { @MainActor in Centro.uno.subiendo = k < t ? "Subiendo la copia cifrada: \(k) de \(t)" : "" } }) { try await Task.sleep(nanoseconds: 3_000_000_000) }; subiendo = "" } catch { subiendo = "La copia cifrada no se ha completado. \(error.localizedDescription)" } } }
    func limpia() { turno += 1; apuntes = [:]; plegados = []; temas = []; tema = nil; modo = .mes; anio = 0; mes = ""; borrador = []; original = []; marcadas = []; examen = Examen(); notas = []; gente = []; estado = nil; copias = []; clave = nil; duda = nil; mirando = nil; limpiando = false; sobran = []; dice("") }
    func cierraDialogos() { avisaLleno = false; duda = nil; clave = nil }
    private var sucio: Bool { modo == .editar && borrador != original || modo == .hacer && marcadas.contains { $0 != nil } }
    func sal(_ f: @escaping () -> Void) { if !sucio { return f() }; duda = modo == .editar ? Duda(t: "¿Salir sin guardar el test?", p: "Se pierden los cambios que no has guardado.", b: "Salir", f: f) : Duda(t: "¿Salir del test?", p: "Las respuestas marcadas se pierden. Podrás empezarlo otra vez.", b: "Salir", f: f) }
    func inicio() { sal { self.limpia(); self.donde = .inicio } }
    func vuelve() { sal { self.modo = .mes; self.tema = nil; self.dice("") } }
    func ponMes(_ m: String) { sal { self.modo = .mes; self.tema = nil; self.mes = m; self.dice("") } }
    func ponAnio(_ a: Int) { sal { self.modo = .mes; self.tema = nil; self.mes = "\(a)-" + self.mes.suffix(2); self.anio = a; self.dice("") } }

    // MARK: formación
    func abreFormacion() { donde = .formacion; haz("Cargando…") { try await self.carga(); return "" } }
    func carga() async throws { temas = try await nube.temas(); if anio == 0 { let h = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: Date()); anio = h.year!; mes = String(format: "%d-%02d", h.year!, h.month!) } }
    var anios: [Int] { let h = Calendar(identifier: .gregorian).component(.year, from: Date()); return Set([h-1, h, h+1, anio] + temas.compactMap { Int($0.mes.prefix(4)) }).filter { $0 > 0 }.sorted() }
    func creaTema(_ t: String) { haz("Guardando…") { try await self.nube.creaTema(self.mes, t); try await self.carga(); return "" } }
    func cambiaTema(_ x: Tema, _ t: String) { haz("Guardando…") { try await self.nube.cambiaTema(x.id, t); try await self.carga(); return "" } }
    func borraTema(_ x: Tema) { duda = Duda(t: "¿Borrar «\(x.titulo)»?", p: "Se borran su material, su test y las respuestas de quien lo haya hecho. No se puede recuperar.", b: "Borrar") { self.haz("Borrando…") { try await self.nube.borraTema(x.id); try await self.carga(); return "" } } }
    func anade(_ x: Tema) { let l = eligeArchivos(); if l.isEmpty { return }
        haz("Subiendo…") { var n = 0, fallos: [String] = []; for u in l { do { try await self.nube.subeArchivo(x.id, u) { nom, p in Task { @MainActor in if Centro.uno.espera { Centro.uno.dice("Subiendo «\(nom)»… \(Int(p*100)) %") } } }; n += 1 } catch { fallos.append(error.localizedDescription) } }
            try await self.carga(); if !fallos.isEmpty { throw Fallo(fallos.joined(separator: " ")) }; return "\(plural(n, "archivo subido", "archivos subidos"))." } }
    func quita(_ x: Tema, _ a: Material) { duda = Duda(t: "¿Quitar «\(a.nombre)»?", p: "Se borra de Firebase y deja de verlo todo el mundo. Tu archivo no se toca.", b: "Quitar") { self.haz("Quitando…") { try await self.nube.borraArchivo(x.id, a.id); try await self.carga(); return "" } } }
    func ve(_ x: Tema, _ a: Material) { haz("Abriendo «\(a.nombre)»…") { let u = try await self.nube.bajaArchivo(x.id, a.id); if !self.abre(u) { throw Fallo("No se ha podido abrir. Puede que no haya ninguna aplicación para ese tipo de archivo.") }; return "" } }
    func lee(_ x: Tema, _ a: Material) { if let l = apuntes[a.id] { guard case .mal = l else { return } }; apuntes[a.id] = .cargando; let n = turno, antes = cola
        cola = Task { await antes?.value; guard n == turno else { return }; let r: Leido; do { r = .listo(try await nube.apuntes(x.id, a.id)) } catch { r = .mal(error.localizedDescription) }; if n == turno { apuntes[a.id] = r } } }
    func descarga(_ x: Tema, _ a: Material) { guard let u = eligeDestino(a.nombre) else { return }; haz("Descargando «\(a.nombre)»…") { let d = try Data(contentsOf: try await self.nube.bajaArchivo(x.id, a.id)); try d.write(to: u); self.ensena(u); return "Guardado en \(u.path)" } }
    func borraTest(_ x: Tema) { duda = Duda(t: "¿Borrar el test de «\(x.titulo)»?", p: "Se borran las preguntas y las notas de quien ya lo haya hecho. El material se queda. No se puede recuperar.", b: "Borrar") { self.haz("Borrando…") { try await self.nube.borraTest(x.id); try await self.carga(); return "Test borrado." } } }
    func test(_ x: Tema, _ m: Modo) { haz("Abriendo…") { var m = m
        do { let e = try await self.nube.test(x.id); if m == .editar && e.bloqueado { throw Fallo("Ya hay quien ha hecho este test. Para cambiarlo, borra antes el test y créalo de nuevo.") }; if m == .hacer && e.respuestas != nil { m = .hecho }
            self.examen = e; self.borrador = e.preguntas.enumerated().map { i, q in Borrador(p: q.p, r: q.r, ok: e.soluciones.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? -1) }; if m == .editar && self.borrador.isEmpty { self.borrador = [Borrador()] }; self.original = self.borrador; self.marcadas = m == .hecho ? e.respuestas! : e.preguntas.map { _ in nil } }
        self.tema = x; self.modo = m; return "" } }
    func guardaTest() { guard let x = tema else { return }; haz("Guardando…") { try await self.nube.guardaTest(x.id, self.borrador); self.modo = .mes; self.tema = nil; try await self.carga(); return "Test guardado." } }
    func envia() { guard let x = tema else { return }; let r = marcadas.compactMap { $0 }, n = marcadas.count - r.count; if n > 0 { return dice("Te \(n == 1 ? "falta 1 pregunta" : "faltan \(n) preguntas") por contestar.", true) }
        haz("Enviando…") { self.examen = try await self.nube.enviaTest(x.id, r); self.marcadas = self.examen.respuestas ?? r; self.modo = .hecho; try await self.carga(); return "" } }
    /// Resultados de los alumnos: de un tema o de todo el año
    func abreNotas(_ x: Tema?) { haz("Abriendo…") { let l = x.map { [$0] } ?? self.temas.filter { $0.preguntas > 0 && $0.mes.hasPrefix("\(self.anio)") }.sorted { ($0.mes, $0.creado) < ($1.mes, $1.creado) }; self.notas = try await self.nube.resultados(l); self.tema = x; self.mirando = nil; self.modo = .notas; return "" } }
    func exporta() { let t = tema?.titulo, G = notas; guard let u = eligePDF(limpiaNombre(t.map { "Resultados \($0)" } ?? "Resultados de formación \(anio)")) else { return }
        haz("Haciendo el PDF…") { try pdfNotas(G, t.map { "Resultados de «\($0)»" } ?? "Resultados de formación de \(self.anio)").write(to: u); self.ensena(u); return "Guardado en \(u.path)" } }
    func reinicia() { guard let x = tema else { return }; duda = Duda(t: "¿Borrar las respuestas de este test?", p: "Todos podrán volver a hacerlo y el test se podrá cambiar. Las notas actuales se pierden.", b: "Borrar") { self.haz("Borrando…") { try await self.nube.reinicia(x.id); self.modo = .mes; self.tema = nil; try await self.carga(); return "Respuestas borradas." } } }

    // MARK: administración
    func abreAdmin() { guard donde != .admin else { return }; sal { self.limpia(); self.donde = .admin; self.haz("Cargando…") { try await self.cargaAdmin(); return "" } } }
    func cargaAdmin() async throws { let g = try await nube.gente(); guard acc?.admin == true else { if donde == .admin { gente = g }; return }; let e = try await nube.copia(), c = e.clave ? try await nube.copias() : []; if donde == .admin { gente = g; estado = e; copias = c } }
    func abreLimpieza() { let f = { self.limpia(); self.donde = .admin; self.haz("Cargando…") { try await self.cargaLimpieza(); return "" } }; if donde == .admin { f() } else { sal(f) } }
    private func cargaLimpieza() async throws { try await cargaAdmin(); temas = try await nube.temas(); sobran = []; limpiando = true }
    func dejaLimpieza() { limpiando = false; sobran = []; haz("Cargando…") { try await self.cargaAdmin(); return "" } }
    func borraElegido() { let l = Array(sobran); duda = Duda(t: "¿Borrar \(plural(l.count, "elemento", "elementos")) de Firebase?", p: "No se puede recuperar desde ahí. Los test, las notas y lo que haya en cada ordenador se quedan como están.", b: "Borrar") { self.haz("Borrando…") { let r: Result<Void, Error>; do { try await self.nube.borraVarios(l) { n, t in Task { @MainActor in if Centro.uno.espera { Centro.uno.dice("Borrando… \(n) de \(t)") } } }; r = .success(()) } catch { r = .failure(error) }; try? await self.cargaLimpieza(); if let e = self.estado { self.lleno = e.formacion + e.partes >= Nube.AVISO ? e.formacion + e.partes : nil }; try r.get(); return "\(plural(l.count, "elemento borrado", "elementos borrados"))." } } }
    func pon(_ p: Persona) { haz("Guardando…") { try await self.nube.ponAcceso(p); if let i = self.gente.firstIndex(where: { $0.id == p.id }) { self.gente[i] = p }; return "Guardado: \(p.correo)." } }
    func activa() { duda = Duda(t: "¿Activar la copia en Firebase?", p: "Desde ahora se subirán cifrados los partes y el histórico de todos los que tengan permiso de partes. Verás una clave: apúntala, porque sin ella la copia no se puede abrir.", b: "Activar") { self.haz("Activando…") { let k = try await self.nube.activaCopia(); self.clave = k; try await self.cargaAdmin(); self.copia(); return "" } } }
    func mete(_ k: String) { haz("Comprobando…") { try await self.nube.meteClave(k); try await self.cargaAdmin(); return "" } }
    func verClave() { do { clave = try nube.verClave() } catch { dice(error.localizedDescription, true) } }
    func baja(_ c: Copia) { guard let d = eligeCarpeta() else { return }; haz("Descargando…") { let u = try await self.nube.bajaCopia(c, d) { k, t in Task { @MainActor in if Centro.uno.espera { Centro.uno.dice("Descargando… \(k) de \(t)") } } }; return "Guardada en \(u.path)" } }
    func borra(_ c: Copia) { duda = Duda(t: "¿Borrar la copia de «\(c.m?.nombre ?? "esta carpeta")»?", p: "Se borra de Firebase y no se puede recuperar desde ahí. Lo que haya en cada ordenador no se toca.", b: "Borrar") { self.haz("Borrando…") { try await self.nube.borraCopia(c); try await self.cargaAdmin(); return "" } } }
}
/// Media de los test que ha hecho cada persona, sin contar los que le faltan
func resumenNotas(_ G: [Grupo]) -> [(correo: String, hechos: Int, media: Double)] { var P: [String: (String, [Double])] = [:]; for g in G { for x in g.lista { P[x.id, default: (x.correo, [])].1.append(x.nota) } }; return P.values.map { ($0.0, $0.1.count, $0.1.reduce(0, +)/Double($0.1.count)) }.sorted { $0.0 < $1.0 } }
/// El PDF de los resultados, con las piezas de la memoria (en Windows, papelNotas). Las tablas largas se parten para que quepan en la página
func pdfNotas(_ G: [Grupo], _ titulo: String) -> Data { let d = Doc(), R = resumenNotas(G), n = G.reduce(0) { $0 + $1.lista.count }
    func limpio(_ t: String) -> String { ["**", "[[", "]]"].reduce(t) { $0.replacingOccurrences(of: $1, with: "") } }; func corto(_ t: String) -> String { t.count > 36 ? t.prefix(35) + "…" : t }
    func tab(_ c: [String], _ F: [[String]], _ ws: [Int]) { for i in stride(from: 0, to: F.count, by: 25) { d.piezas.append(.tab([c] + F[i..<min(i+25, F.count)], ws)) } }; func P(_ t: String) { d.piezas.append(.p(t, nil, 10, false, 0, false)) }
    if let l = try? Data(contentsOf: RECURSOS.appendingPathComponent("logo.png")) { d.piezas.append(.img(l, 4.5, 0)) }; d.piezas.append(.h(limpio(titulo), 1, nil, false))
    P("\(plural(R.count, "persona", "personas")) y \(plural(n, "test hecho", "test hechos")), a \(diaDe(Date().timeIntervalSince1970*1000)). Las notas van de 0 a 10. Contiene datos personales.")
    if G.count > 1 { d.piezas.append(.h("Resumen por persona", 2, nil, false)); tab(["Persona", "Test hechos", "Nota media"], R.map { [corto($0.correo), "\($0.hechos) de \(G.count)", decimal($0.media)] }, [4100, 1700, 1700]) }
    for g in G { d.piezas.append(.h(limpio("\(g.tema.titulo) (\(MES[Int(g.tema.mes.suffix(2)) ?? 1].lowercased()) de \(g.tema.mes.prefix(4)))"), 2, nil, false)); if g.lista.isEmpty { P("Todavía no lo ha hecho nadie.") } else { tab(["Persona", "Fecha", "Aciertos", "Nota", "Falladas"], g.lista.map { x in [corto(x.correo), diaDe(x.fecha), "\(x.aciertos) de \(x.total)", decimal(x.nota), x.fallos.isEmpty ? "Ninguna" : x.fallos.prefix(4).map(String.init).joined(separator: ", ") + (x.fallos.count > 4 ? " y \(x.fallos.count-4) más" : "")] }, [4100, 1300, 1150, 750, 2300]) } }
    return generarPDF(d, limpio(titulo)) }
func tamano(_ b: Int) -> String { b == 0 ? "0 KB" : b < 1_000_000 ? "\(max(1, Int((Double(b)/1000).rounded()))) KB" : "\(decimal(Double(b)/1e6)) MB" }
func decimal(_ x: Double) -> String { x.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "es"))) }
func diaDe(_ ms: Double) -> String { Date(timeIntervalSince1970: ms/1000).formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(Locale(identifier: "es"))) }

private struct Enlace: ButtonStyle { @State private var sobre = false; @Environment(\.isEnabled) var activo
    func makeBody(configuration c: Configuration) -> some View { c.label.underline(sobre && activo).foregroundColor(AZUL).opacity(!activo ? 0.45 : c.isPressed ? 0.7 : 1).contentShape(Rectangle()).onHover { sobre = $0 } } }
private func gris(_ t: String) -> some View { Text(t).foregroundColor(GRIS).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 760*ESC, alignment: .leading) }
private func titulo(_ t: String) -> some View { Text(t).font(.system(size: 16*ESC, weight: .semibold)).fixedSize(horizontal: false, vertical: true) }
/// Cabecera, avisos y diálogos que comparten las dos pantallas
private struct Marco<H: View, D: View>: View { @ObservedObject var C = Centro.uno; var t: String, p: String; @ViewBuilder var extra: H; @ViewBuilder var dentro: D
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) { Button("‹ Atrás") { C.inicio() }.buttonStyle(Boton()).disabled(C.espera).help("Volver a la pantalla de subir archivos"); Logo(alto: 64); VStack(alignment: .leading, spacing: 3) { Text(t).font(.system(size: 22*ESC, weight: .bold)).foregroundColor(AZUL); Text(p).foregroundColor(GRIS) }; Spacer(); extra }.padding(.bottom, 12)
            LINEA.frame(height: 1)
            if !C.aviso.isEmpty { Text(C.aviso).foregroundColor(C.mal ? ROJO : GRIS).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).padding(.top, 8) }
            dentro.disabled(C.espera).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }.padding(.horizontal, 24).padding(.top, 16).frame(maxWidth: 1520*ESC).frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert(C.duda?.t ?? "", isPresented: Binding(get: { C.duda != nil }, set: { if !$0 { C.duda = nil } }), presenting: C.duda) { d in Button(d.b, role: .destructive) { d.f() }; Button("Cancelar", role: .cancel) {} } message: { Text($0.p) }
        .sheet(isPresented: Binding(get: { C.clave != nil }, set: { if !$0 { C.clave = nil } })) { ClaveCopia(k: C.clave ?? "") { C.clave = nil } } } }
struct ClaveCopia: View { var k: String; var cerrar: () -> Void
    var body: some View { VStack(alignment: .leading, spacing: 12) { Text("Clave de la copia").font(.system(size: 17*ESC, weight: .bold)); Text("Apúntala y guárdala fuera de este ordenador. Es la única forma de abrir la copia desde otro equipo: si la pierdes, nadie puede recuperarla.").fixedSize(horizontal: false, vertical: true)
        Text(k).font(.system(size: 17*ESC, weight: .semibold, design: .monospaced)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 8).fill(HIELO))
        HStack { Spacer(); Button("Ya la he apuntado", action: cerrar).buttonStyle(Boton(lleno: true)).keyboardShortcut(.defaultAction) } }.padding(20).font(.system(size: 13*ESC)).frame(width: 520*ESC).background(Color.white).foregroundColor(TINTA) } }
/// Una línea de texto con su botón
private struct Linea: View { var hueco: String, boton: String, ancho: CGFloat = 620; @State var t = ""; var cancela: (() -> Void)?; var f: (String) -> Void
    private func manda() { let x = t.trimmingCharacters(in: .whitespacesAndNewlines); if !x.isEmpty { f(x); t = "" } }
    var body: some View { HStack(spacing: 8) { TextField(hueco, text: $t).textFieldStyle(.roundedBorder).font(.system(size: 14*ESC)).onSubmit(manda); Button(boton, action: manda).buttonStyle(Boton()); if let c = cancela { Button("Cancelar", action: c).buttonStyle(Boton()) } }.frame(maxWidth: ancho*ESC) } }

struct VistaFormacion: View { @ObservedObject var C = Centro.uno; @State private var nombre: String?
    var cursos: Bool { C.acc?.cursos == true }
    var body: some View {
        Marco(t: "Centro de formación", p: "El material y los test de cada mes.") { HStack(spacing: 6) { Text("Año").foregroundColor(GRIS); Picker("Año", selection: Binding(get: { C.anio }, set: { C.ponAnio($0) })) { ForEach(C.anios, id: \.self) { Text(String($0)).tag($0) } }.labelsHidden().fixedSize() }.disabled(C.espera) } dentro: {
            if C.anio > 0 { HStack(alignment: .top, spacing: 28) {
                ScrollView { VStack(spacing: 2) { ForEach(1...12, id: \.self, content: mes) }.padding(.vertical, 12) }.frame(width: 216*ESC)
                ScrollView { VStack(alignment: .leading, spacing: 14) { switch C.modo { case .mes: temas; case .editar: editor; case .hacer, .hecho: hoja; case .notas: notas; case .detalle: detalle } }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14).padding(.bottom, 24).padding(.trailing, 12) }.id("\(C.modo)\(C.mes)") } } } }
    func mes(_ m: Int) -> some View { let k = String(format: "%d-%02d", C.anio, m), l = C.temas.filter { $0.mes == k }, pend = l.filter { $0.preguntas > 0 && !$0.hecho }.count, si = k == C.mes
        return Button { C.ponMes(k) } label: { HStack(spacing: 0) { (si ? NARANJA : .clear).frame(width: 4); VStack(alignment: .leading, spacing: 1) { Text(MES[m]).fontWeight(l.isEmpty && !si ? .regular : .semibold).foregroundColor(si ? AZUL : l.isEmpty ? GRIS : TINTA); if !l.isEmpty { Text(plural(l.count, "tema", "temas") + (pend > 0 ? ", \(plural(pend, "test pendiente", "test pendientes"))" : "")).font(.system(size: 12*ESC)).foregroundColor(GRIS) } }.padding(.horizontal, 12).padding(.vertical, 7*ESC); Spacer(minLength: 0) }.background(si ? HIELO : .clear).fixedSize(horizontal: false, vertical: true).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(si ? .isSelected : []) }
    @ViewBuilder var temas: some View { let l = C.temas.filter { $0.mes == C.mes }
        HStack { titulo("\(MES[Int(C.mes.suffix(2)) ?? 1]) de \(C.mes.prefix(4))"); Spacer(); if C.acc?.notas == true, C.temas.contains(where: { $0.preguntas > 0 && $0.mes.hasPrefix("\(C.anio)") }) { Button("Resultados de todo \(String(C.anio))") { C.abreNotas(nil) }.buttonStyle(Boton()) } }; if cursos { Linea(hueco: "Nombre del tema nuevo", boton: "Añadir tema") { C.creaTema($0) } }
        if l.isEmpty { gris(cursos ? "Todavía no hay temas en este mes. Añade el primero y sube después su material." : "Todavía no hay material en este mes.") }; ForEach(l, content: tema) }
    func tema(_ t: Tema) -> some View {
        VStack(alignment: .leading, spacing: 8) { LINEA.frame(height: 1).padding(.bottom, 4)
            if nombre == t.id { Linea(hueco: "Nombre del tema", boton: "Guardar", t: t.titulo, cancela: { nombre = nil }) { nombre = nil; C.cambiaTema(t, $0) } } else { HStack(spacing: 16) { Text(t.titulo).font(.system(size: 16*ESC, weight: .semibold)).fixedSize(horizontal: false, vertical: true); Spacer(); if cursos { Button("Cambiar nombre") { nombre = t.id }.buttonStyle(Enlace()); Button("Borrar tema") { C.borraTema(t) }.buttonStyle(Enlace()) } } }
            if t.archivos.isEmpty { gris("Sin material todavía.") }
            ForEach(t.archivos) { a in let n = a.nombre.lowercased(), w = n.hasSuffix(".docx"), ve = w && !C.plegados.contains(a.id)
                HStack(spacing: 14) { HStack(spacing: 10) { if w { Text(a.nombre).fontWeight(.semibold) } else { Button(a.nombre) { C.ve(t, a) }.buttonStyle(Enlace()).multilineTextAlignment(.leading) }; Text(tamano(a.bytes)).font(.system(size: 12*ESC)).foregroundColor(GRIS) }; Spacer(); if w { Button(ve ? "Ocultar" : "Mostrar") { if ve { C.plegados.insert(a.id) } else { C.plegados.remove(a.id) } }.buttonStyle(Enlace()) }; Button("Descargar…") { C.descarga(t, a) }.buttonStyle(Enlace()); if cursos { Button("Quitar") { C.quita(t, a) }.buttonStyle(Enlace()) } }
                if ve { leido(t, a) }; if cursos && n.hasSuffix(".doc") { gris("Es un Word antiguo. Para que se lea aquí, guárdalo en Word como .docx y súbelo otra vez.") } }
            gris(t.preguntas > 0 ? "Test de \(plural(t.preguntas, "pregunta", "preguntas"))\(t.hecho ? ", hecho" : "")" : "Sin test")
            HStack(spacing: 8) { if cursos { Button("Añadir archivos…") { C.anade(t) }.buttonStyle(Boton()); Button(t.preguntas > 0 ? "Editar test" : "Crear test") { C.test(t, .editar) }.buttonStyle(Boton()) }
                if t.preguntas > 0 { Button(t.hecho ? "Ver mi resultado" : "Hacer el test") { C.test(t, .hacer) }.buttonStyle(Boton(lleno: !t.hecho)); if C.acc?.notas == true { Button("Ver resultados de los alumnos") { C.abreNotas(t) }.buttonStyle(Boton()) }; if cursos { Button("Borrar test…") { C.borraTest(t) }.buttonStyle(Boton(rojo: true)) } } }
        }.frame(maxWidth: 860*ESC, alignment: .leading).padding(.top, 4) }
    func leido(_ t: Tema, _ a: Material) -> some View { HStack(alignment: .top, spacing: 16) { LINEA.frame(width: 3); VStack(alignment: .leading, spacing: 8) { switch C.apuntes[a.id] { case .listo(let l)?: VistaApuntes(l: l); case .mal(let e)?: Text(e).foregroundColor(ROJO).fixedSize(horizontal: false, vertical: true); Button("Volver a probar") { C.lee(t, a) }.buttonStyle(Boton()); default: gris("Cargando los apuntes…") } }.padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading) }.fixedSize(horizontal: false, vertical: true).padding(.bottom, 10).onAppear { if C.apuntes[a.id] == nil { C.lee(t, a) } } }
    func cabeza(_ t: String) -> some View { HStack { titulo(t); Spacer(); Button("Volver al mes") { C.vuelve() }.buttonStyle(Boton()) } }
    @ViewBuilder var editor: some View { cabeza("Test de «\(C.tema?.titulo ?? "")»"); gris("Escribe las preguntas y marca la respuesta correcta de cada una.")
        ForEach($C.borrador) { $q in let n = (C.borrador.firstIndex { $0.id == q.id } ?? 0) + 1
            VStack(alignment: .leading, spacing: 8) { LINEA.frame(height: 1); Text("Pregunta \(n)").fontWeight(.semibold); TextField("Pregunta", text: $q.p, axis: .vertical).lineLimit(2...6).textFieldStyle(.roundedBorder).accessibilityLabel("Pregunta \(n)")
                ForEach(q.r.indices, id: \.self) { j in HStack(spacing: 10) { Button { q.ok = j } label: { Image(systemName: q.ok == j ? "largecircle.fill.circle" : "circle").font(.system(size: 16*ESC)).foregroundColor(q.ok == j ? AZUL : GRIS) }.buttonStyle(.plain).accessibilityLabel("La respuesta \(j+1) es la correcta").accessibilityAddTraits(q.ok == j ? .isSelected : [])
                    TextField("Respuesta \(j+1)", text: Binding(get: { q.r.indices.contains(j) ? q.r[j] : "" }, set: { if q.r.indices.contains(j) { q.r[j] = $0 } })).textFieldStyle(.roundedBorder)
                    if q.r.count > 2 { Button("Quitar") { q.r.remove(at: j); q.ok = q.ok == j ? -1 : q.ok > j ? q.ok-1 : q.ok }.buttonStyle(Enlace()) } } }
                HStack(spacing: 16) { if q.r.count < 6 { Button("Añadir respuesta") { q.r.append("") }.buttonStyle(Enlace()) }; Button("Quitar pregunta") { let i = q.id; C.borrador.removeAll { $0.id == i } }.buttonStyle(Enlace()) } }.frame(maxWidth: 760*ESC, alignment: .leading) }
        HStack(spacing: 8) { Button("Añadir pregunta") { C.borrador.append(Borrador()) }.buttonStyle(Boton()); Button(C.borrador.isEmpty ? "Guardar sin test" : "Guardar test") { C.guardaTest() }.buttonStyle(Boton(lleno: true)) } }
    @ViewBuilder var hoja: some View { let ya = C.modo == .hecho, S = C.examen.soluciones ?? []; cabeza("Test de «\(C.tema?.titulo ?? "")»")
        if ya { let b = zip(S, C.marcadas).filter { $0 == $1 }.count; Text("Nota: \(decimal(10*Double(b)/Double(max(1, S.count)))). Has acertado \(b) de \(S.count).").font(.system(size: 16*ESC, weight: .semibold)).foregroundColor(AZUL) } else { gris("Se puede hacer una sola vez. Al enviarlo verás qué has acertado.") }
        preguntas(C.examen.preguntas, S, C.marcadas, ya, "Tu respuesta")
        if !ya { Button("Enviar respuestas") { C.envia() }.buttonStyle(Boton(lleno: true)) } }
    /// Las respuestas de una persona: las propias, al hacer el test o después, o las de otra desde los resultados
    func preguntas(_ l: [Pregunta], _ S: [Int], _ M: [Int?], _ ya: Bool, _ suya: String) -> some View {
        ForEach(l.indices, id: \.self) { i in let q = l[i]
            VStack(alignment: .leading, spacing: 4) { LINEA.frame(height: 1).padding(.bottom, 6); Text("\(i+1). \(q.p)").fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                ForEach(q.r.indices, id: \.self) { j in let m = M.indices.contains(i) && M[i] == j, bien = ya && S.indices.contains(i) && S[i] == j, mal = ya && m && !bien
                    Button { if !ya, C.marcadas.indices.contains(i) { C.marcadas[i] = j } } label: { HStack(spacing: 10) { (bien ? AZUL : mal ? NARANJA : .clear).frame(width: 4); Image(systemName: m ? "largecircle.fill.circle" : "circle").font(.system(size: 16*ESC)).foregroundColor(m ? AZUL : GRIS); Text(q.r[j]).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).padding(.vertical, 7*ESC); Spacer(); if bien || mal { Text(bien ? "Correcta" : suya).font(.system(size: 12*ESC, weight: .semibold)).foregroundColor(bien ? AZUL : Color(0xa34a00)).padding(.trailing, 10) } }.background(bien ? HIELO : .clear).fixedSize(horizontal: false, vertical: true).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(m ? .isSelected : []) } }.frame(maxWidth: 760*ESC, alignment: .leading) } }
    @ViewBuilder var detalle: some View { if let (g, x) = C.mirando { HStack { titulo("Test de «\(g.tema.titulo)»"); Spacer(); Button("Volver a los resultados") { C.mirando = nil; C.modo = .notas }.buttonStyle(Boton()) }; gris("Respuestas de \(x.correo), el \(diaDe(x.fecha))")
        Text("Nota: \(decimal(x.nota)). Ha acertado \(x.aciertos) de \(x.total).").font(.system(size: 16*ESC, weight: .semibold)).foregroundColor(AZUL); preguntas(g.preguntas, g.soluciones, x.respuestas, true, "Su respuesta") } }
    func rotulos(_ l: [String]) -> some View { GridRow { ForEach(l, id: \.self) { Text($0).font(.system(size: 12*ESC, weight: .semibold)).foregroundColor(GRIS) } } }
    @ViewBuilder func lista(_ g: Grupo) -> some View { if g.lista.isEmpty { gris("Todavía no lo ha hecho nadie.") } else {
        Grid(alignment: .leading, horizontalSpacing: 28*ESC, verticalSpacing: 8*ESC) { rotulos(["Persona", "Fecha", "Aciertos", "Nota", ""]); ForEach(g.lista) { x in LINEA.frame(height: 1).gridCellUnsizedAxes(.horizontal); GridRow { Text(x.correo).textSelection(.enabled); Text(diaDe(x.fecha)); Text("\(x.aciertos) de \(x.total)"); Text(decimal(x.nota)); Button("Ver respuestas") { C.mirando = (g, x); C.modo = .detalle }.buttonStyle(Enlace()) } } } } }
    @ViewBuilder var notas: some View { let hay = C.notas.contains { !$0.lista.isEmpty }, pdf = Button("Exportar en PDF…") { C.exporta() }.buttonStyle(Boton(lleno: true))
        if let t = C.tema { cabeza("Resultados de «\(t.titulo)»"); ForEach(C.notas, content: lista); if hay { HStack(spacing: 8) { pdf; if C.acc?.admin == true { Button("Borrar las respuestas…") { C.reinicia() }.buttonStyle(Boton(rojo: true)) } } } }
        else { cabeza("Resultados de \(String(C.anio))"); if !hay { gris("Todavía nadie ha hecho ningún test de \(String(C.anio)).") } else { pdf; titulo("Resumen por persona").padding(.top, 8); let R = resumenNotas(C.notas)
            Grid(alignment: .leading, horizontalSpacing: 28*ESC, verticalSpacing: 8*ESC) { rotulos(["Persona", "Test hechos", "Nota media"]); ForEach(R.indices, id: \.self) { i in LINEA.frame(height: 1).gridCellUnsizedAxes(.horizontal); GridRow { Text(R[i].correo).textSelection(.enabled); Text("\(R[i].hechos) de \(C.notas.count)"); Text(decimal(R[i].media)) } } }
            ForEach(C.notas) { g in HStack(alignment: .firstTextBaseline, spacing: 8) { titulo(g.tema.titulo); Text(MES[Int(g.tema.mes.suffix(2)) ?? 1]).foregroundColor(GRIS) }.padding(.top, 12); lista(g) } } } }
}

struct VistaAdmin: View { @ObservedObject var C = Centro.uno; var manda: Bool { C.acc?.admin == true }
    var body: some View { Marco(t: "Administración", p: manda ? "Permisos de cada persona y copia de los partes." : "Permisos de cada persona.") { EmptyView() } dentro: { if C.limpiando { limpieza } else { ScrollView { if manda ? C.estado != nil : !C.gente.isEmpty { VStack(alignment: .leading, spacing: 10) {
        titulo("Quién puede entrar"); gris("Aquí sale cada persona después de entrar por primera vez en la aplicación. Las cuentas nuevas se crean en Firebase."); if manda { gris("«Dar permisos» deja que esa persona cambie las otras cuatro casillas a los demás. No puede tocar las suyas, ni las tuyas, ni nombrar a otra.") }; personas
        if let e = C.estado {
        titulo("Copia de los partes y el histórico").padding(.top, 16); copia(e)
        titulo("Espacio").padding(.top, 16); gris("Firebase guarda \(tamano(e.formacion + e.partes)) de \(tamano(Nube.CUPO)): \(tamano(e.partes)) de la copia y \(tamano(e.formacion)) de formación."); if C.lleno != nil { Text("Se está llenando: conviene borrar algo.").fontWeight(.semibold).foregroundColor(Color(0xa34a00)) }; Button("Elegir qué borrar…") { C.abreLimpieza() }.buttonStyle(Boton()) }
    }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14).padding(.bottom, 24) } } } } }
    /// Qué ocupa cada cosa y qué se borra. Lo que se enseña es lo que ocupa en Firebase, un tercio más que el archivo
    var limpieza: some View { let A = C.temas.flatMap { t in t.archivos.map { (t, $0) } }.sorted { $0.1.bytes > $1.1.bytes }, K = C.copias.sorted { $0.bytes > $1.bytes }, e = C.estado ?? EstadoCopia(), o = { (b: Int) in Int((Double(b)*1.34).rounded()) }
        let suma = A.reduce(0) { C.sobran.contains(.archivo($1.0.id, $1.1.id)) ? $0 + o($1.1.bytes) : $0 } + K.reduce(0) { C.sobran.contains(.copia($1.uid, $1.idc)) ? $0 + o($1.bytes) : $0 }
        return VStack(alignment: .leading, spacing: 0) { ScrollView { VStack(alignment: .leading, spacing: 10) {
            HStack { titulo("Elegir qué borrar"); Spacer(); Button("Volver a Administración") { C.dejaLimpieza() }.buttonStyle(Boton()) }; gris("Firebase guarda \(tamano(e.formacion + e.partes)) de \(tamano(Nube.CUPO)). Marca lo que quieras borrar; lo demás se queda.")
            titulo("Material de formación").padding(.top, 12)
            if A.isEmpty { gris("No hay archivos subidos.") } else { Grid(alignment: .leading, horizontalSpacing: 24*ESC, verticalSpacing: 8*ESC) { cabecera(["", "Archivo", "Tema", "Mes", "Ocupa"]); ForEach(A, id: \.1.id) { t, a in raya; GridRow { marca(.archivo(t.id, a.id), a.nombre); Text(a.nombre).lineLimit(1).truncationMode(.middle).help(a.nombre); Text(t.titulo).lineLimit(1).help(t.titulo); Text("\(MES[Int(t.mes.suffix(2)) ?? 1]) de \(t.mes.prefix(4))"); Text(tamano(o(a.bytes))) } } } }
            titulo("Copia de los partes y el histórico").padding(.top, 12)
            if !e.activa { gris("La copia no está activada.") } else if !e.clave { gris("Para ver y borrar las copias, escribe antes la clave en Administración.") } else if K.isEmpty { gris("No hay ninguna copia subida.") } else { gris("Si dos copias tienen los mismos partes, solo se libera su espacio al borrar las dos.")
                Grid(alignment: .leading, horizontalSpacing: 24*ESC, verticalSpacing: 8*ESC) { cabecera(["", "Copia", "De", "Fecha", "Ocupa"]); ForEach(K) { c in let n = c.m?.nombre ?? "No se puede abrir con tu clave"; raya; GridRow { marca(.copia(c.uid, c.idc), n); Text(n).lineLimit(1).truncationMode(.middle); Text(c.correo).lineLimit(1).truncationMode(.middle); Text(fecha(c)); Text(c.m == nil ? "" : tamano(o(c.bytes))) } } } }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 14).padding(.trailing, 12) }
            LINEA.frame(height: 1); HStack(spacing: 12) { Button("Borrar lo elegido…") { C.borraElegido() }.buttonStyle(Boton(rojo: true)).disabled(C.sobran.isEmpty); Text(C.sobran.isEmpty ? "No has elegido nada." : "Elegido: \(plural(C.sobran.count, "elemento", "elementos")), \(tamano(suma)).") }.padding(.vertical, 12) } }
    func marca(_ s: Sobra, _ n: String) -> some View { Toggle("", isOn: Binding(get: { C.sobran.contains(s) }, set: { if $0 { C.sobran.insert(s) } else { C.sobran.remove(s) } })).toggleStyle(.checkbox).labelsHidden().accessibilityLabel("Borrar \(n)") }
    func fecha(_ c: Copia) -> String { c.m.map { $0.fecha.prefix(10).split(separator: "-").reversed().joined(separator: "/") } ?? "" }
    func cabecera(_ l: [String]) -> some View { GridRow { ForEach(l, id: \.self) { Text($0).font(.system(size: 12*ESC, weight: .semibold)).foregroundColor(GRIS) } } }
    var raya: some View { LINEA.frame(height: 1).gridCellUnsizedAxes(.horizontal) }
    var personas: some View { Grid(alignment: .leading, horizontalSpacing: 20*ESC, verticalSpacing: 8*ESC) { cabecera(["Persona", "Última vez", "Partes y memoria", "Formación", "Subir cursos", "Ver notas"] + (manda ? ["Dar permisos", ""] : [""]))
        ForEach(C.gente) { p in raya; GridRow { Text(p.correo).lineLimit(1).truncationMode(.middle).help(p.correo).frame(minWidth: 190*ESC, alignment: .leading); Text(p.visto.map(diaDe) ?? "")
            let fijo = p.admin || p.yo && manda ? "Administrador, con acceso a todo" : manda ? "" : p.yo ? "Tu cuenta. Tus permisos los cambia el administrador" : p.gestor ? "También da permisos. Los suyos los cambia el administrador" : ""
            if !fijo.isEmpty { Text(fijo).gridCellColumns(manda ? 6 : 5) } else { casilla(p, \.partes, "Partes y memoria"); casilla(p, \.formacion, "Formación"); casilla(p, \.cursos, "Subir cursos"); casilla(p, \.notas, "Ver notas"); if manda { casilla(p, \.gestor, "Dar permisos") }
                Button("Quitar todo") { var q = p; q.partes = false; q.formacion = false; q.cursos = false; q.notas = false; q.gestor = false; C.pon(q) }.buttonStyle(Enlace()).disabled(!p.algo) } } } } }
    func casilla(_ p: Persona, _ k: WritableKeyPath<Persona, Bool>, _ t: String) -> some View { Toggle("", isOn: Binding(get: { p[keyPath: k] }, set: { var q = p; q[keyPath: k] = $0; C.pon(q) })).toggleStyle(.checkbox).labelsHidden().accessibilityLabel("\(t): \(p.correo)") }
    @ViewBuilder func copia(_ e: EstadoCopia) -> some View {
        if !e.activa { gris("Sin activar: los partes y el histórico no salen de cada ordenador. Si la activas, se cifran antes de subirlos y solo se pueden abrir con una clave que tendrás tú. Ni Google ni los demás usuarios pueden leerlos."); gris("Llevan datos personales y de salud. Antes de activarla, confirma con la agrupación o el ayuntamiento que se pueden guardar en Firebase."); Button("Activar la copia…") { C.activa() }.buttonStyle(Boton()) }
        else if !e.clave { gris("La copia está activada. Para verla en este ordenador, escribe la clave que apuntaste al activarla."); Linea(hueco: "Clave de la copia", boton: "Abrir la copia") { C.mete($0) } }
        else { gris("Activada. Cada ordenador sube lo suyo al entrar y al añadir una carpeta o un histórico."); if C.copias.isEmpty { gris("Todavía no se ha subido nada.") } else { Grid(alignment: .leading, horizontalSpacing: 28*ESC, verticalSpacing: 8*ESC) { cabecera(["Copia", "De", "Fecha", ""])
                ForEach(C.copias) { c in raya; GridRow { VStack(alignment: .leading, spacing: 1) { Text(c.m?.nombre ?? "No se puede abrir con tu clave").fontWeight(.semibold); if let m = c.m { Text(m.tipo == "historico" ? "Histórico, \(tamano(c.bytes))" : "Partes de \(String(m.anio ?? 0)), \(plural(m.archivos.count, "archivo", "archivos")), \(tamano(c.bytes))").font(.system(size: 12*ESC)).foregroundColor(GRIS) } }; Text(c.correo).lineLimit(1).truncationMode(.middle); Text(c.m.map { $0.fecha.prefix(10).split(separator: "-").reversed().joined(separator: "/") } ?? "")
                    HStack(spacing: 14) { if c.m != nil { Button("Descargar…") { C.baja(c) }.buttonStyle(Enlace()) }; Button("Borrar…") { C.borra(c) }.buttonStyle(Enlace()) } } } } }; Button("Ver la clave…") { C.verClave() }.buttonStyle(Boton()) } }
}

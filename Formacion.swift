import SwiftUI
import UniformTypeIdentifiers

// Centro de formación y administración: lo que se ve (en Windows, windows/formacion.js; los textos, iguales). Los datos los lleva Nube.swift
@MainActor final class Centro: ObservableObject {
    static let uno = Centro()
    enum Donde { case inicio, formacion, admin }
    enum Modo { case mes, editar, hacer, hecho, notas }
    struct Duda: Identifiable { let id = UUID(); var t: String, p: String, b: String, f: () -> Void }
    @Published var acc: Acceso?      // nil: todavía sin comprobar
    @Published var donde = Donde.inicio
    @Published var temas: [Tema] = []; @Published var anio = 0; @Published var mes = ""; @Published var tema: Tema?; @Published var modo = Modo.mes; @Published var borrador: [Borrador] = []; @Published var marcadas: [Int?] = []; @Published var examen = Examen(); @Published var notas: [Resultado] = []
    @Published var gente: [Persona] = []; @Published var estado: EstadoCopia?; @Published var copias: [Copia] = []
    @Published var aviso = ""; @Published var mal = false; @Published var espera = false; @Published var subiendo = ""; @Published var duda: Duda?; @Published var clave: String?
    let nube = Nube(Cerrojo.uno.cuenta); private var original: [Borrador] = [], de: String?, turno = 0
    // los paneles del sistema; las pruebas ponen los suyos
    var eligeArchivos: () -> [URL] = { let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = false; p.allowedContentTypes = Nube.EXTENSIONES.compactMap { UTType(filenameExtension: $0) }; p.prompt = "Subir"; return p.runModal() == .OK ? p.urls : [] }
    var eligeCarpeta: () -> URL? = { let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.message = "Elige dónde guardar la copia."; p.prompt = "Guardar aquí"; return p.runModal() == .OK ? p.url : nil }
    var abre: (URL) -> Bool = { NSWorkspace.shared.open($0) }

    func dice(_ t: String, _ m: Bool = false) { aviso = t; mal = m }
    /// Una cosa cada vez: mientras se espera, los botones de esa pantalla no hacen nada y la aplicación no se bloquea
    func haz(_ t: String, _ f: @escaping @MainActor () async throws -> String) { Task { await hazlo(t, f) } }
    func hazlo(_ t: String, _ f: @MainActor () async throws -> String) async { guard !espera else { return }; let n = turno; espera = true; Cerrojo.uno.ocupada = true; dice(t); defer { espera = false; Cerrojo.uno.ocupada = false }
        do { let r = try await f(); if n == turno { dice(r) } } catch { if n == turno { dice(error.localizedDescription, true) } } }
    /// Al entrar, cada hora y al pulsar «Volver a comprobar»
    func comprueba() async { let u = Cerrojo.uno.uid; if de != u { limpia(); acc = nil; donde = .inicio; subiendo = ""; de = u }; let r = await nube.acceso(); guard Cerrojo.uno.paso == .abierta, Cerrojo.uno.uid == u else { return }
        acc = r; if donde == .formacion && !r.formacion || donde == .admin && !r.admin { limpia(); donde = .inicio }; copia() }
    func copia() { guard acc?.partes == true else { return }; let n = nube
        Task { do { while try await n.sincroniza({ k, t in Task { @MainActor in Centro.uno.subiendo = k < t ? "Subiendo la copia cifrada: \(k) de \(t)" : "" } }) { try await Task.sleep(nanoseconds: 3_000_000_000) }; subiendo = "" } catch { subiendo = "La copia cifrada no se ha completado. \(error.localizedDescription)" } } }
    func limpia() { turno += 1; temas = []; tema = nil; modo = .mes; anio = 0; mes = ""; borrador = []; original = []; marcadas = []; examen = Examen(); notas = []; gente = []; estado = nil; copias = []; clave = nil; duda = nil; dice("") }
    func cierraDialogos() { duda = nil; clave = nil }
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
    func test(_ x: Tema, _ m: Modo) { haz("Abriendo…") { var m = m
        if m == .notas { self.notas = try await self.nube.resultados(x.id) } else { let e = try await self.nube.test(x.id); if m == .editar && e.bloqueado { throw Fallo("Ya hay quien ha hecho este test. Para cambiarlo, el administrador tiene que borrar antes las respuestas, en «Resultados».") }; if m == .hacer && e.respuestas != nil { m = .hecho }
            self.examen = e; self.borrador = e.preguntas.enumerated().map { i, q in Borrador(p: q.p, r: q.r, ok: e.soluciones.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? -1) }; if m == .editar && self.borrador.isEmpty { self.borrador = [Borrador()] }; self.original = self.borrador; self.marcadas = m == .hecho ? e.respuestas! : e.preguntas.map { _ in nil } }
        self.tema = x; self.modo = m; return "" } }
    func guardaTest() { guard let x = tema else { return }; haz("Guardando…") { try await self.nube.guardaTest(x.id, self.borrador); self.modo = .mes; self.tema = nil; try await self.carga(); return "Test guardado." } }
    func envia() { guard let x = tema else { return }; let r = marcadas.compactMap { $0 }, n = marcadas.count - r.count; if n > 0 { return dice("Te \(n == 1 ? "falta 1 pregunta" : "faltan \(n) preguntas") por contestar.", true) }
        haz("Enviando…") { self.examen = try await self.nube.enviaTest(x.id, r); self.marcadas = self.examen.respuestas ?? r; self.modo = .hecho; try await self.carga(); return "" } }
    func reinicia() { guard let x = tema else { return }; duda = Duda(t: "¿Borrar las respuestas de este test?", p: "Todos podrán volver a hacerlo y el test se podrá cambiar. Las notas actuales se pierden.", b: "Borrar") { self.haz("Borrando…") { try await self.nube.reinicia(x.id); self.modo = .mes; self.tema = nil; try await self.carga(); return "Respuestas borradas." } } }

    // MARK: administración
    func abreAdmin() { guard donde != .admin else { return }; sal { self.limpia(); self.donde = .admin; self.haz("Cargando…") { try await self.cargaAdmin(); return "" } } }
    func cargaAdmin() async throws { let g = try await nube.gente(), e = try await nube.copia(), c = e.clave ? try await nube.copias() : []; if donde == .admin { gente = g; estado = e; copias = c } }
    func pon(_ p: Persona) { haz("Guardando…") { try await self.nube.ponAcceso(p); if let i = self.gente.firstIndex(where: { $0.id == p.id }) { self.gente[i] = p }; return "Guardado: \(p.correo)." } }
    func activa() { duda = Duda(t: "¿Activar la copia en Firebase?", p: "Desde ahora se subirán cifrados los partes y el histórico de todos los que tengan permiso de partes. Verás una clave: apúntala, porque sin ella la copia no se puede abrir.", b: "Activar") { self.haz("Activando…") { let k = try await self.nube.activaCopia(); self.clave = k; try await self.cargaAdmin(); self.copia(); return "" } } }
    func mete(_ k: String) { haz("Comprobando…") { try await self.nube.meteClave(k); try await self.cargaAdmin(); return "" } }
    func verClave() { do { clave = try nube.verClave() } catch { dice(error.localizedDescription, true) } }
    func baja(_ c: Copia) { guard let d = eligeCarpeta() else { return }; haz("Descargando…") { let u = try await self.nube.bajaCopia(c, d) { k, t in Task { @MainActor in if Centro.uno.espera { Centro.uno.dice("Descargando… \(k) de \(t)") } } }; return "Guardada en \(u.path)" } }
    func borra(_ c: Copia) { duda = Duda(t: "¿Borrar la copia de «\(c.m?.nombre ?? "esta carpeta")»?", p: "Se borra de Firebase y no se puede recuperar desde ahí. Lo que haya en cada ordenador no se toca.", b: "Borrar") { self.haz("Borrando…") { try await self.nube.borraCopia(c); try await self.cargaAdmin(); return "" } } }
}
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
            HStack(spacing: 16) { Logo(alto: 64); VStack(alignment: .leading, spacing: 3) { Text(t).font(.system(size: 22*ESC, weight: .bold)).foregroundColor(AZUL); Text(p).foregroundColor(GRIS) }; Spacer(); extra; Button("Volver al inicio") { C.inicio() }.buttonStyle(Boton()).disabled(C.espera) }.padding(.bottom, 12)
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
                ScrollView { VStack(alignment: .leading, spacing: 14) { switch C.modo { case .mes: temas; case .editar: editor; case .hacer, .hecho: hoja; case .notas: notas } }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14).padding(.bottom, 24).padding(.trailing, 12) }.id("\(C.modo)\(C.mes)") } } } }
    func mes(_ m: Int) -> some View { let k = String(format: "%d-%02d", C.anio, m), l = C.temas.filter { $0.mes == k }, pend = l.filter { $0.preguntas > 0 && !$0.hecho }.count, si = k == C.mes
        return Button { C.ponMes(k) } label: { HStack(spacing: 0) { (si ? NARANJA : .clear).frame(width: 4); VStack(alignment: .leading, spacing: 1) { Text(MES[m]).fontWeight(l.isEmpty && !si ? .regular : .semibold).foregroundColor(si ? AZUL : l.isEmpty ? GRIS : TINTA); if !l.isEmpty { Text(plural(l.count, "tema", "temas") + (pend > 0 ? ", \(plural(pend, "test pendiente", "test pendientes"))" : "")).font(.system(size: 12*ESC)).foregroundColor(GRIS) } }.padding(.horizontal, 12).padding(.vertical, 7*ESC); Spacer(minLength: 0) }.background(si ? HIELO : .clear).fixedSize(horizontal: false, vertical: true).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(si ? .isSelected : []) }
    @ViewBuilder var temas: some View { let l = C.temas.filter { $0.mes == C.mes }
        titulo("\(MES[Int(C.mes.suffix(2)) ?? 1]) de \(C.mes.prefix(4))"); if cursos { Linea(hueco: "Nombre del tema nuevo", boton: "Añadir tema") { C.creaTema($0) } }
        if l.isEmpty { gris(cursos ? "Todavía no hay temas en este mes. Añade el primero y sube después su material." : "Todavía no hay material en este mes.") }; ForEach(l, content: tema) }
    func tema(_ t: Tema) -> some View {
        VStack(alignment: .leading, spacing: 8) { LINEA.frame(height: 1).padding(.bottom, 4)
            if nombre == t.id { Linea(hueco: "Nombre del tema", boton: "Guardar", t: t.titulo, cancela: { nombre = nil }) { nombre = nil; C.cambiaTema(t, $0) } } else { HStack(spacing: 16) { Text(t.titulo).font(.system(size: 16*ESC, weight: .semibold)).fixedSize(horizontal: false, vertical: true); Spacer(); if cursos { Button("Cambiar nombre") { nombre = t.id }.buttonStyle(Enlace()); Button("Borrar tema") { C.borraTema(t) }.buttonStyle(Enlace()) } } }
            if t.archivos.isEmpty { gris("Sin material todavía.") }
            ForEach(t.archivos) { a in HStack(spacing: 10) { Button(a.nombre) { C.ve(t, a) }.buttonStyle(Enlace()).multilineTextAlignment(.leading); Text(tamano(a.bytes)).font(.system(size: 12*ESC)).foregroundColor(GRIS); Spacer(); if cursos { Button("Quitar") { C.quita(t, a) }.buttonStyle(Enlace()) } } }
            gris(t.preguntas > 0 ? "Test de \(plural(t.preguntas, "pregunta", "preguntas"))\(t.hecho ? ", hecho" : "")" : "Sin test")
            HStack(spacing: 8) { if cursos { Button("Añadir archivos…") { C.anade(t) }.buttonStyle(Boton()); Button(t.preguntas > 0 ? "Editar test" : "Crear test") { C.test(t, .editar) }.buttonStyle(Boton()) }
                if t.preguntas > 0 { Button(t.hecho ? "Ver mi resultado" : "Hacer el test") { C.test(t, .hacer) }.buttonStyle(Boton(lleno: !t.hecho)); if C.acc?.admin == true { Button("Resultados") { C.test(t, .notas) }.buttonStyle(Boton()) } } }
        }.frame(maxWidth: 860*ESC, alignment: .leading).padding(.top, 4) }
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
        ForEach(C.examen.preguntas.indices, id: \.self) { i in let q = C.examen.preguntas[i]
            VStack(alignment: .leading, spacing: 4) { LINEA.frame(height: 1).padding(.bottom, 6); Text("\(i+1). \(q.p)").fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                ForEach(q.r.indices, id: \.self) { j in let m = C.marcadas.indices.contains(i) && C.marcadas[i] == j, bien = ya && S.indices.contains(i) && S[i] == j, mal = ya && m && !bien
                    Button { if !ya, C.marcadas.indices.contains(i) { C.marcadas[i] = j } } label: { HStack(spacing: 10) { (bien ? AZUL : mal ? NARANJA : .clear).frame(width: 4); Image(systemName: m ? "largecircle.fill.circle" : "circle").font(.system(size: 16*ESC)).foregroundColor(m ? AZUL : GRIS); Text(q.r[j]).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).padding(.vertical, 7*ESC); Spacer(); if bien || mal { Text(bien ? "Correcta" : "Tu respuesta").font(.system(size: 12*ESC, weight: .semibold)).foregroundColor(bien ? AZUL : Color(0xa34a00)).padding(.trailing, 10) } }.background(bien ? HIELO : .clear).fixedSize(horizontal: false, vertical: true).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(m ? .isSelected : []) } }.frame(maxWidth: 760*ESC, alignment: .leading) }
        if !ya { Button("Enviar respuestas") { C.envia() }.buttonStyle(Boton(lleno: true)) } }
    @ViewBuilder var notas: some View { cabeza("Resultados de «\(C.tema?.titulo ?? "")»")
        if C.notas.isEmpty { gris("Todavía no lo ha hecho nadie.") } else {
            Grid(alignment: .leading, horizontalSpacing: 28*ESC, verticalSpacing: 8*ESC) { GridRow { ForEach(["Persona", "Fecha", "Aciertos", "Nota"], id: \.self) { Text($0).font(.system(size: 12*ESC, weight: .semibold)).foregroundColor(GRIS) } }; ForEach(C.notas) { x in LINEA.frame(height: 1).gridCellUnsizedAxes(.horizontal); GridRow { Text(x.correo); Text(diaDe(x.fecha)); Text("\(x.aciertos) de \(x.total)"); Text(decimal(10*Double(x.aciertos)/Double(max(1, x.total)))) } } }
            Button("Borrar las respuestas…") { C.reinicia() }.buttonStyle(Boton(rojo: true)) } }
}

struct VistaAdmin: View { @ObservedObject var C = Centro.uno
    var body: some View { Marco(t: "Administración", p: "Permisos de cada persona y copia de los partes.") { EmptyView() } dentro: { ScrollView { if let e = C.estado { VStack(alignment: .leading, spacing: 10) {
        titulo("Quién puede entrar"); gris("Aquí sale cada persona después de entrar por primera vez en la aplicación. Las cuentas nuevas se crean en Firebase."); personas
        titulo("Copia de los partes y el histórico").padding(.top, 16); copia(e)
        titulo("Espacio").padding(.top, 16); gris("Firebase guarda \(tamano(e.formacion + e.partes)) de \(tamano(Nube.CUPO)): \(tamano(e.partes)) de la copia y \(tamano(e.formacion)) de formación.")
    }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14).padding(.bottom, 24) } } } }
    func cabecera(_ l: [String]) -> some View { GridRow { ForEach(l, id: \.self) { Text($0).font(.system(size: 12*ESC, weight: .semibold)).foregroundColor(GRIS) } } }
    var raya: some View { LINEA.frame(height: 1).gridCellUnsizedAxes(.horizontal) }
    var personas: some View { Grid(alignment: .leading, horizontalSpacing: 28*ESC, verticalSpacing: 8*ESC) { cabecera(["Persona", "Última vez", "Partes y memoria", "Formación", "Subir cursos", ""])
        ForEach(C.gente) { p in raya; GridRow { Text(p.correo).lineLimit(1).truncationMode(.middle).help(p.correo); Text(p.visto.map(diaDe) ?? "")
            if p.yo { Text("Administrador, con acceso a todo").gridCellColumns(4) } else { casilla(p, \.partes, "Partes y memoria"); casilla(p, \.formacion, "Formación"); casilla(p, \.cursos, "Subir cursos")
                Button("Quitar todo") { var q = p; q.partes = false; q.formacion = false; q.cursos = false; C.pon(q) }.buttonStyle(Enlace()).disabled(!p.partes && !p.formacion && !p.cursos) } } } } }
    func casilla(_ p: Persona, _ k: WritableKeyPath<Persona, Bool>, _ t: String) -> some View { Toggle("", isOn: Binding(get: { p[keyPath: k] }, set: { var q = p; q[keyPath: k] = $0; C.pon(q) })).toggleStyle(.checkbox).labelsHidden().accessibilityLabel("\(t): \(p.correo)") }
    @ViewBuilder func copia(_ e: EstadoCopia) -> some View {
        if !e.activa { gris("Sin activar: los partes y el histórico no salen de cada ordenador. Si la activas, se cifran antes de subirlos y solo se pueden abrir con una clave que tendrás tú. Ni Google ni los demás usuarios pueden leerlos."); gris("Llevan datos personales y de salud. Antes de activarla, confirma con la agrupación o el ayuntamiento que se pueden guardar en Firebase."); Button("Activar la copia…") { C.activa() }.buttonStyle(Boton()) }
        else if !e.clave { gris("La copia está activada. Para verla en este ordenador, escribe la clave que apuntaste al activarla."); Linea(hueco: "Clave de la copia", boton: "Abrir la copia") { C.mete($0) } }
        else { gris("Activada. Cada ordenador sube lo suyo al entrar y al añadir una carpeta o un histórico."); if C.copias.isEmpty { gris("Todavía no se ha subido nada.") } else { Grid(alignment: .leading, horizontalSpacing: 28*ESC, verticalSpacing: 8*ESC) { cabecera(["Copia", "De", "Fecha", ""])
                ForEach(C.copias) { c in raya; GridRow { VStack(alignment: .leading, spacing: 1) { Text(c.m?.nombre ?? "No se puede abrir con tu clave").fontWeight(.semibold); if let m = c.m { Text(m.tipo == "historico" ? "Histórico, \(tamano(c.bytes))" : "Partes de \(String(m.anio ?? 0)), \(plural(m.archivos.count, "archivo", "archivos")), \(tamano(c.bytes))").font(.system(size: 12*ESC)).foregroundColor(GRIS) } }; Text(c.correo).lineLimit(1).truncationMode(.middle); Text(c.m.map { $0.fecha.prefix(10).split(separator: "-").reversed().joined(separator: "/") } ?? "")
                    HStack(spacing: 14) { if c.m != nil { Button("Descargar…") { C.baja(c) }.buttonStyle(Enlace()) }; Button("Borrar…") { C.borra(c) }.buttonStyle(Enlace()) } } } } }; Button("Ver la clave…") { C.verClave() }.buttonStyle(Boton()) } }
}

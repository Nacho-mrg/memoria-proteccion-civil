import SwiftUI

// Carpetas guardadas dentro de la aplicación y desinstalación. En Windows, lo mismo está en windows/main.js.
struct Ficha: Codable, Identifiable, Equatable { var id: String, nombre: String, anio: Int, nPDF: Int, fecha: Date, origen: String, archivos: [String]? = nil
    var nube: String? = nil, v: String? = nil, propia: Bool? = nil, shas: [String]? = nil }      // si es la de un año compartido: cuál, qué versión y si es del propio administrador (Comun.swift)
let PORTADAS: Set = ["portada.jpg", "portada.jpeg", "portada.png"]
struct Lectura: Codable { var version: String, analisis: Analisis }

enum Almacen {
    static func ruta(_ f: Ficha, _ n: String) -> String { "carpetas/\(f.id)/\(n)" }
    private static func ids() -> [String] { Array(Set((Caja.url("carpetas").flatMap { try? FileManager.default.contentsOfDirectory(atPath: $0.path) } ?? []).filter { !$0.hasPrefix(".") } + (Caja.indice() ?? []).filter { $0.hasPrefix("carpetas/") }.map { String($0.split(separator: "/")[1]) })) }
    private static func ficha(_ id: String) -> Ficha? { (try? Caja.lee("carpetas/\(id)/ficha")).flatMap { try? JSONDecoder().decode(Ficha.self, from: $0) }.flatMap { $0.id == id ? $0 : nil } }
    static func lista() -> [Ficha] { ids().compactMap(ficha).sorted { $0.fecha > $1.fecha } }
    /// Copias cuya ficha no se puede abrir: alguien las ha tocado desde fuera
    static func alteradas() -> [String] { Caja.abierta ? ids().filter { ficha($0) == nil } : [] }
    static func quitaAlteradas() { alteradas().forEach { Caja.borra("carpetas/\($0)") } }
    /// Guarda cifrados los PDF y la portada. Si esa misma carpeta ya estaba guardada, la sustituye.
    static func guarda(_ u: URL, _ A: Analisis) throws { try Caja.seguido {
        let fm = FileManager.default; var f = Ficha(id: UUID().uuidString, nombre: u.lastPathComponent, anio: A.anio, nPDF: A.nPDF, fecha: Date(), origen: u.path), l: [String] = []
        do {
            let e = fm.enumerator(atPath: u.path)
            while let r = e?.nextObject() as? String {
                if r.split(separator: "/").contains(where: { $0.hasPrefix(".") }) { continue }
                let n = r.lowercased(); guard n.hasSuffix(".pdf") || PORTADAS.contains(n) else { continue }
                let o = u.appendingPathComponent(r).resolvingSymlinksInPath(); var esDir: ObjCBool = false
                guard fm.fileExists(atPath: o.path, isDirectory: &esDir), !esDir.boolValue else { continue }
                try autoreleasepool { try Caja.escribe(ruta(f, "\(l.count)"), Data(contentsOf: o)) }; l.append(r) }
            f.archivos = l; let viejas = lista().filter { $0.origen == f.origen }
            guardaLectura(f, A); try Caja.escribe(ruta(f, "ficha"), JSONEncoder().encode(f)); viejas.forEach(quita)
        } catch { quita(f); throw error } } }
    /// Abre y comprueba todos los archivos de la copia. Si falta alguno o se ha tocado, no se usa ninguno.
    static func comprueba(_ f: Ficha) throws { let l = f.archivos ?? [], c = NSLock(); var mal = 0
        DispatchQueue.concurrentPerform(iterations: l.count) { i in autoreleasepool { if (try? Caja.lee(ruta(f, "\(i)"))) == nil { c.lock(); mal += 1; c.unlock() } } }
        if mal > 0 { throw Fallo("La copia de «\(f.nombre)» se ha modificado desde fuera de la aplicación (\(mal == 1 ? "1 archivo cambiado o borrado" : "\(mal) archivos cambiados o borrados")) y no se va a usar. Quítala y vuelve a meter la carpeta original.") } }
    static func fuentes(_ f: Ficha) -> [Fuente] { (f.archivos ?? []).enumerated().filter { $0.element.lowercased().hasSuffix(".pdf") }.map { i, r in Fuente(rel: r) { try? Caja.lee(ruta(f, "\(i)")) } } }
    static func portada(_ f: Ficha) -> Data? { (f.archivos ?? []).firstIndex { PORTADAS.contains($0.lowercased()) }.flatMap { try? Caja.lee(ruta(f, "\($0)")) } }
    /// Lo leído solo vale para la misma versión de la aplicación: si cambia, se vuelven a leer los partes
    static func lectura(_ f: Ficha) -> Analisis? {
        guard let d = try? Caja.lee(ruta(f, "lectura")), let l = try? JSONDecoder().decode(Lectura.self, from: d), l.version == VERSION else { return nil }; return l.analisis }
    static func guardaLectura(_ f: Ficha, _ A: Analisis) { if let d = try? JSONEncoder().encode(Lectura(version: VERSION, analisis: A)) { try? Caja.escribe(ruta(f, "lectura"), d) } }
    static func quita(_ f: Ficha) { Caja.borra("carpetas/\(f.id)") }
    static func ocupa() -> Int64 {
        var t: Int64 = 0; if let r = Caja.url("carpetas"), let e = FileManager.default.enumerator(at: r, includingPropertiesForKeys: [.fileSizeKey]) { for case let u as URL in e { t += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) } }; return t }
}

/// Todo lo que la aplicación y macOS guardan sobre ella en este usuario
func rastros(_ id: String) -> [URL] {
    let fm = FileManager.default, lib = fm.urls(for: .libraryDirectory, in: .userDomainMask)[0], tmp = fm.temporaryDirectory
    var r = [GUARDADO] + ["Caches/\(id)", "HTTPStorages/\(id)", "HTTPStorages/\(id).binarycookies", "WebKit/\(id)", "Preferences/\(id).plist", "Saved Application State/\(id).savedState"].map { lib.appendingPathComponent($0) }
    r += [Nube.TEMPORAL, tmp.appendingPathComponent(id), tmp.deletingLastPathComponent().appendingPathComponent("C/\(id)")]
    r += ((try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil)) ?? []).filter { d in d.lastPathComponent.hasPrefix("memoria-") && ["app.zip", "anterior.app"].contains { fm.fileExists(atPath: d.appendingPathComponent($0).path) } }
    let inf = lib.appendingPathComponent("Logs/DiagnosticReports"); r += ((try? fm.contentsOfDirectory(at: inf, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasPrefix("MemoriaPC") }
    return r }

/// Borra los datos y la propia aplicación en cuanto se cierra. No toca la carpeta original ni los Word y Excel guardados.
func desinstalar() throws {
    let fm = FileManager.default, app = Bundle.main.bundleURL
    guard let id = Bundle.main.bundleIdentifier, app.pathExtension == "app", !app.path.contains("/AppTranslocation/"), !app.path.hasPrefix("/Volumes/"), fm.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
        throw Fallo("La aplicación no puede borrarse desde donde está. Muévela a Aplicaciones, ábrela desde ahí y vuelve a intentarlo. No se ha borrado nada.") }
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.currentDirectoryURL = URL(fileURLWithPath: "/")
    p.arguments = ["-c", """
        p="$1"; id="$2"; shift 2; while kill -0 "$p" 2>/dev/null; do sleep 0.2; done; sleep 0.5
        /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$1" >/dev/null 2>&1
        /usr/bin/tccutil reset All "$id" >/dev/null 2>&1; /usr/bin/defaults delete "$id" >/dev/null 2>&1
        rm -rf "$@"; sleep 2; rm -rf "$@"
        """, "sh", "\(ProcessInfo.processInfo.processIdentifier)", id, app.path] + rastros(id).map(\.path)
    p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; try p.run(); exit(0) }

struct Ajustes: View { @ObservedObject var C = Cerrojo.uno; var cerrar: () -> Void; @State var seguro = false; @State private var cambio = false; @State private var dePin = false; @State private var hecho = ""; @State private var error = ""
    var body: some View { let n = Almacen.lista().count
        VStack(alignment: .leading, spacing: 12) {
            Logo(alto: 64)
            if !seguro {
                Text("Ajustes").font(.system(size: 17*ESC, weight: .bold))
                Text("Carpetas guardadas").font(.system(size: 13*ESC, weight: .semibold))
                Text(n == 0 ? "No hay ninguna carpeta guardada en la aplicación." : "\(plural(n, "carpeta ocupa", "carpetas ocupan")) \(ByteCountFormatter.string(fromByteCount: Almacen.ocupa(), countStyle: .file)). Puedes quitarlas de una en una desde la pantalla de inicio.").foregroundColor(GRIS).fixedSize(horizontal: false, vertical: true)
                Text("Tu cuenta").font(.system(size: 13*ESC, weight: .semibold)).padding(.top, 6)
                Text("Has entrado como \(Caja.correo). Lo que guardas en este equipo va cifrado y solo se abre con tu cuenta.").foregroundColor(GRIS).fixedSize(horizontal: false, vertical: true)
                HStack { Button("Cambiar contraseña…") { hecho = ""; dePin = false; cambio = true }.buttonStyle(Boton()); Button("Cambiar PIN…") { hecho = ""; dePin = true; cambio = true }.buttonStyle(Boton()); Button("Cerrar sesión") { C.cerrarSesion() }.buttonStyle(Boton()) }.disabled(C.ocupada)
                if !hecho.isEmpty { Text(hecho).foregroundColor(AZUL).fixedSize(horizontal: false, vertical: true) }
                Picker("Bloquear si no se usa en", selection: $C.opciones.bloqueo) { ForEach([5, 10, 15, 30, 60], id: \.self) { Text($0 == 60 ? "1 hora" : "\($0) minutos").tag($0) }; Text("Nunca").tag(0) }.frame(width: 300*ESC, alignment: .leading)
                Text("Desinstalar").font(.system(size: 13*ESC, weight: .semibold)).padding(.top, 6)
                Text("Quita la aplicación de este Mac junto con todo lo que tiene guardado dentro.").foregroundColor(GRIS)
                Button("Desinstalar la aplicación…") { seguro = true }.buttonStyle(Boton(rojo: true))
            } else {
                Text("¿Desinstalar y borrar todo?").font(.system(size: 17*ESC, weight: .bold))
                Text("Se borrará y no se podrá recuperar:").font(.system(size: 13*ESC, weight: .semibold))
                Text("• La aplicación.\n• Las copias de las carpetas guardadas dentro (\(n)) y el histórico.\n• Las cifras y los textos corregidos a mano y los avisos revisados.\n• Lo que tengan guardado las demás cuentas que usan este equipo.\n• Los ajustes y archivos temporales.").fixedSize(horizontal: false, vertical: true)
                Text("Se queda como está:").font(.system(size: 13*ESC, weight: .semibold))
                Text("• Tus carpetas originales de partes.\n• Los Word, PDF y Excel que hayas guardado y el Excel del histórico.\n• El instalador, si aún lo tienes en Descargas.").fixedSize(horizontal: false, vertical: true)
                if !error.isEmpty { Text(error).foregroundColor(ROJO).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            HStack { Spacer()
                if seguro { Button("Cancelar") { seguro = false; error = "" }.buttonStyle(Boton()).keyboardShortcut(.cancelAction); Button("Desinstalar y borrar todo") { do { try desinstalar() } catch let e { error = e.localizedDescription } }.buttonStyle(Boton(rojo: true)) }
                else { Button("Cerrar", action: cerrar).buttonStyle(Boton(lleno: true)).keyboardShortcut(.cancelAction) } }
        }.padding(20).font(.system(size: 13*ESC)).frame(width: 520*ESC, height: (seguro ? 550 : 570)*ESC).background(Color.white).foregroundColor(TINTA)
        .sheet(isPresented: $cambio) { [dePin] in Cambio(pin: dePin) { hecho = $0; cambio = false } } } }

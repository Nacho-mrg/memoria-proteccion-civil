import SwiftUI
import CryptoKit

struct Nota: Codable, Identifiable { var version: String, fecha: String, cambios: [String]; var id: String { version } }
struct Archivo: Codable { var archivo: String, sha256: String, bytes: Int }
struct Publicada: Codable { var version: String, notas: [Nota], mac: Archivo, win: Archivo }
struct Fallo: LocalizedError { var errorDescription: String?; init(_ t: String) { errorDescription = t } }
let VERSION = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
func esMayor(_ a: String, _ b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }

@MainActor final class Actualizador: ObservableObject {
    enum Paso: Equatable { case nada, buscando, alDia, hay, descargando, instalando, error(String) }
    @Published var paso = Paso.nada
    @Published var avance = 0.0
    @Published var notas: [Nota] = (try? JSONDecoder().decode([Nota].self, from: recurso("notas.json"))) ?? []
    @Published var nueva: Publicada?
    private struct Conf: Codable { var repo: String, clave: String }
    private let conf = try? JSONDecoder().decode(Conf.self, from: recurso("actualizaciones.json"))
    private func url(_ archivo: String, _ version: String? = nil) throws -> URL {
        if let p = ProcessInfo.processInfo.environment["MEMORIA_ACTUALIZACIONES"], let u = URL(string: p) { return u.appendingPathComponent(archivo) }   // pruebas
        guard let c = conf, let u = URL(string: "https://github.com/\(c.repo)/releases/" + (version.map { "download/v\($0)/" } ?? "latest/download/") + archivo) else { throw Fallo("Falta la dirección de las actualizaciones.") }
        return u }
    private func pide(_ u: URL) async throws -> Data {
        let (d, r) = try await URLSession.shared.data(for: URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20))
        if let h = r as? HTTPURLResponse, h.statusCode != 200 { throw Fallo(h.statusCode == 404 ? "Todavía no hay ninguna versión publicada." : "El servidor ha respondido con el error \(h.statusCode).") }
        return d }
    /// Solo vale lo firmado con la clave de publicación
    private func publicada() async throws -> Publicada {
        let d = try await pide(url("version.json")), f = try await pide(url("version.json.firma"))
        guard let c = conf, let k = Data(base64Encoded: c.clave), let firma = Data(base64Encoded: f), try Curve25519.Signing.PublicKey(rawRepresentation: k).isValidSignature(firma, for: d) else { throw Fallo("La actualización no lleva una firma válida y no se ha usado.") }
        return try JSONDecoder().decode(Publicada.self, from: d) }
    private func explica(_ e: Error) -> String { e is URLError ? "No se ha podido conectar. Comprueba la conexión a internet." : e.localizedDescription }
    func buscar() async {
        guard ![.buscando, .descargando, .instalando].contains(paso) else { return }
        paso = .buscando
        do { let p = try await publicada(); notas = p.notas; nueva = esMayor(p.version, VERSION) ? p : nil; paso = nueva == nil ? .alDia : .hay } catch { paso = .error(explica(error)) } }
    /// Al abrir: en silencio, sin avisar de nada si no hay conexión o ya está al día
    func hayAlAbrir() async -> Bool {
        guard paso == .nada, let p = try? await publicada(), paso == .nada, esMayor(p.version, VERSION) else { return false }
        notas = p.notas; nueva = p; paso = .hay; return true }
    func refrescarNotas() async { if let p = try? await publicada() { notas = p.notas } }
    func instalar() async {
        guard let p = nueva, paso != .descargando, paso != .instalando else { return }
        paso = .descargando; avance = 0
        let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("memoria-\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let zip = dir.appendingPathComponent("app.zip"), d = Descarga { v in Task { @MainActor in self.avance = v } }
            try await d.baja(url(p.mac.archivo, p.version), a: zip)
            let suma = SHA256.hash(data: try Data(contentsOf: zip, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
            guard suma == p.mac.sha256 else { throw Fallo("La descarga está dañada. Vuelve a intentarlo.") }
            paso = .instalando
            let sale = dir.appendingPathComponent("sale"); try orden("/usr/bin/ditto", ["-x", "-k", zip.path, sale.path])
            guard let app = try fm.contentsOfDirectory(at: sale, includingPropertiesForKeys: nil).first(where: { $0.pathExtension == "app" }), Bundle(url: app)?.bundleIdentifier == Bundle.main.bundleIdentifier else { throw Fallo("La descarga no contiene la aplicación.") }
            try orden("/usr/bin/codesign", ["--verify", "--deep", app.path])
            let aqui = Bundle.main.bundleURL, vieja = dir.appendingPathComponent("anterior.app")
            guard aqui.pathExtension == "app", !aqui.path.contains("/AppTranslocation/"), !aqui.path.hasPrefix("/Volumes/"), fm.isWritableFile(atPath: aqui.deletingLastPathComponent().path) else { throw Fallo("Mueve primero la aplicación a la carpeta Aplicaciones, ábrela desde allí y vuelve a buscar actualizaciones.") }
            try fm.moveItem(at: aqui, to: vieja)
            do { try fm.moveItem(at: app, to: aqui) } catch { try? fm.moveItem(at: vieja, to: aqui); throw error }
            let t = Process(); t.executableURL = URL(fileURLWithPath: "/bin/sh"); t.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"", "sh", "\(ProcessInfo.processInfo.processIdentifier)", aqui.path]; try t.run()
            print("instalada", p.version); exit(0)      // terminate() no cierra la aplicación mientras haya una ventana de diálogo abierta, y aquí siempre la hay
        } catch { try? fm.removeItem(at: dir); paso = .error(explica(error)) }
    }
    private func orden(_ x: String, _ a: [String]) throws { let p = Process(); p.executableURL = URL(fileURLWithPath: x); p.arguments = a; p.standardError = FileHandle.nullDevice; try p.run(); p.waitUntilExit(); if p.terminationStatus != 0 { throw Fallo("La versión descargada no se ha podido comprobar y no se ha instalado.") } }
}
final class Descarga: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let avance: (Double) -> Void; private var c: CheckedContinuation<Void, Error>?; private var destino = URL(fileURLWithPath: "/")
    init(_ a: @escaping (Double) -> Void) { avance = a }
    func baja(_ u: URL, a: URL) async throws { destino = a; let s = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil); defer { s.finishTasksAndInvalidate() }
        try await withCheckedThrowingContinuation { c = $0; s.downloadTask(with: u).resume() } }
    private func fin(_ r: Result<Void, Error>) { c?.resume(with: r); c = nil }
    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten w: Int64, totalBytesExpectedToWrite e: Int64) { if e > 0 { avance(Double(w) / Double(e)) } }
    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo l: URL) {
        if let h = t.response as? HTTPURLResponse, h.statusCode != 200 { return fin(.failure(Fallo("No se ha podido descargar (error \(h.statusCode))."))) }
        fin(Result { try FileManager.default.moveItem(at: l, to: destino) }) }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) { if let e { fin(.failure(e)) } }
}

/// La aplicación se llamaba «Memoria Protección Civil» hasta la 1.2.5 y «PC Administración» hasta la 2.1.0.1: al actualizar conserva aquel nombre de archivo, así que se cambia al abrirla
func renombrar() { let fm = FileManager.default, a = Bundle.main.bundleURL, d = a.deletingLastPathComponent(), n = d.appendingPathComponent("PC Plataforma.app")
    guard ["Memoria Protección Civil.app", "PC Administración.app"].contains(a.lastPathComponent.precomposedStringWithCanonicalMapping), !a.path.contains("/AppTranslocation/"), !a.path.hasPrefix("/Volumes/"), fm.isWritableFile(atPath: d.path), !fm.fileExists(atPath: n.path), (try? fm.moveItem(at: a, to: n)) != nil else { return }
    let t = Process(); t.executableURL = URL(fileURLWithPath: "/bin/sh"); t.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"", "sh", "\(ProcessInfo.processInfo.processIdentifier)", n.path]
    do { try t.run() } catch { try? fm.moveItem(at: n, to: a); return }; exit(0) }
/// Borra la versión anterior que quedó en la carpeta temporal tras actualizar
func limpiarRestos() { let fm = FileManager.default, t = fm.temporaryDirectory
    for d in (try? fm.contentsOfDirectory(at: t, includingPropertiesForKeys: nil)) ?? [] where d.lastPathComponent.hasPrefix("memoria-") && fm.fileExists(atPath: d.appendingPathComponent("anterior.app").path) { try? fm.removeItem(at: d) } }
struct ListaNotas: View { let notas: [Nota]
    var body: some View { ScrollView { VStack(alignment: .leading, spacing: 16) { ForEach(notas) { n in VStack(alignment: .leading, spacing: 5) {
        HStack { Text("Versión \(n.version)").font(.system(size: 13*ESC, weight: .semibold)); Text(n.fecha.split(separator: "-").reversed().joined(separator: "/")).foregroundColor(.secondary); if n.version == VERSION { Text("instalada").font(.system(size: 12*ESC)).foregroundColor(.secondary) } }
        ForEach(n.cambios, id: \.self) { Text("• " + $0).fixedSize(horizontal: false, vertical: true) } } } }.frame(maxWidth: .infinity, alignment: .leading) } } }
struct Pie: View { var esc: CGFloat = 1; var completo = false;      // completo: en la memoria, que no lleva el menú al lado
    @ObservedObject var C = Cerrojo.uno; @ObservedObject var F = Centro.uno
    @StateObject var U = Actualizador(); @State private var verNotas = false; @State private var verNueva = false
    var body: some View {
        HStack(spacing: 7) {
            Text("PC Plataforma").fontWeight(.semibold).foregroundColor(TINTA); Text("Versión \(VERSION)").foregroundColor(GRIS)
            if C.paso == .abierta, !F.subiendo.isEmpty { Text(F.subiendo).foregroundColor(GRIS).lineLimit(1).help(F.subiendo).padding(.leading, 14) }
            Spacer(minLength: 0)
            if C.paso == .abierta, let n = F.lleno { Text("\(n/1_000_000) MB de 1 GB").help("Espacio usado en Firebase").fontWeight(.semibold).foregroundColor(Color(0xa34a00)).padding(.trailing, 6) }
            if completo, C.paso == .abierta, F.acc?.gestor == true || F.acc?.altas == true { Button("Personas") { F.abreAdmin() }.padding(.trailing, 6).disabled(F.espera) }
            if C.paso == .abierta { Button(F.recargando ? "Recargando…" : "Recargar") { Task { await F.recarga() } }.padding(.trailing, 6).disabled(F.recargando || C.ocupada).help("Comprueba otra vez tus permisos y lo que hay en Firebase") }
            if completo, C.paso == .abierta { Button("Bloquear") { C.bloquear() }.padding(.trailing, 6).disabled(C.ocupada) }
            if completo { Button("Ajustes") { F.verAjustes = true }.padding(.trailing, 6).disabled(C.paso != .abierta).opacity(C.paso == .abierta ? 1 : 0.45) }
            Button("Notas de parche") { verNotas = true; Task { await U.refrescarNotas() } }
            Button("Buscar actualizaciones") { verNueva = true; Task { await U.buscar() } }.padding(.leading, 6)
        }.lineLimit(1).buttonStyle(.plain).font(.system(size: 13*ESC)).foregroundColor(AZUL).padding(.horizontal, 24).padding(.vertical, 9).overlay(alignment: .top) { LINEA.frame(height: 1) }
        .onAppear { limpiarRestos(); try? FileManager.default.removeItem(at: Nube.TEMPORAL) }.onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in try? FileManager.default.removeItem(at: Nube.TEMPORAL) }.onChange(of: C.paso) { p in if p != .abierta { F.verAjustes = false; verNotas = false } }
        .task { if await U.hayAlAbrir() { while verNotas || F.verAjustes { try? await Task.sleep(nanoseconds: 500_000_000) }; verNueva = true } }
        .sheet(isPresented: $F.verAjustes) { Ajustes { F.verAjustes = false } }
        .sheet(isPresented: $verNotas) { VStack(alignment: .leading, spacing: 14) { Logo(alto: 64); Text("Notas de parche").font(.system(size: 17*ESC, weight: .bold)); ListaNotas(notas: U.notas); HStack { Spacer(); Button("Cerrar") { verNotas = false }.keyboardShortcut(.cancelAction) } }.padding(20).font(.system(size: 13*ESC)).frame(width: 520*ESC, height: (420)*ESC) }
        .sheet(isPresented: $verNueva) { VStack(alignment: .leading, spacing: 14) { Logo(alto: 64)
            switch U.paso {
            case .nada, .buscando: Text("Buscando actualizaciones…").font(.system(size: 17*ESC, weight: .bold)); ProgressView()
            case .alDia: Text("Tienes la última versión").font(.system(size: 17*ESC, weight: .bold)); Text("La \(VERSION) es la más reciente publicada.")
            case .error(let t): Text("No se ha podido actualizar").font(.system(size: 17*ESC, weight: .bold)); Text(t).fixedSize(horizontal: false, vertical: true)
            case .hay, .descargando, .instalando:
                Text("Hay una versión nueva: \(U.nueva?.version ?? "")").font(.system(size: 17*ESC, weight: .bold)); Text("Tienes la \(VERSION). Al instalarla, la aplicación se cerrará y se volverá a abrir sola.").foregroundColor(.secondary)
                ListaNotas(notas: U.notas.filter { esMayor($0.version, VERSION) })
                if U.paso == .descargando { ProgressView(value: U.avance); Text("Descargando… \(Int(U.avance*100)) %") }
                if U.paso == .instalando { ProgressView(); Text("Instalando…") }
            }
            Spacer(minLength: 0)
            HStack { Spacer(); Button(U.paso == .hay ? "Recordármelo más tarde" : "Cerrar") { verNueva = false }.keyboardShortcut(.cancelAction).disabled(U.paso == .descargando || U.paso == .instalando)
                if U.paso == .hay { Button("Instalar ahora") { Task { await U.instalar() } }.keyboardShortcut(.defaultAction) } }
        }.padding(20).font(.system(size: 13*ESC)).frame(width: 520*ESC, height: (U.nueva == nil ? 190 : 420)*ESC) }
    }
}

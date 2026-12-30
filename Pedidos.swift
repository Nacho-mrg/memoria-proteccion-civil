import SwiftUI

// Pedidos: lo que la agrupación quiere comprar y cómo va. En Windows, windows/pedidos.js y el final de nube.js: cambiar los dos a la vez
struct Pedido: Identifiable, Equatable { var id = "", que = "", cantidad = "", nota = "", por = "", fecha = 0.0, estado = Paso.pendiente
    enum Paso: String, CaseIterable { case pendiente, aprobado, comprado, rechazado; var nombre: String { rawValue.capitalized }; var color: Estado.Clase { switch self { case .pendiente: .ojo; case .aprobado: .bien; case .comprado: .nada; case .rechazado: .mal } } } }
struct Pedidos { enum Edita { case no, nuevo, este }; var lista: [Pedido] = [], filtro: Pedido.Paso?, sel = "", edita = Edita.no
    var dentro: [Pedido] { lista.filter { filtro == nil || $0.estado == filtro } }; var visto: Pedido? { let l = dentro; return l.first { $0.id == sel } ?? l.first } }
extension Nube {
    // shortcut: se leen todos de una vez. Si algún día hay miles, separar los comprados por año
    func pedidos() async throws -> [Pedido] { let (ve, d) = try await si("pedidos"); if !ve { throw Malo(texto: mio.pedidos == true ? Self.REGLAS : Self.SIN) }
        return (d as? D ?? [:]).compactMap { i, v in guard Self.vale(i), let x = v as? D, let q = x["que"] as? String else { return nil }; return Pedido(id: i, que: q, cantidad: x["cantidad"] as? String ?? "", nota: x["nota"] as? String ?? "", por: x["por"] as? String ?? "", fecha: n(x["fecha"]) ?? 0, estado: (x["estado"] as? String).flatMap(Pedido.Paso.init) ?? .pendiente) }.sorted { $0.fecha > $1.fecha } }
    private func cambia(_ i: String, _ x: D) async throws { guard Self.vale(i) else { throw Malo(texto: "Identificador desconocido.") }; do { try await junto(Dictionary(uniqueKeysWithValues: x.map { ("pedidos/\(i)/\($0.key)", $0.value) })) } catch let e as Malo where e.negado { let (ve, y) = try await si("pedidos/\(i)"); throw Malo(texto: ve && y == nil ? "Ese pedido ya lo ha borrado otra persona. Pulsa «Recargar»." : Self.SIN) } }
    /// Sin id, uno nuevo
    func guardaPedido(_ p: Pedido) async throws -> String { func corta(_ t: String, _ n: Int) -> String { String(t.trimmingCharacters(in: .whitespacesAndNewlines).prefix(n)) }; let q = corta(p.que, 200), c = corta(p.cantidad, 100), t = corta(p.nota, 2000); if q.isEmpty { throw Malo(texto: "Escribe qué hace falta.") }
        var x: D = ["que": q, "cantidad": c.isEmpty ? NSNull() : c, "nota": t.isEmpty ? NSNull() : t]; if !p.id.isEmpty { try await cambia(p.id, x); return p.id }; let i = Self.nuevoId(); x["estado"] = "pendiente"; x["por"] = Caja.correo.lowercased(); x["fecha"] = Self.HORA
        do { try await llama("PUT", "pedidos/\(i)", x) } catch let e as Malo where e.negado && mio.pedidos == true { throw Malo(texto: Self.REGLAS) }; return i }
    func estadoPedido(_ i: String, _ e: Pedido.Paso) async throws { try await cambia(i, ["estado": e.rawValue]) }
    func borraPedido(_ i: String) async throws { guard Self.vale(i) else { throw Malo(texto: "Identificador desconocido.") }; try await llama("PUT", "pedidos/\(i)", NSNull()) }
}
extension Centro {
    func abrePedidos() { donde = .pedidos; haz("Cargando…") { try await self.cargaPedidos(); return "" } }
    func cargaPedidos() async throws { let l = try await nube.pedidos(); guard donde == .pedidos else { return }; ped.lista = l; ped.edita = .no }
    func guarda(_ p: Pedido) { if p.que.limpio.isEmpty { return dice("Escribe qué hace falta.", true) }; haz("Guardando…") { let i = try await self.nube.guardaPedido(p); if p.id.isEmpty { self.ped.filtro = nil }; self.ped.sel = i; try await self.cargaPedidos(); return p.id.isEmpty ? "Pedido añadido." : "Pedido guardado." } }
    func marca(_ p: Pedido, _ e: Pedido.Paso) { if e != p.estado { haz("Guardando…") { self.ped.sel = p.id; try await self.nube.estadoPedido(p.id, e); try await self.cargaPedidos(); return "«\(p.que)»: \(e.rawValue)." } } }
    func borra(_ p: Pedido) { duda = Duda(t: "¿Borrar «\(p.que)»?", p: "Dejará de verlo todo el mundo. No se puede recuperar.", b: "Borrar") { self.haz("Borrando…") { try await self.nube.borraPedido(p.id); try await self.cargaPedidos(); return "Pedido borrado." } } }
}
struct VistaPedidos: View { @ObservedObject var C = Centro.uno
    var body: some View { let P = C.ped, x = P.visto; Marco(t: "Pedidos") { Button { C.dice(""); C.ped.edita = .nuevo } label: { Text("Añadir pedido…").frame(maxWidth: .infinity) }.buttonStyle(Boton(lleno: true))
            VStack(alignment: .leading, spacing: 6) { HStack(spacing: 6) { filtro(nil); filtro(.pendiente) }; HStack(spacing: 6) { filtro(.aprobado); filtro(.comprado) }; filtro(.rechazado) }
        } lista: { ScrollView { VStack(alignment: .leading, spacing: 0) { ForEach(P.dentro) { p in EnLista(t: p.que, p: p.cantidad.isEmpty ? diaDe(p.fecha) : p.cantidad, si: P.edita != .nuevo && p.id == x?.id, e: p.estado.nombre, c: p.estado.color) { C.dice(""); C.ped.sel = p.id; C.ped.edita = .no } }
            if !P.lista.isEmpty && P.dentro.isEmpty { gris("No hay ninguno así.").padding(.horizontal, 16).padding(.vertical, 14) } } }
        } dentro: { Hueco { if P.edita == .nuevo { grande("Añadir un pedido"); EditaPedido(p: Pedido()) } else if let x { if P.edita == .este { grande(x.que); EditaPedido(p: x) } else { ficha(x) } } else if !C.espera { Text(P.lista.isEmpty ? "Todavía no hay pedidos" : "No hay ninguno así").font(.system(size: 16*ESC, weight: .semibold)); gris(P.lista.isEmpty ? "Apunta aquí lo que la agrupación quiere comprar. Lo verá quien tenga el permiso «Pedidos»." : "Elige otro estado a la izquierda.") } }.id("\(x?.id ?? "")\(P.edita)") } }
    func filtro(_ e: Pedido.Paso?) -> some View { let l = C.ped.lista; return Ficha2(t: "\(e.map { $0.nombre + "s" } ?? "Todos") \(l.filter { e == nil || $0.estado == e }.count)", si: C.ped.filtro == e) { C.ped.filtro = e; C.ped.edita = .no } }
    @ViewBuilder func ficha(_ x: Pedido) -> some View { grande(x.que); gris("Lo añadió \(x.por) el \(diaDe(x.fecha))")
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 12*ESC) { dato("Cantidad", x.cantidad.isEmpty ? "Sin indicar" : x.cantidad); if !x.nota.isEmpty { dato("Notas", x.nota) } }.textSelection(.enabled).padding(.top, 10)
        titulo("Estado").padding(.top, 14); Segmento(ops: Pedido.Paso.allCases.map { ($0, $0.nombre) }, si: x.estado) { C.marca(x, $0) }.accessibilityElement(children: .contain).accessibilityLabel("Estado del pedido")
        HStack(spacing: 8) { Button("Editar") { C.dice(""); C.ped.sel = x.id; C.ped.edita = .este }.buttonStyle(Boton()); Button("Borrar…") { C.borra(x) }.buttonStyle(Boton(rojo: true)) }.padding(.top, 12) }
    func dato(_ t: String, _ v: String) -> some View { GridRow { Text(t).foregroundColor(GRIS).frame(width: 140*ESC, alignment: .leading); Text(v).fixedSize(horizontal: false, vertical: true) } }
}
private struct EditaPedido: View { @State var p: Pedido
    var body: some View { VStack(alignment: .leading, spacing: 12) { campo("Qué hace falta", $p.que, ""); campo("Cantidad", $p.cantidad, "2 cajas"); campo("Notas", $p.nota, "Talla, modelo, tienda, precio…", 5)
        HStack(spacing: 8) { Button(p.id.isEmpty ? "Añadir" : "Guardar") { Centro.uno.guarda(p) }.buttonStyle(Boton(lleno: true)).keyboardShortcut(.defaultAction); Button("Cancelar") { Centro.uno.dice(""); Centro.uno.ped.edita = .no }.buttonStyle(Boton()) }.padding(.top, 4) }.frame(maxWidth: 420*ESC, alignment: .leading).padding(.top, 10) }
    func campo(_ t: String, _ v: Binding<String>, _ hueco: String, _ l: Int = 1) -> some View { VStack(alignment: .leading, spacing: 4) { Text(t).foregroundColor(GRIS); TextField(hueco, text: v, axis: l > 1 ? .vertical : .horizontal).lineLimit(l...max(l, 10)).textFieldStyle(.roundedBorder).accessibilityLabel(t) } } }

import SwiftUI

// Pestañas Avisos, Voluntarios y Vehículos, e informe de un periodo. En Windows, windows/pestanas.js.
struct Avisos: View { @ObservedObject var M: Modelo; let A: Analisis; @State var filtro = -1; @State var clase = ""; @State var hechos = false
    var body: some View {
        let T = A.avisos.map(tipo), K = claseDeAvisos(A), cl = K.contains(clase) ? clase : "", pend = A.avisos.map { !M.revisados.contains(clave($0)) }, lado = A.avisos.indices.filter { pend[$0] != hechos }, deClase = lado.filter { cl.isEmpty || K[$0] == cl }, L = deClase.filter { filtro < 0 || T[$0] == filtro }, n = pend.filter { $0 }.count
        VStack(alignment: .leading, spacing: 10) {
            Text(A.avisos.isEmpty ? "No hay nada que revisar." : hechos ? "Lo que ya has comprobado. Si alguno necesita otra vuelta, devuélvelo a sin revisar." : "Cosas que la aplicación ha visto raras en los partes o en el histórico. Marca las que ya hayas comprobado: no cambia ninguna cifra, solo pasa a «Revisados».").fixedSize(horizontal: false, vertical: true)
            if !A.avisos.isEmpty {
                HStack(spacing: 14) { Segmento(ops: [(false, "Sin revisar \(n)"), (true, "Revisados \(A.avisos.count - n)")], si: hechos) { hechos = $0 }
                    Segmento(ops: [("", "Todos"), ("S", "Sanitario \(lado.filter { K[$0] == "S" }.count)"), ("G", "General \(lado.filter { K[$0] == "G" }.count)")], si: cl, no: Set(["S", "G"].filter { !K.contains($0) })) { clase = $0 }; Spacer()
                    Button(hechos ? "Devolver estos a sin revisar" : "Marcar estos como revisados") { M.revisa(L.map { A.avisos[$0] }, !hechos) }.buttonStyle(Boton()).disabled(L.isEmpty) }
                HStack(spacing: 8) { Ficha2(t: "Todos los tipos \(deClase.count)", si: filtro < 0) { filtro = -1 }; ForEach(TIPOS.indices, id: \.self) { t in if T.contains(t) { Ficha2(t: "\(TIPOS[t]) \(deClase.filter { T[$0] == t }.count)", si: filtro == t) { filtro = t } } } }
                if !cl.isEmpty { Text("Solo los de partes asistenciales \(cl == "S" ? "sanitarios" : "de intervenciones generales"). Los de actividad y de vehículos salen en «Todos».").foregroundColor(GRIS) }
                if L.isEmpty { if !lado.isEmpty { Text("No hay ninguno con estos filtros.").foregroundColor(GRIS) } else if hechos { Text("Todavía no has revisado ninguno.").foregroundColor(GRIS) } else { HStack(spacing: 10) { Image(systemName: "checkmark.circle").font(.system(size: 24*ESC)); Text("Todo revisado").font(.system(size: 17*ESC, weight: .semibold)) }.foregroundColor(AZUL).padding(.top, 6) } }
                LazyVStack(alignment: .leading, spacing: 0) { ForEach(L, id: \.self) { i in let a = A.avisos[i]
                    LINEA.frame(height: 1)
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Toggle("Revisado", isOn: Binding(get: { !pend[i] }, set: { M.revisa([a], $0) })).toggleStyle(.checkbox).labelsHidden()
                        Text(TIPOS[T[i]]).font(.system(size: 12*ESC, weight: .semibold)).foregroundColor(GRIS).frame(width: 96*ESC, alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) { Text(a.texto).fixedSize(horizontal: false, vertical: true); Text(a.origen).font(.system(size: 12*ESC)).foregroundColor(GRIS) }.textSelection(.enabled)
                        Spacer(minLength: 10)
                        if hechos { Button("Devolver a sin revisar") { M.revisa([a], false) }.buttonStyle(.plain).foregroundColor(AZUL) }
                        if a.origen.lowercased().hasSuffix(".pdf"), M.carpeta != nil { Button("Abrir parte") { M.abrirParte(a.origen) }.buttonStyle(.plain).foregroundColor(AZUL) }
                    }.padding(.vertical, 8*ESC) } }
            } } }
}

struct Personas: View { @ObservedObject var M: Modelo; @ObservedObject var C = Cerrojo.uno; let A: Analisis; @State private var orden = 4
    var body: some View {
        let V = voluntarios(A), est = estimable(A), ancho = (est ? 150 : 260)*ESC, k: [(Voluntario) -> Double] = [{ _ in 0 }, { Double($0.guardias) }, { Double($0.eventos) }, { Double($0.servicios) }, { $0.total }, { Double($0.mes*100 + $0.dia) }, { $0.partes }, { $0.estimadas }], cols: [(Int, String)] = [(0,"Indicativo"),(1,"Guardias"),(2,"Preventivos"),(3,"Servicios"),(4,"Horas")] + (est ? [(6,"En partes"),(7,"Estimadas")] : []) + [(5,"Último en partes")]
        let L = orden == 0 ? V.sorted { persona($0.id) < persona($1.id) } : V.sorted { (k[orden]($0), $1.id) > (k[orden]($1), $0.id) }, mx = max(1, V.map(\.total).max() ?? 1), min = Double(C.opciones.minimo)
        VStack(alignment: .leading, spacing: 10) {
            if V.isEmpty { Text("No hay partes de actividad con voluntarios. El histórico no dice quién fue a cada servicio, así que hace falta la carpeta del año.") } else {
                Text(textoVoluntarios(A) + " Son datos personales: no van en la memoria, solo en su propio Excel.").fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) { Text("Señalar a quien no llegue a"); Casilla(calc: 0, v: Binding(get: { C.opciones.minimo > 0 ? C.opciones.minimo : nil }, set: { C.opciones.minimo = $0 ?? 0 })); Text("horas al año")
                    if min > 0 { Text("(\(V.filter { $0.total < min }.count) de \(V.count))").foregroundColor(GRIS) }; Spacer(); Button("Guardar Excel de voluntarios…") { M.guardarVoluntarios() }.buttonStyle(Boton()) }
                Grid(alignment: .trailing, horizontalSpacing: 22*ESC, verticalSpacing: 0) {
                    GridRow { ForEach(cols, id: \.0) { i, t in Button { orden = i } label: { Text(t).underline(orden == i, color: NARANJA).foregroundColor(orden == i ? AZUL : GRIS) }.buttonStyle(.plain).gridColumnAlignment(i == 0 ? .leading : .trailing).help("Ordenar") }; Text("") }.font(.system(size: 12*ESC, weight: .semibold)).padding(.bottom, 5)
                    ForEach(L) { v in let poco = min > 0 && v.total < min
                        LINEA.frame(height: 1).gridCellUnsizedAxes(.horizontal)
                        GridRow { Text(v.id).fontWeight(.semibold); Text("\(v.guardias)"); Text("\(v.eventos)"); Text("\(v.servicios)"); Text(fmt(v.total)).fontWeight(.semibold).foregroundColor(poco ? Color(0xa34a00) : TINTA); if est { Text(fmt(v.partes)); Text(fmt(v.estimadas)).foregroundColor(GRIS) }; Text(corta(v.mes, v.dia))
                            HStack(spacing: 8) { HStack(spacing: 0) { if est { Rectangle().fill(poco ? NARANJA : AZUL).frame(width: max(2, ancho*v.partes/mx), height: 12*ESC) } else { UnevenBar(lado: true).fill(poco ? NARANJA : AZUL).frame(width: max(2, ancho*v.partes/mx), height: 12*ESC) }; if est { UnevenBar(lado: true).fill((poco ? NARANJA : AZUL).opacity(0.35)).frame(width: ancho*v.estimadas/mx, height: 12*ESC) } }; if poco { Text("faltan \(fmt(min - v.total)) h").font(.system(size: 12*ESC)).foregroundColor(GRIS) } }.frame(width: ancho + 100*ESC, alignment: .leading) }.padding(.vertical, 5*ESC).monospacedDigit() }
                }.fixedSize()
            } } }
}

struct Parque: View { @ObservedObject var M: Modelo; let A: Analisis
    var body: some View { let V = vehiculos(A), mas = (A.extra ?? []).reduce(0) { $0 + $1.inc }
        VStack(alignment: .leading, spacing: 10) {
            Text(V.isEmpty ? "No hay revisiones ni incidencias de vehículos en los partes." : "Revisiones de cada vehículo mes a mes, según los partes de revisión de la carpeta, y sus incidencias.").fixedSize(horizontal: false, vertical: true)
            if !V.isEmpty {
                Grid(alignment: .trailing, horizontalSpacing: 6*ESC, verticalSpacing: 4*ESC) {
                    GridRow { Text("Vehículo").gridColumnAlignment(.leading); ForEach(1...12, id: \.self) { Text(MES[$0].prefix(3)).frame(width: 40*ESC) }; Text("Total").padding(.leading, 12); Text("Última").padding(.leading, 12); Text("Incidencias").padding(.leading, 12) }.font(.system(size: 12*ESC, weight: .semibold)).foregroundColor(GRIS)
                    ForEach(V) { v in GridRow { Text(v.id).fontWeight(.semibold).padding(.trailing, 14)
                        ForEach(0..<12, id: \.self) { m in RoundedRectangle(cornerRadius: 3).fill(v.rev[m] == 0 ? HIELO : AZUL).frame(width: 40*ESC, height: 24*ESC).overlay(Text(v.rev[m] == 0 ? "" : "\(v.rev[m])").font(.system(size: 12*ESC, weight: .semibold)).foregroundColor(.white)).help("\(v.id), \(MES[m+1].lowercased()): \(plural(v.rev[m], "revisión", "revisiones"))").accessibilityLabel("\(MES[m+1]): \(v.rev[m])") }
                        Text("\(v.n)").fontWeight(.semibold); Text(v.ultima.map { corta($0.mes, $0.dia) } ?? "–"); Text("\(v.inc.count)").foregroundColor(v.inc.isEmpty ? TINTA : Color(0xa85400)).fontWeight(.semibold) }.monospacedDigit() }
                }.fixedSize()
                Text("Incidencias").font(.system(size: 16*ESC, weight: .semibold)).padding(.top, 10)
                if V.allSatisfy({ $0.inc.isEmpty }) { Text("No consta ninguna en los partes.") }
                ForEach(V.filter { !$0.inc.isEmpty }) { v in LINEA.frame(height: 1); HStack(alignment: .top, spacing: 0) { Text(v.id).font(.system(size: 15*ESC, weight: .semibold)).frame(width: 150*ESC, alignment: .leading)
                    VStack(alignment: .leading, spacing: 8) { ForEach(Array(v.inc.enumerated()), id: \.offset) { _, i in HStack(alignment: .firstTextBaseline) { VStack(alignment: .leading, spacing: 1) { Text("\(corta(i.mes, i.dia)): \(i.texto)").fixedSize(horizontal: false, vertical: true); Text((i.origen as NSString).lastPathComponent).font(.system(size: 12*ESC)).foregroundColor(GRIS) }.textSelection(.enabled); Spacer(minLength: 10); if M.carpeta != nil { Button("Abrir parte") { M.abrirParte(i.origen) }.buttonStyle(.plain).foregroundColor(AZUL) } } } } } }
                if mas > 0 { Text(mas == 1 ? "Hay 1 más en el histórico, sin detalle." : "Hay \(mas) más en el histórico, sin detalle.").font(.system(size: 12*ESC)).foregroundColor(GRIS) }
            } } }
}

struct Informe: View { @ObservedObject var M: Modelo; var cerrar: () -> Void; @State var per: Periodo
    var body: some View { let hay = M.A.map { A in per.meses.contains { !final(A, $0, M.man).vacio } } ?? false
        VStack(alignment: .leading, spacing: 12) {
            Logo(alto: 64); Text("Informe de un periodo").font(.system(size: 17*ESC, weight: .bold))
            Text("Es la misma memoria, solo con los meses que elijas. Se guarda en Word, en PDF y con su Excel de control.").foregroundColor(GRIS).fixedSize(horizontal: false, vertical: true)
            Picker("Periodo", selection: $per) { Section("Meses") { opciones(Periodo.mes) }; Section("Trimestres") { opciones(Periodo.trimestre) }; Section("Semestres") { opciones(Periodo.semestre) } }.frame(width: 280*ESC).onChange(of: per) { _ in M.informe = nil }
            if !hay { Text("No hay datos de \(per.unMes ? "ese mes" : "esos meses").").foregroundColor(ROJO) }
            if let i = M.informe { Text("Guardado en \(i.word.deletingLastPathComponent().path)").fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                HStack { Button("Abrir Word") { NSWorkspace.shared.open(i.word) }; Button("Abrir PDF") { NSWorkspace.shared.open(i.pdf) }; Button("Abrir Excel") { NSWorkspace.shared.open(i.excel) }; Button("Ver en Finder") { NSWorkspace.shared.activateFileViewerSelecting([i.word]) } }.buttonStyle(Boton()) }
            else if !M.error.isEmpty { Text(M.error).foregroundColor(ROJO).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 0)
            HStack { Spacer(); Button("Cerrar", action: cerrar).buttonStyle(Boton()).keyboardShortcut(.cancelAction); Button("Guardar informe") { M.generar(per) }.buttonStyle(Boton(lleno: true)).disabled(!hay || M.informe != nil) }
        }.padding(20).font(.system(size: 13*ESC)).frame(width: 520*ESC, height: 360*ESC).background(Color.white).foregroundColor(TINTA) }
    func opciones(_ l: [Periodo]) -> some View { ForEach(l, id: \.self) { Text($0.titulo).tag($0) } }
}

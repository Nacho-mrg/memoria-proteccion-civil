// Lectura de los partes. Mismas reglas que Lector.swift (versión de Mac): si cambias una, cambia la otra.
import * as pdfjs from '../node_modules/pdfjs-dist/build/pdf.mjs';
pdfjs.GlobalWorkerOptions.workerSrc = '../node_modules/pdfjs-dist/build/pdf.worker.mjs';
export const MES = ['', 'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'];
export const llano = s => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
export const limpio = s => s.split(/\s+/).filter(Boolean).join(' ');
const G = (s, r) => [...s.matchAll(r)].map(m => m.map(x => x ?? ''));
const en = (p, pg, x0, x1, y0, y1) => p.campos.filter(c => c.p === pg && c.x >= x0 && c.x <= x1 && c.y >= y0 && c.y <= y1).sort((a, b) => b.y - a.y || a.x - b.x).map(c => c.v).join('\n');
const u2 = n => String(n).padStart(2, '0');

async function leerPDF(f) {
  const nombre = f.rel.split('/').pop().replace(/\.pdf$/i, ''), dirs = f.rel.split('/').slice(0, -1);
  const r = { ruta: f.rel, nombre, carpeta: dirs[dirs.length - 1] || '', campos: [], texto: '', ocr: false, tipo: '', lineas: [] };
  const tarea = pdfjs.getDocument({ data: new Uint8Array(await pc.leer(f.abs)), verbosity: 0, standardFontDataUrl: '../node_modules/pdfjs-dist/standard_fonts/', wasmUrl: '../node_modules/pdfjs-dist/wasm/', cMapUrl: '../node_modules/pdfjs-dist/cmaps/', cMapPacked: true });
  const d = await tarea.promise;
  try {
    for (let i = 1; i <= d.numPages; i++) {
      const p = await d.getPage(i), t = await p.getTextContent();
      r.texto += t.items.map(x => (x.str || '') + (x.hasEOL ? '\n' : '')).join('') + '\n';
      for (const a of await p.getAnnotations()) {
        if (a.subtype !== 'Widget' || a.fieldType === 'Btn' || a.fieldType === 'Sig') continue;
        let v = a.fieldValue; if (Array.isArray(v)) v = v.join('\n'); v = String(v ?? '').replace(/\r\n?/g, '\n');
        if (v.trim()) r.campos.push({ p: i, x: a.rect[0], y: a.rect[1], v });
      }
    }
    if (!r.campos.length && limpio(r.texto).length < 60) {      // parte escaneado
      r.ocr = true;
      const p = await d.getPage(1), k = 4, vp = p.getViewport({ scale: k }), c = document.createElement('canvas'); c.width = vp.width; c.height = vp.height;
      await p.render({ canvas: c, viewport: vp }).promise;
      const png = new Uint8Array(await (await new Promise(ok => c.toBlob(ok, 'image/png'))).arrayBuffer());
      for (const w of await pc.ocr(png)) r.campos.push({ p: 1, x: w.x0 / vp.width * 595, y: 842 - w.y1 / vp.height * 842, v: w.t.replace(/[—–]/g, '-').replace(/^y(?=-\d)/i, 'V') });
      for (const w of [...r.campos].sort((a, b) => b.y - a.y)) { let l = r.lineas.find(l => Math.abs(l.y - w.y) < 5); if (!l) r.lineas.push(l = { y: w.y, w: [] }); l.w.push(w); }
      for (const l of r.lineas) { l.w.sort((a, b) => a.x - b.x); l.x = l.w[0].x; l.v = l.w.map(w => w.v).join(' '); r.texto += l.v + '\n'; }
    }
  } finally { await tarea.destroy(); }
  const n = llano(nombre + ' ' + r.texto), nn = llano(nombre);
  if (n.includes('parte de actividad') || nn.startsWith('actividad')) r.tipo = 'actividad';
  else if (n.includes('motivo de intervencion') || nn.startsWith('asistencial')) r.tipo = 'asistencial';
  else if (n.includes('botiquin') || n.includes('revision general')) r.tipo = 'revision';
  r.huella = r.tipo + r.campos.map(c => `${c.p},${Math.trunc(c.x)},${Math.trunc(c.y)},${c.v}`).sort().join('|');
  return r;
}

// indicativos, horas y fechas
export const indicativos = s => G(s, /(?<![A-Za-z])(DELTA|VICTOR|ECO|[DVE])[\s\-_]*(\d{1,2})(?![\d:])/gi).map(g => g[1][0].toUpperCase() + '-' + u2(+g[2]));
export const persona = id => id.slice(-2);
export const horas = s => G(s.replace(/(?<![A-Za-z])O(?=\d:)/gi, '0'), /(?<!\d)(\d{1,2})['´]?\s*[:;.,]\s*(\d{1,2})(?!\d)/g).filter(g => +g[1] <= 24 && +g[2] < 60).map(g => +g[1] === 23 && +g[2] === 59 ? 24 : +g[1] + g[2] / 60);
function columna(s) { const h = []; let comillas = false; for (const l of s.split('\n')) { const x = horas(l)[0]; if (x !== undefined) h.push(x); else if (/["”]/.test(l) && h.length) { h.push(h[h.length - 1]); comillas = true; } } return [h, comillas]; }
function fecha(t) {
  const s = t.trim(), ok = (a, m, d) => m >= 1 && m <= 12 && d >= 1 && d <= 31 ? { a: a == null ? null : a < 100 ? 2000 + a : a, m, d } : null; let g, f;
  if ((g = /(\d{4})[/\-. ](\d{1,2})[/\-. ](\d{1,2})/.exec(s)) && (f = ok(+g[1], +g[2], +g[3]))) return f;
  if ((g = /(\d{1,2})[/\-. ](\d{1,2})[/\-. ](\d{2,4})/.exec(s)) && (f = ok(+g[3], +g[2], +g[1]))) return f;
  if ((g = /(\d{1,2})\/(\d{1,2})/.exec(s)) && (f = ok(null, +g[2], +g[1]))) return f;
  return fechaJunta(s);
}
function fechaJunta(s) {
  for (const [x] of G(s, /\d{6,}/g)) { let c = x; if (c.length === 9 && c[6] === '0') c = c.slice(0, 6) + c.slice(7);
    const n = (a, b) => b <= c.length ? +c.slice(a, b) : 0;
    for (const [a, m, d] of [[n(0, 4), n(4, 6), c.length === 7 ? n(6, 7) : n(6, 8)], [2000 + n(0, 2), n(2, 4), n(4, 6)]]) if (a >= 2015 && a <= 2099 && m >= 1 && m <= 12 && d >= 1 && d <= 31) return { a, m, d }; }
  return null;
}
// los asistenciales se numeran año + mes + nº de parte del mes: del nombre solo valen año y mes
function fechaNombre(p) { const g = p.tipo === 'asistencial' && /(?<!\d)(20\d\d)(0[1-9]|1[0-2])\d{1,3}(?!\d)/.exec(p.nombre); return g ? { a: +g[1], m: +g[2], d: null } : fechaJunta(p.nombre); }
function mesCarpeta(s) { const t = llano(s); for (let i = 1; i <= 12; i++) if (t.includes(llano(MES[i])) || (i === 9 && t.includes('setiembre'))) return i; const g = /^\s*(\d{1,2})(?!\d)/.exec(t); return g && +g[1] >= 1 && +g[1] <= 12 ? +g[1] : null; }

export const C_ = 'Caídas y traumatismos', SI = 'Síncopes y mareos', ET = 'Intoxicaciones etílicas', TR = 'Accidentes de tráfico', OT = 'Otras asistencias', IN = 'Incendios', NU = 'Avisos nulos', EL = 'Elementos caídos y vía pública', VE = 'Tráfico y vehículos', OG = 'Otras generales';
export const SANIT = new Set([C_, SI, ET, TR, OT]);
export const NOMBRE = { M: 'Guardia de mañana', T: 'Guardia de tarde', D: 'Guardia de mañana y tarde', N: 'Guardia de noche', E: 'Preventivo o evento' };
export const totalHoras = s => s.hHist ?? s.turnos.reduce((a, t) => a + t.fin - t.ini, 0);
export const gente = s => s.nHist ?? new Set(s.ids.map(persona)).size;
export const fmt = d => d === Math.round(d) ? String(d) : d.toFixed(1).replace('.', ',');
const cmp = (...k) => (a, b) => { for (const f of k) { const d = f(a) - f(b); if (d) return d; } return 0; };

export async function analizar(carpeta, progreso = () => {}) {
  const A = { anio: 0, servicios: [], intervenciones: [], incidencias: [], avisos: [], nPDF: 0, mesesConPartes: new Set(), revisiones: [] }, av = (origen, texto) => A.avisos.push({ origen, texto });
  const L = await pc.listar(carpeta); if (!L) throw new Error('Eso no es una carpeta. Arrastra la carpeta del año con los partes dentro.');
  A.nPDF = L.length; const leidos = Array(L.length).fill(null); let sig = 0, hechos = 0;
  await Promise.all(Array.from({ length: 4 }, async () => { while (sig < L.length) { const i = sig++; try { leidos[i] = await leerPDF(L[i]); } catch (e) { leidos[i] = null; } progreso(++hechos / L.length); } }));
  const partes = [], vistas = new Map();
  L.forEach((u, i) => { const p = leidos[i];
    if (!p) av(u.rel, 'No se ha podido abrir el PDF.');
    else if (!p.tipo) av(p.ruta, 'No es un parte reconocible: no se ha contado.');
    else if (!p.campos.length && p.tipo !== 'revision') av(p.ruta, 'El parte está en blanco: no se ha contado.');
    else if (vistas.has(p.huella) && p.campos.length) av(p.ruta, `Copia exacta de ${vistas.get(p.huella)}: se cuenta una sola vez.`);
    else { vistas.set(p.huella, p.ruta); partes.push(p); } });
  const anios = {};
  function situar(p, escrito) {
    const junta = fechaNombre(p), porCarpeta = p.ruta.split('/').slice(0, -1).reverse().map(mesCarpeta).find(Boolean), mc = porCarpeta ?? junta?.m ?? null, por = porCarpeta ? 'por la carpeta' : 'por el nombre del archivo', fe = fecha(escrito), fn = p.tipo === 'asistencial' ? null : junta;
    for (const f of [fe, fn, junta]) if (f && f.a >= 2015 && f.a <= 2099) { anios[f.a] = (anios[f.a] || 0) + 1; break; }
    if (p.ocr && fn) return [fn.m, fn.d];
    if (fe && (fe.m === mc || mc == null || (fn && fn.m === fe.m))) { if (fn && fn.m === fe.m && fn.d !== fe.d) av(p.ruta, `El parte dice día ${fe.d} y el nombre del archivo día ${fn.d}: se usa el del parte.`); return [fe.m, fe.d]; }
    if (fn) { if (fe) av(p.ruta, `La fecha escrita (${limpio(escrito)}) no encaja con ${porCarpeta ? 'la carpeta' : 'el nombre del archivo'}; se usa la del nombre del archivo.`); return [fn.m, fn.d]; }
    if (mc) { const m = MES[mc].toLowerCase(); av(p.ruta, fe ? `La fecha escrita (${limpio(escrito)}) no es de ${m}; se cuenta en ese mes ${por}.` : `Sin fecha legible; se cuenta en ${m} ${por}.`); return [mc, fe ? fe.d : null]; }
    av(p.ruta, 'No se puede saber de qué mes es: no se ha contado.'); return null;
  }
  const rastros = [];
  for (const p of partes) {
    if (p.tipo === 'actividad') {
      const [s, fec] = leerActividad(p, av), q = situar(p, fec); if (!q) continue;
      [s.mes, s.dia] = q; A.mesesConPartes.add(s.mes);
      const j = A.servicios.findIndex(x => x.mes === s.mes && x.dia === s.dia && x.ini === s.ini && (x.ids[0] && persona(x.ids[0])) === (s.ids[0] && persona(s.ids[0])));
      if (j >= 0) { const o = A.servicios[j]; av(p.ruta, `Mismo servicio que ${o.origen[0]}: se cuenta una vez, con la versión más completa.`);
        if (totalHoras(s) > totalHoras(o)) { s.origen.push(...o.origen); A.servicios[j] = s; } else o.origen.push(...s.origen); }
      else A.servicios.push(s);
      A.incidencias.push(...incidenciasDeServicio(s, p));
    } else if (p.tipo === 'asistencial') {
      const mot = limpio(en(p, 1, 185, 200, 545, 560)), val = limpio(en(p, 2, 65, 80, 440, 500)), esc = en(p, 1, 220, 236, 618, 636), th = en(p, 1, 340, 356, 618, 636);
      const ap = /^\s*(\d{1,2})\s*[ap]?\.?m/i.exec(th), hs = horas(th)[0] ?? (ap ? +ap[1] : null), inter = en(p, 1, 65, 80, 575, 600), tit = en(p, 1, 110, 130, 618, 632);
      if (!mot && !val) { av(p.ruta, 'Parte asistencial sin motivo ni valoración: no se ha contado.'); continue; }
      const q = situar(p, esc); if (!q) continue; const [m, d] = q; A.mesesConPartes.add(m);
      const pac = llano(en(p, 1, 170, 300, 512, 532)).replace(/[^a-z]/g, '');
      const v = { mes: m, dia: d, hora: hs, cat: categoria(mot, val, pac.length > 2), motivo: mot, origen: [p.ruta], paciente: pac, lugar: limpio(llano(en(p, 1, 265, 290, 575, 600))) };
      const o = A.intervenciones.find(x => misma(x, v));
      if (o) { av(p.ruta, `Misma intervención que ${o.origen[0]}: se cuenta una vez.`); o.origen.push(p.ruta); }
      else { A.intervenciones.push(v); if (!mot) av(p.ruta, `Sin motivo escrito; clasificada como «${v.cat}» por la valoración.`); }
      if (d) rastros.push({ mes: m, dia: d, hora: hs, titulo: limpio(tit), ids: indicativos(inter), origen: p.ruta });
    } else {
      const arriba = p.campos.filter(c => c.p === 1 && c.y > 630 && c.y < 670), fs = p.ocr ? '' : arriba.filter(c => c.x >= 225 && c.x <= 255).map(c => c.v).join(''), hs = arriba.filter(c => c.x > 340 && c.x < 420).map(c => c.v).join('');
      const tit = p.ocr ? 'Guardia' : limpio(arriba.filter(c => c.x < 100).map(c => c.v).join(' ').replace(/SERVICIO:?|BOTIQUIN:?/gi, ''));
      const q = situar(p, fs); if (!q) continue; const [m, d] = q; A.mesesConPartes.add(m); A.revisiones.push({ mes: m, dia: d, veh: vehiculo(p), origen: p.ruta });
      const firmas = p.campos.filter(c => c.x > 195 && c.x < 330 && c.y > 120 && c.y < 185 && c.v.length < 40).map(c => c.v).join(' ');
      if (d) rastros.push({ mes: m, dia: d, hora: horas(hs)[0] ?? null, revision: true, titulo: tit, ids: indicativos(firmas), origen: p.ruta });
      const obs = p.ocr ? '' : p.campos.filter(c => (c.y < 30 && c.x < 200) || (c.x > 200 && c.x < 215 && c.y > 170 && c.y < 200)).map(c => c.v).join('\n'), i = incidenciaRevision(obs, vehiculo(p), m, d, p.ruta);
      if (i) A.incidencias.push(i);
    }
  }
  function cubierto(r, todos, ayer) {
    const quien = new Set(r.ids.map(persona)), hoy = todos.filter(s => !(s.clase === 'E' && llano(r.titulo).includes('guardia') && quien.size && !s.ids.some(i => quien.has(persona(i))))), t = r.hora;
    if (t == null) return hoy.length > 0;
    for (const s of hoy) { if (s.ini == null) return true; if (t >= s.ini - 2 && t <= (s.fin ?? s.ini + 6) + 2) return true; if (s.clase === 'N' && t < 7) return true; }
    return ayer.some(s => s.fin != null && t + 24 <= s.fin + 2);
  }
  const conParte = [...A.servicios], sueltos = new Map();
  const turnoDe = r => { const t = r.hora, l = llano(r.titulo); if (t != null && t < 7) return 'N'; if (l.includes('tarde')) return 'T'; if (l.includes('manan')) return 'M'; if (l.includes('noche') || l.includes('noct')) return 'N'; if (t == null) return r.titulo ? 'M' : null; return t < 15 ? 'M' : t < 21.5 ? 'T' : 'N'; };
  for (const r of rastros) {
    const hoy = conParte.filter(s => s.mes === r.mes && s.dia === r.dia), ayer = conParte.filter(s => s.mes === r.mes && s.dia === r.dia - 1);
    if (cubierto(r, hoy, ayer)) continue;
    if (r.revision && hoy.some(s => s.clase !== 'E')) { av(r.origen, 'Revisión fuera del horario del parte de actividad de ese día: no se cuenta como otro servicio.'); continue; }
    const t = turnoDe(r); if (!t) { av(r.origen, 'Revisión de un día sin parte de actividad y sin turno: no se cuenta como servicio.'); continue; }
    const k = `${u2(r.mes)}-${u2(r.dia)}-${t === 'N' ? 'N' : 'D'}`; if (!sueltos.has(k)) sueltos.set(k, []); sueltos.get(k).push(r);
  }
  for (const k of [...sueltos.keys()].sort()) { const g = sueltos.get(k), ts = new Set(g.map(turnoDe)), cl = k.endsWith('N') ? 'N' : ts.size > 1 ? 'D' : [...ts][0];
    const tit = g.map(r => r.titulo).reduce((a, b) => especial(b).length > especial(a).length ? b : a);
    A.servicios.push({ mes: g[0].mes, dia: g[0].dia, clase: cl, titulo: tit, notas: '', turnos: [], ids: [...new Set(g.flatMap(r => r.ids))].sort(), ini: null, fin: null, origen: g.map(r => r.origen), sinParte: true });
    av(g[0].origen, `No hay parte de actividad del ${g[0].dia}/${g[0].mes} (${NOMBRE[cl].toLowerCase()}): cuenta como servicio, pero sin horas.`); }
  for (const s of A.servicios) if (s.ocr) av(s.origen[0], `Parte escaneado, leído por reconocimiento de texto: ${gente(s)} ${gente(s) === 1 ? 'voluntario' : 'voluntarios'} y ${fmt(totalHoras(s))} horas. Compruébalo.`);
  A.servicios.sort(cmp(s => s.mes, s => s.dia ?? 0, s => s.ini ?? 0)); A.intervenciones.sort(cmp(s => s.mes, s => s.dia ?? 0, s => s.hora ?? 0));
  const ya = new Set(); A.incidencias = A.incidencias.sort(cmp(s => s.mes, s => s.dia ?? 0)).filter(i => { const k = `${i.mes}${i.veh}${i.clave}`; return !ya.has(k) && ya.add(k); });
  A.anio = +(Object.entries(anios).sort((a, b) => b[1] - a[1])[0]?.[0] ?? new Date().getFullYear());
  return A;
}

function leerActividad(p, av) {
  const jefes = [], filas = []; let tit = '', fec = '', obs = '', raro = false, comillas = false;
  const nn = x => x ?? null;
  function jefe(a, b, c) { const i = indicativos(a)[0], h = nn(horas(b)[0]); let f = nn(horas(c)[0]); if (i) { if (f === h) f = null; jefes.push({ id: i, i: h, f }); } else if (h != null && !jefes.length && f != null) jefes.push({ id: '', i: h, f }); }
  if (p.ocr) {
    for (const l of p.lineas) if (l.y > 612 && l.y < 640 && /SERVICI[O0]\s*:/i.test(l.v)) tit += l.v.replace(/^.*SERVICI[O0]\s*:/i, '');
    const W = p.campos, J = (y0, y1, x0, x1) => W.filter(c => c.y >= y0 && c.y < y1 && c.x >= x0 && c.x < x1).sort((a, b) => a.x - b.x).map(c => c.v).join(' ');
    for (const [a, b] of [[583, 600], [570, 583]]) jefe(J(a, b, 0, 190).replace(/INDICATIVO/gi, ''), J(a, b, 190, 315), J(a, b, 315, 600));
    const z = p.lineas.filter(l => l.y > 312 && l.y < 432);
    const col = (x, x2, x3) => { const de = (r, f) => z.flatMap(l => f(l.w.filter(w => w.x >= r[0] && w.x < r[1]).map(w => w.v).join(' ').replace(/INDICATIVO|H\s*\.?\s*INICIO|H\s*\.?\s*FINAL/gi, ' ')));
      const a = de(x, indicativos), b = de(x2, horas), c = de(x3, horas); if (a.length && (a.length !== b.length || a.length !== c.length)) raro = true;
      a.forEach((id, i) => filas.push({ id, i: nn(b[i]), f: nn(c[i]) })); };
    col([60, 150], [150, 225], [225, 300]); col([300, 390], [390, 466], [466, 560]);
    obs = p.lineas.filter(l => l.y < 238 && l.x < 200 && !/OBSERVACIONES/i.test(l.v)).map(l => l.v).join('\n');
  } else {
    tit = en(p, 1, 290, 310, 598, 610); fec = en(p, 1, 100, 118, 598, 610); obs = en(p, 1, 70, 85, 5, 20);
    for (const [a, b] of [[564, 575], [545, 560]]) jefe(en(p, 1, 118, 130, a, b), en(p, 1, 252, 266, a, b), en(p, 1, 370, 382, a, b));
    if (p.campos.some(c => c.x > 60 && c.x < 75 && c.y > 300 && c.y < 400)) {
      for (const [a, b, c] of [[68, 171, 226], [255, 349, 403]]) for (const y of [397, 384.5, 371.5, 358, 345, 331, 319.5, 306]) { const q = x => en(p, 1, x - 4, x + 4, y - 4, y + 4), id = indicativos(q(a))[0]; if (id) filas.push({ id, i: nn(horas(q(b))[0]), f: nn(horas(q(c))[0]) }); }
    } else for (const [a, b, c] of [[117, 195, 268], [366, 441, 523]]) {
      const q = x => en(p, 1, x - 6, x + 6, 285, 300), ids = indicativos(q(a)); let [i, k1] = columna(q(b)), [f, k2] = columna(q(c)); if (!ids.length) continue;
      comillas = comillas || k1 || k2;
      if (!i.length !== !f.length) { const u = [...i, ...f], ref = jefes[0]?.i ?? 0, fj = jefes.map(j => j.f).filter(x => x != null), ult = fj.length ? Math.max(...fj) : 24;
        if (u.every(x => x <= ref) || (!f.length && Math.max(...u) < ult)) { i = u; f = []; } else { f = u; i = []; } raro = true; }
      const ajusta = h => { if (h.length && h.length !== ids.length) { if (new Set(h).size === 1) return Array(ids.length).fill(h[0]); raro = true; } return h; };
      i = ajusta(i); f = ajusta(f); ids.forEach((id, n) => filas.push({ id, i: nn(i[n]), f: nn(f[n]) }));
    }
  }
  const min = a => a.length ? Math.min(...a) : null, max = a => a.length ? Math.max(...a) : null, si = x => x != null;
  const ini = min(jefes.map(j => j.i).filter(si)) ?? min(filas.map(j => j.i).filter(si));
  const tras = (f, i) => f == null || i == null ? f : f === i ? null : f < i ? f + 24 : f;
  let fin = max(jefes.map(j => tras(j.f, j.i ?? ini)).filter(si)) ?? max(filas.map(j => tras(j.f, j.i ?? ini)).filter(si));
  const s = { mes: 0, dia: null, clase: '', titulo: limpio(tit), notas: obs, turnos: [], ids: [], ini, fin, origen: [p.ruta], sinParte: false, ocr: p.ocr };
  const hechos = new Set(), enLista = new Set(filas.map(f => persona(f.id))), J = jefes.filter(j => j.id); let completa = false;
  [...J, ...filas].forEach((r, n) => { s.ids.push(r.id); const q = persona(r.id); if (n < J.length && enLista.has(q)) return; if (hechos.has(q)) return; hechos.add(q);
    if (r.i == null || r.f == null) completa = true;
    const a = r.i ?? ini; let b = a == null ? null : tras(r.f, a) ?? fin; if (a != null && b != null) { if (b <= a) b = Math.max(fin ?? a, a); if (b - a <= 24) s.turnos.push({ id: r.id, ini: a, fin: b }); } });
  if (s.turnos.length && fin != null) s.fin = fin = Math.max(fin, ...s.turnos.map(t => t.fin));
  const l = llano(tit), dura = (fin ?? 0) - (ini ?? 0);
  if (limpio(l) && !/gua?r?dia/.test(l)) s.clase = 'E';
  else if (ini != null && fin != null) s.clase = ini < 6 || ini >= 21 ? 'N' : ini >= 14 ? 'T' : fin <= 17.5 && dura <= 9 ? 'M' : 'D';
  else s.clase = l.includes('tarde') ? 'T' : l.includes('noche') || l.includes('noct') ? 'N' : 'M';
  if (!s.ids.length) av(p.ruta, 'No se ha leído ningún voluntario.');
  if (fin == null) av(p.ruta, 'Sin hora final: cuenta como servicio, con 0 horas.');
  else if (comillas) av(p.ruta, 'Horas con comillas ("): se ha repetido la hora de arriba. Compruébalas.');
  else if (raro || completa) av(p.ruta, `Horas incompletas de algún voluntario: se ha usado el horario del jefe de guardia (${fmt(totalHoras(s))} horas en total).`);
  return [s, fec];
}

function misma(a, b) {
  if (a.mes !== b.mes || a.dia !== b.dia || a.hora == null || a.hora !== b.hora) return false; const x = a.paciente, y = b.paciente;
  if (x.length > 2 && y.length > 2) return x.includes(y) || y.includes(x) || distancia(x, y) <= 3;
  if (x.length > 2 || y.length > 2) return false;
  return limpio(llano(a.motivo)) === limpio(llano(b.motivo)) || (a.lugar && a.lugar === b.lugar);
}
function distancia(x, y) { const d = Array.from({ length: y.length + 1 }, (_, i) => i); for (let i = 1; i <= x.length; i++) { let p = d[0]; d[0] = i; for (let j = 1; j <= y.length; j++) { const t = d[j]; d[j] = Math.min(d[j] + 1, d[j - 1] + 1, p + (x[i - 1] === y[j - 1] ? 0 : 1)); p = t; } } return d[y.length]; }
function categoria(mot, val, pac) {
  const m = llano(mot), v = llano(val), t = limpio(m) ? m : v, h = r => r.test(t);
  if (!pac && /quema controlada|aviso falso|falsa alarma|falso aviso|direccion era falsa|no habia nadie|no hay nadie|nadie se encuentra|negativ|no apreciamos|no se aprecia|no hay contenedor|anulan|anulad|todo controlado|nos desactiva|coche averiado/.test(m + ' ' + v)) return NU;
  if (h(/atropello|accidente|colision|choque|vuelco|salida de (la )?via|salido de (la )?via/)) return pac || /consciente|ctes|constantes/.test(v) ? TR : VE;
  if (h(/incendi|ardiendo|fuego|\bquema|fogata|chimenea|humo/) && !h(/quemadura|intoxic/)) return IN;
  if (h(/cable|farola|vallado|teja|tendido|alcantarilla|arbol|\brama|cornisa|canalon|cartel/)) return EL;
  if (h(/cuneta|vehiculo averiado|corte de trafico|balizamiento/)) return VE;
  if (h(/fuga|olor a gas|ganado|animal|mochila|forestal|apertura de puerta|inundaci/)) return OG;
  if (h(/etilic|ebri[oa]|alcohol|embriag/)) return ET;
  if (h(/sincop|mare[oa]|lipotimia|desmayo|desvanec/)) return SI;
  if (h(/caid|golpe|\bcorte|herid|fractur|esguince|esquince|lesion|trauma|cristal|contusi|agresi|torced|luxaci|quemadura/)) return C_;
  return pac ? OT : OG;
}

// vehículos
function normVeh(l, n) { const c = l[0].toUpperCase(), k = parseInt(n.replace(/O/gi, '0')) || 0; return c === 'A' || c === 'T' ? `${c}-${u2(k || 2)}` : `${c}-${k}`; }
function vehiculo(p) { let g = G(p.texto, /VEHICULO:\s*(ALFA|TANGO|[AMRT])[-\s]*([0O]?\d?)/gi).find(x => x[2]); if (g) return normVeh(g[1], g[2]); g = /([AMRT])[-\s]*(\d{1,2}?)\D*20\d{6}/i.exec(p.nombre); return g ? normVeh(g[1], g[2]) : 'vehículo'; }
const AVERIA = [[/itv/, 'paso de la ITV'], [/presion baja|baja presion/, 'presión de ruedas'], [/rueda|neumatic|pincha/, 'ruedas'], [/\bluz|\bluces|estrobo|foco|faro\b/, 'luces'], [/abolla|aranaz|chapa|retrovisor|parabrisas/, 'carrocería'], [/embrague|motor|freno|aceite|bateria|marcha|averia|no arranca/, 'mecánica'], [/sirena/, 'sirena'], [/\bolor/, 'olor anómalo'], [/deterior|\brot[oa]\b|no funciona/, 'desperfecto']];
const averia = l => AVERIA.find(a => a[0].test(l));
const frases = s => s.replace(/\.(\s|$)/g, '\n').split('\n').map(limpio).filter(Boolean);
function incidenciaRevision(obs, veh, mes, dia, origen) {
  const f = frases(obs), juntas = obs.includes('\n') && !obs.includes('. ') ? [limpio(obs)] : [], buenas = []; let clave;
  for (const x of f.some(l => averia(llano(l))) ? f : juntas) { const l = llano(x); if (/glucometr|termometr|pilas|linterna|canula|esfing|suero|guedel|compresa|\bdesa\b|reponer|repone|torniquete/.test(l)) continue; const k = averia(l); if (k) { clave ??= k[1]; buenas.push(x); } }
  return clave ? { mes, dia, veh, texto: frase(buenas.join('; ')), origen, clave } : null;
}
function incidenciasDeServicio(s, p) { let ult; const o = [];
  for (const f of frases(s.notas)) { const v = G(f, /(?<![A-Za-z])(ALFA|MIKE|ROMEO|TANGO|[AMRT])[-\s]*(\d{1,2})(?!\d)/gi).pop(), l = llano(f); if (v) ult = normVeh(v[1], v[2]);
    const k = averia(l); if (k && ult && /itv|\bluz|\bluces|abolla|averia|pincha|no funciona/.test(l)) o.push({ mes: s.mes, dia: s.dia, veh: ult, texto: k[1] === 'paso de la ITV' ? 'Paso de la ITV' : k[1] === 'luces' ? 'Fallo de luces' : k[1] === 'carrocería' ? 'Desperfecto en la carrocería durante un servicio' : `Avería (${k[1]})`, origen: p.ruta, clave: k[1] }); }
  return o; }

// redacción
export const PUEBLOS = ['Alpedrete', 'Becerril', 'Cercedilla', 'Navalcarnero', 'Los Molinos', 'Moralzarzal', 'Collado Mediano', 'Collado Villalba', 'Collado', 'Móstoles', 'Rozas', 'Puerto Real', 'Navacerrada', 'Galapagar', 'El Escorial', 'Torrelodones', 'Villalba', 'San Lorenzo', 'Cerceda', 'Manzanares', 'Tres Cantos', 'Colmenar Viejo', 'El Boalo', 'Mataelpino', 'El Espinar', 'Rivas Vaciamadrid', 'Villarejo de Salvanés', 'Getafe'];
const PROPIOS = [...PUEBLOS, 'Guadarrama', 'San Juan', 'Pilar', 'Domingo de Ramos', 'Dolores', 'Carnaval', 'Cáritas', 'Navidad', 'Reyes', 'Semana Santa', 'Agustinos', 'La Inmaculada', 'Villa de Guadarrama', 'IFISE', 'ACAR', 'ITV', 'La Jarosa', 'Policía Local'];
const VOC = { a: '[aá]', e: '[eé]', i: '[ií]', o: '[oó]', u: '[uú]' }, sinTilde = p => llano(p).replace(/[aeiou]/g, c => VOC[c]);
const REPROPIOS = PROPIOS.map(p => [new RegExp(`(?<!\\p{L})${sinTilde(p)}(?!\\p{L})`, 'giu'), p]);
const RECORTE = /^[ .,;:+/\-]+|[ .,;:+/\-]+$/g;
export function frase(s) {
  let t = limpio(s); const L = [...t].filter(c => /\p{L}/u.test(c)); if (L.filter(c => c !== c.toLowerCase()).length > Math.floor(L.length * 6 / 10)) t = t.toLowerCase();
  for (const [r, p] of REPROPIOS) t = t.replace(r, p);
  for (const [a, b] of [['caida', 'caída'], ['vehiculo', 'vehículo'], ['electrico', 'eléctrico'], ['transito', 'tránsito'], ['arbol', 'árbol'], ['caritas', 'Cáritas'], ['sincope', 'síncope']]) t = t.replace(new RegExp(a, 'gi'), b);
  t = t.replace(RECORTE, ''); return t.charAt(0).toUpperCase() + t.slice(1);
}
export function especial(t) {
  const r = limpio(t.replace(/(?<!\p{L})(gua?r?dia|ordinaria|orinaria|ordimaria|ordinari\p{L}*|nocturna|ma(ñ|n)ana(ña)?|manana|tarde|rarde|noche|fin de semana|lunes|martes|mi[eé]rcoles|jueves(?!\s+santo)|viernes(?!\s+santo)|s[aá]bado(?!\s+santo)|domingo(?!\s+de\s+ramos)|20\d\d|deportivo|JD|SA|concentraci[oó]n)(?!\p{L})/giu, ' '));
  return limpio(r.replace(/^([\s/+,.\-]|(de|y|del|la|a|e)(?=\s|$))+|([\s/+,.\-]|\s(de|y|del|la))+$/gi, '').replace(/\s*\/\s*/g, ' / '));
}
function anonimo(s) { const id = '(?<![A-Za-z])(?:DELTA|VICTOR|ECO|[DVE])[\\s\\-_]*\\d{1,2}-?(?!\\d)'; return s.replace(new RegExp(`${id}(?:(?:\\s*,\\s*|\\s+y\\s+|\\s+)${id})*`, 'gi'), m => { const n = new Set(indicativos(m).map(persona)).size; return n === 1 ? 'un voluntario' : `${n} voluntarios`; }); }
export const notasUtiles = s => frases(s).filter(x => { const l = llano(x); return /cubr|cubiert|preventiv|curso|encierr|carrera|procesi|desfile|cabalgata|botellas|prueba|marcha|pasacalles|elecciones|desplaza|se dirigen|romeria|hoguera/.test(l) && !/paciente|intoxic|personal|abandona|llamada|conductor|dotacion|\bjd\b|jefe|incendio|itv/.test(l); }).filter(x => x.split(/\s+/).length > 2).map(x => frase(anonimo(x)));

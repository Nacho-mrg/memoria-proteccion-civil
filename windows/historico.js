// Histórico de servicios de la aplicación de la agrupación (Excel). Mismo contenido que Historico.swift (versión de Mac): cambiar los dos a la vez.
import { llano, limpio, fmt, gente, persona, totalHoras, NOMBRE, SANIT } from './lector.js';
const sum = a => a.reduce((x, y) => x + y, 0), cod = f => f.a * 10000 + f.mes * 100 + f.dia, dias = (a, m, d) => Math.round(Date.UTC(a, m - 1, d) / 864e5);
const cmp = (...k) => (a, b) => { for (const f of k) { const x = f(a), y = f(b); if (x < y) return -1; if (x > y) return 1; } return 0; }, orden = cmp(cod, f => f.ini, f => f.id);
export const aniosDe = h => [...new Set(h.filas.map(f => f.a))].sort((a, b) => b - a);
// minutos desde el 1/1/1970, tanto si es texto (2026-03-07 09:00) como si es una fecha de Excel
function minutos(s) { const g = /^\s*(\d{4})-(\d\d)-(\d\d)(?:[ T](\d\d):(\d\d))?/.exec(s); if (g && +g[2] >= 1 && +g[2] <= 12 && +g[3] >= 1 && +g[3] <= 31) return dias(+g[1], +g[2], +g[3]) * 1440 + (+g[4] || 0) * 60 + (+g[5] || 0); const x = s.trim() === '' ? NaN : Number(s); return x > 36000 && x < 80000 ? Math.round((x - 25569) * 1440) : null; }
const xml = t => new DOMParser().parseFromString(t, 'application/xml'), hijos = (n, t) => [...n.getElementsByTagNameNS('*', t)], textos = n => hijos(n, 't').filter(t => t.parentNode.localName !== 'rPh').map(t => t.textContent).join('');
export function leerHistorico({ hoja, cadenas }, archivo) {
  const malo = new Error('Ese Excel no es el histórico de servicios: tiene que ser el que exporta la aplicación, con las columnas «fecha», «tipo», «hora_inicio», «hora_fin» y «total_asistentes».'); if (!hoja) throw malo;
  const S = cadenas ? hijos(xml(cadenas), 'si').map(textos) : [];
  const h = hijos(xml(hoja), 'row').map(r => { const o = {}; for (const c of hijos(r, 'c')) { const t = c.getAttribute('t'), v = hijos(c, 'v')[0]?.textContent ?? ''; o[(c.getAttribute('r') || '').replace(/\d/g, '')] = t === 's' ? S[+v] ?? '' : t === 'inlineStr' ? textos(c) : v; } return o; });
  if (!h.length) throw malo; const col = {}; for (const [k, v] of Object.entries(h[0])) col[limpio(llano(v))] = k;
  if (!['fecha', 'tipo', 'hora_inicio', 'hora_fin', 'total_asistentes'].every(k => col[k])) throw malo;
  const F = [], ids = new Set();
  h.slice(1).forEach((f, i) => {
    const v = k => limpio((col[k] && f[col[k]]) || ''), n = k => Math.max(0, Math.trunc(Number(v(k)) || 0)), fe = minutos(v('fecha')), hi = minutos(v('hora_inicio')), hf = minutos(v('hora_fin')); if (fe == null || hi == null || hf == null) return;
    const id = v('id') || `fila ${i + 2}`; if (ids.has(id)) return; ids.add(id);
    const base = minutos(v('hora_base')) ?? hi, d0 = Math.floor(fe / 1440), g = new Date(d0 * 864e5), tipo = llano(v('tipo')); let dur = (hf - base) / 60, aviso;
    // horas imposibles: fin anterior al inicio o varios días seguidos
    if (dur <= 0 || dur > 30) { const x = fmt(dur); dur %= 24; if (dur <= 0) dur += 24; aviso = `Las horas de inicio y fin dan ${x} horas: se cuentan ${fmt(dur)}. Corrígelo en la aplicación.`; }
    else if (dur > 16) aviso = `Dura ${fmt(dur)} horas. Compruébalo.`;
    const ini = (base - d0 * 1440) / 60, loc = v('localidad'), tit = v('titulo');
    const clase = !tipo.startsWith('guardia') ? 'E' : tipo.includes('tarde') ? 'T' : tipo.includes('noche') ? 'N' : tipo.includes('manana') ? 'M' : ini < 6 || ini >= 21 ? 'N' : ini >= 14 ? 'T' : 'M';
    const fuera = clase === 'E' && loc && !llano(loc).includes('guadarrama') && !/\d/.test(loc) && !llano(tit).includes(llano(loc));
    F.push({ id, a: g.getUTCFullYear(), mes: g.getUTCMonth() + 1, dia: g.getUTCDate(), ini, dur, clase, titulo: fuera ? `${tit} (${loc.toLowerCase().replace(/(?<!\p{L})\p{L}/gu, c => c.toUpperCase())})` : tit, n: n('total_asistentes'), san: n('total_asistencias_sanitarias'), gen: n('total_intervenciones'), inc: n('total_incidencias'), aviso }); });
  if (!F.length) throw new Error('Ese Excel no tiene ningún servicio.');
  return { archivo, fecha: new Date().toISOString(), filas: F.sort(orden) };
}
// el Excel nuevo sustituye al anterior en las fechas que abarca; lo que quede fuera se conserva
export function unir(h, v) { if (!v) return h; const a = cod(h.filas[0]), b = cod(h.filas[h.filas.length - 1]), ids = new Set(h.filas.map(f => f.id)); return { ...h, filas: [...h.filas, ...v.filas.filter(f => (cod(f) < a || cod(f) > b) && !ids.has(f.id))].sort(orden) }; }
// totales de un año, o de un mes. El año, solo si están los doce meses
function totales(h, a, excluir, m) { const t = h.filas.filter(x => x.a === a && (!m || x.mes === m)), f = excluir ? t.filter(x => x.n > 0) : t; return new Set(t.map(x => x.mes)).size !== (m ? 1 : 12) ? null : { servicios: f.length, horas: Math.round(sum(f.map(x => x.dur * x.n))), san: sum(f.map(x => x.san)), gen: sum(f.map(x => x.gen)), inc: sum(f.map(x => x.inc)) }; }
const TURNO = { M: [9, 15], T: [15, 21], D: [9, 21], N: [21, 33], E: [0, 24] };
// Los servicios los pone el histórico. Un parte que coincide en día y hora no suma otra vez: aporta voluntarios, motivos e incidencias.
// excluir: deja fuera los servicios del histórico en los que no consta ningún asistente ni hay papeles en la carpeta
export function combinar(P, h, excluir = false) {
  const F = h ? h.filas.filter(f => f.a === P.anio) : []; if (!F.length) return P;
  const L = F.map(f => ({ mes: f.mes, dia: f.dia, clase: f.clase, titulo: f.titulo, notas: '', turnos: [], ids: [], ini: f.ini, fin: f.ini + f.dur, origen: [`Histórico nº ${f.id}`], sinParte: false, nHist: f.n, hHist: f.n * f.dur, van: [], dura: f.dur }));
  const conActa = new Set(), otros = [], nuevos = [], callar = new Set(), av = (origen, texto) => nuevos.push({ origen, texto });
  F.forEach((f, i) => { if (f.aviso) av(L[i].origen[0], `${f.dia}/${f.mes}, «${f.titulo}». ${f.aviso}`); });
  F.forEach((f, i) => { if (F.slice(0, i).some(x => cod(x) === cod(f) && x.ini === f.ini && x.dur === f.dur && llano(x.titulo) === llano(f.titulo))) av(L[i].origen[0], `${f.dia}/${f.mes}, «${f.titulo}». Está dos veces en el histórico con las mismas horas y se cuentan las dos. Si es un error, bórralo en la aplicación.`); });
  for (const s of P.servicios) {
    if (s.dia == null) { otros.push(s); continue; }
    const [a, b] = s.ini != null ? [s.ini, Math.max(s.fin ?? s.ini + 6, s.ini + .5)] : TURNO[s.clase], hoy = [], ayer = []; let c = [];
    const y = dias(P.anio, s.mes, s.dia) - 1; F.forEach((f, i) => { if (f.mes === s.mes && f.dia === s.dia) hoy.push(i); else if (dias(f.a, f.mes, f.dia) === y) ayer.push(i); });
    const mira = (i, mas) => { const o = Math.min(b + mas, F[i].ini + F[i].dur) - Math.max(a + mas, F[i].ini); if (o >= 1 || (o > 0 && o >= Math.min(b - a, F[i].dur) / 2)) c.push([i, o]); };
    hoy.forEach(i => mira(i, 0));
    for (const i of ayer) if (s.clase === 'N' && s.ini == null && F[i].ini + F[i].dur > 24.5) c.push([i, 6]); else mira(i, 24);       // la madrugada puede ser del servicio de la noche anterior
    if (!c.length && s.sinParte) c = hoy.map(i => [i, 0]);       // solo hay una revisión o un asistencial: basta con que sea el mismo día
    if (!c.length) { otros.push(s); av(s.origen[0], `El servicio del ${s.dia}/${s.mes} (${NOMBRE[s.clase].toLowerCase()}) no está en el histórico: se añade con los datos del parte.`); continue; }
    if (s.sinParte) s.origen.forEach(o => callar.add(o)); else c.forEach(x => conActa.add(x[0]));
    const misma = i => F[i].clase === s.clase || (s.clase === 'D' && 'MT'.includes(F[i].clase)) ? 1 : 0;
    const j = [...c].sort((p, q) => misma(q[0]) - misma(p[0]) || q[1] - p[1] || p[0] - q[0])[0][0], hs = sum(c.map(x => totalHoras(L[x[0]]))), sh = totalHoras(s), l = L[j];
    for (const i of s.ids.filter(i => !l.ids.includes(i))) l.ids.push(i); l.origen.push(...s.origen);
    // quién estuvo en cada servicio del histórico, para las horas de cada voluntario. Un parte de día completo cubre la guardia de mañana y la de tarde
    const apunta = (i, id) => { if (!L[i].van.some(x => persona(x) === persona(id))) L[i].van.push(id); };
    if (s.sinParte) { if (c.length === 1 || (c[0][1] > 0 && s.clase !== 'E')) s.ids.forEach(id => apunta(j, id)); }        // revisión o asistencial: si ese día hay varios servicios y no se sabe la hora, no se reparte
    else for (const id of s.ids) { const t = s.turnos.filter(t => persona(t.id) === persona(id)), va = c.filter(([i]) => !t.length || t.some(t => [0, 24].some(m => Math.min(t.fin + m, F[i].ini + F[i].dur) - Math.max(t.ini + m, F[i].ini) >= Math.min(1, F[i].dur / 2)))); (va.length ? va.map(x => x[0]) : [j]).forEach(i => apunta(i, id)); }
    if (!hoy.some(i => F[i].clase === 'E')) l.notas += (l.notas ? '\n' : '') + s.notas;
    if (hs === 0 && sh > 0) { l.nHist = gente(s); l.hHist = sh; av(l.origen[0], `El histórico no tiene asistentes el ${s.dia}/${s.mes}: se usan los del parte.`); }
    else if (sh > hs * 1.5 && sh - hs > 6) av(s.origen[0], `El parte del ${s.dia}/${s.mes} suma ${fmt(sh)} horas y el histórico ${fmt(hs)}: se usa el histórico. Compruébalo.`);
    if (s.clase !== 'E' && !s.sinParte && c.every(x => F[x[0]].clase === 'E')) av(s.origen[0], `El histórico no tiene esa guardia del ${s.dia}/${s.mes}, solo un evento a la misma hora: se cuentan como un único servicio.`);
  }
  // guardias del histórico sin parte de actividad; los meses de los que no hay ningún parte no se miran
  L.forEach((l, i) => { if (l.clase !== 'E' && !conActa.has(i) && P.mesesConPartes.has(l.mes)) l.sinParte = true; });
  // intervenciones e incidencias: solo se añade lo que falte en los partes
  const extra = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12].map(m => { let san = 0, gen = 0; const I = P.intervenciones.filter(i => i.mes === m), M = F.filter(f => f.mes === m);
    for (const d of new Set(M.map(f => f.dia))) { const f = M.filter(x => x.dia === d), hs = sum(f.map(x => x.san)), hg = sum(f.map(x => x.gen)), p = I.filter(i => i.dia === d), ps = p.filter(i => SANIT.has(i.cat)).length, falta = Math.max(0, hs + hg - p.length), s = Math.min(falta, Math.max(0, hs - ps)); san += s; gen += falta - s; }
    let sobra = I.filter(i => i.dia == null).length; const q = Math.min(sobra, gen); gen -= q; sobra -= q; san -= Math.min(sobra, san);      // las de día desconocido pueden ser esas mismas
    return { mes: m, san, gen, inc: Math.max(0, sum(M.map(f => f.inc)) - P.incidencias.filter(i => i.mes === m).length) }; });
  const vacio = s => s.nHist === 0 && s.origen.length === 1, vacios = Array.from({ length: 12 }, (_, m) => L.filter(s => s.mes === m + 1 && vacio(s)).length);
  return { ...P, extra, avisos: [...nuevos, ...P.avisos.filter(x => !(callar.has(x.origen) && x.texto.startsWith('No hay parte de actividad del')))], servicios: [...L, ...otros].filter(s => !excluir || !vacio(s)).sort(cmp(s => s.mes, s => s.dia ?? 0, s => s.ini ?? 0)),
    cruce: { servicios: L.length, comunes: P.servicios.length - otros.length, soloPartes: otros.length, conPartes: P.nPDF > 0, anterior: totales(h, P.anio - 1, excluir), antMeses: vacios.map((_, m) => totales(h, P.anio - 1, excluir, m + 1)), vacios, excluidos: excluir } };
}
// totales del año anterior: los escritos a mano y, si faltan, los del histórico
export function anterior(A, man) { const h = A.cruce?.anterior, m = man.anterior; return h ? { ...h, ...Object.fromEntries(Object.entries(m || {}).filter(([, v]) => v != null)) } : m; }

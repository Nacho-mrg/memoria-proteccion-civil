// Avisos, voluntarios, vehículos e informes de un periodo. Mismo contenido que Informes.swift (versión de Mac): cambiar los dos a la vez.
import { MES, persona, SANIT } from './lector.js';
const sum = a => a.reduce((x, y) => x + y, 0), u2 = n => String(n).padStart(2, '0'), cero = () => Array(12).fill(0);
// periodos
const P = (desde, hasta, nombre) => ({ desde, hasta, nombre, anual: !nombre, unMes: desde === hasta, meses: Array.from({ length: hasta - desde + 1 }, (_, i) => desde + i) });
export const ANUAL = P(1, 12, ''), MENSUAL = MES.slice(1).map((m, i) => P(i + 1, i + 1, m.toLowerCase()));
export const TRIMESTRE = ['primer', 'segundo', 'tercer', 'cuarto'].map((o, i) => P(i * 3 + 1, i * 3 + 3, `${o} trimestre`)), SEMESTRE = ['primer', 'segundo'].map((o, i) => P(i * 6 + 1, i * 6 + 6, `${o} semestre`));
export const frasePer = (p, a) => p.anual ? `el año ${a}` : p.unMes ? `el mes de ${p.nombre} de ${a}` : `el ${p.nombre} de ${a}`, tituloPer = p => p.nombre.charAt(0).toUpperCase() + p.nombre.slice(1);
// solo lo que cae en esos meses. El año anterior se compara con los mismos meses, si están en el histórico
export function recorta(A, p) {
  if (p.anual) return A; const si = m => p.meses.includes(m), f = l => l.filter(x => si(x.mes)), M = mesesDeAvisos(A), B = { ...A, servicios: f(A.servicios), intervenciones: f(A.intervenciones), incidencias: f(A.incidencias), revisiones: f(A.revisiones), avisos: A.avisos.filter((_, i) => M[i] == null || si(M[i])) };
  if (A.extra) B.extra = f(A.extra);
  if (A.cruce) { const a = p.meses.map(m => A.cruce.antMeses[m - 1]).filter(Boolean); B.cruce = { ...A.cruce, vacios: A.cruce.vacios.map((n, i) => si(i + 1) ? n : 0), anterior: a.length === p.meses.length ? Object.fromEntries(['servicios', 'horas', 'san', 'gen', 'inc'].map(k => [k, sum(a.map(x => x[k]))])) : null }; }
  return B;
}
export const recortaMan = (m, p) => p.anual ? m : { meses: Object.fromEntries(Object.entries(m.meses).filter(([k]) => p.meses.includes(+k))), ...(m.sinGente ? { sinGente: true } : {}) };
// avisos
export const TIPOS = ['Sin contar', 'Horas', 'Duplicados', 'Histórico', 'Fechas', 'Lectura', 'Falta el parte'];
const PAT = [/No es un parte|en blanco|No se ha podido abrir|No se puede saber|sin motivo ni valoración/, /Las horas de inicio|Dura [0-9]|Horas incompletas|Horas con comillas|Sin hora final/, /Copia exacta|Mismo servicio que|Misma intervención|Está dos veces/, /histórico/, /fecha|dice día/, /escaneado|ningún voluntario|Sin motivo escrito/];
export const tipo = a => { const i = PAT.findIndex(p => p.test(a.texto)); return i < 0 ? 6 : i; }, clave = a => a.origen + '\n' + a.texto;
// de qué mes es cada aviso: por el parte al que se refiere o por la fecha que cita. null: no se sabe
export function mesesDeAvisos(A) { const M = new Map(); for (const l of [A.servicios, A.intervenciones]) for (const s of l) for (const o of s.origen) M.set(o, s.mes); for (const l of [A.incidencias, A.revisiones]) for (const s of l) M.set(s.origen, s.mes);
  return A.avisos.map(a => M.get(a.origen) ?? (g => g ? +g[1] : null)(/(?:^|del )\d{1,2}\/(\d{1,2})(?!\d)/i.exec(a.texto))); }
// S: el parte es de una asistencia sanitaria; G: de una intervención general; '': ninguna de las dos (actividad, revisiones, histórico)
export function claseDeAvisos(A) { const M = new Map(); for (const i of A.intervenciones) for (const o of i.origen) M.set(o, SANIT.has(i.cat) ? 'S' : 'G'); return A.avisos.map(a => M.get(a.origen) ?? M.get(/^Copia exacta de (.+): se cuenta una sola vez/.exec(a.texto)?.[1]) ?? ''); }
// voluntarios. Con histórico: cada servicio suyo en el que un papel de la carpeta dice que esa persona estuvo, con la duración del servicio. Sin histórico: lo que pone el parte.
// La guardia de mañana va de 9:00 a 15:00 y la de tarde de 15:00 a 21:00: 6 horas cada una, y un día completo son dos guardias.
export const HORARIO = { M: [9, 15], T: [15, 21] };
export function asistencias(s) {
  const horas = c => HORARIO[c][1] - HORARIO[c][0]; if (s.van) return s.van.map(id => ({ id, clase: s.clase, h: HORARIO[s.clase] ? horas(s.clase) : s.dura }));
  if (s.sinParte) return []; const vistos = new Set();
  return s.ids.flatMap(id => { const q = persona(id); if (vistos.has(q)) return []; vistos.add(q); const t = s.turnos.filter(t => persona(t.id) === q);
    if (s.clase === 'E' || s.clase === 'N') return [{ id, clase: s.clase, h: sum(t.map(t => t.fin - t.ini)) }]; if (s.clase !== 'D') return [{ id, clase: s.clase, h: horas(s.clase) }];
    const c = ['M', 'T'].filter(c => !t.length || t.some(t => Math.min(t.fin, HORARIO[c][1]) - Math.max(t.ini, HORARIO[c][0]) >= 1)); return (c.length ? c : ['M']).map(c => ({ id, clase: c, h: horas(c) })); });
}
// lo que consta en el histórico y lo que tiene nombre: [asistencias con nombre, asistencias en total]
export const conNombre = A => A.cruce ? A.servicios.reduce(([a, b], s) => { const n = asistencias(s).length; return [a + n, b + (s.van ? Math.max(n, s.nHist) : n)]; }, [0, 0]) : null;
// con menos de 1 de cada 5 asistencias con nombre no se puede estimar el resto
export const estimable = A => { const c = conNombre(A); return !!c && c[0] > 0 && c[0] >= c[1] / 5; };
export function voluntarios(A) {
  const V = new Map(), formas = {}, est = estimable(A);
  for (const s of A.servicios) for (const x of asistencias(s)) { const q = persona(x.id), f = formas[q] ??= {}; f[x.id] = (f[x.id] || 0) + 1;
    if (!V.has(q)) V.set(q, { g: 0, e: 0, partes: 0, horas: cero(), mes: 0, dia: 0 }); const v = V.get(q); if (x.clase === 'E') v.e++; else v.g++;
    v.horas[s.mes - 1] += x.h; v.partes += x.h; if (s.mes > v.mes || (s.mes === v.mes && (s.dia ?? 0) > v.dia)) { v.mes = s.mes; v.dia = s.dia ?? 0; } }
  // estimación: los asistentes sin nombre de cada servicio se reparten entre los demás voluntarios según las veces que constan, sin pasar de una por persona
  if (est) { const Q = [...V].map(([q, v]) => ({ q, v, w: v.g + v.e }));
    for (const s of A.servicios) { if (!s.van) continue; const ya = new Set(s.van.map(persona)); let C = Q.filter(x => !ya.has(x.q)), f = Math.min(s.nHist - ya.size, C.length); const h = HORARIO[s.clase] ? HORARIO[s.clase][1] - HORARIO[s.clase][0] : s.dura;
      const da = (x, p) => { if (s.clase === 'E') x.v.e += p; else x.v.g += p; x.v.horas[s.mes - 1] += p * h; };
      while (f > 1e-9 && C.length) { const t = sum(C.map(x => x.w)), k = f / t, L = C.filter(x => k * x.w >= 1); if (!L.length) { C.forEach(x => da(x, k * x.w)); break; } L.forEach(x => da(x, 1)); f -= L.length; C = C.filter(x => !L.includes(x)); } } }
  return [...V].map(([q, v]) => { const t = sum(v.horas), total = est ? Math.round(t) : t, partes = est ? Math.min(total, Math.round(v.partes)) : t, servicios = Math.round(v.g + v.e), guardias = Math.min(servicios, Math.round(v.g)); return { guardias, eventos: servicios - guardias, servicios, horas: v.horas, total, partes, estimadas: total - partes, mes: v.mes, dia: v.dia, id: Object.entries(formas[q]).sort((a, b) => b[1] - a[1] || (a[0] < b[0] ? -1 : 1))[0][0] }; }).sort((a, b) => b.total - a.total || (a.id < b.id ? -1 : 1));
}
export function textoVoluntarios(A) {
  const c = conNombre(A), m = n => String(n).replace(/\B(?=(\d{3})+$)/g, '.'), fin = ' Cada guardia de mañana (9:00 a 15:00) o de tarde (15:00 a 21:00) cuenta 6 horas.';
  if (!c) return `Sale de los ${A.servicios.filter(s => !s.sinParte).length} partes de actividad de la carpeta. Con el histórico se pueden estimar también las horas de los servicios sin parte.` + fin;
  return `De las ${m(c[1])} asistencias del año, ${m(c[0])} tienen nombre en los partes de la carpeta. ` + (estimable(A) ? 'El histórico no dice quién fue a las demás: se reparten entre los voluntarios según lo que va cada uno, y salen como «estimadas». El total es aproximado.' : 'Son muy pocas para estimar las demás: mete más partes.') + fin;
}
const r1 = x => Math.round(x * 10) / 10;
export const hojasVoluntarios = (V, minimo, A) => { const e = estimable(A); return [['Voluntarios', [14, 12, 14, 12, 12, ...(e ? [16, 18] : []), 16, ...(minimo ? [16] : [])], ['Indicativo', 'Guardias', 'Preventivos', 'Servicios', 'Horas', ...(e ? ['Horas en partes', 'Horas estimadas'] : []), 'Último en partes', ...(minimo ? [`Menos de ${minimo} h`] : [])], V.map(v => [v.id, v.guardias, v.eventos, v.servicios, r1(v.total), ...(e ? [r1(v.partes), r1(v.estimadas)] : []), corta(v.mes, v.dia), ...(minimo ? [v.total < minimo ? 'Sí' : ''] : [])])],
  ['Horas por mes', [14, ...Array(13).fill(11)], ['Indicativo', ...MES.slice(1), 'Total'], V.map(v => [v.id, ...v.horas.map(r1), r1(v.total)])], ['Cómo se calcula', [150], ['Cómo se calcula'], [[textoVoluntarios(A)]]]]; };
export const corta = (m, d) => `${d > 0 ? u2(d) : '?'}/${u2(m)}`;
// vehículos
export function vehiculos(A) {
  const V = new Map(), de = v => { const k = v === 'vehículo' ? 'Sin identificar' : v; if (!V.has(k)) V.set(k, { id: k, rev: cero(), ultima: null, inc: [] }); return V.get(k); }, n = x => x.mes * 100 + (x.dia ?? 0);
  for (const r of A.revisiones) { const v = de(r.veh); v.rev[r.mes - 1]++; if (!v.ultima || n(v.ultima) < n(r)) v.ultima = r; } for (const i of A.incidencias) de(i.veh).inc.push(i);
  const s = v => v.id === 'Sin identificar' ? 1 : 0; return [...V.values()].map(v => ({ ...v, n: sum(v.rev) })).sort((a, b) => s(a) - s(b) || (a.id < b.id ? -1 : 1));
}

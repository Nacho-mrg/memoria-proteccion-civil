// Avisos, voluntarios, vehículos e informes de un periodo. Mismo contenido que Informes.swift (versión de Mac): cambiar los dos a la vez.
import { MES, persona } from './lector.js';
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
// voluntarios: solo sale de los partes de actividad, el histórico no dice quién fue. P es lo leído de los partes, sin el histórico
export function voluntarios(P) {
  const V = new Map(), formas = {};
  for (const s of P.servicios) { if (s.sinParte) continue;
    for (const i of s.ids) { const f = formas[persona(i)] ??= {}; f[i] = (f[i] || 0) + 1; }
    for (const q of new Set(s.ids.map(persona))) { if (!V.has(q)) V.set(q, { guardias: 0, eventos: 0, horas: cero(), mes: 0, dia: 0 }); const v = V.get(q); if (s.clase === 'E') v.eventos++; else v.guardias++;
      v.horas[s.mes - 1] += sum(s.turnos.filter(t => persona(t.id) === q).map(t => t.fin - t.ini)); if (s.mes > v.mes || (s.mes === v.mes && (s.dia ?? 0) > v.dia)) { v.mes = s.mes; v.dia = s.dia ?? 0; } } }
  return [...V].map(([q, v]) => ({ ...v, id: Object.entries(formas[q]).sort((a, b) => b[1] - a[1] || (a[0] < b[0] ? -1 : 1))[0][0], total: sum(v.horas), servicios: v.guardias + v.eventos })).sort((a, b) => b.total - a.total || (a.id < b.id ? -1 : 1));
}
export const corta = (m, d) => `${d > 0 ? u2(d) : '?'}/${u2(m)}`;
const r2 = x => Math.round(x * 100) / 100;
export const hojasVoluntarios = (V, minimo) => [['Voluntarios', [14, 12, 14, 12, 12, 16, ...(minimo ? [16] : [])], ['Indicativo', 'Guardias', 'Preventivos', 'Servicios', 'Horas', 'Último servicio', ...(minimo ? [`Menos de ${minimo} h`] : [])], V.map(v => [v.id, v.guardias, v.eventos, v.servicios, r2(v.total), corta(v.mes, v.dia), ...(minimo ? [v.total < minimo ? 'Sí' : ''] : [])])],
  ['Horas por mes', [14, ...Array(13).fill(11)], ['Indicativo', ...MES.slice(1), 'Total'], V.map(v => [v.id, ...v.horas.map(r2), r2(v.total)])]];
// vehículos
export function vehiculos(A) {
  const V = new Map(), de = v => { const k = v === 'vehículo' ? 'Sin identificar' : v; if (!V.has(k)) V.set(k, { id: k, rev: cero(), ultima: null, inc: [] }); return V.get(k); }, n = x => x.mes * 100 + (x.dia ?? 0);
  for (const r of A.revisiones) { const v = de(r.veh); v.rev[r.mes - 1]++; if (!v.ultima || n(v.ultima) < n(r)) v.ultima = r; } for (const i of A.incidencias) de(i.veh).inc.push(i);
  const s = v => v.id === 'Sin identificar' ? 1 : 0; return [...V.values()].map(v => ({ ...v, n: sum(v.rev) })).sort((a, b) => s(a) - s(b) || (a.id < b.id ? -1 : 1));
}

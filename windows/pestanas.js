// Pestañas Avisos, Voluntarios y Vehículos (en Mac, Pestanas.swift). ctx lo pone app.js: lo que hay abierto y lo que se puede hacer.
import { MES, fmt, persona } from './lector.js';
import { TIPOS, tipo, clave, claseDeAvisos, voluntarios, estimable, textoVoluntarios, vehiculos, corta } from './informes.js';
export const el = (t, c, ...h) => { const e = document.createElement(t); if (c) e.className = c; e.append(...h.filter(x => x != null)); return e; };
const boton = (t, c, f) => { const b = el('button', c, t); b.onclick = f; return b; }, marca = (t, si, f) => { const i = el('input'); i.type = 'checkbox'; i.checked = si; i.onchange = () => f(i.checked); return el('label', 'ch', i, t ? el('span', '', t) : null); };
const abre = (ctx, o) => ctx.origen && /\.pdf$/i.test(o) ? boton('Abrir parte', 'enl', () => ctx.abreParte(o)) : null, casa = (n, x) => { const f = document.activeElement?.dataset?.f; n.replaceChildren(...x.filter(Boolean)); if (f) n.querySelector(`[data-f="${CSS.escape(f)}"]`)?.focus(); };
let filtro = -1, clase = '', hechos = false, orden = 4;
export const pendientes = ctx => ctx.A.avisos.filter(a => !ctx.revisados.has(clave(a))).length;
export function avisos(n, ctx) {
  const K = claseDeAvisos(ctx.A), L = ctx.A.avisos.map((a, i) => ({ a, t: tipo(a), k: K[i], p: !ctx.revisados.has(clave(a)) })), pend = L.filter(x => x.p).length, hay = new Set(L.map(x => x.t)); if (filtro >= 0 && !hay.has(filtro)) filtro = -1; if (clase && !K.includes(clase)) clase = '';
  const pinta = () => avisos(n, ctx), chip = (f, t, c, si, pon) => { const b = boton(c == null ? t : `${t} ${c}`, '', () => { pon(); pinta(); }); b.dataset.f = f; b.setAttribute('aria-pressed', si); return b; }, deLado = L.filter(x => x.p !== hechos), deClase = deLado.filter(x => !clase || x.k === clase), V = deClase.filter(x => filtro < 0 || x.t === filtro);
  if (!L.length) return casa(n, [el('p', '', 'No hay nada que revisar.')]);
  const todos = boton(hechos ? 'Devolver estos a sin revisar' : 'Marcar estos como revisados', '', () => ctx.revisa(V.map(x => x.a), !hechos)); todos.disabled = !V.length; todos.dataset.f = 'todos';
  const grupo = (t, c, ...h) => { const d = el('div', c, ...h); d.setAttribute('role', 'group'); d.setAttribute('aria-label', t); return d; };
  casa(n, [el('p', '', hechos ? 'Lo que ya has comprobado. Si alguno necesita otra vuelta, devuélvelo a sin revisar.' : 'Cosas que la aplicación ha visto raras en los partes o en el histórico. Marca las que ya hayas comprobado: no cambia ninguna cifra, solo pasa a «Revisados».'),
    el('div', 'f avf', grupo('Revisados o no', 'seg', chip('l0', 'Sin revisar', pend, !hechos, () => { hechos = false; }), chip('l1', 'Revisados', L.length - pend, hechos, () => { hechos = true; })), grupo('Sanitario o general', 'seg', ...[['', 'Todos'], ['S', 'Sanitario'], ['G', 'General']].map(([k, t]) => chip('k' + k, t, k ? deLado.filter(x => x.k === k).length : null, clase === k, () => { clase = k; })).map((b, i) => { b.disabled = i > 0 && !K.includes('SG'[i - 1]); return b; })), el('span', 's'), todos),
    grupo('Tipo de aviso', 'chips', chip('c-1', 'Todos los tipos', deClase.length, filtro < 0, () => { filtro = -1; }), ...TIPOS.map((x, t) => hay.has(t) ? chip('c' + t, x, deClase.filter(y => y.t === t).length, filtro === t, () => { filtro = t; }) : null)),
    clase ? el('p', 'g', `Solo los de partes asistenciales ${clase === 'S' ? 'sanitarios' : 'de intervenciones generales'}. Los de actividad y de vehículos salen en «Todos».`) : null,
    V.length ? null : el('p', deLado.length || hechos ? 'g' : 'bien', deLado.length ? 'No hay ninguno con estos filtros.' : hechos ? 'Todavía no has revisado ninguno.' : 'Todo revisado'),
    el('ul', 'avs', ...V.map(x => { const c = marca('', !x.p, s => ctx.revisa([x.a], s)); c.firstChild.setAttribute('aria-label', 'Revisado: ' + x.a.texto); return el('li', '', c, el('small', 'tp', TIPOS[x.t]), el('div', 's', x.a.texto, el('small', '', x.a.origen)), hechos ? boton('Devolver a sin revisar', 'enl', () => ctx.revisa([x.a], false)) : null, abre(ctx, x.a.origen)); }))]);
}
export function personas(n, ctx) {
  const V = voluntarios(ctx.A), est = estimable(ctx.A), ancho = est ? 150 : 260, k = [null, v => v.guardias, v => v.eventos, v => v.servicios, v => v.total, v => v.mes * 100 + v.dia, v => v.partes, v => v.estimadas], min = ctx.ops.minimo, mx = Math.max(1, ...V.map(v => v.total)), pinta = () => personas(n, ctx), cols = [['Indicativo', 0], ['Guardias', 1], ['Preventivos', 2], ['Servicios', 3], ['Horas', 4], ...(est ? [['En partes', 6], ['Estimadas', 7]] : []), ['Último en partes', 5]]; if (!est && orden > 5) orden = 4;
  if (!V.length) return casa(n, [el('p', '', 'No hay partes de actividad con voluntarios. El histórico no dice quién fue a cada servicio, así que hace falta la carpeta del año.')]);
  const L = [...V].sort(orden ? (a, b) => k[orden](b) - k[orden](a) || (a.id < b.id ? -1 : 1) : (a, b) => persona(a.id) < persona(b.id) ? -1 : 1), t = el('table', 'vol'), i = el('input'); i.inputMode = 'numeric'; i.value = min || ''; i.placeholder = 0; i.dataset.f = 'min'; i.setAttribute('aria-label', 'Horas mínimas al año');
  i.oninput = () => { i.value = i.value.replace(/\D/g, '').slice(0, 5); ctx.minimo(+i.value || 0); pinta(); };
  t.append(el('tr', '', ...cols.map(([x, j]) => { const b = boton(x, orden === j ? 'enl on' : 'enl', () => { orden = j; pinta(); }); b.dataset.f = 'o' + j; b.title = 'Ordenar'; return el('th', '', b); }), el('th')));
  for (const v of L) { const poco = min > 0 && v.total < min, b = el('i', poco ? 'poco' : ''), e = est ? el('i', poco ? 'poco est' : 'est') : null; b.style.width = ancho * v.partes / mx + 'px'; if (e) e.style.width = ancho * v.estimadas / mx + 'px';
    t.append(el('tr', '', el('td', '', el('b', '', v.id)), ...[v.guardias, v.eventos, v.servicios].map(x => el('td', '', String(x))), el('td', poco ? 'a' : '', el('b', '', fmt(v.total))), ...(est ? [el('td', '', fmt(v.partes)), el('td', 'g', fmt(v.estimadas))] : []), el('td', '', corta(v.mes, v.dia)), el('td', 'br', b, e, poco ? el('small', '', `faltan ${fmt(min - v.total)} h`) : null))); }
  casa(n, [el('p', '', textoVoluntarios(ctx.A) + ` Son datos personales: no van en la memoria, solo en su propio Excel.`),
    el('div', 'f', 'Señalar a quien no llegue a', i, 'horas al año', min ? el('span', 'g', `(${V.filter(v => v.total < min).length} de ${V.length})`) : null, el('span', 's'), boton('Guardar Excel de voluntarios…', '', () => ctx.guardaVol(V))), t]);
}
export function parque(n, ctx) {
  const V = vehiculos(ctx.A), mas = (ctx.A.extra ?? []).reduce((a, x) => a + x.inc, 0); if (!V.length) return casa(n, [el('p', '', 'No hay revisiones ni incidencias de vehículos en los partes.')]);
  const t = el('table', 'veh'); t.append(el('tr', '', ...['Vehículo', ...MES.slice(1).map(m => m.slice(0, 3)), 'Total', 'Última', 'Incidencias'].map(x => el('th', '', x))));
  for (const v of V) t.append(el('tr', '', el('td', '', el('b', '', v.id)), ...v.rev.map((r, m) => { const c = el('td', '', el('i', r ? 'si' : '', r ? String(r) : '')); c.title = `${v.id}, ${MES[m + 1].toLowerCase()}: ${r} ${r === 1 ? 'revisión' : 'revisiones'}`; return c; }), el('td', '', el('b', '', String(v.n))), el('td', '', v.ultima ? corta(v.ultima.mes, v.ultima.dia) : '–'), el('td', v.inc.length ? 'a' : '', el('b', '', String(v.inc.length)))));
  const I = V.filter(v => v.inc.length);
  casa(n, [el('p', '', 'Revisiones de cada vehículo mes a mes, según los partes de revisión de la carpeta, y sus incidencias.'), t, el('h2', 'sep', 'Incidencias'), I.length ? null : el('p', '', 'No consta ninguna en los partes.'),
    el('div', 'incs', ...I.flatMap(v => [el('h3', '', v.id), el('ul', '', ...v.inc.map(i => el('li', '', el('div', 's', `${corta(i.mes, i.dia)}: ${i.texto}`, el('small', '', i.origen.split('/').pop())), abre(ctx, i.origen))))])),
    mas ? el('p', 'g', mas === 1 ? 'Hay 1 más en el histórico, sin detalle.' : `Hay ${mas} más en el histórico, sin detalle.`) : null]);
}

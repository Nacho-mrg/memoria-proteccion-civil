// Memoria en Word y Excel de control. Mismo contenido que Memoria.swift (versión de Mac).
import { MES, llano, limpio, persona, SANIT, IN, EL, VE, OG, NU, NOMBRE, totalHoras, gente, fmt, frase, especial, notasUtiles, PUEBLOS } from './lector.js';
import { anterior } from './historico.js';
import { ANUAL, frasePer, tituloPer, recorta, recortaMan, TIPOS, tipo, clave, vehiculos, corta } from './informes.js';
export const ORDEN = ['M', 'T', 'D', 'N', 'E'];
const u2 = n => String(n).padStart(2, '0'), sum = a => a.reduce((x, y) => x + y, 0), si = x => x != null;
const pon = m => ({ ...m, get n() { return sum(ORDEN.map(k => this.t[k])); }, get vacio() { return this.n + this.horas + this.san + this.gen + this.inc === 0; } });
export function calcular(A, m) {
  const s = A.servicios.filter(x => x.mes === m), i = A.intervenciones.filter(x => x.mes === m), t = { M: 0, T: 0, D: 0, N: 0, E: 0 };
  for (const x of s) t[x.clase]++;
  const san = i.filter(x => SANIT.has(x.cat)).length;
  const x = A.extra?.find(e => e.mes === m) ?? { san: 0, gen: 0, inc: 0 }; let vol = new Set(s.flatMap(x => x.ids).map(persona)).size, volMin = false;
  if (A.cruce) { vol = Math.max(vol, ...s.map(gente)); volMin = s.some(e => e.nHist > 0 && !e.ids.length); }      // el histórico no dice quién fue
  return pon({ t, horas: Math.round(sum(s.map(totalHoras))), vol, volMin, san: san + x.san, gen: i.length - san + x.gen, inc: A.incidencias.filter(x => x.mes === m).length + x.inc });
}
export function final(A, m, man) {
  const r = calcular(A, m), o = man.meses[m]; if (!o) return r;
  for (const k of ORDEN) if (si(o[k])) r.t[k] = o[k];
  if (si(o.vol)) r.volMin = false;
  for (const k of ['horas', 'vol', 'san', 'gen', 'inc']) if (si(o[k])) r[k] = o[k];
  return r;
}
// ZIP sin compresión
const TABLA = Uint32Array.from({ length: 256 }, (_, i) => { let c = i; for (let k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1; return c >>> 0; });
export class Zip {
  d = []; dir = []; n = 0; pos = 0; ld = 0;
  campos(x) { const o = []; for (const [v, b] of x) for (let i = 0; i < b; i++) o.push(Math.floor(v / 2 ** (8 * i)) & 255); return Uint8Array.from(o); }
  add(nombre, c) {
    const U = new TextEncoder(); if (typeof c === 'string') c = U.encode(c); const nm = U.encode(nombre);
    let k = 0xFFFFFFFF; for (const b of c) k = TABLA[(k ^ b) & 255] ^ (k >>> 8); const crc = (k ^ 0xFFFFFFFF) >>> 0;
    const com = this.campos([[20, 2], [0x800, 2], [0, 2], [0, 2], [0x5C21, 2], [crc, 4], [c.length, 4], [c.length, 4], [nm.length, 2], [0, 2]]);
    const e = [this.campos([[0x02014b50, 4], [20, 2]]), com, this.campos([[0, 2], [0, 2], [0, 2], [0, 4], [this.pos, 4]]), nm]; this.dir.push(...e); this.ld += sum(e.map(x => x.length));
    const f = [this.campos([[0x04034b50, 4]]), com, nm, c]; this.d.push(...f); this.pos += sum(f.map(x => x.length)); this.n++;
  }
  get datos() { const t = [...this.d, ...this.dir, this.campos([[0x06054b50, 4], [0, 4], [this.n, 2], [this.n, 2], [this.ld, 4], [this.pos, 4], [0, 2]])], o = new Uint8Array(sum(t.map(x => x.length))); let p = 0; for (const x of t) { o.set(x, p); p += x.length; } return o; }
}
const esc = s => String(s).replace(/[\x00-\x08\x0b-\x1f]/g, '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
export const miles = n => String(n).replace(/\B(?=(\d{3})+(?!\d))/g, '.');
function lista(x) { if (x.length < 2) return x[0] ?? ''; const u = x[x.length - 1]; return x.slice(0, -1).join(', ') + (/^h?i(?!e)/.test(llano(u.replace(/\*/g, ''))) ? ' e ' : ' y ') + u; }
const num = (n, s, p) => `**${n} ${n === 1 ? s : p}**`, min1 = s => s.charAt(0).toLowerCase() + s.slice(1);
const L2 = document.createElement('canvas').getContext('2d');
const dim = p => { const v = new DataView(p.buffer, p.byteOffset); return [v.getUint32(16), v.getUint32(20)]; };
const aURL = u => { let s = ''; for (let i = 0; i < u.length; i += 32768) s += String.fromCharCode(...u.subarray(i, i + 32768)); return 'data:image/png;base64,' + btoa(s); };
const deURL = u => Uint8Array.from(atob(u.split(',')[1]), c => c.charCodeAt(0));
export async function aPNG(d) { const b = await createImageBitmap(new Blob([d])), c = document.createElement('canvas'); c.width = b.width; c.height = b.height; c.getContext('2d').drawImage(b, 0, 0); return deURL(c.toDataURL('image/png')); }

class Doc {
  piezas = [];      // lo mismo, para el PDF
  body = ''; media = []; id = 10; y = 0; pag = 0; marcas = {}; alto = 720; ancho = 482;
  avanza(h, nueva, junto = 0) { if (nueva || this.y + h + junto > this.alto) { this.pag++; this.y = h; } else this.y += h; }
  altura(t, tam, w) { L2.font = `${tam * 10}px "Trebuchet MS", sans-serif`; let n = 1, l = ''; for (const p of t.split(' ')) { const x = l ? l + ' ' + p : p; if (l && L2.measureText(x).width / 10 > w) { n++; l = p; } else l = x; } return n * tam * 1.161 * 1.1; }
  run(t, { b, sz, hl } = {}) { return `<w:r><w:rPr>${b ? '<w:b/>' : ''}${sz ? `<w:sz w:val="${sz}"/><w:szCs w:val="${sz}"/>` : ''}${hl ? '<w:highlight w:val="yellow"/>' : ''}</w:rPr><w:t xml:space="preserve">${esc(t)}</w:t></w:r>`; }
  rico(t, sz) { return t.split(/(\*\*.+?\*\*|\[\[.+?\]\])/).filter(Boolean).map(x => /^\*\*.+\*\*$/.test(x) ? this.run(x.slice(2, -2), { b: true, sz }) : /^\[\[.+\]\]$/.test(x) ? this.run('[' + x.slice(2, -2) + ']', { sz, hl: true }) : this.run(x, { sz })).join(''); }
  P(t, { estilo, ppr = '', sz, nueva } = {}) { this.piezas.push({ k: 'p', t, e: estilo, tam: (sz ?? 20) / 2, nueva, antes: ppr.includes('w:before="900"') ? 45 : 0, junto: ppr.includes('keepNext') });
    this.body += `<w:p><w:pPr>${estilo ? `<w:pStyle w:val="${estilo}"/>` : ''}${nueva ? '<w:pageBreakBefore/>' : ''}${ppr}</w:pPr>${this.rico(t, sz)}</w:p>`; const lb = estilo === 'ListBullet';
    this.avanza(this.altura(t.replace(/\*\*/g, ''), (sz ?? 20) / 2, lb ? this.ancho - 36 : this.ancho) + (lb ? 1.5 : 5), nueva); }
  H(t, n, marca, nueva) { this.id++; this.piezas.push({ k: 'h', t, n, m: marca, nueva, junto: true });
    this.body += `<w:p><w:pPr><w:pStyle w:val="Heading${n}"/>${nueva ? '<w:pageBreakBefore/>' : ''}</w:pPr>${marca ? `<w:bookmarkStart w:id="${this.id}" w:name="${marca}"/>` : ''}${this.run(t)}${marca ? `<w:bookmarkEnd w:id="${this.id}"/>` : ''}</w:p>`;
    this.avanza([0, 47, 31, 24][n], nueva, 30); if (marca) this.marcas[marca] = this.pag; }
  grafico(d, cm, alt) { const [w, h] = dim(d); this.id++; const cx = Math.trunc(cm * 360000), cy = Math.trunc(cx * h / w);
    return [cx, cy, `<a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:nvPicPr><pic:cNvPr id="${this.id}" name="${esc(alt)}"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="@@"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="${cx}" cy="${cy}"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic>`]; }
  IMG(d, cm, alt, antes = 60) { if (!d || !d.length) return; const [cx, cy, g] = this.grafico(d, cm, alt); this.media.push([`img${this.media.length + 1}.png`, d]); this.piezas.push({ k: 'img', src: aURL(d), cm, r: cy / cx, antes: antes / 20, alt });
    this.body += `<w:p><w:pPr><w:spacing w:before="${antes}" w:after="80" w:line="240" w:lineRule="auto"/><w:jc w:val="center"/></w:pPr><w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0"><wp:extent cx="${cx}" cy="${cy}"/><wp:docPr id="${this.id}" name="${esc(alt)}" descr="${esc(alt)}"/>${g.replace('@@', 'rI' + this.media.length)}</wp:inline></w:drawing></w:r></w:p>`;
    this.avanza(cy / 12700 + antes / 20 + 7); }
  TAB(filas, ws) { this.piezas.push({ k: 'tab', filas, ws });
    const bd = ['top', 'left', 'bottom', 'right', 'insideH', 'insideV'].map(b => `<w:${b} w:val="single" w:sz="4" w:color="B9C9A6"/>`).join('');
    this.body += `<w:tbl><w:tblPr><w:tblW w:w="${sum(ws)}" w:type="dxa"/><w:tblBorders>${bd}</w:tblBorders><w:tblLayout w:type="fixed"/></w:tblPr><w:tblGrid>${ws.map(w => `<w:gridCol w:w="${w}"/>`).join('')}</w:tblGrid>` + filas.map((f, i) => '<w:tr><w:trPr><w:cantSplit/></w:trPr>' + f.map((c, j) => `<w:tc><w:tcPr><w:tcW w:w="${ws[j]}" w:type="dxa"/></w:tcPr><w:p><w:pPr>${i < filas.length - 1 ? '<w:keepNext/>' : ''}<w:spacing w:before="20" w:after="20" w:line="240" w:lineRule="auto"/><w:jc w:val="${j ? 'right' : 'left'}"/></w:pPr>${this.run(c, { b: i === 0 || f[0] === 'Total' })}</w:p></w:tc>`).join('') + '</w:tr>').join('') + '</w:tbl>';
    this.avanza(filas.length * 14.1); this.P('', { ppr: '<w:spacing w:after="60"/>' }); }
}
function barras(d, titulo) {
  const v = d.filter(e => e[1] > 0); if (!v.length) return null; const w = 610, fila = 34, h = 58 + fila * v.length, k = 2.5, mx = Math.max(...v.map(e => e[1]));
  const c = document.createElement('canvas'); c.width = w * k; c.height = Math.trunc(h * k); const g = c.getContext('2d'); g.scale(k, k); g.fillStyle = '#fff'; g.fillRect(0, 0, w, h);
  const F = s => { g.font = `${s}px "Trebuchet MS", sans-serif`; g.fillStyle = '#404040'; g.textBaseline = 'middle'; };
  F(15); g.textAlign = 'center'; g.fillText(titulo, w / 2, 19); F(12.5); const izq = Math.max(...v.map(e => g.measureText(e[0]).width)) + 20;
  v.forEach((e, i) => { const y = 44 + fila * i + 6; F(12.5); g.textAlign = 'right'; g.fillText(e[0], izq - 10, y + 11.5); const L = (w - izq - 60) * e[1] / mx; g.fillStyle = '#6c8eeb'; g.fillRect(izq, y, L, 22); F(12.5); g.textAlign = 'left'; g.fillText(miles(e[1]), izq + L + 6, y + 11.5); });
  g.fillStyle = '#bababa'; g.fillRect(izq - 1, 40, 1, h - 50); return deURL(c.toDataURL('image/png'));
}
// la memoria en Word y lo que hace falta para el PDF (papel.js): del año entero o de un periodo
export function generarWord(A, man, R, per = ANUAL) { A = recorta(A, per); man = recortaMan(man, per); let ind = {}, d; for (let i = 0; i < 2; i++) { d = componer(A, man, R, ind, per); ind = d.marcas; }
  const cab = per.anual ? `Memoria de Protección Civil Guadarrama ${A.anio}` : `Informe de Protección Civil Guadarrama, ${per.nombre} de ${A.anio}`; return { word: empaquetar(d, cab, R), papel: { cab, piezas: d.piezas, marca: aURL(R.marca) } }; }
const textoVacios = A => { const n = A.cruce?.excluidos ? sum(A.cruce.vacios) : 0; return !n ? '' : n === 1 ? ' No se cuenta un servicio del histórico en el que no consta ningún asistente.' : ` No se cuentan ${n} servicios del histórico en los que no consta ningún asistente.`; };
const contar = l => { const c = {}; for (const i of l) c[i.cat] = (c[i.cat] || 0) + 1; return Object.entries(c).sort((a, b) => b[1] - a[1] || (a[0] < b[0] ? -1 : 1)); };
const SING = { [IN]: 'incendio', [EL]: 'elemento caído en la vía pública', [VE]: 'incidencia de tráfico', [OG]: 'otro aviso' };
function componer(A, man, R, PG, per) {
  const d = new Doc(), anio = A.anio, F = [null, ...MES.slice(1).map((_, i) => final(A, i + 1, man))], MM = per.meses, el = frasePer(per, anio), vacios = MM.filter(m => F[m].vacio), hi = !!A.cruce, los = hi ? 'datos' : 'partes';
  const LB = { estilo: 'ListBullet' }, low = m => MES[m].toLowerCase();
  d.body += '<w:p><w:pPr><w:spacing w:before="600"/></w:pPr></w:p>'; d.piezas.push({ k: 'hueco', h: 42 });
  d.IMG(R.logo, 9.5, 'Escudo de Protección Civil Guadarrama'); d.IMG(R.foto, 10.2, 'Foto de portada', 200);
  d.P(per.anual ? 'Memoria Servicios' : 'Informe Servicios', { estilo: 'Portada', ppr: '<w:spacing w:before="900"/>' }); d.P(per.anual ? `Protección Civil ${anio}` : `${tituloPer(per)} de ${anio}`, { estilo: 'Portada' }); d.pag = 0;
  d.H('Contenido', 1, null, true);
  const toc = (t, k, ind = 0) => { d.piezas.push({ k: 'toc', t, m: k, ind: ind / 20 }); d.body += `<w:p><w:pPr><w:tabs><w:tab w:val="right" w:leader="dot" w:pos="9630"/></w:tabs><w:spacing w:before="30" w:after="50"/><w:ind w:left="${ind}"/></w:pPr><w:hyperlink w:anchor="${k}">${d.run(t, { sz: 22 })}<w:r><w:tab/></w:r>${d.run(String(PG[k] ?? 1), { sz: 22 })}</w:hyperlink></w:p>`; d.avanza(18); };
  toc('1.  Presentación', 's1'); toc(`2.  Datos ${per.anual ? 'Anuales' : 'Totales'} de los Servicios y Preventivos`, 's2'); toc('3.  Datos Mensuales de los Servicios y Preventivos', 's3'); for (const m of MM) toc(MES[m], 'm' + m, 280);
  d.H('1. Presentación', 1, 's1');
  d.P(`La presente memoria recoge aquellos datos relativos a los servicios realizados durante ${el} de servicios ordinarios y preventivos tanto en la localidad de Guadarrama como en otras localidades. Para ello, se adjuntarán tablas y gráficos para aclarar datos y mostrar de una manera más visual los datos que se van a exponer en todo el documento.`);
  d.P(`El objetivo de esta memoria es exponer, de una manera visual y objetiva, la importancia y la relevancia de la agrupación de voluntarios de Protección Civil Guadarrama como servicio público que garantiza una respuesta rápida ante los diferentes tipos de emergencias y catástrofes habidas en el municipio de índole natural o provocadas por la actuación humana.`);
  d.P(`Los datos que se reflejan en este documento expresan la información de una manera ${per.anual ? 'anual' : 'global'} y mensual, teniendo como finalidad reflejar la actividad realizada con una visión de los servicios realizados.`);
  d.P('Los datos que se van a exponer son:', { nueva: true });
  d.P(`**Servicios realizados dentro del municipio**: Dentro de esta categoría se encuentran tanto los eventos realizados a petición de la administración, como los servicios de guardia ordinaria.`);
  d.P(`**Servicios preventivos**: en esta categoría se engloban tanto los preventivos realizados en nuestro municipio como los realizados en colaboración con las agrupaciones de protección civil de otras localidades.`);
  d.P(`**Información sobre las intervenciones realizadas**. Este punto engloba tanto las intervenciones sanitarias como las generales (incendios, actuaciones en apoyo a Policía Local o incidentes por viento, entre otros). Cabe destacar que se hablará también de intervenciones realizadas en los preventivos de otras localidades.`);
  d.P(`En este apartado se incluye la categoría “avisos nulos”, en donde se recogen todas las llamadas recibidas en donde finalmente no se ha realizado ninguna intervención o no ha hecho falta nuestra presencia; como quemas controladas.`);
  d.P(`También hablaremos de las incidencias de los vehículos que se han producido durante ${el}.`);
  d.H(`Datos ${per.anual ? 'Anuales' : 'Totales'} de los Servicios y Preventivos`, 2, 's2');
  const T = f => sum(MM.map(m => f(F[m]))), TS = T(x => x.n), TH = T(x => x.horas), TA = T(x => x.san), TG = T(x => x.gen), TI = T(x => x.inc);
  const top = f => MM.filter(m => f(F[m]) > 0).sort((a, b) => f(F[b]) - f(F[a])), ts = top(x => x.n);
  let t = `En ${el} se han realizado un total de **${miles(TS)}** servicios. De estos servicios, se han realizado un total de **${miles(TH)}** horas aproximadamente gracias a la implicación de los voluntarios.`;
  if (ts.length > 1) t += ` Cabe destacar que los meses con más servicios realizados son **${low(ts[0])}**, con **${F[ts[0]].n}** servicios, y **${low(ts[1])}**, con **${F[ts[1]].n}**.`;
  d.P(t);
  const marca = m => MES[m] + (vacios.includes(m) ? '*' : '');
  d.TAB([['Mes', 'Nº Servicios', 'Nº Horas'], ...MM.map(m => [marca(m), String(F[m].n), miles(F[m].horas)]), ['Total', miles(TS), miles(TH)]], [2200, 1700, 1700]);
  if (vacios.length) d.P(`* Sin ${los}${hi ? '' : ' archivados'} de ${lista(vacios.map(low))}.`, { sz: 17 });
  const sin = A.servicios.filter(s => s.sinParte && s.hHist == null && !si(man.meses[s.mes]?.M)).length;
  d.P((hi ? `Los servicios y las horas proceden del histórico de la aplicación de la agrupación (asistentes por duración de cada servicio)${A.cruce.conPartes ? ', completado con los partes archivados sin contar dos veces los que coinciden' : ''}.` : 'Las horas son la suma de las horas de cada voluntario que figuran en los partes de actividad.') + (sin > 0 ? ` ${sin === 1 ? 'Un servicio sin parte de actividad, contabilizado' : `Los ${sin} servicios sin parte de actividad, contabilizados`} a partir de los partes asistenciales y de las revisiones de vehículos, no ${sin === 1 ? 'suma' : 'suman'} horas.` : '') + textoVacios(A), { sz: 17 });
  if (MM.length > 1) d.IMG(barras(MM.map(m => [MES[m], F[m].n]), 'Nº de servicios por mes'), 14, 'Número de servicios por mes');
  d.P(`Así mismo durante ${per.anual ? `el ${anio}` : el} se realizaron un total de **${TA + TG}** intervenciones de las cuales **${TA}** fueron de carácter sanitario y **${TG}** de carácter general. Paralelamente, se han registrado un total de **${TI}** incidencias de vehículos.`, { ppr: '<w:keepNext/>' });
  d.TAB([['', 'Intervención Sanitaria', 'Intervención General', 'Incidencias'], ...MM.map(m => [marca(m), String(F[m].san), String(F[m].gen), String(F[m].inc)]), ['Total', String(TA), String(TG), String(TI)]], [2000, 2300, 2200, 1500]);
  const cont = contar(A.intervenciones), rank = s => cont.filter(c => SANIT.has(c[0]) === s).slice(0, 3).map(c => `**${c[0].toLowerCase()} (${c[1]})**`), ng = A.intervenciones.filter(i => !SANIT.has(i.cat)).length, ns = A.intervenciones.length - ng;
  if (ng > 0) d.P(`De las ${ng} intervenciones generales con parte asistencial, las más frecuentes fueron: ${lista(rank(false))}.`);
  if (ns > 0) d.P(`En cuanto a las ${ns} intervenciones sanitarias con parte asistencial, las más frecuentes fueron: ${lista(rank(true))}.`);
  const ti0 = top(x => x.san + x.gen);
  if (MM.length > 1 && ti0.length) { const x = F[ti0[0]].san + F[ti0[0]].gen, ig = ti0.filter(m => F[m].san + F[m].gen === x).sort((a, b) => a - b); d.P(ig.length === 1 ? `Así mismo el mes con más intervenciones realizadas fue **${low(ig[0])}**, con ${x}.` : `Así mismo los meses con más intervenciones realizadas fueron ${lista(ig.map(m => `**${low(m)}**`))}, con ${x} intervenciones cada uno.`); }
  if (cont.length) d.IMG(barras(cont, 'Intervenciones por categoría'), 14, 'Intervenciones por categoría');
  const a = anterior(A, man);
  if (a) { const dif = (n, v, s) => !si(v) ? null : n === v ? `los mismos ${s}` : `**${miles(Math.abs(n - v))}** ${s} ${n < v ? 'menos' : 'más'}`;
    const x = [dif(TS, a.servicios, 'servicios'), dif(TH, a.horas, 'horas'), si(a.san) && si(a.gen) ? dif(TA + TG, a.san + a.gen, 'intervenciones') : null, dif(TI, a.inc, 'incidencias de vehículos')].filter(Boolean);
    if (x.length) d.P(`Respecto al ${per.anual ? `año ${anio - 1}` : `mismo periodo de ${anio - 1}`}, se han registrado ${lista(x)}. ${!man.anterior ? `Los datos de ${anio - 1} proceden del histórico.` : `La comparación depende de los ${hi ? 'datos' : 'partes que estén'} archivados en cada año.`}`); }
  for (const m of MM) {
    const r = F[m], S = A.servicios.filter(x => x.mes === m), I = A.intervenciones.filter(x => x.mes === m), V = A.incidencias.filter(x => x.mes === m), o = man.meses[m];
    if (m === MM[0]) d.H('Datos Mensuales de los Servicios y Preventivos.', 2, 's3', true);
    d.H(MES[m], 2, 'm' + m, m > MM[0]);
    const aMano = !!o && (si(o.M) || si(o.D) || si(o.T)), propio = (o?.texto ?? '').split('\n').map(limpio).filter(Boolean);
    if (r.vacio && !propio.length) { d.P(`[[PENDIENTE: no hay ${hi ? `datos de ${low(m)}` : `partes de ${low(m)} en la carpeta`}]]`); continue; }
    let textos = ''; const porTexto = [];
    for (const s of S) { const e = especial(s.titulo), n = notasUtiles(s.notas); if (e.length < 3 && !n.length) continue;
      let x = e.length < 3 ? '' : frase(e); for (const q of n) if (!llano(x).includes(llano(q))) x += (x ? '. ' : '') + q;
      textos += ' ' + llano(x); const y = porTexto.find(p => llano(p.x) === llano(x)); if (y) { if (!y.dias.includes(s.dia ?? 0)) y.dias.push(s.dia ?? 0); } else porTexto.push({ x, dias: [s.dia ?? 0], gente: gente(s) }); }
    const dest = porTexto.map(e => e.dias.length > 1 ? `**Días ${lista(e.dias.map(String))}:** ${e.x}.` : `**Día ${e.dias[0]}:** ${e.x}` + (e.gente > 0 ? ` (${e.gente} ${e.gente === 1 ? 'voluntario' : 'voluntarios'}).` : '.'));
    d.P('Durante este mes se han realizado tipos de servicios diferentes:');
    const e = r.t.E, guardias = r.n - e, todo = textos + ' ' + llano(propio.join(' ')), tipos = [];
    if (guardias > 0) tipos.push('Guardias ordinarias.'); if (e > 0 || dest.length) tipos.push('Preventivos y eventos.'); if (/curso|formaci|ifise/.test(todo)) tipos.push('Formación.');
    if (PUEBLOS.some(p => todo.includes(llano(p))) || todo.includes('otra agrupacion')) tipos.push('Apoyo a otras agrupaciones.');
    for (const x of tipos) d.P(x, LB);
    d.P(`En este mes se han contabilizado un total de ${num(r.n, 'servicio', 'servicios')}` + (r.vol > 0 && !(aMano && !si(o.vol)) ? `, con ${r.volMin ? 'al menos ' : ''}${num(r.vol, 'voluntario activo', 'voluntarios activos')}` : '') + (r.horas > 0 ? ` y un total de **${miles(r.horas)} horas** de servicio.` : '.'));
    if (aMano && !si(o.horas) && r.horas > 0 && !hi) d.P('Las horas corresponden solo a los partes de actividad archivados de este mes.', { sz: 17 });
    const nom = { M: 'de **mañana**', T: 'de **tarde**', D: 'de día completo (**mañana y tarde**)', N: 'de **noche**' }, g = ['M', 'T', 'D', 'N'].filter(k => r.t[k] > 0).map(k => `**${r.t[k]}** ${nom[k]}`);
    if (guardias > 0) d.P(`De ellos, **${guardias}** ${guardias === 1 ? 'ha sido una guardia' : 'han sido guardias'}: ${lista(g)}.` + (e === 0 ? '' : e === 1 ? ' El servicio restante fue un preventivo o evento.' : ` Los **${e}** servicios restantes fueron preventivos y otros servicios.`));
    d.IMG(barras(ORDEN.map(k => [k === 'E' ? 'Preventivos y otros' : NOMBRE[k], r.t[k]]), 'Nº de servicios por tipo'), 12, `Servicios de ${low(m)} por tipo`);
    d.H('Servicios destacados', 3); for (const x of propio) d.P(x); for (const x of dest) d.P(x, LB);
    if (!propio.length && !dest.length) d.P(`En los ${los} de este mes solo constan guardias ordinarias.`);
    const mx = S.reduce((a, b) => a && gente(a) >= gente(b) ? a : b, null); if (mx && gente(mx) > 4) d.P(`El servicio con más participación fue el del día ${mx.dia ?? 0}, con ${gente(mx)} voluntarios.`);
    const ti = r.san + r.gen;
    d.P(ti === 0 ? `En los ${los} de este mes no constan intervenciones.` : `Respecto a las intervenciones, este mes se ${ti === 1 ? 'realizó' : 'realizaron'} un total de ${num(ti, 'intervención', 'intervenciones')}: ${num(r.san, 'sanitaria', 'sanitarias')} y ${num(r.gen, 'general', 'generales')}.`);
    const c = contar(I), cs = c.filter(x => SANIT.has(x[0])); if (cs.length) d.P(`Las sanitarias${hi && r.san > sum(cs.map(x => x[1])) ? ' con parte asistencial' : ''} se debieron a: ${lista(cs.map(x => `${x[0].toLowerCase()} (${x[1]})`))}.`);
    const veces = I.filter(i => !SANIT.has(i.cat) && i.cat !== NU).map(i => min1(frase((i.paciente.length > 2 || i.motivo.length < 4 || i.motivo.length > 60 ? SING[i.cat] ?? i.cat : i.motivo).toLowerCase())) + (i.dia ? ` (día ${i.dia})` : '')), nu = I.filter(i => i.cat === NU).length;
    if (veces.length || nu) d.P(`En cuanto a las generales${hi && r.gen > I.filter(i => !SANIT.has(i.cat)).length ? ' con parte asistencial' : ''}, ` + (veces.length ? `se acudió por: ${lista(veces)}` : '') + (nu === 0 ? '.' : (veces.length ? '. Hubo además ' : 'hubo ') + num(nu, 'aviso nulo', 'avisos nulos') + '.'));
    if (I.length > 1) d.IMG(barras(c, 'Intervenciones por categoría'), 12, `Intervenciones de ${low(m)} por categoría`);
    if (r.inc === 0) d.P(`En los ${los} de este mes no constan incidencias de vehículos.`);
    else { d.P(`Durante este mes ${r.inc === 1 ? 'consta' : 'constan'} ${num(r.inc, 'incidencia', 'incidencias')} de vehículos` + (V.length ? ':' : '.')); for (const v of V) d.P(`${v.veh}: ${min1(v.texto)}` + (v.dia ? ` (día ${v.dia}).` : '.'), LB); }
  }
  return d;
}
const X = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>', O = 'http://schemas.openxmlformats.org/', RH = `${X}<Relationships xmlns="${O}package/2006/relationships">`;
const rel = (i, t, x) => `<Relationship Id="${i}" Type="${O}officeDocument/2006/relationships/${t}" Target="${x}"/>`;
function empaquetar(d, cabecera, R) {
  const NS = `xmlns:w="${O}wordprocessingml/2006/main" xmlns:r="${O}officeDocument/2006/relationships" xmlns:wp="${O}drawingml/2006/wordprocessingDrawing"`;
  const st = (i, n, p, r) => `<w:style w:type="paragraph" w:styleId="${i}"><w:name w:val="${n}"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr>${p}</w:pPr><w:rPr>${r}</w:rPr></w:style>`;
  const h = (n, a, b, s, x = '') => st(`Heading${n}`, `heading ${n}`, `<w:keepNext/><w:spacing w:before="${a}" w:after="${b}"/><w:outlineLvl w:val="${n - 1}"/>`, `${x}<w:color w:val="0D4560"/><w:sz w:val="${s}"/><w:szCs w:val="${s}"/>`);
  const estilos = `${X}<w:styles ${NS}><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Trebuchet MS" w:hAnsi="Trebuchet MS" w:eastAsia="Trebuchet MS" w:cs="Trebuchet MS"/><w:sz w:val="20"/><w:szCs w:val="20"/><w:lang w:val="es-ES"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="100" w:line="264" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults><w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>` + h(1, 360, 120, 36) + h(2, 200, 80, 26) + h(3, 140, 60, 22, '<w:i/>') + st('Portada', 'Portada', '<w:spacing w:after="60"/><w:jc w:val="center"/>', '<w:color w:val="145E82"/><w:sz w:val="72"/><w:szCs w:val="72"/>') + st('ListBullet', 'List Bullet', '<w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr><w:spacing w:after="30"/>', '') + '</w:styles>';
  const nume = `${X}<w:numbering ${NS}><w:abstractNum w:abstractNumId="0"><w:multiLevelType w:val="hybridMultilevel"/><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="bullet"/><w:lvlText w:val="•"/><w:lvlJc w:val="left"/><w:pPr><w:ind w:left="720" w:hanging="360"/></w:pPr></w:lvl></w:abstractNum><w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num></w:numbering>`;
  const [cx, cy, g] = d.grafico(R.marca, 14.5, 'Marca de agua');
  const ancla = `<w:r><w:drawing><wp:anchor distT="0" distB="0" distL="0" distR="0" simplePos="0" relativeHeight="1" behindDoc="1" locked="0" layoutInCell="1" allowOverlap="1"><wp:simplePos x="0" y="0"/><wp:positionH relativeFrom="page"><wp:align>center</wp:align></wp:positionH><wp:positionV relativeFrom="page"><wp:align>center</wp:align></wp:positionV><wp:extent cx="${cx}" cy="${cy}"/><wp:effectExtent l="0" t="0" r="0" b="0"/><wp:wrapNone/><wp:docPr id="${d.id}" name="Marca de agua" descr="Marca de agua"/><wp:cNvGraphicFramePr/>${g.replace('@@', 'rW')}</wp:anchor></w:drawing></w:r>`;
  const fld = t => `<w:r><w:fldChar w:fldCharType="${t}"/></w:r>`, z = new Zip();
  z.add('[Content_Types].xml', `${X}<Types xmlns="${O}package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/>` + [['document', 'document.main'], ['styles', 'styles'], ['numbering', 'numbering'], ['header1', 'header'], ['footer1', 'footer']].map(x => `<Override PartName="/word/${x[0]}.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.${x[1]}+xml"/>`).join('') + '</Types>');
  z.add('_rels/.rels', RH + rel('r1', 'officeDocument', 'word/document.xml') + '</Relationships>');
  z.add('word/document.xml', `${X}<w:document ${NS}><w:body>${d.body}<w:sectPr><w:headerReference w:type="default" r:id="rH"/><w:footerReference w:type="default" r:id="rF"/><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1300" w:right="1134" w:bottom="1134" w:left="1134" w:header="600" w:footer="500" w:gutter="0"/><w:pgNumType w:start="0"/><w:titlePg/></w:sectPr></w:body></w:document>`);
  z.add('word/styles.xml', estilos); z.add('word/numbering.xml', nume);
  z.add('word/header1.xml', `${X}<w:hdr ${NS}><w:p>${ancla}${d.run(cabecera, { sz: 22 })}</w:p></w:hdr>`);
  z.add('word/footer1.xml', `${X}<w:ftr ${NS}><w:p>${d.run('pág. ', { sz: 22 })}${fld('begin')}<w:r><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r>${fld('separate')}${d.run('1', { sz: 22 })}${fld('end')}</w:p></w:ftr>`);
  z.add('word/_rels/document.xml.rels', RH + rel('rS', 'styles', 'styles.xml') + rel('rN', 'numbering', 'numbering.xml') + rel('rH', 'header', 'header1.xml') + rel('rF', 'footer', 'footer1.xml') + d.media.map((x, i) => rel(`rI${i + 1}`, 'image', 'media/' + x[0])).join('') + '</Relationships>');
  z.add('word/_rels/header1.xml.rels', RH + rel('rW', 'image', 'media/marca.png') + '</Relationships>');
  z.add('word/media/marca.png', R.marca); for (const [n, x] of d.media) z.add('word/media/' + n, x);
  return z.datos;
}
const nota = (A, s) => [!A.cruce ? '' : s.nHist == null ? 'Solo en los partes' : s.origen.length > 1 ? 'Histórico y partes' : 'Solo en el histórico', s.sinParte ? 'Sin parte de actividad' : ''].filter(Boolean).join('. ');
const detalle = n => n === 1 ? '1 sin detalle' : `${n} sin detalle`, SOLO = 'Solo en el histórico';
export function generarExcel(A, man, per = ANUAL, revisados = new Set()) { A = recorta(A, per); man = recortaMan(man, per);
  const f = (m, d) => `${d ? u2(d) : '?'}/${u2(m)}`, NL = '\n', hojas = [
    ['Servicios', [9, 26, 40, 10, 46, 12, 26, 60], ['Fecha', 'Tipo', 'Denominación', 'Personas', 'Indicativos', 'Horas', 'Nota', 'Archivos'], A.servicios.map(s => [f(s.mes, s.dia), NOMBRE[s.clase], s.titulo, gente(s), s.turnos.length ? s.turnos.map(t => `${t.id} (${fmt(t.fin - t.ini)} h)`).join(', ') : s.ids.join(', '), Math.round(totalHoras(s) * 100) / 100, nota(A, s), s.origen.join(NL)])],
    ['Intervenciones', [9, 12, 32, 70], ['Fecha', 'Tipo', 'Categoría', 'Archivos'], A.intervenciones.map(i => [f(i.mes, i.dia), SANIT.has(i.cat) ? 'Sanitaria' : 'General', i.cat, i.origen.join(NL)]).concat((A.extra ?? []).flatMap(x => [['Sanitaria', x.san], ['General', x.gen]].filter(k => k[1] > 0).map(([k, n]) => [f(x.mes), k, detalle(n), SOLO])))],
    ['Incidencias vehículos', [9, 10, 70, 50], ['Fecha', 'Vehículo', 'Incidencia', 'Archivo'], A.incidencias.map(i => [f(i.mes, i.dia), i.veh, i.texto, i.origen]).concat((A.extra ?? []).filter(x => x.inc > 0).map(x => [f(x.mes), '', detalle(x.inc), SOLO]))],
    ['A revisar', [16, 55, 100, 11], ['Tipo', 'Archivo', 'Qué revisar', 'Revisado'], [...Object.keys(man.meses).filter(m => Object.values(man.meses[m]).some(si)).reverse().map(m => ['A mano', MES[m], `Hay datos o texto puestos a mano en el programa; mandan sobre los de los partes${A.cruce ? ' y el histórico' : ''}.`, '']), ...A.avisos.map(a => [TIPOS[tipo(a)], a.origen, a.texto, revisados.has(clave(a)) ? 'Sí' : ''])]],
    ['Vehículos', [18, ...per.meses.map(() => 11), 12, 14, 12], ['Vehículo', ...per.meses.map(m => MES[m]), 'Revisiones', 'Última', 'Incidencias'], vehiculos(A).map(v => [v.id, ...per.meses.map(m => v.rev[m - 1]), v.n, v.ultima ? corta(v.ultima.mes, v.ultima.dia) : '', v.inc.length])]];
  return libro(hojas);
}
export function libro(hojas) {
  const N = `xmlns="${O}spreadsheetml/2006/main"`, z = new Zip(), ct = 'application/vnd.openxmlformats-officedocument.spreadsheetml';
  z.add('[Content_Types].xml', `${X}<Types xmlns="${O}package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="${ct}.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="${ct}.styles+xml"/>` + hojas.map((_, i) => `<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="${ct}.worksheet+xml"/>`).join('') + '</Types>');
  z.add('_rels/.rels', RH + rel('r1', 'officeDocument', 'xl/workbook.xml') + '</Relationships>');
  z.add('xl/workbook.xml', `${X}<workbook ${N} xmlns:r="${O}officeDocument/2006/relationships"><sheets>` + hojas.map((x, i) => `<sheet name="${x[0]}" sheetId="${i + 1}" r:id="r${i + 1}"/>`).join('') + '</sheets></workbook>');
  z.add('xl/_rels/workbook.xml.rels', RH + hojas.map((_, i) => rel(`r${i + 1}`, 'worksheet', `worksheets/sheet${i + 1}.xml`)).join('') + rel('rS', 'styles', 'styles.xml') + '</Relationships>');
  z.add('xl/styles.xml', `${X}<styleSheet ${N}><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF145E82"/></patternFill></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="2"><xf applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf><xf fontId="1" fillId="2" applyFont="1" applyFill="1"/></cellXfs></styleSheet>`);
  hojas.forEach((x, i) => { const filas = [x[2], ...x[3]], cel = (v, r, c) => { const p = `r="${'ABCDEFGHIJKLMNOPQRSTUVWXYZ'[c]}${r}" s="${r === 1 ? 1 : 0}"`; return typeof v === 'number' ? `<c ${p}><v>${v}</v></c>` : `<c ${p} t="inlineStr"><is><t xml:space="preserve">${esc(v)}</t></is></c>`; };
    z.add(`xl/worksheets/sheet${i + 1}.xml`, `${X}<worksheet ${N}><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><cols>${x[1].map((w, n) => `<col min="${n + 1}" max="${n + 1}" width="${w}" customWidth="1"/>`).join('')}</cols><sheetData>${filas.map((f, r) => `<row r="${r + 1}">${f.map((v, c) => cel(v, r + 1, c)).join('')}</row>`).join('')}</sheetData><autoFilter ref="A1:${'ABCDEFGHIJKLMNOPQRSTUVWXYZ'[x[2].length - 1]}${filas.length}"/></worksheet>`); });
  return z.datos;
}

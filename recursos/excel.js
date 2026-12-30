// Escribe en el Excel del inventario lo corregido y los materiales añadidos en la nube, sin tocar lo demás. Lo usan las dos aplicaciones (en el Mac, por JavaScriptCore): ni DOM ni Node
// textos: los .xml del libro. L: { sitio, a, b } de cada material: dónde está, qué dice el Excel y qué tiene que decir. Los añadidos no llevan ni sitio ni a
// Si algo no cabe sin mover lo que hay, da error y se descarga la tabla sencilla de tablaInventario
function editaExcel(textos, L) {
  const TIT = { nombre: 'Material', n: 'Unidades', cad: 'Caducidad', urge: 'Urge', cat: 'Grupo' }, hojas = {}, T = {}, sale = {}, no = t => { throw new Error(t); };
  const letra = n => (n > 26 ? letra(Math.floor((n - 1) / 26)) : '') + String.fromCharCode(65 + (n - 1) % 26), numero = c => [...c].reduce((s, x) => s * 26 + x.charCodeAt(0) - 64, 0);
  const esc = s => String(s).replace(/[\x00-\x08\x0b-\x1f]/g, '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;'), CELDA = /<c\b([^>]*?)(?:\/>|>([\s\S]*?)<\/c>)/g;
  const abre = h => hojas[h] ??= (() => { const x = textos['xl/' + h] ?? no('Falta la hoja'), m = /<sheetData(?:\s[^>]*)?>([\s\S]*)<\/sheetData>/.exec(x) ?? no('Hoja sin datos'), ini = m.index + m[0].indexOf('>') + 1; let r = 0;
    const filas = [...m[1].matchAll(/<row\b([^>]*?)(?:\/>|>([\s\S]*?)<\/row>)/g)].map(f => { r = +(/\br="(\d+)"/.exec(f[1])?.[1] ?? r + 1); const cel = new Map();
      for (const [raw, at, d = ''] of (f[2] ?? '').matchAll(CELDA)) { const c = /\br="([A-Z]+)\d+"/.exec(at)?.[1] ?? no('Celda sin sitio'), t = /\bt="(\w+)"/.exec(at)?.[1] ?? 'n', v = /<v[^>]*>([\s\S]*?)<\/v>/.exec(d)?.[1] ?? '', lleno = !!v || /<t[^>]*>[^<]/.test(d); cel.set(numero(c), { raw, s: /\bs="(\d+)"/.exec(at)?.[1], lleno, num: lleno && t === 'n', varias: /<f\b[^>]*\bref=/.test(d) }); }
      return { r, at: f[1], cel, resto: (f[2] ?? '').replace(CELDA, ''), raw: f[0] }; });
    return { x, ini, fin: ini + m[1].length, filas, por: new Map(filas.map(f => [f.r, f])) }; })();
  const cel = (H, r, c) => H.por.get(r)?.cel.get(c), hay = (H, r, c) => !!cel(H, r, c)?.lleno;
  function escribe(H, r, c, v, s) { if (v === '' && !cel(H, r, c) && !s) return; if (cel(H, r, c)?.varias) no('Fórmula de varias celdas'); if (!H.por.has(r)) H.por.set(r, { r, at: ` r="${r}"`, cel: new Map(), resto: '' }); const f = H.por.get(r), num = typeof v === 'number'; f.raw = null;
    f.cel.set(c, { s, lleno: v !== '', num, raw: `<c r="${letra(c)}${r}"${s ? ` s="${s}"` : ''}${v === '' ? '/>' : num ? `><v>${v}</v></c>` : ` t="inlineStr"><is><t xml:space="preserve">${esc(v)}</t></is></c>`}` }); }
  // una fecha va como fecha de Excel solo si esa columna ya las tiene así
  const serie = t => { const m = /^(?:(\d\d)\/)?(\d\d)\/(\d{4})$/.exec(t); return m ? Date.UTC(+m[3], m[2] - 1, +(m[1] ?? 1)) / 864e5 + 25569 : t; }, cifra = t => /^-?(0|[1-9]\d*)([.,]\d+)?$/.test(t) ? Number(t.replace(',', '.')) : t;
  const valor = (q, t, num) => q === 'n' ? cifra(t) : !num || t === '' ? t : q === 'cad' || /fecha|revisi|compra|pr[oó]xim|\bitv\b/i.test(q) ? serie(t) : q[0] === '=' ? cifra(t) : t;
  // si un formato de fecha enseña el día o solo el mes y el año
  const xf = (/<cellXfs[\s\S]*?<\/cellXfs>/.exec(textos['xl/styles.xml'] ?? '')?.[0].match(/<xf\b[^>]*>/g) ?? []).map(x => /numFmtId="(\d+)"/.exec(x)?.[1]), conDia = x => { const i = xf[x.s ?? 0], m = new RegExp(`<numFmt\\b[^>]*numFmtId="${i}"[^>]*>`).exec(textos['xl/styles.xml'] ?? '')?.[0]; return m ? /formatCode="[^"]*d/i.test(m) : ['14', '15', '16', '22'].includes(i); };
  const deTabla = z => T[`${z.h}/${z.t}`] ??= { cab: z.cab == null ? null : abre(z.h).filas[z.cab].r, filas: [...new Set(L.filter(x => x.a && x.sitio.h === z.h && x.sitio.t === z.t).map(x => abre(z.h).filas[x.sitio.i].r))], nuevas: [] };
  const vals = (x, cols) => { const resto = [...x?.mas ?? []]; return cols.map(([, q]) => { if (q[0] !== '=') return !x ? '' : q === 'urge' ? x.urge ? 'SI' : '' : x[q]; const i = resto.findIndex(m => m[0] === q.slice(1)); return i < 0 ? '' : resto.splice(i, 1)[0][1]; }); };
  // el dato no tiene columna en esa tabla: se abre una a su derecha, si está libre
  function columna(H, z, q, r0) { const t = deTabla(z), c = Math.max(...z.cols.map(x => x[0]), ...t.nuevas.map(x => x[0])) + 1, fin = Math.max(...t.filas, r0); if (t.cab == null) no('Tabla sin títulos'); for (let r = t.cab; r <= fin; r++) if (hay(H, r, c)) no('No cabe otra columna'); escribe(H, t.cab, c, TIT[q], cel(H, t.cab, c - 1)?.s); t.nuevas.push([c, q]); return c; }
  function pon(H, z, r, a, b, cols) { const t = deTabla(z), poner = (c, q, v) => { const y = cel(H, r, c), dia = /^\d\d\/\d\d\//.test(v), l = [y, ...t.filas.map(i => cel(H, i, c)).reverse()].filter(x => x?.num), m = y?.num && (!dia || conDia(y)) ? y : l.find(x => conDia(x) === dia) ?? l[0], n = valor(q, v, !!m); escribe(H, r, c, n, typeof n === 'number' && m ? m.s : y?.s ?? cel(H, t.filas.at(-1), c)?.s); }, A = vals(a, cols), B = vals(b, cols);
    cols.forEach(([c, q], i) => { if (!a || A[i] !== B[i]) poner(c, q, B[i]); }); for (const q of ['n', 'cad', 'urge']) { const [x] = vals(a, [[0, q]]), [y] = vals(b, [[0, q]]); if (x !== y && !cols.some(k => k[1] === q)) poner(t.nuevas.find(k => k[1] === q)?.[0] ?? columna(H, z, q, r), q, y); } }
  for (const { sitio: z, a, b } of L) if (a) pon(abre(z.h), z, abre(z.h).filas[z.i].r, a, b, z.cols);
  // los añadidos, debajo del último de su grupo. Si ahí hay otra cosa, al final de la hoja con su título
  const N = L.filter(x => !x.a).map(x => x.b); for (const cat of new Set(N.map(b => b.cat))) { const z = L.findLast(x => x.a?.cat === cat)?.sitio ?? no('Grupo desconocido'), H = abre(z.h), t = deTabla(z), C = [...z.cols, ...t.nuevas].map(x => x[0]), min = Math.min(...C), max = Math.max(...C); let r = Math.max(...t.filas) + 1, cols = z.cols, aparte = false;
    const libre = () => { for (let c = min; c <= max; c++) if (hay(H, r, c)) return false; return true; };
    for (const b of N.filter(x => x.cat === cat)) { if (z.ojo) while (!libre()) r++; else if (!aparte && !libre()) { aparte = true; r = Math.max(...[...H.por.values()].filter(f => [...f.cel.values()].some(x => x.lleno)).map(f => f.r)) + 2; cols = [...z.cols, ...['n', 'cad', 'urge'].filter(q => !z.cols.some(x => x[1] === q)).map((q, i) => [max + 1 + i, q])]; escribe(H, r++, min, cat, cel(H, t.cab, min)?.s); for (const [c, q] of cols) escribe(H, r, c, TIT[q] ?? q.slice(1), cel(H, t.cab, Math.min(c, max))?.s); r++; }
      pon(H, z, r, null, b, cols); if (!aparte) t.filas.push(r); r++; } }
  for (const [h, H] of Object.entries(hojas)) { const d = [...H.por.values()].sort((p, q) => p.r - q.r).map(f => f.raw ?? `<row${f.at.replace(/\sspans="[^"]*"/, '')}>${[...f.cel].sort((p, q) => p[0] - q[0]).map(x => x[1].raw).join('')}${f.resto}</row>`).join(''); sale['xl/' + h] = (H.x.slice(0, H.ini) + d + H.x.slice(H.fin)).replace(/<dimension\b[^>]*\/>/, ''); }
  // que Excel rehaga las cuentas al abrirlo. Las macros y las plantillas salen como un libro normal
  const cambia = (n, f) => { if (textos[n]) sale[n] = f(textos[n]); }; cambia('xl/workbook.xml', x => x.replace(/<calcPr(?![^>]*fullCalcOnLoad)/, '<calcPr fullCalcOnLoad="1"'));
  cambia('[Content_Types].xml', x => x.replace(/<Override\b[^>]*PartName="\/xl\/(?:calcChain|vbaProject)[^>]*\/>/g, '').replace(/application\/vnd\.(?:ms-excel\.(?:sheet|template)\.macroEnabled|openxmlformats-officedocument\.spreadsheetml\.template)\.main\+xml/g, 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml'));
  cambia('xl/_rels/workbook.xml.rels', x => x.replace(/<Relationship\b[^>]*Target="[^"]*(?:calcChain|vbaProject)[^>]*\/>/g, '')); return sale;
}
// todo el inventario en una sola tabla: para los .xls y .csv, y cuando no se puede escribir en el original
function tablaInventario(l) { const TOPE = 20, todos = [...new Set(l.flatMap(x => x.mas.map(m => m[0])))], cols = todos.slice(0, TOPE), otros = todos.length > TOPE, cifra = t => /^-?\d+(\.\d+)?$/.test(t) ? Number(t) : t;
  return { cab: ['Grupo', 'Material', 'Unidades', 'Caducidad', 'Urge reponer', ...cols, ...(otros ? ['Otros datos'] : [])], anchos: [28, 44, 12, 14, 14, ...cols.map(() => 22), ...(otros ? [50] : [])],
    filas: l.map(x => [x.cat, x.nombre, cifra(x.n), x.cad, x.urge ? 'SI' : '', ...cols.map(c => x.mas.filter(m => m[0] === c).map(m => m[1]).join('; ')), ...(otros ? [x.mas.filter(m => !cols.includes(m[0])).map(m => m.join(': ')).join('; ')] : [])]) }; }
if (typeof module !== 'undefined') module.exports = { editaExcel, tablaInventario };

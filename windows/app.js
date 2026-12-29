import { analizar, MES, NOMBRE, gente, fmt, totalHoras } from './lector.js';
import { leerHistorico, unir, combinar, aniosDe } from './historico.js';
import { calcular, final, generarWord, generarExcel, aPNG, miles, ORDEN } from './memoria.js';
const $ = i => document.getElementById(i), R = {}; let destino, fichas = [], hist = null, leida, carpeta, A, man, usado, hecho = {}, ocupado = false;
const CAMPOS = ['M', 'T', 'D', 'N', 'E', 'horas', 'vol', 'san', 'gen', 'inc'], CAB = ['Mes', 'Mañana', 'Tarde', 'Mañ.+tarde', 'Noche', 'Eventos', 'Servicios', 'Horas', 'Volunt.', 'Sanit.', 'General.', 'Incid.', 'Sin parte'];
// guardias de las que hay asistencial o revisión de vehículo, pero no parte de actividad
const sinActa = (A, m) => A.servicios.filter(s => s.sinParte && s.clase !== 'E' && (m == null || s.mes === m)), d2 = n => String(n).padStart(2, '0');
const lineaSinActa = s => `${d2(s.dia ?? 0)}/${d2(s.mes)} · ${NOMBRE[s.clase]} · consta en ${s.origen.join(', ')}`, el = (t, x, ...h) => { const e = document.createElement(t); if (x !== '') e.textContent = x; e.append(...h); return e; };
const vacio = o => !o || Object.values(o).every(v => v == null || v === '');
async function recursos(c) { for (const n of ['logo', 'marca', 'foto']) R[n] = new Uint8Array(await pc.recurso(n + '.png')); const p = await pc.portada(c).catch(() => null); if (p) try { R.foto = await aPNG(new Uint8Array(p)); } catch {} }
let enRes = false, abierta = false; function ver(res = enRes) { enRes = res; $('inicio').hidden = res || !abierta; $('res').hidden = !res || !abierta; $('bloqueo').hidden = abierta; }
const empaqueta = a => ({ ...a, mesesConPartes: [...a.mesesConPartes] }), desempaqueta = a => ({ ...a, mesesConPartes: new Set(a.mesesConPartes) });
function lista() { $('alterado').replaceChildren(...(ocupado ? [] : [...(malas ? [alterado(malas === 1 ? 'Una carpeta guardada se ha modificado desde fuera de la aplicación y no se usa.' : `${malas} carpetas guardadas se han modificado desde fuera de la aplicación y no se usan.`, () => pc.quitaAlteradas())] : []), ...(histMal ? [alterado('El histórico se ha modificado desde fuera de la aplicación y no se usa. Quítalo y vuelve a añadir el Excel.', () => pc.quitaHistorico())] : [])]));
  const si = fichas.length > 0 && !ocupado, h = hist && !ocupado; $('guardadas').hidden = !si; $('hist').hidden = !h; $('hmas').hidden = !!hist; document.body.classList.toggle('lista-si', si || !!h || malas > 0 || histMal); document.body.classList.toggle('todo-si', !!(si && h) || malas > 0 || histMal);
  if (h) { const a = aniosDe(hist); $('hn').textContent = `${miles(hist.filas.length)} servicios, de ${a[a.length - 1]} a ${a[0]}`; $('hn').title = hist.archivo; $('hd').textContent = `Añadido el ${new Date(hist.fecha).toLocaleDateString('es', { day: '2-digit', month: '2-digit', year: 'numeric' })}`; $('ha').replaceChildren(new Option('Memoria sin partes', ''), ...a.map(x => new Option(`Año ${x}`, x))); }
  $('lg').replaceChildren(...fichas.map(f => { const t = el('button', '', el('b', f.nombre), el('small', `Memoria de ${f.anio}, ${f.nPDF} PDF. Guardada el ${new Date(f.fecha).toLocaleDateString('es', { day: '2-digit', month: '2-digit', year: 'numeric' })}`)), a = el('button', 'Abrir'), q = el('button', 'Quitar'); t.className = 'fi'; t.title = f.origen; t.onclick = a.onclick = () => abrirCopia(f); a.setAttribute('aria-label', `Abrir ${f.nombre}`); q.setAttribute('aria-label', `Quitar ${f.nombre}`);
    q.onclick = () => quitar(`«${f.nombre}»`, 'La carpeta original no se toca.', () => pc.quitaCopia(f.id)); return el('li', '', t, a, q); })); }
function quitar(que, nota, f) { $('dqt').textContent = `¿Quitar ${que} de la aplicación?`; $('dqp').textContent = `Se borra la copia guardada aquí. ${nota}`; $('dqs').onclick = async () => { $('dq').close(); fallo('err', ''); await f().catch(e => fallo('err', e.message)); await relista(); }; $('dq').showModal(); }
// histórico: se guarda dentro y completa la memoria de cualquier carpeta de los años que abarca
async function meterHistorico(p) { if (!p || ocupado || !abierta) return; const e = enRes ? 'err2' : 'err'; try { const x = await pc.leeExcel(p), h = unir(leerHistorico(x, x.nombre), hist); await pc.guardaHistorico(h); hist = h; histMal = false; fallo(e, ''); if (enRes) { A = combinar(leida, hist); pintar(); } lista(); } catch (x) { fallo(e, `No se ha añadido el histórico. ${x.message}`); } }
async function abrirAnio(a) { if (ocupado) return; fallo('err', ''); fallo('err2', ''); hecho = {}; carpeta = null; destino = null; await poner({ anio: a, servicios: [], intervenciones: [], incidencias: [], avisos: [], nPDF: 0, mesesConPartes: new Set() }); ver(true); }
async function poner(a) { leida = a; A = combinar(a, hist); const r = await pc.manual(a.anio); man = r.man; man.meses ??= {}; if (r.error) fallo('err2', r.error); usado = JSON.stringify(man); await recursos(carpeta); pintar(); }
async function relista() { const g = await pc.guardadas(), h = await pc.historico(); fichas = g.fichas; malas = g.alteradas; hist = h.hist; histMal = !!h.alterado; lista(); }
let malas = 0, histMal = false; const alterado = (t, f) => { const b = el('button', 'Quitar'); b.onclick = () => f().then(relista).catch(e => fallo('err', e.message)); return el('div', '', el('span', t), b); };
function cargando(si, p = 0) { if (ocupado !== si) { ocupado = si; lista(); pinta(); } $('marcha').hidden = !si; $('nivel').style.width = 100 * p + '%'; $('pct').textContent = `${Math.floor(p * 100)} %`; $('botones').hidden = si; $('sub').hidden = si; $('tit').textContent = si ? 'Leyendo los partes…' : 'Arrastra aquí la carpeta del año'; }
const fallo = (i, t) => { $(i).textContent = t; $(i).hidden = !t; };
async function abrir(c) {
  if (!c || !abierta) return; await leer(c, null, c.replace(/[\\/]+$/, '').replace(/[\\/][^\\/]*$/, '') || c, async a => { guardando = true; pinta(); const r = await pc.guardaCopia(c, a.anio, a.nPDF, empaqueta(a)).catch(e => ({ error: e.message })); guardando = false; pinta(); if (r.error) fallo('err2', `Los partes se han leído, pero no se ha podido guardar la copia de la carpeta: ${r.error}`); await relista(); });
}
// si la carpeta guardada la leyó esta misma versión, no hace falta volver a leer los partes
async function abrirCopia(f) { if (ocupado) return; let r; try { r = await pc.abreCopia(f.id); } catch (e) { return fallo('err', e.message); } if (r.error) return fallo('err', r.error); await leer(r.carpeta, r.analisis && desempaqueta(r.analisis), r.destino, a => r.analisis || pc.guardaLectura(f.id, empaqueta(a))); }
async function leer(c, lectura, d, despues) {
  if (ocupado) return; ver(false); fallo('err', ''); fallo('err2', ''); hecho = {}; cargando(true);
  try { const a = lectura || await analizar(c, p => cargando(true, p));
    if (!a.servicios.length && !a.intervenciones.length) throw new Error(a.nPDF ? `Hay ${a.nPDF} PDF, pero ninguno es un parte reconocible.` : 'No hay ningún PDF en esa carpeta.');
    carpeta = c; destino = d; await poner(a); ver(true); Promise.resolve(despues(a)).catch(e => fallo('err2', e.message));
  } catch (e) { fallo('err', e.message); } finally { cargando(false); }
}
async function generar() {
  $('rehacer').disabled = $('bg').disabled = true; const r = await pc.guardar(destino, A.anio, generarWord(A, man, R), generarExcel(A, man), JSON.parse(JSON.stringify(man)), !carpeta);
  fallo('err2', r.error || r.aviso || ''); if (!r.error) { hecho = r; usado = JSON.stringify(man); } estado();
}
const fuente = c => !c ? '' : !c.conPartes ? `Solo con el histórico: ${c.servicios} ${c.servicios === 1 ? 'servicio' : 'servicios'}.` : `Histórico: ${c.servicios} ${c.servicios === 1 ? 'servicio' : 'servicios'}. De los partes, ${c.comunes} ya estaban en él y no se repiten; ${c.soloPartes === 1 ? 'se añade 1 que faltaba' : `se añaden ${c.soloPartes} que faltaban`}.`;
function estado() {
  $('creada').textContent = `Memoria ${A.anio}${hecho.word ? ' guardada' : ''}`; $('ruta').textContent = hecho.word || (destino ? `Sin guardar todavía. El Word y el Excel irán a ${destino}` : 'Sin guardar todavía. Al guardar podrás elegir dónde.'); $('fuente').textContent = fuente(A.cruce); for (const b of ['bw', 'bx', 'bv']) $(b).hidden = !hecho.word; $('bg').hidden = !!hecho.word; $('bg').disabled = false;
  const c = !!hecho.word && JSON.stringify(man) !== usado; $('cambios').hidden = !c; $('rehacer').disabled = !c;
}
function casilla(calc, val, pone, nombre) { const i = document.createElement('input'); i.inputMode = 'numeric'; i.placeholder = calc; i.value = val ?? ''; i.setAttribute('aria-label', nombre); i.oninput = () => { i.value = i.value.replace(/\D/g, '').slice(0, 7); pone(i.value === '' ? undefined : +i.value); totales(); estado(); }; return i; }
const pon = (m, k, v) => { const o = { ...man.meses[m], [k]: v }; if (v === undefined || v === '') delete o[k]; if (vacio(o)) delete man.meses[m]; else man.meses[m] = o; };
function pintar() {
  $('info').textContent = `La hoja «A revisar» del Excel tiene ${A.avisos.length} avisos. Para corregir una cifra, escríbela en su casilla (en naranja) y guarda la memoria; si la dejas vacía, se usa la ${A.cruce ? 'calculada' : 'de los partes'}, en gris.`;
  const T = $('tabla'); T.replaceChildren(); const h = T.insertRow(); for (const c of CAB) { const x = document.createElement('th'); x.textContent = c; h.append(x); }
  for (let m = 1; m <= 12; m++) { const c = calcular(A, m), f = T.insertRow(); f.insertCell().textContent = MES[m];
    CAMPOS.forEach((k, j) => { if (j === 5) f.insertCell().style.fontWeight = '600'; f.insertCell().append(casilla(c.t[k] ?? c[k], man.meses[m]?.[k], v => pon(m, k, v), `${MES[m]}, ${CAB[j < 5 ? j + 1 : j + 2]}`)); }); const n = sinActa(A, m).length, x = f.insertCell(); x.textContent = n; x.className = n ? 'e' : 'g'; }
  T.insertRow().style.fontWeight = '600'; const a = $('ant'); a.replaceChildren(el('span', `Totales de ${A.anio - 1} para comparar (opcional)`));
  for (const [n, k] of [['Servicios', 'servicios'], ['Horas', 'horas'], ['Sanit.', 'san'], ['General.', 'gen'], ['Incid.', 'inc']]) a.append(el('label', n, casilla(A.cruce?.anterior?.[k] ?? '–', man.anterior?.[k], v => { const o = { ...man.anterior, [k]: v }; if (v === undefined) delete o[k]; if (vacio(o)) delete man.anterior; else man.anterior = o; }, `${n} de ${A.anio - 1}`)));
  $('mes').replaceChildren(...MES.slice(1).map((x, i) => new Option(x, i + 1))); $('mes').onchange = () => { $('texto').value = man.meses[$('mes').value]?.texto ?? ''; }; $('mes').onchange(); cuadrante(); faltan(); cambia('ano'); totales(); estado();
}
const COL = s => s.clase === 'E' ? 'c-e' : s.sinParte ? 'c-f' : 'c-g', MED = [['n', 'Servicios'], ['horas', 'Horas'], ['int', 'Intervenciones']]; let medida = 'n', vista = 'ano';
const describe = s => `${s.titulo || NOMBRE[s.clase]}: ` + (s.sinParte && s.hHist == null ? 'falta el parte de actividad' : `${gente(s)} ${gente(s) === 1 ? 'voluntario' : 'voluntarios'}, ${fmt(totalHoras(s))} horas${s.sinParte ? ', falta el parte de actividad' : ''}`);
function globo(n, t) { const g = $('globo'); n.addEventListener('pointerenter', () => { g.textContent = t; g.hidden = false; const r = n.getBoundingClientRect(), w = g.offsetWidth, h = g.offsetHeight; g.style.left = Math.max(8, Math.min(innerWidth - w - 8, r.left + r.width / 2 - w / 2)) + 'px'; g.style.top = (r.top - h - 6 < 4 ? r.bottom + 6 : r.top - h - 6) + 'px'; }); n.addEventListener('pointerleave', () => { g.hidden = true; }); }
function cambia(v) { vista = v; for (const b of document.querySelectorAll('nav button')) { const y = b.dataset.v === v; b.setAttribute('aria-selected', y); b.tabIndex = y ? 0 : -1; $('v-' + b.dataset.v).hidden = !y; } $('zona').scrollTop = 0; }
document.querySelectorAll('nav button').forEach((b, i, l) => { b.onclick = () => cambia(b.dataset.v); b.onkeydown = e => { const d = { ArrowRight: 1, ArrowLeft: -1 }[e.key]; if (d) { const n = l[(i + d + l.length) % l.length]; cambia(n.dataset.v); n.focus(); } }; });
function cuadrante() {
  const c = $('cuad'), libre = 'Pulsa un día para ver sus servicios.'; c.replaceChildren(el('span', '')); $('dia').textContent = libre; for (let d = 1; d <= 31; d++) { const x = el('span', d); x.className = 'n'; c.append(x); }
  for (let m = 1; m <= 12; m++) { const S = A.servicios.filter(s => s.mes === m), n = el('span', MES[m]), nd = new Date(A.anio, m, 0).getDate(); n.className = S.length ? 'm' : 'm sin'; c.append(n);
    for (let d = 1; d <= 31; d++) { const s = S.filter(x => x.dia === d); if (!s.length) { const v = el('span', ''); v.className = d > nd ? 'v no' : 'v'; c.append(v); continue; }
      const peor = s.find(x => x.sinParte) || s.find(x => x.clase === 'E') || s[0], b = el('button', s.length > 1 ? s.length : ''), t = `${d} de ${MES[m].toLowerCase()}\n${s.map(describe).join('\n')}`; b.className = COL(peor); b.setAttribute('aria-label', t); b.setAttribute('aria-pressed', false); globo(b, t);
      b.onclick = () => { const y = b.getAttribute('aria-pressed') !== 'true'; c.querySelectorAll('[aria-pressed=true]').forEach(o => o.setAttribute('aria-pressed', false)); b.setAttribute('aria-pressed', y); $('dia').textContent = y ? t : libre; }; c.append(b); } }
}
function panel(F) {
  const T = f => F.reduce((a, x) => a + f(x), 0), nf = sinActa(A).length, san = T(f => f.san), gen = T(f => f.gen), cif = (n, t, p, tag = 'div') => el(tag, '', el('b', miles(n)), t, ...(p ? [el(tag === 'div' ? 'br' : 'span', ''), el('small', p)] : [])), eventos = T(f => f.t.E);
  const bf = cif(nf, 'Guardias sin parte', nf ? 'Ver cuáles' : 'Todo al día', 'button'); if (nf) bf.className = 'hay'; bf.onclick = () => cambia('falta');
  $('cifras').replaceChildren(cif(T(f => f.n), 'Servicios', `${eventos} preventivos o eventos`), cif(T(f => f.horas), 'Horas de voluntarios'), cif(san + gen, 'Intervenciones', `${san} sanitarias y ${gen} generales`), cif(T(f => f.inc), 'Incidencias de vehículos'), bf); $('nf').textContent = nf ? `(${nf})` : '';
  const val = f => medida === 'int' ? f.san + f.gen : f[medida], mx = Math.max(1, ...F.map(val)); $('tm').textContent = MED.find(x => x[0] === medida)[1] + ' por mes';
  $('medida').replaceChildren(...MED.map(([k, t]) => { const b = el('button', t); b.setAttribute('aria-pressed', k === medida); b.onclick = () => { medida = k; totales(); $('medida').querySelector('[aria-pressed=true]').focus(); }; return b; }));
  $('meses').replaceChildren(...F.map((f, i) => { const b = el('i', ''), v = val(f); b.style.height = 122 * v / mx + 'px'; const c = el('div', '', String(v ? miles(v) : ''), b, el('span', MES[i + 1].slice(0, 3))); globo(c, `${MES[i + 1]}\n${f.n} servicios, ${miles(f.horas)} horas\n${f.san} intervenciones sanitarias y ${f.gen} generales`); return c; }));
  const q = {}; for (const i of A.intervenciones) q[i.cat] = (q[i.cat] || 0) + 1; const l = Object.entries(q).sort((a, b) => b[1] - a[1]), m2 = l[0]?.[1] || 1;
  $('motivos').replaceChildren(...(l.length ? l.flatMap(([k, n]) => { const b = el('i', ''); b.style.width = `calc((100% - 34px) * ${n / m2})`; return [el('span', k), el('div', '', b, String(n))]; }) : [el('span', 'No constan motivos en los partes.')])); const mas = (A.extra ?? []).reduce((a, x) => a + x.san + x.gen, 0); $('mas').textContent = !mas ? '' : mas === 1 ? 'Hay 1 más en el histórico, sin motivo.' : `Hay ${mas} más en el histórico, sin motivo.`;
}
function faltan() {
  const G = sinActa(A); $('ftxt').textContent = A.cruce ? (!A.cruce.conPartes ? 'Esta memoria sale solo del histórico. Para saber de qué guardias falta el parte, mete la carpeta del año.' : (G.length ? 'Estas guardias no tienen parte de actividad en la carpeta. Si están en el histórico, sus horas sí se cuentan.' : 'Todas las guardias tienen su parte de actividad en la carpeta.') + ' Los meses de los que no hay ningún parte no se miran.') : (G.length ? 'De estas guardias hay algún parte asistencial o una revisión de vehículo, pero no el parte de actividad de voluntarios. Por eso cuentan como servicio, pero con 0 horas.' : 'Todas las guardias detectadas tienen su parte de actividad.') + ' Si de una guardia no hay ningún papel en la carpeta, no puede aparecer aquí.';
  $('fbien').hidden = !!G.length || (A.cruce && !A.cruce.conPartes);
  $('flista').replaceChildren(...MES.flatMap((n, m) => { const g = m ? sinActa(A, m) : []; return g.length ? [el('h3', `${n} (${g.length})`), el('ul', '', ...g.map(s => el('li', '', `Día ${s.dia}: ${NOMBRE[s.clase].toLowerCase()}`, el('small', 'Consta en ' + s.origen.map(o => o.split('/').pop()).join(', ')))))] : []; }));
}
function totales() {
  const F = MES.slice(1).map((_, i) => final(A, i + 1, man)), T = $('tabla'), S = f => miles(F.reduce((a, x) => a + f(x), 0));
  panel(F);
  F.forEach((f, i) => { T.rows[i + 1].cells[6].textContent = f.n; T.rows[i + 1].cells[0].className = f.vacio ? 'e' : ''; });
  const r = T.rows[13]; while (r.cells.length) r.deleteCell(0); for (const x of ['Total', ...ORDEN.map(k => S(f => f.t[k])), S(f => f.n), S(f => f.horas), '', S(f => f.san), S(f => f.gen), S(f => f.inc), sinActa(A).length]) r.insertCell().textContent = x;
}
$('texto').oninput = () => { pon($('mes').value, 'texto', $('texto').value); estado(); };
$('elegir').onclick = async () => abrir(await pc.elegir()); $('otra').onclick = () => ver(false); $('rehacer').onclick = $('bg').onclick = () => generar().catch(e => { fallo('err2', e.message); estado(); });
$('bw').onclick = () => pc.abrir(hecho.word); $('bx').onclick = () => pc.abrir(hecho.excel); $('bv').onclick = () => pc.mostrar(hecho.word);
document.ondragover = e => { e.preventDefault(); document.body.classList.add('sobre'); }; document.ondragleave = () => document.body.classList.remove('sobre');
document.ondrop = e => { e.preventDefault(); document.body.classList.remove('sobre'); const f = e.dataTransfer.files[0]; if (f) { const p = pc.ruta(f); /\.xlsx$/i.test(p) ? meterHistorico(p) : abrir(p); } };
$('hmas').onclick = $('hc').onclick = async () => meterHistorico(await pc.eligeHistorico()); $('hq').onclick = () => quitar('el histórico', 'Tu Excel no se toca.', () => pc.quitaHistorico()); $('ha').onchange = () => { const a = +$('ha').value; $('ha').value = ''; if (a) abrirAnio(a).catch(e => fallo('err', e.message)); };
pc.recurso('logo-app.png').then(l => { const u = URL.createObjectURL(new Blob([l], { type: 'image/png' })); document.querySelectorAll('img.logo').forEach(i => { i.src = u; }); });
// versión, notas de parche y actualizaciones
const V = await pc.version(); let notas = V.notas; $('ver').textContent = `Versión ${V.version}`;
const pintaNotas = (d, l) => $(d).replaceChildren(...l.flatMap(n => [el('h3', `Versión ${n.version} `, el('span', n.fecha.split('-').reverse().join('/') + (n.version === V.version ? ' · instalada' : ''))), el('ul', '', ...n.cambios.map(c => el('li', c)))]));
$('not').onclick = async () => { pintaNotas('ln', notas); $('dn').showModal(); const r = await pc.buscar(); if (r.notas) { notas = r.notas; pintaNotas('ln', notas); } }; $('dnc').onclick = () => $('dn').close();
let trabajando = false; const di = (t, p = '') => { $('dat').textContent = t; $('dap').textContent = p; }; $('da').oncancel = e => { if (trabajando) e.preventDefault(); }; $('dac').onclick = () => $('da').close(); pc.avance(p => { $('dag').value = p; $('dap').textContent = `Descargando… ${Math.floor(p * 100)} %`; });
function ofrece(r) { di(`Hay una versión nueva: ${r.nueva}`, `Tienes la ${V.version}. Al instalarla, la aplicación se cerrará y se volverá a abrir sola.`); pintaNotas('la', r.pendientes); $('dag').hidden = true; $('dai').hidden = false; $('dac').textContent = 'Recordármelo más tarde'; }
$('bus').onclick = async () => { di('Buscando actualizaciones…'); $('la').replaceChildren(); $('dai').hidden = true; $('dag').hidden = true; $('dac').textContent = 'Cerrar'; $('da').showModal(); const r = await pc.buscar();
  if (r.error) return di('No se ha podido buscar', r.error); notas = r.notas; if (!r.nueva) return di('Tienes la última versión', `La ${V.version} es la más reciente publicada.`);
  ofrece(r); };
$('dai').onclick = async () => { trabajando = true; $('dai').hidden = true; $('dac').disabled = true; $('dag').value = 0; $('dag').hidden = false; $('dap').textContent = 'Descargando…'; const r = await pc.instalar(); trabajando = false; $('dac').disabled = false; $('dac').textContent = 'Cerrar'; $('dag').hidden = true;
  if (r.error) { di('No se ha podido actualizar', r.error); $('la').replaceChildren(); } else di('Instalando la versión nueva…', 'La aplicación se cerrará en un momento.'); };
// ajustes
const pasoAj = s => { $('dj1').hidden = s; $('dj2').hidden = !s; fallo('dje', ''); };
$('aju').onclick = async () => { pasoAj(false); await relista(); const n = fichas.length, t = await pc.ocupa(); $('djo').textContent = n ? `${n} ${n === 1 ? 'carpeta ocupa' : 'carpetas ocupan'} ${(t / 1e6).toLocaleString('es', { maximumFractionDigits: 1 })} MB. Puedes quitarlas de una en una desde la pantalla de inicio.` : 'No hay ninguna carpeta guardada en la aplicación.'; $('djn').textContent = `Las copias de las carpetas guardadas dentro (${n}) y el histórico.`; $('dj').showModal(); };
$('djc').onclick = () => $('dj').close(); $('djd').onclick = () => pasoAj(true); $('djx').onclick = () => pasoAj(false); $('dqc').onclick = () => $('dq').close();
$('djs').onclick = async () => { $('djs').disabled = $('djx').disabled = true; const r = await pc.desinstalar(); if (r.error) { fallo('dje', r.error); $('djs').disabled = $('djx').disabled = false; } };
// contraseña: pedirla al abrir, bloquear, ponerla, cambiarla y quitarla (en Mac, Caja.swift)
let conClave = false, minimo = 8, guardando = false, quitando = false;
function pinta() { $('blo').hidden = !abierta || !conClave; $('blo').disabled = ocupado || guardando; $('aju').disabled = !abierta; $('cls').disabled = $('clq').disabled = ocupado || guardando; $('clq').hidden = !conClave; $('cls').textContent = conClave ? 'Cambiar contraseña…' : 'Poner contraseña…';
  $('clt').textContent = conClave ? 'La aplicación pide la contraseña al abrirse. Sin ella no se pueden leer ni cambiar los partes y el histórico guardados.' : 'Lo guardado va cifrado y la aplicación detecta si se cambia desde fuera. Con una contraseña, además, nadie más puede abrirlo.'; }
const pantalla = (t, p, modo) => { $('bt').textContent = t; $('bp').textContent = p; for (const k of ['bf', 'bo', 'br', 'bz']) $(k).hidden = !modo.includes(k); };
async function entra(r) { conClave = !!r.conClave; minimo = r.minimo ?? minimo; if (r.paso === 'abierta') await relista(); abierta = r.paso === 'abierta'; ver(); pinta(); fallo('be', '');
  if (abierta) return; if (r.paso === 'bloqueada') { pantalla('Escribe la contraseña', '', ['bf', 'bo']); $('bc').focus(); }
  else if (r.paso === 'danada') pantalla('No se puede abrir lo que hay guardado', 'El archivo con la llave falta, está dañado o se ha modificado desde fuera.', ['bz']); else pantalla('No se han podido proteger los archivos guardados', `${r.error} No se ha borrado nada.`, ['br']); }
$('bf').onsubmit = async e => { e.preventDefault(); const c = $('bc').value; if (!c || $('bn').disabled) return; $('bn').disabled = true; $('bc').value = ''; const ok = await pc.abreClave(c); $('bn').disabled = false; if (ok) await entra({ paso: 'abierta', conClave: true }); else { fallo('be', 'La contraseña no es correcta.'); $('bc').focus(); } };
$('blo').onclick = async () => { if (ocupado || guardando) return; await pc.bloquear(); fallo('err', ''); await entra({ paso: 'bloqueada', conClave: true }); }; $('br').onclick = async () => entra(await pc.arrancar());
$('bo').onclick = $('bz').onclick = () => { fallo('dve', ''); $('dv').showModal(); }; $('dvc').onclick = () => $('dv').close(); $('dvs').onclick = async () => { const r = await pc.vaciar(); if (r.error) return fallo('dve', r.error); $('dv').close(); enRes = false; await entra({ paso: 'abierta', ...r }); };
function pideClave(q) { quitando = q; for (const i of ['ka', 'kn', 'kr']) $(i).value = ''; fallo('ke', ''); $('kt').textContent = q ? 'Quitar la contraseña' : conClave ? 'Cambiar la contraseña' : 'Poner una contraseña'; $('ks').textContent = q ? 'Quitar' : 'Guardar'; $('kl1').hidden = !conClave; $('kl2').hidden = $('kl3').hidden = q; $('kn').placeholder = `Al menos ${minimo} caracteres`;
  $('kp').textContent = q ? 'La aplicación se abrirá sin preguntar. Los archivos seguirán cifrados, pero la clave quedará guardada en este equipo.' : 'Se pedirá cada vez que se abra la aplicación. Apúntala en un sitio seguro: si se olvida, no se puede recuperar y habrá que volver a meter las carpetas y el histórico.'; $('dk').showModal(); $(conClave ? 'ka' : 'kn').focus(); }
$('cls').onclick = () => pideClave(false); $('clq').onclick = () => pideClave(true); $('kc').onclick = () => $('dk').close(); $('dk').oncancel = e => { if ($('ks').disabled) e.preventDefault(); };
$('kf').onsubmit = async e => { e.preventDefault(); if ($('ks').disabled) return; const a = $('kn').value; if (!quitando) { if ([...a].length < minimo) return fallo('ke', `La contraseña nueva tiene que tener al menos ${minimo} caracteres.`); if (a !== $('kr').value) return fallo('ke', 'Las dos contraseñas nuevas no coinciden.'); }
  fallo('ke', ''); $('ks').disabled = $('kc').disabled = true; $('ks').textContent = 'Cifrando…'; await new Promise(x => setTimeout(x, 60)); const r = await pc.ponClave(quitando ? null : a, $('ka').value).catch(x => ({ error: x.message })); $('ks').disabled = $('kc').disabled = false; $('ks').textContent = quitando ? 'Quitar' : 'Guardar'; if (r.error) return fallo('ke', r.error); conClave = r.conClave; pinta(); $('dk').close(); };
ver(false); pinta(); pantalla('Abriendo…', 'La primera vez se protegen los archivos ya guardados y puede tardar unos segundos.', []); await new Promise(x => setTimeout(x, 60)); await entra(await pc.arrancar());
const K = await pc.consola();
if (K) try { const t0 = performance.now(); const P = K.anio ? { anio: +K.anio, servicios: [], intervenciones: [], incidencias: [], avisos: [], nPDF: 0, mesesConPartes: new Set() } : await analizar(K.carpeta); if (K.historico) hist = leerHistorico(await pc.leeExcel(K.historico), 'historico.xlsx'); A = combinar(P, K.historico ? hist : null); man = { meses: {} }; await recursos(K.carpeta); if (A.cruce) pc.log(`cruce ${A.cruce.servicios} ${A.cruce.comunes} ${A.cruce.soloPartes} anterior ${A.cruce.anterior ? Object.values(A.cruce.anterior).join(' ') : '-'}`); pc.log(`año ${A.anio} pdf ${A.nPDF} avisos ${A.avisos.length}`);
  for (let m = 1; m <= 12; m++) { const c = calcular(A, m), f = final(A, m, man); pc.log(`${m} calc n${c.n} ${ORDEN.map(k => k + c.t[k]).join(' ')} h${c.horas} v${c.vol} s${c.san} g${c.gen} i${c.inc} | final n${f.n} h${f.horas} s${f.san} g${f.gen} i${f.inc}`); }
  pc.log(`sin acta ${sinActa(A).length}`); for (const s of sinActa(A)) pc.log('SA ' + lineaSinActa(s));
  await pc.guardar(K.carpeta, A.anio, generarWord(A, man, R), generarExcel(A, man), man); pc.log(`${Math.round(performance.now() - t0)} ms`); pc.fin(0); } catch (e) { pc.log('FALLO ' + e.stack); pc.fin(1); }
// al abrir: en silencio, sin avisar de nada si no hay conexión o ya está al día
else { const r = await pc.buscar(); if (r.nueva) { while (document.querySelector('dialog[open]:not(#da)')) await new Promise(x => setTimeout(x, 500)); if (!$('da').open) { notas = r.notas; ofrece(r); $('da').showModal(); } } }

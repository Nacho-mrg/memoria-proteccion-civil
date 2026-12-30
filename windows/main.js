const { app, BrowserWindow, nativeImage, ipcMain, dialog, shell, Menu, net } = require('electron');
const fs = require('fs'), path = require('path'), crypto = require('crypto'), { spawn } = require('child_process');
const REC = path.join(__dirname, 'recursos');
const arg = process.argv.indexOf('--consola'), opcion = k => { const i = process.argv.indexOf(k); return i > 0 ? process.argv[i + 1] : null; };
const consola = arg > 0 && !app.isPackaged ?      // solo para pruebas: la aplicación instalada siempre pide la cuenta
  { carpeta: process.argv[arg + 1], salida: process.argv[arg + 2], historico: opcion('--historico'), anio: opcion('--anio'), periodo: opcion('--periodo'), sinVacios: process.argv.includes('--sin-vacios') } : null;
let win, ocr;
// los datos siguen en la carpeta de siempre, aunque la aplicación haya cambiado de nombre en la 1.2.5.1 y en la 2.1.0.2
if (['PC Administracion', 'PC Plataforma'].includes(path.basename(app.getPath('userData')))) app.setPath('userData', path.join(app.getPath('appData'), 'Memoria Proteccion Civil'));

function pdfs(dir) {
  const o = [];
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    if (e.name.startsWith('.')) continue;
    const p = path.join(dir, e.name);
    if (e.isDirectory()) o.push(...pdfs(p)); else if (/\.pdf$/i.test(e.name)) o.push(p);
  }
  return o;
}
const leerJSON = p => { try { return JSON.parse(fs.readFileSync(p, 'utf8')); } catch { return null; } };
// lo guardado va cifrado: caja.js. En las pruebas por consola no se abre.
let _caja, _cuenta; const caja = () => _caja ??= require('./caja.js')(app.getPath('userData'));
const PRUEBAS = !app.isPackaged && process.env.MEMORIA_CUENTAS ? { cuentas: process.env.MEMORIA_CUENTAS, sesion: process.env.MEMORIA_CUENTAS, pines: process.env.MEMORIA_CUENTAS } : null;
const cuenta = () => _cuenta ??= require('./cuenta.js')({ caja: caja(), pide: (u, o) => net.fetch(u, o), conf: leerJSON(path.join(REC, 'cuentas.json')), base: PRUEBAS });
ipcMain.handle('cuenta', async (_, que, ...a) => { if (consola) return { paso: 'abierta' }; const c = cuenta(); return !['permiso', 'alta', 'borradas', 'prepara'].includes(que) && Object.hasOwn(c, que) ? c[que](...a) : { error: 'Orden desconocida.' }; });
// permisos, formación y copia cifrada: nube.js. Los archivos los elige siempre quien usa la aplicación, en una ventana del sistema
const TEMPORAL = path.join(app.getPath('temp'), 'memoria-formacion'); let _nube; const nube = () => _nube ??= require('./nube.js')({ caja: caja(), cuenta, pide: (u, o) => net.fetch(u, o), base: () => PRUEBAS?.pines ?? leerJSON(path.join(REC, 'cuentas.json')).pines, temporal: TEMPORAL, avisa: (t, x) => { if (win && !win.isDestroyed()) win.webContents.send('nube', t, x); } });
const NUBE = { eligeYSube: async t => { const d = await dialog.showOpenDialog(win, { properties: ['openFile', 'multiSelections'], filters: [{ name: 'Material del curso', extensions: ['pdf', 'doc', 'docx', 'ppt', 'pptx', 'xls', 'xlsx', 'odt', 'odp', 'ods', 'txt', 'jpg', 'jpeg', 'png'] }], buttonLabel: 'Subir' }); if (d.canceled) return {}; const fallos = []; let n = 0; for (const p of d.filePaths) try { await nube().subeArchivo(t, p); n++; } catch (e) { fallos.push(e.message); } return { n, fallos }; },
  abreArchivo: async (t, a) => { const e = await shell.openPath(await nube().bajaArchivo(t, a)); if (e) throw new Error('No se ha podido abrir. Puede que no haya ninguna aplicación para ese tipo de archivo.'); },
  descarga: async (t, a, n) => { const d = await dialog.showSaveDialog(win, { title: 'Descargar', defaultPath: path.join(app.getPath('downloads'), require('./nube.js').limpio(n)) }); if (d.canceled || !d.filePath) return null; fs.copyFileSync(await nube().bajaArchivo(t, a), d.filePath); shell.showItemInFolder(d.filePath); return d.filePath; },
  abreEnlace: async u => { if (!/^(https?:\/\/|mailto:)/i.test(u)) throw new Error('Ese enlace no se puede abrir.'); await shell.openExternal(u); },
  anadeComun: async (i, c) => { const d = await dialog.showOpenDialog(win, { title: 'Elige los partes en PDF.', properties: ['openFile', 'multiSelections'], filters: [{ name: 'Partes en PDF', extensions: ['pdf'] }], buttonLabel: 'Subir' }); return d.canceled ? null : nube().anadeComun(i, c, d.filePaths); },
  abreComun: async (i, r) => { if (await shell.openPath(await nube().abreComun(i, r))) throw new Error('No se ha podido abrir.'); },
  historicoComun: async () => { const { b, ...x } = await nube().historicoComun(); return { ...x, ...hojas(b) }; },
  eligeInventario: async () => { const d = await dialog.showOpenDialog(win, { title: 'Elige el Excel del inventario.', properties: ['openFile'], filters: [{ name: 'Excel', extensions: ['xlsx', 'xlsm', 'xltx', 'xls', 'csv'] }], buttonLabel: 'Usar este Excel' }); return d.canceled ? null : d.filePaths[0]; },
  leeInventario: p => ({ nombre: path.basename(p), ...libro(fs.readFileSync(p)) }),
  inventario: async c => { const x = await nube().inventario(c), abre = y => y && { nombre: y.nombre, fecha: y.fecha, cambios: y.cambios, ...libro(Buffer.from(y.b, 'base64')) }; return { error: x.error, local: abre(x.local), nube: abre(x.nube) }; },
  excelInventario: (c, q) => { const x = nube().crudoInventario(c, q), b = Buffer.from(x.b, 'base64'); return { nombre: x.nombre, cambios: x.cambios, archivos: b.toString('latin1', 0, 2) === 'PK' ? abreZip(b, () => true) : {}, ...libro(b) }; },
  bajaCopia: async (u, i) => { const d = await dialog.showOpenDialog(win, { title: 'Elige dónde guardar la copia.', properties: ['openDirectory', 'createDirectory'], buttonLabel: 'Guardar aquí' }); return d.canceled ? null : nube().bajaCopia(u, i, d.filePaths[0]); },
  guardaNotas: async ({ nombre, cab, piezas }) => { const d = await dialog.showSaveDialog(win, { title: 'Guardar los resultados', defaultPath: path.join(app.getPath('documents'), nombre.replace(/[<>:"/\\|?*\x00-\x1f]/g, '_').slice(0, 120) + '.pdf'), filters: [{ name: 'PDF', extensions: ['pdf'] }] }); if (d.canceled || !d.filePath) return null; const url = n => 'data:image/png;base64,' + fs.readFileSync(path.join(REC, n)).toString('base64'), t = nativeImage.createFromPath(path.join(REC, 'logo.png')).getSize();
    const p = /\.pdf$/i.test(d.filePath) ? d.filePath : d.filePath + '.pdf'; fs.writeFileSync(p, await hazPDF({ cab, marca: url('marca.png'), piezas: [{ k: 'img', src: url('logo.png'), cm: 4.5, r: t.height / t.width, antes: 0, alt: 'Protección Civil Guadarrama' }, ...piezas] })); shell.showItemInFolder(p); return p; } };
const DIRECTAS = ['limpiaGente', 'guardaInventario', 'quitaInventario', 'subeInventario', 'bajaInventario', 'editaInventario', 'quitaMaterial', 'pedidos', 'guardaPedido', 'estadoPedido', 'borraPedido', 'ocultaTest', 'creaUsuario', 'autorizaUsuario', 'comunes', 'subeComun', 'subeHistorico', 'borraComun', 'archivosComun', 'quitaComun', 'renombraComun', 'traeComun', 'espacio', 'borraVarios', 'acceso', 'gente', 'desbloquea', 'ponAcceso', 'plan', 'ponAsignatura', 'quitaAsignatura', 'ponAnio', 'temas', 'creaTema', 'cambiaTema', 'borraTema', 'borraArchivo', 'apuntes', 'borraTest', 'test', 'guardaTest', 'enviaTest', 'resultados', 'reinicia', 'copia', 'activaCopia', 'verClave', 'meteClave', 'sincroniza', 'copias', 'borraCopia'];
ipcMain.handle('nube', async (_, que, ...a) => { try { if (consola) return { ok: { partes: true } }; const f = Object.hasOwn(NUBE, que) ? NUBE[que] : DIRECTAS.includes(que) ? nube()[que] : null; if (!f) throw new Error('Orden desconocida.'); return { ok: await f(...a) }; } catch (e) { return { error: e.message }; } });
app.on('will-quit', () => { try { fs.rmSync(TEMPORAL, { recursive: true, force: true }); } catch {} });
// nunca pisa un archivo: añade (2), (3)… Los que van juntos llevan el mismo número
function libres(dir, l) { for (let n = 1; ; n++) { const p = l.map(([b, e]) => path.join(dir, `${b}${n > 1 ? ` (${n})` : ''}.${e}`)); if (!p.some(x => fs.existsSync(x))) return p; } }
// el PDF lo imprime una ventana que no se ve, con las piezas colocadas por papel.js
async function hazPDF(papel) {
  const w = new BrowserWindow({ show: false, width: 900, height: 1200, webPreferences: { contextIsolation: true, nodeIntegration: false, sandbox: true } });
  try { await w.loadFile(path.join(__dirname, 'papel.html')); await w.webContents.executeJavaScript(`maqueta(${JSON.stringify(papel)})`); return await w.webContents.printToPDF({ printBackground: true, preferCSSPageSize: true, margins: { top: 0, bottom: 0, left: 0, right: 0 } }); } finally { w.destroy(); }
}
// avisos ya comprobados de cada año, y ajustes (minutos para bloquearse y horas mínimas de voluntarios)
ipcMain.handle('revisados', (_, a) => { if (consola) return []; try { return caja().json(`revisados_${Number(a)}`) || []; } catch { return []; } });
ipcMain.handle('guardaRevisados', (_, a, l) => caja().escribe(`revisados_${Number(a)}`, JSON.stringify(l)));
ipcMain.handle('ajustes', () => { if (consola) return {}; try { return caja().json('ajustes') || {}; } catch { return {}; } }); ipcMain.handle('guardaAjustes', (_, o) => caja().escribe('ajustes', JSON.stringify(o)));
ipcMain.handle('abreParte', async (_, dir, rel) => { if (dir.startsWith('nube:')) try { return await shell.openPath(nube().parteLocal(dir, rel)); } catch (e) { return e.message; } const p = path.resolve(dir, rel), r = path.relative(path.resolve(dir), p); if (!/\.pdf$/i.test(p) || r.startsWith('..') || path.isAbsolute(r)) return 'Ese parte no se puede abrir.'; if (!fs.existsSync(p)) return `Ese parte ya no está en la carpeta original (${dir}).`; return shell.openPath(p); });
ipcMain.handle('guardaExcel', async (_, nombre, datos, titulo) => { const d = await dialog.showOpenDialog(win, { title: titulo, properties: ['openDirectory', 'createDirectory'], buttonLabel: 'Guardar aquí' }); if (d.canceled) return {};
  try { const [p] = libres(d.filePaths[0], [[nombre, 'xlsx']]); fs.writeFileSync(p, datos); shell.showItemInFolder(p); return { excel: p }; } catch (e) { return { error: 'No se ha podido guardar: ' + e.message }; } });
ipcMain.handle('elegir', async () => { const r = await dialog.showOpenDialog(win, { properties: ['openDirectory'], buttonLabel: 'Usar esta carpeta' }); return r.canceled ? null : r.filePaths[0]; });
const orden = l => l.sort((a, b) => a.rel.localeCompare(b.rel, 'es', { numeric: true, sensitivity: 'base' }));
ipcMain.handle('listar', (_, c) => {
  if (c.startsWith('caja:')) { const id = c.slice(5); return orden(caja().ficha(id).archivos.map((rel, i) => ({ abs: `caja:${caja().dir(id)}/${i}`, rel })).filter(x => /\.pdf$/i.test(x.rel))); }
  if (!fs.existsSync(c) || !fs.statSync(c).isDirectory()) return null;
  return orden(pdfs(c).map(p => ({ abs: p, rel: path.relative(c, p).split(path.sep).join('/') })));
});
ipcMain.handle('leer', (_, p) => p.startsWith('caja:') ? caja().lee(p.slice(5)) : fs.readFileSync(p));
ipcMain.handle('recurso', (_, n) => { const p = path.join(REC, path.basename(n)); return fs.existsSync(p) ? fs.readFileSync(p) : null; });
ipcMain.handle('portada', (_, c) => { if (c.startsWith('caja:')) { const id = c.slice(5), i = caja().ficha(id).archivos.findIndex(n => caja().PORTADA.test(n)); return i < 0 ? null : caja().lee(`${caja().dir(id)}/${i}`); } for (const n of ['portada.jpg', 'portada.jpeg', 'portada.png']) { const f = fs.readdirSync(c).find(x => x.toLowerCase() === n); if (f) return fs.readFileSync(path.join(c, f)); } return null; });
ipcMain.handle('manual', (_, a) => { if (consola) return { man: { meses: {} } }; try { return { man: caja().json(`datos_${a}`) || { meses: {} } }; } catch { return { man: { meses: {} }, error: `Las cifras corregidas a mano de ${a} se han modificado desde fuera de la aplicación y no se usan. Vuelve a escribirlas.` }; } });
ipcMain.handle('ocr', async (_, png) => {   // reconocimiento de texto sin internet
  if (!ocr) ocr = (async () => { const { createWorker } = require('tesseract.js');
    const w = await createWorker('spa', 1, { langPath: path.join(path.dirname(require.resolve('@tesseract.js-data/spa/package.json')), '4.0.0_best_int'), gzip: true, cachePath: app.getPath('temp'), cacheMethod: 'none' });
    await w.setParameters({ tessedit_pageseg_mode: '11', user_defined_dpi: '288' }); return w; })();
  const { data } = await (await ocr).recognize(Buffer.from(png), {}, { blocks: true, text: false });
  const o = [];
  for (const b of data.blocks || []) for (const p of b.paragraphs) for (const l of p.lines) for (const w of l.words) o.push({ t: w.text, x0: w.bbox.x0, y0: w.bbox.y0, x1: w.bbox.x1, y1: w.bbox.y1 });
  return o;
});
ipcMain.handle('guardar', async (_, destino, { anio, nombre, control, word, papel, excel, man, sinCarpeta }) => {
  let pdf; try { pdf = await hazPDF(papel); } catch (e) { return { error: 'No se ha podido hacer el PDF: ' + e.message }; }
  if (consola) { fs.writeFileSync(path.join(consola.salida, 'prueba.docx'), word); fs.writeFileSync(path.join(consola.salida, 'prueba.pdf'), pdf); fs.writeFileSync(path.join(consola.salida, 'prueba.xlsx'), excel); return {}; }
  const escribir = d => { const [w, p, x] = libres(d, [[nombre, 'docx'], [nombre, 'pdf'], [control, 'xlsx']]); fs.writeFileSync(w, word); fs.writeFileSync(p, pdf); fs.writeFileSync(x, excel); return { word: w, pdf: p, excel: x }; };
  let r;
  try { if (!destino) throw 0; r = escribir(destino); } catch {
    const d = await dialog.showOpenDialog(win, { title: sinCarpeta ? 'Elige dónde guardar la memoria.' : destino ? 'No se puede guardar junto a la carpeta. Elige dónde guardar la memoria.' : 'La carpeta original ya no está donde estaba. Elige dónde guardar la memoria.', properties: ['openDirectory', 'createDirectory'], buttonLabel: 'Guardar aquí' });
    if (d.canceled) return { error: 'La memoria no se ha guardado.' };
    try { r = escribir(d.filePaths[0]); } catch (e) { return { error: 'No se ha podido guardar: ' + e.message }; } }
  try { caja().escribe(`datos_${anio}`, JSON.stringify(man)); } catch (e) { r.aviso = `La memoria se ha guardado, pero no las cifras corregidas a mano: ${e.message}`; }
  return r;
});
ipcMain.handle('abrir', (_, p) => shell.openPath(p));
ipcMain.handle('mostrar', (_, p) => shell.showItemInFolder(p));
// carpetas guardadas dentro de la aplicación (en Mac, Almacen.swift)
const VERSION = JSON.parse(fs.readFileSync(path.join(REC, 'notas.json'), 'utf8'))[0].version;      // la de package.json no admite cuatro números
const borra = d => fs.rmSync(d, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 });
ipcMain.handle('guardadas', () => consola ? { fichas: [], alteradas: 0 } : { fichas: caja().guardadas(), alteradas: caja().alteradas().length });
ipcMain.handle('guardaCopia', (_, c, anio, nPDF, analisis) => {     // si esa misma carpeta ya estaba guardada, la sustituye
  try { caja().guardaCopia(c, [...pdfs(c).map(p => path.relative(c, p).split(path.sep).join('/')), ...fs.readdirSync(c).filter(n => caja().PORTADA.test(n))], { anio, nPDF }, { version: VERSION, analisis }); return {}; } catch (e) { return { error: e.message }; }
});
ipcMain.handle('abreCopia', (_, id) => { let f, l; try { f = caja().comprueba(id); } catch (e) { return { error: e.message }; } try { l = caja().json(caja().dir(id) + '/lectura'); } catch {} const o = f.origen.startsWith('nube:') ? '' : path.dirname(f.origen); return { carpeta: 'caja:' + id, origen: f.origen, destino: o && fs.existsSync(o) ? o : null, analisis: l && l.version === VERSION ? l.analisis : null }; });
ipcMain.handle('guardaLectura', (_, id, analisis) => caja().escribe(caja().dir(id) + '/lectura', JSON.stringify({ version: VERSION, analisis })));
ipcMain.handle('quitaCopia', (_, id) => caja().borra(caja().dir(id))); ipcMain.handle('quitaAlteradas', () => caja().quitaAlteradas());
ipcMain.handle('ocupa', () => caja().ocupa());
// histórico de la aplicación (en Mac, Historico.swift): un xlsx es un ZIP
const { abreZip } = require('./zip.js');
ipcMain.handle('eligeHistorico', async () => { const r = await dialog.showOpenDialog(win, { properties: ['openFile'], filters: [{ name: 'Excel', extensions: ['xlsx'] }], buttonLabel: 'Usar este histórico' }); return r.canceled ? null : r.filePaths[0]; });
const hojas = b => { let z = {}; try { z = abreZip(b, n => n.startsWith('xl/')); } catch {} const h = z['xl/worksheets/sheet1.xml'] ?? z[Object.keys(z).filter(n => /^xl\/worksheets\/[^/]+\.xml$/.test(n)).sort()[0]]; return { hoja: h?.toString('utf8') ?? null, cadenas: z['xl/sharedStrings.xml']?.toString('utf8') ?? null }; };
// todas las hojas, con su nombre y en su orden. Lo que no es un ZIP (.xls y .csv) lo lee recursos/tablas.js
const libro = b => { if (b.toString('latin1', 0, 2) !== 'PK') try { return { tablas: require(path.join(REC, 'tablas.js'))(b) }; } catch (e) { return { mal: e.message }; } let z = {}; try { z = abreZip(b, n => /^xl\/(workbook\.xml|sharedStrings\.xml|_rels\/workbook\.xml\.rels|worksheets\/[^/]+\.xml)$/.test(n)); } catch {} const t = n => z[n]?.toString('utf8') ?? null; return { libro: t('xl/workbook.xml'), rels: t('xl/_rels/workbook.xml.rels'), cadenas: t('xl/sharedStrings.xml'), hojas: Object.fromEntries(Object.keys(z).filter(n => n.startsWith('xl/worksheets/')).map(n => [n.slice(3), t(n)])) }; };
ipcMain.handle('leeExcel', (_, p) => ({ ...hojas(fs.readFileSync(p)), nombre: path.basename(p) }));
ipcMain.handle('historico', () => { if (consola) return { hist: null }; try { return { hist: caja().json('historico') }; } catch { return { hist: null, alterado: true }; } });
ipcMain.handle('guardaHistorico', (_, h, p, v) => { caja().escribe('historico', JSON.stringify(h)); if (v) caja().escribe('histNube', String(v)); if (p) { caja().escribe('excel', fs.readFileSync(p)); caja().escribe('excelNombre', JSON.stringify({ nombre: path.basename(p), fecha: new Date().toISOString() })); } });
ipcMain.handle('quitaHistorico', () => { for (const n of ['historico', 'excel', 'excelNombre', 'histNube']) caja().borra(n); });
// desinstalar: se borran las copias ya, y el resto en cuanto se cierra la aplicación. No toca la carpeta original ni los Word y Excel guardados.
const GUION = ['@echo off', 'for /L %%i in (1,1,60) do (tasklist /FI "PID eq %MPC_PID%" /NH 2>nul | find "%MPC_PID%" >nul && ping -n 2 127.0.0.1 >nul)', '"%MPC_DES%" /S --delete-app-data',
  'for /L %%i in (1,1,20) do (if exist "%MPC_DATOS%" (rmdir /s /q "%MPC_DATOS%" 2>nul & ping -n 2 127.0.0.1 >nul))', 'if exist "%MPC_COPIA%" rmdir /s /q "%MPC_COPIA%"', '(goto) 2>nul & del "%~f0"', ''].join('\r\n');
ipcMain.handle('desinstalar', async () => {
  try {
    const des = path.join(path.dirname(process.execPath), `Uninstall ${path.basename(process.execPath, '.exe')}.exe`), datos = app.getPath('userData'), temp = app.getPath('temp');
    if (process.platform !== 'win32' || !fs.existsSync(des)) return { error: 'No se encuentra el desinstalador de la aplicación. No se ha borrado nada: desinstálala desde Configuración, Aplicaciones.' };
    const g = path.join(temp, 'memoria-desinstalar.cmd'); fs.writeFileSync(g, GUION);
    const env = { ...process.env, MPC_PID: String(process.pid), MPC_DES: des, MPC_DATOS: datos, MPC_COPIA: path.join(process.env.LOCALAPPDATA || temp, 'memoria-proteccion-civil-updater') };
    await new Promise((ok, no) => { const p = spawn('cmd.exe', ['/d', '/c', g], { detached: true, stdio: 'ignore', windowsHide: true, cwd: temp, env }); p.once('error', no); p.once('spawn', () => { p.unref(); ok(); }); });
    try { caja().borraTodo(); for (const d of fs.readdirSync(temp)) if (d.startsWith('memoria-') && fs.existsSync(path.join(temp, d, 'instalador.exe'))) borra(path.join(temp, d)); } catch {}
    setTimeout(() => app.exit(0), 300); return {};
  } catch (e) { return { error: 'No se ha podido desinstalar: ' + e.message }; }
});
// actualizaciones: solo vale lo firmado con la clave de publicación
const CONF = leerJSON(path.join(REC, 'actualizaciones.json')) || {};
const esMayor = (a, b) => { const x = a.split('.').map(Number), y = b.split('.').map(Number); for (let i = 0; i < Math.max(x.length, y.length); i++) if ((x[i] || 0) !== (y[i] || 0)) return (x[i] || 0) > (y[i] || 0); return false; };
const urlDe = (f, v) => process.env.MEMORIA_ACTUALIZACIONES ? process.env.MEMORIA_ACTUALIZACIONES + '/' + encodeURIComponent(f) : `https://github.com/${CONF.repo}/releases/${v ? `download/v${v}` : 'latest/download'}/${encodeURIComponent(f)}`;
class Fallo extends Error {}
async function pide(u, s) { let r; try { r = await net.fetch(u, { cache: 'no-store', signal: s }); } catch { throw new Fallo('No se ha podido conectar. Comprueba la conexión a internet.'); }
  if (!r.ok) throw new Fallo(r.status === 404 ? 'Todavía no hay ninguna versión publicada.' : `El servidor ha respondido con el error ${r.status}.`); return r; }
async function publicada() {
  const s = AbortSignal.timeout(20000), d = Buffer.from(await (await pide(urlDe('version.json'), s)).arrayBuffer()), f = Buffer.from(await (await pide(urlDe('version.json.firma'), s)).text(), 'base64');
  const k = crypto.createPublicKey({ key: Buffer.concat([Buffer.from('302a300506032b6570032100', 'hex'), Buffer.from(CONF.clave, 'base64')]), format: 'der', type: 'spki' });
  if (!crypto.verify(null, d, k, f)) throw new Fallo('La actualización no lleva una firma válida y no se ha usado.');
  return JSON.parse(d.toString('utf8'));
}
const explica = e => ({ error: e instanceof Fallo ? e.message : 'No se ha podido completar: ' + e.message });
let nueva;
ipcMain.handle('version', () => ({ version: VERSION, notas: leerJSON(path.join(REC, 'notas.json')) || [] }));
ipcMain.handle('buscar', async () => { try { const p = await publicada(); nueva = esMayor(p.version, VERSION) ? p : null; return { nueva: nueva && p.version, notas: p.notas, pendientes: p.notas.filter(n => esMayor(n.version, VERSION)) }; } catch (e) { return explica(e); } });
ipcMain.handle('instalar', async () => {
  if (!nueva) return { error: 'Busca primero si hay una versión nueva.' }; const w = nueva.win; let dir;
  try {
    dir = fs.mkdtempSync(path.join(app.getPath('temp'), 'memoria-')); const f = path.join(dir, 'instalador.exe'), r = await pide(urlDe(w.archivo, nueva.version)), h = crypto.createHash('sha256'), o = fs.createWriteStream(f); let n = 0, ult = 0;
    o.on('error', () => {});
    for await (const c of r.body) { h.update(c); n += c.length; if (!o.write(c)) await require('events').once(o, 'drain'); const p = n / w.bytes; if (p - ult > .01) { ult = p; win.webContents.send('avance', p); } }
    await new Promise((ok, no) => { o.once('error', no); o.end(ok); });
    if (h.digest('hex') !== w.sha256) throw new Fallo('La descarga está dañada. Vuelve a intentarlo.');
    if (process.platform !== 'win32') return { listo: f };          // en pruebas fuera de Windows no se instala
    await new Promise((ok, no) => { const p = spawn(f, ['--updated', '/S', '--force-run'], { detached: true, stdio: 'ignore' }); p.once('error', no); p.once('spawn', () => { p.unref(); ok(); }); });
    setTimeout(() => app.quit(), 300); return { listo: true };
  } catch (e) { if (dir) fs.rmSync(dir, { recursive: true, force: true }); return explica(e); }
});
ipcMain.handle('consola', () => consola);
ipcMain.on('log', (_, s) => console.log(s));
ipcMain.on('fin', (_, c) => app.exit(c));
const primera = !!consola || app.requestSingleInstanceLock(); if (!primera) app.quit();       // dos ventanas a la vez podrían pisarse lo guardado
app.on('second-instance', () => { if (win) { if (win.isMinimized()) win.restore(); win.focus(); } });
app.whenReady().then(() => {
  if (!primera) return;
  try { for (const d of fs.readdirSync(app.getPath('temp'))) if (d.startsWith('memoria-') && fs.existsSync(path.join(app.getPath('temp'), d, 'instalador.exe')) && Date.now() - fs.statSync(path.join(app.getPath('temp'), d)).mtimeMs > 36e5) fs.rmSync(path.join(app.getPath('temp'), d), { recursive: true, force: true }); } catch {}      // instaladores ya usados
  Menu.setApplicationMenu(process.platform === 'darwin' ? Menu.buildFromTemplate([{ role: 'appMenu' }, { role: 'editMenu' }]) : null);
  win = new BrowserWindow({ width: 1080, height: 860, minWidth: 940, minHeight: 640, show: !consola, title: 'PC Plataforma', icon: path.join(__dirname, 'icono.ico'),
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, nodeIntegration: false, backgroundThrottling: false } });
  // en ventanas grandes todo crece en proporción, en vez de quedarse pequeño en medio de la pantalla
  const escala = () => { const [w, h] = win.getContentSize(); win.webContents.setZoomFactor(Math.round(100 * Math.min(1.8, Math.max(1, Math.min(w / 1400, h / 1000)))) / 100); };
  win.on('resize', escala); win.webContents.on('did-finish-load', escala);
  win.webContents.on('before-input-event', (e, i) => { if (i.type === 'keyDown' && (i.key === 'F11' || (i.key === 'Escape' && win.isFullScreen()))) { if (i.key === 'F11') e.preventDefault(); win.setFullScreen(i.key === 'F11' && !win.isFullScreen()); } });
  win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  win.webContents.on('will-navigate', e => e.preventDefault());
  if (consola) win.webContents.on('console-message', e => { if (e.level === 'error') console.log('ERROR', e.message); });
  win.loadFile(path.join(__dirname, 'index.html'));
});
app.on('window-all-closed', () => app.quit());

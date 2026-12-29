const { app, BrowserWindow, ipcMain, dialog, shell, Menu, net } = require('electron');
const fs = require('fs'), path = require('path'), zlib = require('zlib'), crypto = require('crypto'), { spawn } = require('child_process');
const REC = path.join(__dirname, 'recursos');
const arg = process.argv.indexOf('--consola'), opcion = k => { const i = process.argv.indexOf(k); return i > 0 ? process.argv[i + 1] : null; };
const consola = arg > 0 ? { carpeta: process.argv[arg + 1], salida: process.argv[arg + 2], sinManual: process.argv.includes('--sin-manual'), historico: opcion('--historico'), anio: opcion('--anio') } : null;
let win, ocr;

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
const guardado = a => path.join(app.getPath('userData'), `datos_${a}.json`);
function libre(dir, base, ext) {           // nunca pisa un archivo
  let p = path.join(dir, `${base}.${ext}`), n = 2;
  while (fs.existsSync(p)) p = path.join(dir, `${base} (${n++}).${ext}`);
  return p;
}
ipcMain.handle('elegir', async () => { const r = await dialog.showOpenDialog(win, { properties: ['openDirectory'], buttonLabel: 'Usar esta carpeta' }); return r.canceled ? null : r.filePaths[0]; });
ipcMain.handle('listar', (_, c) => {
  if (!fs.existsSync(c) || !fs.statSync(c).isDirectory()) return null;
  return pdfs(c).sort((a, b) => a.localeCompare(b, 'es', { numeric: true, sensitivity: 'base' })).map(p => ({ abs: p, rel: path.relative(c, p).split(path.sep).join('/') }));
});
ipcMain.handle('leer', (_, p) => fs.readFileSync(p));
ipcMain.handle('recurso', (_, n) => { const p = path.join(REC, path.basename(n)); return fs.existsSync(p) ? fs.readFileSync(p) : null; });
ipcMain.handle('portada', (_, c) => { for (const n of ['portada.jpg', 'portada.jpeg', 'portada.png']) { const f = fs.readdirSync(c).find(x => x.toLowerCase() === n); if (f) return fs.readFileSync(path.join(c, f)); } return null; });
ipcMain.handle('manual', (_, a) => (consola && consola.sinManual ? null : (!consola && leerJSON(guardado(a))) || leerJSON(path.join(REC, `datos_${a}.json`))) || { meses: {} });
ipcMain.handle('ocr', async (_, png) => {   // reconocimiento de texto sin internet
  if (!ocr) ocr = (async () => { const { createWorker } = require('tesseract.js');
    const w = await createWorker('spa', 1, { langPath: path.join(path.dirname(require.resolve('@tesseract.js-data/spa/package.json')), '4.0.0_best_int'), gzip: true, cachePath: app.getPath('temp'), cacheMethod: 'none' });
    await w.setParameters({ tessedit_pageseg_mode: '11', user_defined_dpi: '288' }); return w; })();
  const { data } = await (await ocr).recognize(Buffer.from(png), {}, { blocks: true, text: false });
  const o = [];
  for (const b of data.blocks || []) for (const p of b.paragraphs) for (const l of p.lines) for (const w of l.words) o.push({ t: w.text, x0: w.bbox.x0, y0: w.bbox.y0, x1: w.bbox.x1, y1: w.bbox.y1 });
  return o;
});
ipcMain.handle('guardar', async (_, destino, anio, word, excel, man, sinCarpeta) => {
  if (consola) { fs.writeFileSync(path.join(consola.salida, 'prueba.docx'), word); fs.writeFileSync(path.join(consola.salida, 'prueba.xlsx'), excel); return {}; }
  const escribir = d => { const w = libre(d, `Memoria ${anio}`, 'docx'), x = libre(d, `Control de datos ${anio}`, 'xlsx'); fs.writeFileSync(w, word); fs.writeFileSync(x, excel); return { word: w, excel: x }; };
  let r;
  try { if (!destino) throw 0; r = escribir(destino); } catch {
    const d = await dialog.showOpenDialog(win, { title: sinCarpeta ? 'Elige dónde guardar la memoria.' : destino ? 'No se puede guardar junto a la carpeta. Elige dónde guardar la memoria.' : 'La carpeta original ya no está donde estaba. Elige dónde guardar la memoria.', properties: ['openDirectory', 'createDirectory'], buttonLabel: 'Guardar aquí' });
    if (d.canceled) return { error: 'La memoria no se ha guardado.' };
    try { r = escribir(d.filePaths[0]); } catch (e) { return { error: 'No se ha podido guardar: ' + e.message }; } }
  try { fs.mkdirSync(app.getPath('userData'), { recursive: true }); fs.writeFileSync(guardado(anio), JSON.stringify(man)); } catch {}
  return r;
});
ipcMain.handle('abrir', (_, p) => shell.openPath(p));
ipcMain.handle('mostrar', (_, p) => shell.showItemInFolder(p));
// carpetas guardadas dentro de la aplicación (en Mac, Almacen.swift)
const VERSION = require('../package.json').version, FP = fs.promises, almacen = () => path.join(app.getPath('userData'), 'carpetas');
const dirDe = id => { if (!/^[0-9a-f]{12}$/.test(id)) throw new Error('Carpeta desconocida'); return path.join(almacen(), id); };
const guardadas = () => { let l = []; try { l = fs.readdirSync(almacen()); } catch {} return l.filter(d => /^[0-9a-f]{12}$/.test(d)).map(d => leerJSON(path.join(almacen(), d, 'ficha.json'))).filter(Boolean).sort((a, b) => b.fecha.localeCompare(a.fecha)); };
const borra = d => fs.rmSync(d, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 });
ipcMain.handle('guardadas', guardadas);
ipcMain.handle('guardaCopia', async (_, c, anio, nPDF, analisis) => {     // si esa misma carpeta ya estaba guardada, la sustituye
  const id = crypto.randomBytes(6).toString('hex'), tmp = path.join(almacen(), '.nueva-' + id);
  try {
    await FP.mkdir(path.join(tmp, 'partes'), { recursive: true, mode: 0o700 });
    for (const p of [...pdfs(c), ...fs.readdirSync(c).filter(n => /^portada\.(jpe?g|png)$/i.test(n)).map(n => path.join(c, n))]) { const d = path.join(tmp, 'partes', path.relative(c, p)); await FP.mkdir(path.dirname(d), { recursive: true }); await FP.copyFile(p, d); }
    await FP.writeFile(path.join(tmp, 'ficha.json'), JSON.stringify({ id, nombre: path.basename(c), anio, nPDF, fecha: new Date().toISOString(), origen: c }));
    await FP.writeFile(path.join(tmp, 'lectura.json'), JSON.stringify({ version: VERSION, analisis }));
    const viejas = guardadas().filter(f => f.origen === c); await FP.rename(tmp, dirDe(id)); for (const f of viejas) borra(dirDe(f.id)); return {};
  } catch (e) { try { borra(tmp); } catch {} return { error: e.message }; }
});
ipcMain.handle('abreCopia', (_, id) => { const d = dirDe(id), f = leerJSON(path.join(d, 'ficha.json')), l = leerJSON(path.join(d, 'lectura.json')), o = path.dirname(f.origen); return { carpeta: path.join(d, 'partes'), destino: fs.existsSync(o) ? o : null, analisis: l && l.version === VERSION ? l.analisis : null }; });
ipcMain.handle('guardaLectura', (_, id, analisis) => fs.writeFileSync(path.join(dirDe(id), 'lectura.json'), JSON.stringify({ version: VERSION, analisis })));
ipcMain.handle('quitaCopia', (_, id) => borra(dirDe(id)));
ipcMain.handle('ocupa', () => { let t = 0; const v = d => { for (const e of fs.readdirSync(d, { withFileTypes: true })) { const p = path.join(d, e.name); if (e.isDirectory()) v(p); else t += fs.statSync(p).size; } }; try { v(almacen()); } catch {} return t; });
// histórico de la aplicación (en Mac, Historico.swift): un xlsx es un ZIP
function abreZip(b) {
  const o = {}; let f = b.length - 22; while (f >= Math.max(0, b.length - 65557) && b.readUInt32LE(f) !== 0x06054b50) f--; if (f < 0 || b.length < 22 || b.readUInt32LE(f) !== 0x06054b50) return o;
  let p = b.readUInt32LE(f + 16);
  for (let k = b.readUInt16LE(f + 10); k > 0 && p + 46 <= b.length && b.readUInt32LE(p) === 0x02014b50; k--) {
    const met = b.readUInt16LE(p + 10), c = b.readUInt32LE(p + 20), l = b.readUInt16LE(p + 28), loc = b.readUInt32LE(p + 42), nom = b.toString('utf8', p + 46, p + 46 + l);
    if (nom.startsWith('xl/') && !nom.endsWith('/') && loc + 30 <= b.length) { const i = loc + 30 + b.readUInt16LE(loc + 26) + b.readUInt16LE(loc + 28), d = b.subarray(i, i + c); o[nom] = met === 8 ? zlib.inflateRawSync(d, { maxOutputLength: 2e8 }) : d; }
    p += 46 + l + b.readUInt16LE(p + 30) + b.readUInt16LE(p + 32); }
  return o;
}
const rutaH = () => path.join(app.getPath('userData'), 'historico.json');
ipcMain.handle('eligeHistorico', async () => { const r = await dialog.showOpenDialog(win, { properties: ['openFile'], filters: [{ name: 'Excel', extensions: ['xlsx'] }], buttonLabel: 'Usar este histórico' }); return r.canceled ? null : r.filePaths[0]; });
ipcMain.handle('leeExcel', (_, p) => { let z = {}; const b = fs.readFileSync(p); try { z = abreZip(b); } catch {} const h = z['xl/worksheets/sheet1.xml'] ?? z[Object.keys(z).filter(n => /^xl\/worksheets\/[^/]+\.xml$/.test(n)).sort()[0]]; return { hoja: h?.toString('utf8') ?? null, cadenas: z['xl/sharedStrings.xml']?.toString('utf8') ?? null, nombre: path.basename(p) }; });
ipcMain.handle('historico', () => leerJSON(rutaH()));
ipcMain.handle('guardaHistorico', (_, h) => { fs.mkdirSync(app.getPath('userData'), { recursive: true }); fs.writeFileSync(rutaH() + '.tmp', JSON.stringify(h), { mode: 0o600 }); fs.renameSync(rutaH() + '.tmp', rutaH()); });
ipcMain.handle('quitaHistorico', () => fs.rmSync(rutaH(), { force: true }));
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
    try { borra(almacen()); for (const n of fs.readdirSync(datos)) if (/^(datos_\d+|historico)\.json/.test(n)) fs.rmSync(path.join(datos, n), { force: true }); for (const d of fs.readdirSync(temp)) if (d.startsWith('memoria-') && fs.existsSync(path.join(temp, d, 'instalador.exe'))) borra(path.join(temp, d)); } catch {}
    setTimeout(() => app.exit(0), 300); return {};
  } catch (e) { return { error: 'No se ha podido desinstalar: ' + e.message }; }
});
// actualizaciones: solo vale lo firmado con la clave de publicación
const CONF = leerJSON(path.join(REC, 'actualizaciones.json')) || {};
const esMayor = (a, b) => { const x = a.split('.').map(Number), y = b.split('.').map(Number); for (let i = 0; i < 3; i++) if ((x[i] || 0) !== (y[i] || 0)) return (x[i] || 0) > (y[i] || 0); return false; };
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
app.whenReady().then(() => {
  try { for (const d of fs.readdirSync(app.getPath('temp'))) if (d.startsWith('memoria-') && fs.existsSync(path.join(app.getPath('temp'), d, 'instalador.exe')) && Date.now() - fs.statSync(path.join(app.getPath('temp'), d)).mtimeMs > 36e5) fs.rmSync(path.join(app.getPath('temp'), d), { recursive: true, force: true }); } catch {}      // instaladores ya usados
  Menu.setApplicationMenu(process.platform === 'darwin' ? Menu.buildFromTemplate([{ role: 'appMenu' }, { role: 'editMenu' }]) : null);
  win = new BrowserWindow({ width: 1080, height: 860, minWidth: 940, minHeight: 640, show: !consola, title: 'Memoria Protección Civil Guadarrama', icon: path.join(REC, 'logo.png'),
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, nodeIntegration: false, backgroundThrottling: false } });
  win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  win.webContents.on('will-navigate', e => e.preventDefault());
  if (consola) win.webContents.on('console-message', e => { if (e.level === 'error') console.log('ERROR', e.message); });
  win.loadFile(path.join(__dirname, 'index.html'));
});
app.on('window-all-closed', () => app.quit());

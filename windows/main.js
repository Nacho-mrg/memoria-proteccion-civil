const { app, BrowserWindow, ipcMain, dialog, shell, Menu, net } = require('electron');
const fs = require('fs'), path = require('path'), crypto = require('crypto'), { spawn } = require('child_process');
const REC = path.join(__dirname, 'recursos');
const arg = process.argv.indexOf('--consola');
const consola = arg > 0 ? { carpeta: process.argv[arg + 1], salida: process.argv[arg + 2], sinManual: process.argv.includes('--sin-manual') } : null;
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
ipcMain.handle('guardar', async (_, carpeta, anio, word, excel, man) => {
  if (consola) { fs.writeFileSync(path.join(consola.salida, 'prueba.docx'), word); fs.writeFileSync(path.join(consola.salida, 'prueba.xlsx'), excel); return {}; }
  const escribir = d => { const w = libre(d, `Memoria ${anio}`, 'docx'), x = libre(d, `Control de datos ${anio}`, 'xlsx'); fs.writeFileSync(w, word); fs.writeFileSync(x, excel); return { word: w, excel: x }; };
  let r;
  try { r = escribir(path.dirname(carpeta)); } catch {
    const d = await dialog.showOpenDialog(win, { title: 'No se puede guardar junto a la carpeta. Elige dónde guardar la memoria.', properties: ['openDirectory', 'createDirectory'], buttonLabel: 'Guardar aquí' });
    if (d.canceled) return { error: 'La memoria no se ha guardado.' };
    try { r = escribir(d.filePaths[0]); } catch (e) { return { error: 'No se ha podido guardar: ' + e.message }; } }
  try { fs.mkdirSync(app.getPath('userData'), { recursive: true }); fs.writeFileSync(guardado(anio), JSON.stringify(man)); } catch {}
  return r;
});
ipcMain.handle('abrir', (_, p) => shell.openPath(p));
ipcMain.handle('mostrar', (_, p) => shell.showItemInFolder(p));
// actualizaciones: solo vale lo firmado con la clave de publicación
const CONF = leerJSON(path.join(REC, 'actualizaciones.json')) || {}, VERSION = require('../package.json').version;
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

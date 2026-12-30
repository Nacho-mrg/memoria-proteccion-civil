// Todo lo que guarda la aplicación va cifrado y autenticado (AES-GCM). Mismo formato y mismas reglas que Caja.swift (versión de Mac): si cambias uno, cambia el otro.
//   cuenta.json              la última cuenta que ha entrado en este equipo
//   usuarios/<cuenta>/       lo de cada cuenta, aparte
//     llave.json             qué caja vale, y su clave cifrada dos veces: con el PIN y con la contraseña de la cuenta
//     caja-…/                indice, historico, datos_2026, revisados_2026, ajustes, sesion, carpetas/<id>/{ficha, lectura, 0, 1, 2…}
// Hasta la 1.2.6.1 había una sola llave.json fuera de usuarios, con contraseña propia o sin ella: pasa a la primera cuenta que entra.
// Cada archivo va atado a su ruta: si se cambia, se intercambia con otro o se trae de otra caja, no se abre.
const fs = require('fs'), path = require('path'), crypto = require('crypto');
const VUELTAS = 600000, FALLOS = 5, UID = /^[A-Za-z0-9_-]{1,128}$/, ALTERADO = 'Se ha modificado desde fuera de la aplicación y no se va a usar.', CERRADA = 'La aplicación está bloqueada.';
const PORTADA = /^portada\.(jpe?g|png)$/i, ID = /^[0-9a-f]{12}$/, SUELTO = /^(historico|datos_\d+)\.json$/;
module.exports = base => {
  let raiz = base, clave = null, llave = null, quien = null, antigua = false;
  const archivo = () => path.join(raiz, 'llave.json'), url = r => path.join(raiz, llave.caja, ...r.split('/')), nombres = d => { try { return fs.readdirSync(d); } catch { return []; } }, fuera = p => fs.rmSync(p, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 });
  function crudo(d, p) { fs.mkdirSync(path.dirname(p), { recursive: true, mode: 0o700 }); const t = p + '.tmp', f = fs.openSync(t, 'w', 0o600); try { fs.writeFileSync(f, d); fs.fsyncSync(f); } finally { fs.closeSync(f); } fs.renameSync(t, p); }
  function cierra(d, k, r) { const n = crypto.randomBytes(12), c = crypto.createCipheriv('aes-256-gcm', k, n); c.setAAD(Buffer.from(r)); return Buffer.concat([n, c.update(d), c.final(), c.getAuthTag()]); }
  function abre(b, k, r) { try { const c = crypto.createDecipheriv('aes-256-gcm', k, b.subarray(0, 12), { authTagLength: 16 }); c.setAAD(Buffer.from(r)); c.setAuthTag(b.subarray(b.length - 16)); return Buffer.concat([c.update(b.subarray(12, b.length - 16)), c.final()]); } catch { throw new Error(ALTERADO); } }
  const todos = (d, r = '') => fs.existsSync(d) ? fs.readdirSync(d, { withFileTypes: true }).flatMap(e => e.name.startsWith('.') || e.name.endsWith('.tmp') ? [] : e.isDirectory() ? todos(path.join(d, e.name), r + e.name + '/') : [r + e.name]) : [];
  const enIndice = r => r === 'historico' || r.startsWith('datos_') || r.endsWith('/ficha'), hazIndice = d => todos(d).filter(enIndice);
  const exige = () => { if (!clave) throw new Error(CERRADA); };
  function lee(r) { exige(); const p = url(r); if (!fs.existsSync(p)) { if (r !== 'indice' && (indice()?.includes(r) ?? true)) throw new Error(ALTERADO); return null; } return abre(fs.readFileSync(p), clave, r); }
  // lo que tiene que haber guardado, para saber si falta algo que la aplicación no ha borrado. null: el propio índice se ha tocado
  function indice() { try { return JSON.parse(lee('indice')); } catch { return null; } }
  const anota = f => crudo(cierra(JSON.stringify(f(indice() ?? hazIndice(path.join(raiz, llave.caja)))), clave, 'indice'), url('indice'));
  function escribe(r, d) { exige(); crudo(cierra(d, clave, r), url(r)); if (enIndice(r)) anota(l => [...new Set([...l, r])]); }
  function borra(r) { exige(); anota(l => l.filter(x => x !== r && !x.startsWith(r + '/'))); fuera(url(r)); }
  // la clave de la caja, cifrada con el PIN o con la contraseña
  const deriva = (c, sal, n) => crypto.pbkdf2Sync(Buffer.from(c.normalize('NFC')), sal, n, 32, 'sha256');
  const sobre = (k, c, que) => { const sal = crypto.randomBytes(32); return { sal: sal.toString('base64'), vueltas: VUELTAS, envuelta: cierra(k, deriva(c, sal, VUELTAS), que).toString('base64') }; };
  const saca = (x, c, que) => { if (!x?.envuelta || !x.sal || !(x.vueltas >= 1 && x.vueltas <= 1e7)) return null; try { return abre(Buffer.from(x.envuelta, 'base64'), deriva(c, Buffer.from(x.sal, 'base64'), x.vueltas), que); } catch { return null; } };
  const pon = x => { const l = { ...llave, ...x }; crudo(JSON.stringify(l), archivo()); llave = l; };
  function estrena(l, llena) {
    l.caja = 'caja-' + crypto.randomUUID().toUpperCase(); const k = crypto.randomBytes(32), d = path.join(raiz, l.caja);
    try { fs.mkdirSync(d, { recursive: true, mode: 0o700 }); llena(d, k); const i = path.join(d, 'indice'); if (!fs.existsSync(i)) crudo(cierra(JSON.stringify(hazIndice(d)), k, 'indice'), i); crudo(JSON.stringify(sella(l, k)), archivo()); } catch (e) { try { fuera(d); } catch {} throw e; }
    llave = l; clave = k; }
  const sella = (l, k) => { if (!l.secretos) l.clave = k.toString('base64'); else { const { pin, cuenta } = l.secretos; delete l.secretos; l.pin = sobre(k, pin, 'pin ' + l.caja); l.cuenta = sobre(k, cuenta, 'cuenta ' + l.caja); } return l; };
  // la primera vez: mete en la caja lo que guardaron sin cifrar las versiones anteriores a la 1.2.5
  function migra(d, k) {
    const mete = (b, r) => { const p = path.join(d, r); crudo(cierra(b, k, r), p); if (!abre(fs.readFileSync(p), k, r).equals(b)) throw new Error('No se ha podido comprobar lo guardado.'); };
    for (const n of nombres(raiz)) if (SUELTO.test(n)) mete(fs.readFileSync(path.join(raiz, n)), n.slice(0, -5));
    for (const id of nombres(path.join(raiz, 'carpetas'))) { if (!ID.test(id)) continue; const o = path.join(raiz, 'carpetas', id); let f; try { f = JSON.parse(fs.readFileSync(path.join(o, 'ficha.json'), 'utf8')); } catch { continue; }
      f.archivos = todos(path.join(o, 'partes')).sort(); f.archivos.forEach((r, i) => mete(fs.readFileSync(path.join(o, 'partes', r)), `carpetas/${id}/${i}`)); mete(Buffer.from(JSON.stringify(f)), `carpetas/${id}/ficha`); } }
  // borra las cajas que ya no valen y, tras convertirlo, lo que había sin cifrar
  function limpia() { let ok = true; for (const n of nombres(raiz)) if ((n.startsWith('caja-') && n !== llave.caja) || (llave.limpiar && (n === 'carpetas' || SUELTO.test(n)))) try { fuera(path.join(raiz, n)); } catch { ok = false; }
    if (ok && llave.limpiar) try { const l = { ...llave, limpiar: false }; crudo(JSON.stringify(l), archivo()); llave = l; } catch {} }
  const lista = p => { try { return JSON.parse(fs.readFileSync(p, 'utf8')); } catch { return null; } }, casa = u => { if (!UID.test(u)) throw new Error('Cuenta desconocida'); return path.join(base, 'usuarios', u); };
  const cierraTodo = () => { clave = null; };
  // lo que hay de una cuenta en este equipo: nueva, lista (falta abrirla) o danada
  function elige(u) { cierraTodo(); llave = null; quien = null; antigua = false; if (!u) return 'nueva'; raiz = casa(u); quien = u; if (!fs.existsSync(archivo())) return nombres(raiz).some(n => n.startsWith('caja-') && todos(path.join(raiz, n)).some(enIndice)) ? 'danada' : 'nueva';
    const l = lista(archivo()); if (!l || !/^caja-[^/\\]+$/.test(l.caja)) return 'danada'; const d = path.join(raiz, l.caja), v = path.join(base, l.caja); if (!fs.existsSync(d) && fs.existsSync(v)) { fs.renameSync(v, d); fuera(path.join(base, 'llave.json')); }      // se cortó justo al pasar lo de la versión anterior
    if (!l.cuenta || !l.pin || !fs.existsSync(path.join(d, 'indice'))) return 'danada'; llave = l; return 'lista'; }
  // lo que guardó la 1.2.6.1 o anterior: nada, abierta, bloqueada (tenía contraseña) o danada
  function heredable() { raiz = base; llave = null; cierraTodo(); antigua = false; const s = nombres(base).some(n => n === 'carpetas' || SUELTO.test(n)); if (!fs.existsSync(archivo()) && !s) return 'nada';
    if (fs.existsSync(archivo())) { const l = lista(archivo()); if (!l || !/^caja-[^/\\]+$/.test(l.caja) || !(l.envuelta || Buffer.from(l.clave || '', 'base64').length === 32) || !fs.existsSync(path.join(raiz, l.caja, 'indice'))) return 'danada';
      llave = l; antigua = true; if (l.envuelta) return 'bloqueada'; clave = Buffer.from(l.clave, 'base64'); limpia(); return 'abierta'; }
    estrena({ limpiar: true }, migra); limpia(); antigua = true; return 'abierta'; }
  // primera vez de una cuenta en este equipo: se queda con lo de la versión anterior, si se ha podido abrir, o empieza de cero
  function funda(u, correo, cuenta, pin) { const d = casa(u), l = { correo, fallos: 0, fuera: false, limpiar: false, secretos: { pin, cuenta } };
    if (antigua && clave) { const k = clave, v = llave.caja; l.caja = v; raiz = d; crudo(JSON.stringify(sella(l, k)), archivo()); fs.renameSync(path.join(base, v), path.join(d, v)); fuera(path.join(base, 'llave.json')); llave = l; clave = k; antigua = false; }
    else { raiz = d; estrena(l, () => {}); } quien = u; limpia(); }
  const abreCon = (que, c) => { const k = llave && !antigua ? saca(llave[que], c, que + ' ' + llave.caja) : null; if (!k) return false; clave = k; return true; }, quedan = () => FALLOS - (llave?.fallos || 0);
  const cuentas = { elige, heredable, funda, quedan, sinPin: () => quedan() <= 0, valePin: () => !!llave?.pin && quedan() > 0 && !llave.fuera, uid: () => quien, correo: () => llave?.correo ?? '', idPin: () => llave?.idPin, porSubir: () => !!llave?.porSubir, apunta: x => { if (llave && !antigua) pon(x); }, cierra: cierraTodo, abierta: () => !!clave && !antigua, abiertaDe: u => !!clave && !antigua && quien === u,
    ultimo: () => { const u = lista(path.join(base, 'cuenta.json'))?.uid; return UID.test(u ?? '') ? u : null; }, recuerda: () => crudo(JSON.stringify({ uid: quien }), path.join(base, 'cuenta.json')),
    abrirCuenta: c => abreCon('cuenta', c), abrirPin: c => { if (!llave?.pin || quedan() <= 0) return false; const abierta = clave; pon({ fallos: (llave.fallos || 0) + 1 }); if (!abreCon('pin', c)) { clave = abierta; return false; } pon({ fallos: 0 }); return true; },      // el fallo se apunta antes de probar
    ponPin: c => { exige(); pon({ pin: sobre(clave, c, 'pin ' + llave.caja), fallos: 0 }); }, ponCuenta: c => { exige(); pon({ cuenta: sobre(clave, c, 'cuenta ' + llave.caja) }); },
    // llave de rescate: la mitad que abre este sobre está en Firebase, que solo la da si alguien desbloquea este equipo
    rescate: () => llave?.rescate && llave.idRescate, avisado: () => !!llave?.avisado, abrirRescate: c => abreCon('rescate', c), ponRescate: (id, c) => { exige(); pon({ rescate: sobre(clave, c, 'rescate ' + llave.caja), idRescate: id, avisado: false }); },
    abrirAntigua: c => { const k = antigua ? saca(llave, c, 'llave ' + llave.caja) : null; if (!k) return false; clave = k; return true; }, sinHeredar: () => { antigua = false; llave = null; cierraTodo(); },
    vacia: u => { cierraTodo(); llave = null; antigua = false; quien = null; fuera(casa(u)); raiz = base; } };
  // carpetas guardadas
  const json = r => { const b = lee(r); return b && JSON.parse(b); }, dir = id => { if (!ID.test(id)) throw new Error('Carpeta desconocida'); return 'carpetas/' + id; };
  const ficha = id => { try { const f = json(dir(id) + '/ficha'); return f?.id === id ? f : null; } catch { return null; } };
  const ids = () => exige() ?? [...new Set([...nombres(url('carpetas')), ...(indice() ?? []).filter(r => r.startsWith('carpetas/')).map(r => r.split('/')[1])])].filter(x => !x.startsWith('.'));
  const guardadas = () => ids().map(ficha).filter(Boolean).sort((a, b) => b.fecha.localeCompare(a.fecha)), alteradas = () => ids().filter(i => !ficha(i));
  function guardaCopia(c, archivos, resto, lectura) { const id = crypto.randomBytes(6).toString('hex'), d = dir(id);
    try { archivos.forEach((r, i) => escribe(`${d}/${i}`, fs.readFileSync(path.join(c, r)))); const viejas = guardadas().filter(f => f.origen === c); escribe(d + '/lectura', JSON.stringify(lectura)); escribe(d + '/ficha', JSON.stringify({ ...resto, id, nombre: path.basename(c), fecha: new Date().toISOString(), origen: c, archivos })); viejas.forEach(f => borra(dir(f.id))); }
    catch (e) { try { borra(d); } catch {} throw e; } }
  // abre y comprueba todos los archivos de la copia: si falta alguno o se ha tocado, no se usa ninguno
  function comprueba(id) { const f = ficha(id); if (!f) throw new Error(ALTERADO); const n = f.archivos.filter((_, i) => { try { return !lee(`${dir(id)}/${i}`); } catch { return true; } }).length;
    if (n) throw new Error(`La copia de «${f.nombre}» se ha modificado desde fuera de la aplicación (${n === 1 ? '1 archivo cambiado o borrado' : `${n} archivos cambiados o borrados`}) y no se va a usar. Quítala y vuelve a meter la carpeta original.`); return f; }
  return { PORTADA, ...cuentas, lee, json, escribe, borra, dir, ficha, guardadas, alteradas, guardaCopia, comprueba, quitaAlteradas: () => alteradas().forEach(i => borra('carpetas/' + i)),
    ocupa: () => clave ? todos(url('carpetas')).reduce((t, r) => t + fs.statSync(path.join(url('carpetas'), r)).size, 0) : 0,
    borraTodo: () => { for (const n of nombres(base)) if (n.startsWith('caja-') || ['llave.json', 'cuenta.json', 'usuarios', 'carpetas'].includes(n) || SUELTO.test(n)) fuera(path.join(base, n)); } };
};

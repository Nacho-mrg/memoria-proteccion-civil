// Todo lo que guarda la aplicación va cifrado y autenticado (AES-GCM). Mismo formato y mismas reglas que Caja.swift (versión de Mac): si cambias uno, cambia el otro.
//   llave.json    dice qué caja vale y lleva su clave: cifrada con la contraseña o, si no hay contraseña, tal cual
//   caja-…/       indice, historico, datos_2026, revisados_2026, ajustes, carpetas/<id>/{ficha, lectura, 0, 1, 2…}
// Cada archivo va atado a su ruta: si se cambia, se intercambia con otro o se trae de otra caja, no se abre.
const fs = require('fs'), path = require('path'), crypto = require('crypto');
const VUELTAS = 600000, MINIMO = 8, ALTERADO = 'Se ha modificado desde fuera de la aplicación y no se va a usar.', CERRADA = 'La aplicación está bloqueada.';
const PORTADA = /^portada\.(jpe?g|png)$/i, ID = /^[0-9a-f]{12}$/, SUELTO = /^(historico|datos_\d+)\.json$/;
module.exports = raiz => {
  let clave = null, llave = null;
  const archivo = path.join(raiz, 'llave.json'), url = r => path.join(raiz, llave.caja, ...r.split('/')), nombres = d => { try { return fs.readdirSync(d); } catch { return []; } }, fuera = p => fs.rmSync(p, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 });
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
  // contraseña
  const deriva = (c, sal, n) => crypto.pbkdf2Sync(Buffer.from(c.normalize('NFC')), sal, n, 32, 'sha256');
  function desenvuelve(c) { const l = llave; if (!l?.envuelta || !l.sal || !(l.vueltas >= 1 && l.vueltas <= 1e7)) return null; try { return abre(Buffer.from(l.envuelta, 'base64'), deriva(c, Buffer.from(l.sal, 'base64'), l.vueltas), 'llave ' + l.caja); } catch { return null; } }
  function estrena(c, limpiar, llena) {
    const l = { caja: 'caja-' + crypto.randomUUID().toUpperCase(), limpiar }, k = crypto.randomBytes(32), d = path.join(raiz, l.caja);
    try { fs.mkdirSync(d, { recursive: true, mode: 0o700 }); llena(d, k); const i = path.join(d, 'indice'); if (!fs.existsSync(i)) crudo(cierra(JSON.stringify(hazIndice(d)), k, 'indice'), i);
      if (c != null) { const sal = crypto.randomBytes(32); Object.assign(l, { sal: sal.toString('base64'), vueltas: VUELTAS, envuelta: cierra(k, deriva(c, sal, VUELTAS), 'llave ' + l.caja).toString('base64') }); } else l.clave = k.toString('base64');
      crudo(JSON.stringify(l), archivo);
    } catch (e) { try { fuera(d); } catch {} throw e; }
    llave = l; clave = k; }
  // pone, cambia o quita (null) la contraseña. Siempre con una clave nueva: se vuelve a cifrar todo en otra caja y solo entonces se deja de usar la anterior
  function ponerClave(c) { exige(); const vieja = path.join(raiz, llave.caja), k = clave;
    estrena(c, llave.limpiar, (d, k2) => { for (const r of todos(vieja)) { const b = fs.readFileSync(path.join(vieja, r)); let x; try { x = abre(b, k, r); } catch {} crudo(x ? cierra(x, k2, r) : b, path.join(d, r)); } }); limpia(); }      // lo alterado sigue alterado
  // la primera vez: mete en la caja lo que guardaron sin cifrar las versiones anteriores a la 1.2.5
  function migra(d, k) {
    const mete = (b, r) => { const p = path.join(d, r); crudo(cierra(b, k, r), p); if (!abre(fs.readFileSync(p), k, r).equals(b)) throw new Error('No se ha podido comprobar lo guardado.'); };
    for (const n of nombres(raiz)) if (SUELTO.test(n)) mete(fs.readFileSync(path.join(raiz, n)), n.slice(0, -5));
    for (const id of nombres(path.join(raiz, 'carpetas'))) { if (!ID.test(id)) continue; const o = path.join(raiz, 'carpetas', id); let f; try { f = JSON.parse(fs.readFileSync(path.join(o, 'ficha.json'), 'utf8')); } catch { continue; }
      f.archivos = todos(path.join(o, 'partes')).sort(); f.archivos.forEach((r, i) => mete(fs.readFileSync(path.join(o, 'partes', r)), `carpetas/${id}/${i}`)); mete(Buffer.from(JSON.stringify(f)), `carpetas/${id}/ficha`); } }
  // borra las cajas que ya no valen y, tras convertirlo, lo que había sin cifrar
  function limpia() { let ok = true; for (const n of nombres(raiz)) if ((n.startsWith('caja-') && n !== llave.caja) || (llave.limpiar && (n === 'carpetas' || SUELTO.test(n)))) try { fuera(path.join(raiz, n)); } catch { ok = false; }
    if (ok && llave.limpiar) try { const l = { ...llave, limpiar: false }; crudo(JSON.stringify(l), archivo); llave = l; } catch {} }
  function arrancar() {
    if (fs.existsSync(archivo)) { let l; try { l = JSON.parse(fs.readFileSync(archivo, 'utf8')); } catch {}
      if (!l || !/^caja-[^/\\]+$/.test(l.caja) || !(l.envuelta || Buffer.from(l.clave || '', 'base64').length === 32) || !fs.existsSync(path.join(raiz, l.caja, 'indice'))) return 'danada';      // también si es una llave antigua: su caja ya no está
      llave = l; if (l.envuelta) { clave = null; return 'bloqueada'; } clave = Buffer.from(l.clave, 'base64'); limpia(); return 'abierta'; }
    const L = nombres(raiz); if (!L.some(n => n === 'carpetas' || SUELTO.test(n)) && L.some(n => n.startsWith('caja-') && todos(path.join(raiz, n)).some(enIndice))) return 'danada';      // falta la llave
    estrena(null, true, migra); limpia(); return 'abierta'; }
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
  return { MINIMO, PORTADA, arrancar, lee, json, escribe, borra, dir, ficha, guardadas, alteradas, guardaCopia, comprueba,
    quitaAlteradas: () => alteradas().forEach(i => borra('carpetas/' + i)), abrir: c => { const k = desenvuelve(c); if (!k) return false; clave = k; limpia(); return true; }, vale: c => !!desenvuelve(c), bloquear: () => { if (llave?.envuelta) clave = null; }, ponerClave,
    vaciar: () => { estrena(null, true, () => {}); limpia(); }, conClave: () => !!llave?.envuelta, abierta: () => !!clave, ocupa: () => clave ? todos(url('carpetas')).reduce((t, r) => t + fs.statSync(path.join(url('carpetas'), r)).size, 0) : 0,
    borraTodo: () => { for (const n of nombres(raiz)) if (n.startsWith('caja-') || n === 'llave.json' || n === 'carpetas' || SUELTO.test(n)) fuera(path.join(raiz, n)); } };
};

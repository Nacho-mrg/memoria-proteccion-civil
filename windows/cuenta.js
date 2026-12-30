// Quién puede entrar: cuentas de Firebase (las crea el administrador en la consola) y un PIN en cada equipo. En Mac, Cuenta.swift: cambiar los dos a la vez.
// El PIN es el mismo en todos los equipos: en Realtime Database, en pines/<cuenta>, hay una huella con la que se comprueba (nunca el PIN). Las reglas están en recursos/reglas-firebase.json.
// A Google solo van el correo, la contraseña, la sesión y esa huella. Los partes, el histórico y las memorias no salen del equipo.
// Cada función devuelve la pantalla que toca (paso) y, si algo ha ido mal, por qué (error).
const crypto = require('crypto'), VUELTAS = 600000, DIAS = 7, FALLOS = 5, MINIMO = 8;
const TEXTO = { INVALID_LOGIN_CREDENTIALS: 'El correo o la contraseña no son correctos.', INVALID_PASSWORD: 'El correo o la contraseña no son correctos.', EMAIL_NOT_FOUND: 'El correo o la contraseña no son correctos.', INVALID_EMAIL: 'Ese correo no es válido.', MISSING_EMAIL: 'Escribe tu correo.', EMAIL_EXISTS: 'Ya hay una cuenta con ese correo.', ADMIN_ONLY_OPERATION: 'Firebase no deja crear cuentas. El administrador tiene que activarlo en Authentication, Configuración, Acciones del usuario.', OPERATION_NOT_ALLOWED: 'Firebase no deja crear cuentas. El administrador tiene que activarlo en Authentication, Configuración, Acciones del usuario.', USER_DISABLED: 'Tu cuenta está desactivada. Habla con quien administra las cuentas.', USER_NOT_FOUND: 'Tu cuenta ya no existe. Habla con quien administra las cuentas.',
  TOO_MANY_ATTEMPTS_TRY_LATER: 'Demasiados intentos seguidos. Espera unos minutos y vuelve a probar.', RESET_PASSWORD_EXCEED_LIMIT: 'Se han pedido demasiados correos. Espera un rato y vuelve a probar.', WEAK_PASSWORD: 'Esa contraseña es demasiado fácil. Prueba con otra más larga.', PASSWORD_DOES_NOT_MEET_REQUIREMENTS: 'Esa contraseña no cumple las condiciones de la agrupación. Prueba con otra más larga, con letras y números.', TOKEN_EXPIRED: 'La sesión ha caducado o la contraseña ha cambiado. Vuelve a entrar.', INVALID_REFRESH_TOKEN: 'La sesión ha caducado. Vuelve a entrar.' };
const ECHA = ['USER_DISABLED', 'USER_NOT_FOUND', 'TOKEN_EXPIRED', 'INVALID_REFRESH_TOKEN'];
const malPin = p => !/^\d{6}$/.test(p) ? 'El PIN tiene que tener 6 cifras.' : /^(\d)\1+$/.test(p) || '01234567890'.includes(p) || '09876543210'.includes(p) ? 'Ese PIN es demasiado fácil. Elige otro.' : '';
const LIBRE = '123456';      // el PIN que vale, solo para poner otro, cuando a alguien le desbloquean la aplicación
const INICIAL = '12345678prote';      // la de todas las cuentas creadas desde la aplicación. Hay que cambiarla al entrar
const malClave = c => c === INICIAL ? 'Esa es la contraseña inicial de todas las cuentas. Pon otra que solo sepas tú.' : [...c].length < MINIMO ? `La contraseña nueva tiene que tener al menos ${MINIMO} caracteres.` : '';
module.exports = ({ caja, pide, conf, base, ahora = () => Date.now() }) => {
  let s = null, ficha = null, dada = 0, suya = null;            // lo que se sabe mientras se entra: { uid, correo, clave, antes, refresco, id, olvidado, pin }; ficha: permiso de la última comprobación
  // huella del PIN en la nube. Si no se puede leer o subir, se sigue con el PIN de este equipo y se intenta en otra ocasión
  const huella = (pin, sal, n) => crypto.pbkdf2Sync(Buffer.from(pin), Buffer.from(sal, 'base64'), n, 32, 'sha256'), hazHuella = pin => { const sal = crypto.randomBytes(32).toString('base64'); return { id: crypto.randomUUID(), sal, vueltas: VUELTAS, huella: huella(pin, sal, VUELTAS).toString('base64') }; };
  const esPin = (pin, r) => /^\d{6}$/.test(pin) && crypto.timingSafeEqual(huella(pin, r.sal, r.vueltas), Buffer.from(r.huella, 'base64'));
  async function datos(ruta, id, metodo = 'GET', r) { const x = await pide(`${base?.pines ?? conf.pines}/${ruta}.json${id ? `?auth=${encodeURIComponent(id)}` : ''}`, { method: metodo, ...(r ? { headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(r) } : {}), cache: 'no-store', signal: AbortSignal.timeout(8000) }); if (!x.ok) throw Object.assign(new Error(`nube ${x.status}`), { estado: x.status }); return x.json(); }
  const nube = (uid, id, r) => datos(`pines/${uid}`, id, r ? 'PUT' : 'GET', r);
  // Al agotar los intentos el equipo ya no tiene sesión: avisa sin ella, y las reglas solo lo aceptan de un equipo que haya dejado su llave de rescate
  async function avisaBloqueo() { try { const d = caja.rescate(); caja.apunta({ avisado: true }); await datos(`bloqueos/${caja.uid()}/${d}/fecha`, null, 'PUT', { '.sv': 'timestamp' }); } catch {} }
  const bloqueada = () => { avisaBloqueo(); return { paso: 'bloqueada', correo: caja.correo() }; }, agotado = () => { caja.cierra(); return caja.rescate() ? bloqueada() : fuera('Demasiados intentos con el PIN. Entra con tu contraseña.'); };
  // ya registrada la cuenta (Nube.acceso): deja la llave de rescate de este equipo, la primera vez y después de cada bloqueo, y quita el aviso
  let preparando = false; async function prepara() { const u = caja.uid(), v = caja.rescate(); if (preparando || !ficha || suya !== u || v && !caja.avisado()) return; preparando = true;
    try { const d = crypto.randomBytes(9).toString('hex'), k = crypto.randomBytes(32).toString('base64'); await datos('', ficha, 'PATCH', { [`rescates/${u}/${d}`]: k, [`bloqueos/${u}${v ? '/' + v : ''}`]: null, ...(v ? { [`rescates/${u}/${v}`]: null } : {}) }); if (caja.abiertaDe(u)) caja.ponRescate(d, k); } catch {} finally { preparando = false; } }
  async function leePin(uid, id) { try { const r = await nube(uid, id); return r === null ? null : typeof r.id === 'string' && typeof r.sal === 'string' && r.vueltas >= 1e5 && r.vueltas <= 1e7 && Buffer.from(String(r.huella), 'base64').length === 32 ? r : undefined; } catch { return undefined; } }      // null: no hay; undefined: no se sabe
  async function subePin(pin, id) { const r = hazHuella(pin); caja.apunta({ porSubir: true }); try { if (!id) return; await nube(caja.uid(), id, r); caja.apunta({ porSubir: false, idPin: r.id }); } catch {} }
  async function llama(url, cuerpo) {
    let r, j; try { r = await pide(`${url}?key=${conf.clave}`, { method: 'POST', headers: { 'Content-Type': 'application/json', 'X-Firebase-Locale': 'es' }, body: JSON.stringify(cuerpo), cache: 'no-store', signal: AbortSignal.timeout(12000) }); j = await r.json(); } catch { throw Object.assign(new Error('No se ha podido conectar. Comprueba la conexión a internet.'), { red: true }); }
    if (r.ok) return j; const c = String(j?.error?.message ?? r.status).split(' ')[0]; throw Object.assign(new Error(TEXTO[c] ?? `El servicio de cuentas ha respondido con un error (${c}). Vuelve a probar en un rato.`), { codigo: c, red: r.status >= 500 }); }
  const cuentas = (que, x) => llama(`${base?.cuentas ?? 'https://identitytoolkit.googleapis.com'}/v1/accounts:${que}`, x);
  const firma = (correo, clave) => cuentas('signInWithPassword', { email: correo, password: clave, returnSecureToken: true });
  const apunta = refresco => caja.escribe('sesion', JSON.stringify({ refresco, visto: ahora() }));
  const abierta = x => { s = null; return { paso: 'abierta', uid: caja.uid(), correo: caja.correo(), ...x }; }, fuera = (error = '', correo = caja.correo()) => { caja.cierra(); return { paso: 'entrar', correo, error }; };
  // con la cuenta ya comprobada: qué falta para abrir lo guardado
  function sigue() {
    if (s.cambiar) return { paso: 'cambiar', correo: s.correo };
    const e = caja.elige(s.uid); if (e === 'danada') return { paso: 'danada' };
    if (e === 'nueva') { const h = caja.heredable(); return h === 'bloqueada' ? { paso: 'antigua', correo: s.correo } : pidePin(); }
    for (const c of [s.clave, s.antes]) if (c && caja.abrirCuenta(c)) { if (c !== s.clave) caja.ponCuenta(s.clave); return s.olvidado || caja.sinPin() ? { paso: 'crearPin', correo: s.correo } : s.pin && !caja.porSubir() && s.pin.id !== caja.idPin() ? pidePin() : listo(); }
    if (caja.sinPin()) caja.apunta({ fallos: 0 });      // ha entrado con su cuenta: vuelve a tener intentos
    return { paso: 'recupera', correo: s.correo }; }      // la contraseña se cambió fuera de la aplicación: lo guardado solo se abre con el PIN
  const pidePin = () => ({ paso: s.pin && !s.olvidado ? 'ponPin' : 'crearPin', correo: s.correo });      // con PIN en la nube se usa ese; si no, se crea
  function listo() { caja.apunta({ correo: s.correo, fallos: 0, fuera: false }); caja.recuerda(); if (s.refresco) apunta(s.refresco); if (s.id) { ficha = s.id; dada = ahora(); suya = s.uid; } return abierta(); }
  // la cuenta sigue activa. Sin conexión vale lo comprobado en los últimos días
  async function comprueba() { ficha = null;
    let x = null; try { x = caja.json('sesion'); } catch {} if (!x?.refresco) { caja.apunta({ fuera: true }); return 'Vuelve a entrar con tu contraseña.'; }
    try { const r = await llama(`${base?.sesion ?? 'https://securetoken.googleapis.com'}/v1/token`, { grant_type: 'refresh_token', refresh_token: x.refresco }); if (!caja.abierta()) return ''; if (r.user_id !== caja.uid()) throw Object.assign(new Error(TEXTO.TOKEN_EXPIRED), { codigo: 'TOKEN_EXPIRED' }); apunta(r.refresh_token); ficha = r.id_token; dada = ahora(); suya = caja.uid(); return ''; }
    catch (e) { if (!caja.abierta()) return ''; if (ECHA.includes(e.codigo)) { caja.apunta({ fuera: true }); return e.message; } const d = ahora() - x.visto; return d >= -36e5 && d <= DIAS * 864e5 ? '' : `Hace más de ${DIAS} días que no se comprueba tu cuenta. Conéctate a internet y vuelve a entrar.`; } }
  const pantallaPin = (error = '') => caja.elige(caja.ultimo()) === 'lista' && caja.valePin() ? { paso: 'pin', correo: caja.correo(), error } : caja.uid() && caja.sinPin() && caja.rescate() ? bloqueada() : fuera(error);
  const con = f => async (...a) => { try { return await f(...a); } catch (e) { return { error: e.message }; } };
  let pidiendo = null;
  return {
    // permiso para leer y escribir en la base de datos. Dura una hora; se renueva antes
    permiso: async () => { if (!caja.abierta()) throw new Error('La aplicación está bloqueada.'); if (!ficha || suya !== caja.uid() || ahora() - dada > 30e5 || ahora() < dada) { const m = await (pidiendo ??= comprueba().finally(() => { pidiendo = null; })); if (m) throw new Error(m); } if (!ficha) throw Object.assign(new Error('No se ha podido conectar. Comprueba la conexión a internet.'), { red: true }); return ficha; },
    // cuenta nueva para otra persona. No cambia la sesión de quien la crea; quita la deshace si luego falla algo
    alta: async (correo, clave) => { const r = await cuentas('signUp', { email: correo, password: clave, returnSecureToken: true }); return { uid: r.localId, correo: r.email || correo, quita: () => cuentas('delete', { idToken: r.idToken }) }; },
    // cuáles de estos correos ya no tienen cuenta. Firebase no deja preguntarlo, así que se intenta crear cada una con una contraseña que nunca acepta: si la cuenta existe, lo dice.
    // propio: un correo que seguro que existe. Si con él no contesta eso, se prueba con una contraseña válida y, si llega a crearse, se borra en el acto
    prepara, borradas: async (correos, propio) => { const existe = async (c, clave) => { try { return (await cuentas('signUp', { email: c, password: clave, returnSecureToken: true })); } catch (e) { if (e.codigo === 'EMAIL_EXISTS') return true; if (['WEAK_PASSWORD', 'PASSWORD_DOES_NOT_MEET_REQUIREMENTS', 'MISSING_PASSWORD'].includes(e.codigo)) return false; throw e; } }, quita = r => cuentas('delete', { idToken: r.idToken });
      const claro = await existe(propio, '1') === true, fuera = []; for (const c of correos) { let r = await existe(c, '1'); if (r === false && !claro) { r = await existe(c, crypto.randomBytes(18).toString('base64') + 'aA1!'); if (r === false) throw new Error('Firebase no deja comprobar qué cuentas existen.'); } if (r === true) continue; if (r) await quita(r).catch(() => quita(r)); fuera.push(c); } return fuera; },
    arrancar: con(() => { const u = caja.ultimo(); return u ? pantallaPin() : { paso: 'entrar', correo: '' }; }),
    entrar: con(async (correo, clave, olvidado) => { correo = String(correo).trim(); clave = String(clave); if (!correo || !clave) return { error: 'Escribe el correo y la contraseña.' };
      const r = await firma(correo, clave), u = (await cuentas('lookup', { idToken: r.idToken })).users?.[0] ?? {};
      s = { uid: r.localId, correo: r.email || correo, clave, refresco: r.refreshToken, id: r.idToken, olvidado: !!olvidado, pin: await leePin(r.localId, r.idToken), cambiar: clave === INICIAL || u.passwordUpdatedAt > 0 && u.passwordUpdatedAt - Number(u.createdAt) < 5000 }; return sigue(); }),      // sigue con la contraseña que le dio el administrador
    olvidada: con(async correo => { correo = String(correo).trim(); if (!correo) return { error: 'Escribe tu correo arriba y vuelve a pulsar.' }; await cuentas('sendOobCode', { requestType: 'PASSWORD_RESET', email: correo }).catch(e => { if (e.codigo !== 'EMAIL_NOT_FOUND') throw e; }); return { hecho: 'Si ese correo tiene cuenta, te llegará un mensaje para poner otra contraseña. Mira también en el correo no deseado.' }; }),
    cambiar: con(async nueva => { const m = malClave(nueva); if (m) return { error: m }; if (nueva === s.clave) return { error: 'La contraseña nueva tiene que ser distinta de la que te dieron.' };
      const r = await cuentas('update', { idToken: s.id, password: nueva, returnSecureToken: true }); Object.assign(s, { antes: s.clave, clave: nueva, refresco: r.refreshToken ?? s.refresco, id: r.idToken ?? s.id, cambiar: false }); return sigue(); }),
    antigua: con(c => { if (c === null) { caja.sinHeredar(); return pidePin(); } return caja.abrirAntigua(String(c)) ? pidePin() : { error: 'Esa no es la contraseña que tenía la aplicación.' }; }),
    recupera: con(pin => { if (pin === null) { caja.vacia(s.uid); return { paso: 'crearPin', correo: s.correo }; } if (caja.sinPin()) return { error: 'Demasiados intentos. Para volver a probar, cierra la aplicación y entra otra vez.' }; if (!caja.abrirPin(String(pin))) return { error: caja.sinPin() ? 'Demasiados intentos. Para volver a probar, cierra la aplicación y entra otra vez.' : 'El PIN no es correcto.' }; caja.ponCuenta(s.clave); return listo(); }),
    creaPin: con(async pin => { const m = malPin(pin); if (m) return { error: m }; if (caja.abiertaDe(s.uid)) caja.ponPin(pin); else caja.funda(s.uid, s.correo, s.clave, pin); await subePin(pin, s.id); return listo(); }),
    // el PIN que ya tiene la cuenta, creado o cambiado en otro equipo
    ponPin: con(pin => { if (pin === null) { s.olvidado = true; return { paso: 'crearPin', correo: s.correo }; } if (!esPin(String(pin), s.pin)) { s.mal = (s.mal || 0) + 1; if (s.mal < FALLOS) return { error: 'El PIN no es correcto.' }; if (s.clave) { s.olvidado = true; return { paso: 'crearPin', correo: s.correo, error: 'Demasiados intentos. Crea un PIN nuevo.' }; } caja.apunta({ fuera: true, fallos: FALLOS }); return agotado(); }
      if (caja.abiertaDe(s.uid)) caja.ponPin(String(pin)); else caja.funda(s.uid, s.correo, s.clave, String(pin)); caja.apunta({ idPin: s.pin.id, porSubir: false }); return listo(); }),
    abrePin: con(async pin => { if (!caja.valePin()) return agotado(); if (!caja.abrirPin(String(pin))) return caja.valePin() ? { error: `El PIN no es correcto. ${caja.quedan() === 1 ? 'Queda 1 intento' : `Quedan ${caja.quedan()} intentos`}.` } : agotado();
      const m = await comprueba(); if (!m) { const u = caja.uid(), r = ficha ? await leePin(u, ficha) : undefined; if (!caja.abierta()) return pantallaPin();
        if (r === null || (r && caja.porSubir())) await subePin(String(pin), ficha); else if (r && r.id !== caja.idPin()) { s = { uid: u, correo: caja.correo(), pin: r }; return { paso: 'ponPin', cambiado: true, correo: s.correo }; } return abierta(); } caja.cierra(); return pantallaPin(m); }),
    // desbloqueada por quien puede dar permisos: con el PIN de siempre para esto se abre, y hay que poner otro
    desbloquea: con(async pin => { if (String(pin) !== LIBRE) return { error: `Con la aplicación bloqueada solo vale el PIN ${LIBRE}, cuando ya te la hayan desbloqueado.` }; const u = caja.uid(); await avisaBloqueo(); let k;
      try { k = await datos(`rescates/${u}/${caja.rescate()}`); } catch (e) { return { error: e.estado ? 'Todavía no te la han desbloqueado.' : 'No se ha podido conectar. Comprueba la conexión a internet.' }; }
      if (typeof k !== 'string' || !caja.abrirRescate(k)) return { error: 'Este equipo no se puede desbloquear así. Entra con tu contraseña.' }; const m = await comprueba(); if (m) return fuera(m); s = { uid: u, correo: caja.correo(), id: ficha, olvidado: true }; return { paso: 'crearPin', libre: true, correo: s.correo }; }),
    otraCuenta: con(correo => { s = null; caja.cierra(); return { paso: 'entrar', correo: correo ?? '' }; }),
    vuelve: con(() => pantallaPin()),
    empieza: con(() => { caja.vacia(s.uid); return { paso: 'crearPin', correo: s.correo }; }),
    bloquear: con(() => { caja.cierra(); return pantallaPin(); }),
    revisa: con(async () => { if (!caja.abierta()) return {}; const m = await comprueba(); if (!m) return {}; caja.cierra(); return pantallaPin(m); }),
    cambiaClave: con(async (actual, nueva) => { const m = malClave(nueva); if (m) return { error: m }; const c = caja.correo(), r = await firma(c, String(actual)).catch(e => { throw e.codigo && /CREDENTIALS|INVALID_PASSWORD/.test(e.codigo) ? new Error('La contraseña actual no es correcta.') : e; }); if (r.localId !== caja.uid()) return { error: 'Esa contraseña no es de esta cuenta.' }; if (nueva === actual) return { error: 'La contraseña nueva es igual que la actual.' };
      const n = await cuentas('update', { idToken: r.idToken, password: nueva, returnSecureToken: true }); caja.ponCuenta(nueva); apunta(n.refreshToken ?? r.refreshToken); return {}; }),
    cambiaPin: con(async (actual, nuevo) => { const m = malPin(nuevo); if (m) return { error: m }; if (!caja.abrirPin(String(actual))) { if (caja.valePin()) return { error: 'El PIN actual no es correcto.' }; return agotado(); } caja.ponPin(nuevo); await comprueba(); await subePin(nuevo, ficha); return caja.porSubir() ? { hecho: 'El PIN ha cambiado en este equipo. En los demás seguirá el anterior hasta que haya conexión.' } : {}; }),
    cerrarSesion: con(() => { caja.apunta({ fuera: true }); const c = caja.correo(); caja.cierra(); return { paso: 'entrar', correo: c }; }) };
};
Object.assign(module.exports, { FALLOS, MINIMO });
module.exports.INICIAL = INICIAL;

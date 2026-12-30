// Lee los Excel antiguos (.xls, de 97 a 2003) y los .csv. Es el mismo en las dos aplicaciones: en Mac lo ejecuta JavaScriptCore (Inventario.swift).
// Devuelve las hojas: [[nombre, [[[columna, texto], …], …]], …]. La primera columna es la 1. Los .xlsx no pasan por aquí
// shortcut: no lee .xlsb, .ods ni los .xls anteriores a 1997. Si llega alguno, añadirlo aquí
function tablas(b) {
  const malo = new Error('No se reconoce ese Excel. Ábrelo en Excel, guárdalo como .xlsx y vuelve a elegirlo.'), une = (i, f, k) => { const o = []; for (; i + k <= f; i += k) o.push(String.fromCharCode(k === 2 ? b[i] | b[i + 1] << 8 : b[i])); return o.join(''); };
  if (b[0] === 0xD0 && b[1] === 0xCF && b[2] === 0x11 && b[3] === 0xE0) { let h; try { h = antiguo(b); } catch (e) { throw e instanceof RangeError ? malo : e; } if (!h) throw malo; return h; }
  let t; if (b[0] === 0xFF && b[1] === 0xFE) t = une(2, b.length, 2); else { t = une(0, b.length, 1); try { t = decodeURIComponent(escape(t)); } catch (e) {} }
  t = t.replace(/^\uFEFF/, ''); if (!t.trim() || /[\0-\x08\x0E-\x1F]/.test(t) || /^\s*(%PDF|<|\{)/.test(t)) throw malo;
  const s = /^sep=(.)\r?\n/i.exec(t); if (s) t = t.slice(s[0].length); const l1 = t.trimStart().split(/\r?\n/)[0].replace(/"[^"]*"/g, ''), sep = s ? s[1] : [';', '\t', ','].reduce((a, c) => l1.split(c).length > l1.split(a).length ? c : a);
  const F = []; let f = [], x = '', dentro = false; const celda = () => { f.push(x); x = ''; }, fila = () => { celda(); F.push(f.map((v, i) => [i + 1, v])); f = []; };
  for (let i = 0; i < t.length; i++) { const c = t[i]; if (dentro) { if (c !== '"') x += c; else if (t[i + 1] === '"') { x += c; i++; } else dentro = false; } else if (c === '"' && !x) dentro = true; else if (c === sep) celda(); else if (c === '\n' || c === '\r') { if (c === '\r' && t[i + 1] === '\n') i++; fila(); } else x += c; }
  if (x || f.length) fila(); return [['', F]];

  function antiguo(b) {
    // el archivo es un disco pequeño: sectores encadenados por una tabla (FAT)
    const v = new DataView(b.buffer, b.byteOffset, b.length), u16 = i => v.getUint16(i, true), u32 = i => v.getUint32(i, true), S = 1 << u16(30), FIN = 0xFFFFFFFA, sitio = n => (n + 1) * S, tope = b.length / 64 + 2, porSector = S / 4;
    const fat = []; for (let i = 0; i < 109; i++) if (u32(76 + 4 * i) < FIN) fat.push(u32(76 + 4 * i));
    for (let n = u32(68), k = 0; n < FIN && k < tope; k++) { for (let i = 0; i < porSector - 1; i++) { const x = u32(sitio(n) + 4 * i); if (x < FIN) fat.push(x); } n = u32(sitio(n) + S - 4); }
    const sig = n => u32(sitio(fat[n / porSector | 0]) + 4 * (n % porSector)), cadena = (n, f) => { const o = []; while (n < FIN) { if (o.length > tope) throw malo; o.push(n); n = f(n); } return o; };
    const junta = (l, s, de, donde) => { const o = new Uint8Array(l.length * s); l.forEach((n, i) => o.set(de.subarray(donde(n), donde(n) + s), i * s)); return o; }, flujo = n => junta(cadena(n, sig), S, b, sitio);
    const D = flujo(u32(48)), d = new DataView(D.buffer); let raiz, libro, viejo;
    for (let i = 0; i + 128 <= D.length; i += 128) { let n = ''; for (let k = 0; k < d.getUint16(i + 64, true) / 2 - 1; k++) n += String.fromCharCode(d.getUint16(i + 2 * k, true)); const x = { n: d.getUint32(i + 116, true), t: d.getUint32(i + 120, true) }; if (D[i + 66] === 5) raiz = x; else if (n === 'Workbook') libro = x; else if (n === 'Book') viejo = x; else if (n === 'EncryptedPackage') throw new Error('Ese Excel tiene contraseña. Quítasela en Excel y vuelve a elegirlo.'); }
    if (!libro) return null;
    let w; if (libro.t >= u32(56)) w = flujo(libro.n); else { const m = flujo(u32(60)), q = new DataView(m.buffer); w = junta(cadena(libro.n, n => q.getUint32(4 * n, true)), 64, flujo(raiz.n), n => n * 64); }
    // dentro, el libro es una lista de registros: tipo, longitud y datos. Los textos largos siguen en otro registro (0x3C)
    const z = new DataView(w.buffer), R = []; for (let i = 0; i + 4 <= Math.min(w.length, libro.t);) { const n = z.getUint16(i + 2, true); R.push({ i, t: z.getUint16(i, true), a: i + 4, f: Math.min(i + 4 + n, w.length) }); i += 4 + n; }
    const lector = T => { let k = 0, p = T[0].a; const salta = () => { while (p >= T[k].f) { if (++k >= T.length) throw malo; p = T[k].a; } }, u8 = () => { salta(); return w[p++]; }, n16 = () => u8() | u8() << 8;
      const letras = (n, ancho) => { const o = []; while (n > 0) { if (p >= T[k].f) { salta(); ancho = w[p++] & 1; } if (ancho) { o.push(w[p] | w[p + 1] << 8); p += 2; } else o.push(w[p++]); n--; } return o.map(c => String.fromCharCode(c)).join(''); };
      return { n16, u8, letras, texto: () => { const n = n16(), g = u8(), r = g & 8 ? n16() : 0, e = g & 4 ? n16() + n16() * 65536 : 0, s = letras(n, g & 1); for (let q = r * 4 + e; q > 0; q--) u8(); return s; } }; };
    const con = i => { const o = [R[i]]; while (R[i + 1] && R[i + 1].t === 0x3C) o.push(R[++i]); return o; }, H = [], C = [], rk = x => { let n; if (x & 2) n = x >> 2; else { const q = new DataView(new ArrayBuffer(8)); q.setUint32(4, x & 0xFFFFFFFC, true); n = q.getFloat64(0, true); } return x & 1 ? n / 100 : n; };
    R.forEach((r, i) => { if (r.t === 0x2F) throw new Error('Ese Excel tiene contraseña. Quítasela en Excel y vuelve a elegirlo.'); if (r.t === 0x85 && w[r.a + 5] === 0) { const l = lector([{ a: r.a + 6, f: r.f }]), n = l.u8(); H.push({ i: z.getUint32(r.a, true), nombre: l.letras(n, l.u8() & 1) }); } else if (r.t === 0xFC) { const T = con(i), n = z.getUint32(T[0].a + 4, true); T[0] = { a: T[0].a + 8, f: T[0].f }; const l = lector(T); for (let k = 0; k < n; k++) C.push(l.texto()); } });
    if (z.getUint16(0, true) !== 0x809 || z.getUint16(4, true) !== 0x600) return null;
    return H.map(h => { const F = new Map(); let hondo = 0, espera = null; const pon = (f, c, x) => { if (x === '') return; if (!F.has(f)) F.set(f, []); F.get(f).push([c + 1, String(x)]); };
      for (let i = R.findIndex(r => r.i === h.i); i >= 0 && i < R.length; i++) { const { t, a, f } = R[i]; if (t === 0x809) { hondo++; continue; } if (t === 0x0A) { if (--hondo <= 0) break; continue; } if (hondo > 1 || f - a < 6) { if (t === 0x207 && espera) { pon(...espera, lector(con(i)).texto()); espera = null; } continue; }
        const y = z.getUint16(a, true), c = z.getUint16(a + 2, true);
        if (t === 0xFD) pon(y, c, C[z.getUint32(a + 6, true)] ?? ''); else if (t === 0x203) pon(y, c, z.getFloat64(a + 6, true)); else if (t === 0x27E) pon(y, c, rk(z.getInt32(a + 6, true))); else if (t === 0xBD) for (let k = 0; a + 4 + 6 * k + 6 <= f - 2; k++) pon(y, c + k, rk(z.getInt32(a + 6 + 6 * k, true)));
        else if (t === 0x204) pon(y, c, lector([{ a: a + 6, f }]).texto()); else if (t === 0x205) { if (!w[a + 7]) pon(y, c, w[a + 6]); } else if (t === 0x207 && espera) { pon(...espera, lector(con(i)).texto()); espera = null; }
        else if (t === 6) { espera = null; if (z.getUint16(a + 12, true) !== 0xFFFF) pon(y, c, z.getFloat64(a + 6, true)); else if (w[a + 6] === 0) espera = [y, c]; else if (w[a + 6] === 1) pon(y, c, w[a + 8]); } }
      return [h.nombre, [...F].sort((p, q) => p[0] - q[0]).map(x => x[1].sort((p, q) => p[0] - q[0]))]; });
  }
}
if (typeof module !== 'undefined') module.exports = tablas;

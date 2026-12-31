// Coloca las piezas de la memoria en páginas A4 para hacer el PDF (en Mac, generarPDF en Informes.swift). La abre main.js en una ventana que no se ve.
function maqueta({ cab, piezas, marca }) {
  document.title = cab; const pt = 96 / 72, ALTO = 720, el = (t, c, x) => { const e = document.createElement(t); if (c) e.className = c; if (x != null) e.textContent = x; return e; };
  const rico = (e, t) => { for (const x of t.split(/(\*\*.+?\*\*|\[\[.+?\]\])/).filter(Boolean)) e.append(/^\*\*.+\*\*$/.test(x) ? el('b', '', x.slice(2, -2)) : /^\[\[.+\]\]$/.test(x) ? el('mark', '', `[${x.slice(2, -2)}]`) : x); return e; };
  const hojas = [], nueva = () => { const p = el('div', 'pag'), z = el('div', 'zona'); if (hojas.length) { const m = el('img', 'agua'); m.src = marca; p.append(m, el('div', 'cab', cab), el('div', 'pie', `pág. ${hojas.length}`)); } p.append(z); document.body.append(p); hojas.push(z); return z; };
  let zona = nueva(), y = 0; const donde = {}, L = piezas.map(q => { let e, antes = 0, despues = 0;
    if (q.k === 'hueco') return { alto: q.h, antes, despues };
    if (q.k === 'p') { e = rico(el('p', q.e === 'Portada' ? 'portada' : q.e === 'ListBullet' ? 'lb' : ''), q.t); if (q.e !== 'Portada') e.style.fontSize = q.tam + 'pt'; antes = q.antes; despues = q.e === 'ListBullet' ? 1.5 : q.e === 'Portada' ? 3 : 5; }
    if (q.k === 'h') { e = el('h' + q.n, '', q.t); if (q.m) e.id = q.m; antes = [0, 18, 10, 7][q.n]; despues = [0, 6, 4, 3][q.n]; }
    if (q.k === 'img') { const w = q.cm * 28.3465; e = el('img'); e.src = q.src; e.alt = q.alt; e.style.cssText = `width:${w}pt;height:${w * q.r}pt;left:${(481.9 - w) / 2}pt`; antes = q.antes; despues = 4; }
    if (q.k === 'tab' || q.k === 'fila') { e = el('table'); const g = el('colgroup'); for (const w of q.ws) { const c = el('col'); c.style.width = w / 20 + 'pt'; g.append(c); } e.append(g); for (const f of q.filas ?? [q.c]) { const r = el('tr', f[0] === 'Total' ? 'tot' : ''); r.append(...f.map(c => el('td', '', c))); e.append(r); } e.style.setProperty('width', q.ws.reduce((a, b) => a + b) / 20 + 'pt', 'important'); despues = 8; if (q.k === 'fila') { e.className = q.b ? 'fila b' : 'fila'; despues = -.5; } }      // fila: una sola, tan alta como pida su texto
    if (q.k === 'toc') { e = el('a', 'toc'); e.href = '#' + q.m; e.dataset.m = q.m; e.append(el('span', '', q.t), el('i', '', '.'.repeat(250)), el('span', 'n')); e.style.paddingLeft = q.ind + 'pt'; antes = 1.5; despues = 2.5; }
    zona.append(e); const alto = q.k === 'p' && !q.t ? 2 : e.getBoundingClientRect().height / pt; e.remove(); return { e, alto, antes, despues, nueva: q.nueva, junto: q.junto, m: q.m && q.k === 'h' ? q.m : null }; });
  // reparto en páginas: los títulos no se quedan solos al final
  L.forEach((h, i) => { let pide = h.antes + h.alto, k = i; while (L[k].junto && k + 1 < L.length) { k++; pide += L[k - 1].despues + L[k].antes + L[k].alto; }
    if (h.nueva || y + h.antes + h.alto > ALTO || (h.junto && y + pide > ALTO && pide < ALTO)) { zona = nueva(); y = 0; } else y += h.antes;
    if (h.e) { h.e.style.top = y + 'pt'; zona.append(h.e); } if (h.m) donde[h.m] = hojas.length - 1; y += h.alto + h.despues; });
  for (const a of document.querySelectorAll('.toc')) a.lastChild.textContent = donde[a.dataset.m] ?? 1;
  return Promise.all([...document.images].map(i => i.decode())).then(() => hojas.length);
}

// Lee un ZIP (los .xlsx y .docx lo son). quiere(nombre) dice qué archivos interesan
const zlib = require('zlib'), IMAGEN = { png: 'png', jpg: 'jpeg', jpeg: 'jpeg', gif: 'gif', bmp: 'bmp' };
function abreZip(b, quiere) {
  const o = {}; let f = b.length - 22, queda = 3e8; while (f >= Math.max(0, b.length - 65557) && b.readUInt32LE(f) !== 0x06054b50) f--; if (f < 0 || b.length < 22 || b.readUInt32LE(f) !== 0x06054b50) return o;
  let p = b.readUInt32LE(f + 16);
  for (let k = b.readUInt16LE(f + 10); k > 0 && p + 46 <= b.length && b.readUInt32LE(p) === 0x02014b50; k--) {
    const met = b.readUInt16LE(p + 10), c = b.readUInt32LE(p + 20), l = b.readUInt16LE(p + 28), loc = b.readUInt32LE(p + 42), nom = b.toString('utf8', p + 46, p + 46 + l);
    if (quiere(nom) && !nom.endsWith('/') && loc + 30 <= b.length) { const i = loc + 30 + b.readUInt16LE(loc + 26) + b.readUInt16LE(loc + 28), d = b.subarray(i, i + c); o[nom] = met === 8 ? zlib.inflateRawSync(d, { maxOutputLength: Math.min(2e8, queda) }) : d; queda -= o[nom].length; if (queda <= 0) throw new Error('El archivo es demasiado grande.'); }
    p += 46 + l + b.readUInt16LE(p + 30) + b.readUInt16LE(p + 32); }
  return o;
}
// lo que hace falta de un .docx para enseñarlo: los textos y las imágenes que se saben pintar
function partesWord(b) {
  let z; try { z = abreZip(b, n => /^word\/(document|styles|numbering|footnotes|endnotes)\.xml$|^word\/_rels\/(document|footnotes|endnotes)\.xml\.rels$|^word\/media\//.test(n)); } catch {} if (!z?.['word/document.xml']) throw new Error('No se puede leer este Word. Descárgalo para abrirlo.');
  const textos = {}, medios = {}; for (const [n, d] of Object.entries(z)) if (n.startsWith('word/media/')) { const t = IMAGEN[/\.(\w+)$/.exec(n)?.[1].toLowerCase()]; if (t) medios[n.slice(5)] = `data:image/${t};base64,${d.toString('base64')}`; } else textos[n.slice(5)] = d.toString('utf8');
  return { textos, medios };
}
module.exports = { abreZip, partesWord };

#!/bin/zsh
# Publica una versión nueva de la aplicación para Mac y Windows.
#   ./publicar.sh 1.2.1 "Primer cambio" "Segundo cambio"    añade las notas de parche, crea los instaladores y los sube
#   ./publicar.sh                                           publica la última versión que figure en recursos/notas.json
#   SOLO_CREAR=1 ./publicar.sh …                            lo deja todo preparado en ../publicacion, sin subir nada
set -e
cd "$(dirname "$0")"
PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"; SAL="${SALIDA:-../publicacion}"; CLAVE="$HOME/Library/Application Support/Memoria PC Publicacion/clave.pem"; WIN="$HOME/Library/Caches/memoria-pc-windows"
[ -f "$CLAVE" ] || { echo "Falta la clave de publicación: $CLAVE"; exit 1; }
REPO=$(plutil -extract repo raw recursos/actualizaciones.json)
if [ $# -ge 1 ]; then
  [ $# -ge 2 ] || { echo 'Escribe al menos un cambio: ./publicar.sh 1.2.1 "Qué ha cambiado"'; exit 1; }
  node - "$@" <<'J'
const fs=require('fs'),f='recursos/notas.json',[v,...c]=process.argv.slice(2),n=JSON.parse(fs.readFileSync(f)),k=x=>x.split('.').map(Number);
if(!/^\d+\.\d+\.\d+(\.\d+)?$/.test(v)){console.error('La versión debe ser como 1.2.1');process.exit(1)}
const [a,b]=[k(v),k(n[0].version)],d=[0,1,2,3].map(i=>(a[i]||0)-(b[i]||0)).find(x=>x)||0; if(d<=0){console.error(`La versión ${v} tiene que ser mayor que la ${n[0].version}`);process.exit(1)}
const h=new Date(),p=x=>String(x).padStart(2,'0'); n.unshift({version:v,fecha:`${h.getFullYear()}-${p(h.getMonth()+1)}-${p(h.getDate())}`,cambios:c}); fs.writeFileSync(f,JSON.stringify(n,null,1)+'\n');
J
fi
V=$(plutil -extract 0.version raw recursos/notas.json); echo "Versión $V"
if [ -z "$SOLO_CREAR" ]; then
  gh auth status >/dev/null 2>&1 || { echo "Inicia sesión antes con: gh auth login"; exit 1; }
  if gh release view "v$V" --repo "$REPO" >/dev/null 2>&1; then echo "La versión $V ya está publicada. Usa un número mayor."; exit 1; fi
fi
# Windows
mkdir -p "$WIN"; rm -rf "$WIN/app" "$WIN/dist"; mkdir "$WIN/app"; cp windows/*.js windows/*.html windows/*.css "$WIN/app/"; cp -R recursos "$WIN/app/"; cp windows/icono.ico "$WIN/"; cp windows/icono.ico "$WIN/app/"
node -e 'const fs=require("fs"),p=JSON.parse(fs.readFileSync("windows/package.json"));const v=process.argv[1];p.version=v.split(".").slice(0,3).join(".");p.build.buildVersion=v;const t=JSON.stringify(p,null,1);fs.writeFileSync("windows/package.json",t);fs.writeFileSync(process.argv[2]+"/package.json",t)' "$V" "$WIN"
[ -d "$WIN/node_modules/electron-builder" ] || (cd "$WIN" && npm install --no-audit --no-fund)
(cd "$WIN" && CSC_IDENTITY_AUTO_DISCOVERY=false npm run instalador > crear.log 2>&1 || { tail -20 crear.log; exit 1; }) & PW=$!
# Mac
./compilar.sh & PM=$!
wait $PW; wait $PM
APP="../PC Administración.app"; mkdir -p "$SAL"; T=$(mktemp -d)
M="$SAL/PC-Administracion-Mac.dmg"; Z="$SAL/PC-Administracion-Mac.zip"; X="$SAL/PC-Administracion-Windows.exe"
ditto "$APP" "$T/d/PC Administración.app"; ln -s /Applications "$T/d/Applications"
hdiutil create -quiet -volname "PC Administración" -srcfolder "$T/d" -ov -format UDZO "$M" 2>/dev/null; rm -rf "$T"
rm -f "$Z"; ditto -c -k --keepParent "$APP" "$Z"
cp "$WIN/dist/"*.exe "$X"
# ficha firmada que leen las aplicaciones instaladas
node - "$SAL" "$CLAVE" <<'J'
const fs=require('fs'),c=require('crypto'),[s,k]=process.argv.slice(2),n=JSON.parse(fs.readFileSync('recursos/notas.json')),f=a=>{const b=fs.readFileSync(s+'/'+a);return{archivo:a,sha256:c.createHash('sha256').update(b).digest('hex'),bytes:b.length}};
const d=Buffer.from(JSON.stringify({version:n[0].version,notas:n,mac:f('PC-Administracion-Mac.zip'),win:f('PC-Administracion-Windows.exe')},null,1));
fs.writeFileSync(s+'/version.json',d);fs.writeFileSync(s+'/version.json.firma',c.sign(null,d,fs.readFileSync(k)).toString('base64'));
fs.writeFileSync(s+'/notas.md',n[0].cambios.map(x=>'- '+x).join('\n')+'\n\n**Mac:** descarga el archivo .dmg. **Windows:** descarga el .exe. Si ya tienes la aplicación (1.2.0 o posterior), pulsa «Buscar actualizaciones».\n');
J
[ -n "$SOLO_CREAR" ] && { echo "Preparado en $SAL (sin subir)"; exit 0; }
gh release create "v$V" "$M" "$Z" "$X" "$SAL/version.json" "$SAL/version.json.firma" --repo "$REPO" --title "Versión $V" --notes-file "$SAL/notas.md" --latest
echo "Publicada: https://github.com/$REPO/releases/tag/v$V"

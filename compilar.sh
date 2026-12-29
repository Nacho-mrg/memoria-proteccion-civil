#!/bin/zsh
# Compila "Memoria Protección Civil.app" (Intel y Apple Silicon)
set -e
cd "$(dirname "$0")"
VERSION=$(plutil -extract 0.version raw recursos/notas.json)
APP="../Memoria Protección Civil.app"; T=$(mktemp -d)
P=(); for a in arm64 x86_64; do swiftc -O -swift-version 5 -parse-as-library -target $a-apple-macos13.0 Lector.swift Memoria.swift App.swift Actualizador.swift Almacen.swift Historico.swift Caja.swift -o $T/$a & P+=($!); done; for p in $P; do wait $p; done
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create $T/arm64 $T/x86_64 -output "$APP/Contents/MacOS/MemoriaPC"
cp recursos/* "$APP/Contents/Resources/"
mkdir $T/i.iconset; sips -s format png -p 700 700 --padColor FFFFFF recursos/logo.png --out $T/l.png >/dev/null 2>&1 || cp recursos/logo.png $T/l.png
for s in 16 32 128 256 512; do sips -z $s $s $T/l.png --out $T/i.iconset/icon_${s}x${s}.png >/dev/null; sips -z $((s*2)) $((s*2)) $T/l.png --out $T/i.iconset/icon_${s}x${s}@2x.png >/dev/null; done
iconutil -c icns $T/i.iconset -o "$APP/Contents/Resources/icono.icns"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
<key>CFBundleName</key><string>Memoria Protección Civil</string><key>CFBundleIdentifier</key><string>local.memoria.proteccioncivil</string>
<key>CFBundleExecutable</key><string>MemoriaPC</string><key>CFBundleIconFile</key><string>icono</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string><key>LSMinimumSystemVersion</key><string>13.0</string><key>NSHighResolutionCapable</key><true/>
<key>CFBundleDocumentTypes</key><array><dict><key>CFBundleTypeName</key><string>Carpeta</string><key>CFBundleTypeRole</key><string>Viewer</string><key>LSItemContentTypes</key><array><string>public.folder</string></array><key>LSHandlerRank</key><string>None</string></dict></array>
<key>NSDesktopFolderUsageDescription</key><string>Para leer los partes y guardar la memoria al lado de la carpeta.</string>
<key>NSDocumentsFolderUsageDescription</key><string>Para leer los partes y guardar la memoria al lado de la carpeta.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Para leer los partes y guardar la memoria al lado de la carpeta.</string>
</dict></plist>
P
codesign --force -s - "$APP"; rm -rf $T; echo "Lista: $APP"

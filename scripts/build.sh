#!/bin/bash
# Compila dist/Espaço.app (release, assinatura ad-hoc) e, com --install, copia para /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
APP="$ROOT/dist/Espaço.app"

swift build -c release --product Espaco

ICONSET="$ROOT/.build/Espaco.iconset"
if [ ! -f "$ROOT/.build/Espaco.icns" ] || [ "$ROOT/scripts/make-icon.swift" -nt "$ROOT/.build/Espaco.icns" ]; then
  rm -rf "$ICONSET"
  swift "$ROOT/scripts/make-icon.swift" "$ICONSET"
  iconutil -c icns "$ICONSET" -o "$ROOT/.build/Espaco.icns"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/.build/release/Espaco" "$APP/Contents/MacOS/Espaco"
strip -S "$APP/Contents/MacOS/Espaco"
cp "$ROOT/.build/Espaco.icns" "$APP/Contents/Resources/Espaco.icns"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Espaco</string>
<key>CFBundleIdentifier</key><string>pt.local.Espaco</string>
<key>CFBundleName</key><string>Espaço</string>
<key>CFBundleDisplayName</key><string>Espaço</string>
<key>CFBundleIconFile</key><string>Espaco</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSDesktopFolderUsageDescription</key><string>Medir quanto espaço os arquivos da Mesa ocupam.</string>
<key>NSDocumentsFolderUsageDescription</key><string>Medir quanto espaço os seus Documentos ocupam.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Medir quanto espaço os seus Downloads ocupam.</string>
<key>NSRemovableVolumesUsageDescription</key><string>Medir o espaço em discos externos que você escolher.</string>
<key>NSNetworkVolumesUsageDescription</key><string>Medir o espaço em discos de rede que você escolher.</string>
</dict></plist>
PLIST
codesign --force --deep --sign - --identifier pt.local.Espaco "$APP"
echo "App criado em $APP"

if [ "${1:-}" = "--install" ]; then
  osascript -e 'quit app "Espaço"' 2>/dev/null || true
  sleep 1
  rm -rf "/Applications/Espaço.app"
  ditto "$APP" "/Applications/Espaço.app"
  echo "Instalado em /Applications/Espaço.app"
fi

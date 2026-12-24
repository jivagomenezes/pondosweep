#!/bin/bash
# Compila dist/Espaço.app (release universal arm64+x86_64).
# Assinatura: usa o certificado "Apple Development" do Mac, se houver, para o macOS manter o
# Acesso Total ao Disco entre versões (na assinatura ad-hoc cada build é "outro app").
# O DMG sai sempre ad-hoc, porque o certificado de desenvolvimento expõe o e-mail da conta.
#   --diagnostics  inclui os modos --report e --self-check (só para desenvolvimento; não distribua)
#   --install  copia para /Applications
#   --dmg      gera dist/Espaco-<versão>.dmg para enviar a testers
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
APP="$ROOT/dist/Espaço.app"

BUILD_ARGS=(-c release --product Espaco --arch arm64 --arch x86_64)
if [ "${1:-}" = "--diagnostics" ]; then BUILD_ARGS+=(-Xswiftc -DDIAGNOSTICS); fi
swift build "${BUILD_ARGS[@]}"
BIN="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)/Espaco"

ICONSET="$ROOT/.build/Espaco.iconset"
if [ ! -f "$ROOT/.build/Espaco.icns" ] || [ "$ROOT/scripts/make-icon.swift" -nt "$ROOT/.build/Espaco.icns" ]; then
  rm -rf "$ICONSET"
  swift "$ROOT/scripts/make-icon.swift" "$ICONSET"
  iconutil -c icns "$ICONSET" -o "$ROOT/.build/Espaco.icns"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Espaco"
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
<key>CFBundleVersion</key><string>3</string>
<key>CFBundleShortVersionString</key><string>1.2</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>pt-BR</string><string>pt-PT</string><string>pt</string></array>
<key>CFBundleAllowMixedLocalizations</key><true/>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSDesktopFolderUsageDescription</key><string>Measure how much space your Desktop files use.</string>
<key>NSDocumentsFolderUsageDescription</key><string>Measure how much space your Documents use.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Measure how much space your Downloads use.</string>
<key>NSRemovableVolumesUsageDescription</key><string>Measure space on external drives you choose.</string>
<key>NSNetworkVolumesUsageDescription</key><string>Measure space on network drives you choose.</string>
</dict></plist>
PLIST
for lp in pt pt-BR pt-PT; do
  mkdir -p "$APP/Contents/Resources/$lp.lproj"
  cat > "$APP/Contents/Resources/$lp.lproj/InfoPlist.strings" <<'STR'
"NSDesktopFolderUsageDescription" = "Medir quanto espaço os arquivos da Mesa ocupam.";
"NSDocumentsFolderUsageDescription" = "Medir quanto espaço os seus Documentos ocupam.";
"NSDownloadsFolderUsageDescription" = "Medir quanto espaço os seus Downloads ocupam.";
"NSRemovableVolumesUsageDescription" = "Medir o espaço em discos externos que você escolher.";
"NSNetworkVolumesUsageDescription" = "Medir o espaço em discos de rede que você escolher.";
STR
done
mkdir -p "$APP/Contents/Resources/en.lproj"
IDENTITY="-"
if [ "${1:-}" != "--dmg" ]; then
  IDENTITY=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
  IDENTITY="${IDENTITY:--}"
fi
# Hardened runtime: impede que outro programa injete código no app e herde o Acesso Total ao Disco.
codesign --force --options runtime --sign "$IDENTITY" --identifier pt.local.Espaco "$APP"
echo "App criado em $APP"

if [ "${1:-}" = "--install" ]; then
  osascript -e 'quit app "Espaço"' 2>/dev/null || true
  sleep 1
  rm -rf "/Applications/Espaço.app"
  ditto "$APP" "/Applications/Espaço.app"
  echo "Instalado em /Applications/Espaço.app"
fi

if [ "${1:-}" = "--dmg" ]; then
  VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
  DMG="$ROOT/dist/Espaco-$VERSION.dmg"
  STAGE="$ROOT/.build/dmg"
  rm -rf "$STAGE" "$DMG"
  mkdir -p "$STAGE"
  ditto "$APP" "$STAGE/Espaço.app"
  ln -s /Applications "$STAGE/Applications"
  cp "$ROOT/docs/TESTERS.txt" "$STAGE/Leia-me · Read me.txt"
  hdiutil create -volname "Espaço" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
  rm -rf "$STAGE"
  (cd "$ROOT/dist" && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
  echo "DMG criado em $DMG ($(du -h "$DMG" | cut -f1))"
fi

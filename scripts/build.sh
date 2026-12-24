#!/bin/bash
# Compila dist/PondoSweep.app (release universal arm64+x86_64).
# Assinatura: usa o certificado "Apple Development" do Mac, se houver, para o macOS manter o
# Acesso Total ao Disco entre versões (na assinatura ad-hoc cada build é "outro app").
# O DMG sai sempre ad-hoc, porque o certificado de desenvolvimento expõe o e-mail da conta.
#   --diagnostics  inclui os modos --report e --self-check (só para desenvolvimento; não distribua)
#   --install  copia para /Applications
#   --dmg      gera dist/PondoSweep-<versão>.dmg para enviar a testers
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
APP="$ROOT/dist/PondoSweep.app"

BUILD_ARGS=(-c release --product PondoSweep --arch arm64 --arch x86_64)
if [ "${1:-}" = "--diagnostics" ]; then BUILD_ARGS+=(-Xswiftc -DDIAGNOSTICS); fi
swift build "${BUILD_ARGS[@]}"
BIN="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)/PondoSweep"

ICONSET="$ROOT/.build/PondoSweep.iconset"
if [ ! -f "$ROOT/.build/PondoSweep.icns" ] || [ "$ROOT/scripts/make-icon.swift" -nt "$ROOT/.build/PondoSweep.icns" ]; then
  rm -rf "$ICONSET"
  swift "$ROOT/scripts/make-icon.swift" "$ICONSET"
  iconutil -c icns "$ICONSET" -o "$ROOT/.build/PondoSweep.icns"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/PondoSweep"
strip -S "$APP/Contents/MacOS/PondoSweep"
cp "$ROOT/.build/PondoSweep.icns" "$APP/Contents/Resources/PondoSweep.icns"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>PondoSweep</string>
<key>CFBundleIdentifier</key><string>io.github.jivagomenezes.PondoSweep</string>
<key>CFBundleName</key><string>PondoSweep</string>
<key>CFBundleDisplayName</key><string>PondoSweep</string>
<key>CFBundleIconFile</key><string>PondoSweep</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundleShortVersionString</key><string>1.3</string>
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
codesign --force --options runtime --sign "$IDENTITY" --identifier io.github.jivagomenezes.PondoSweep "$APP"
echo "App criado em $APP"

if [ "${1:-}" = "--install" ]; then
  osascript -e 'quit app "PondoSweep"' 2>/dev/null || true
  sleep 1
  rm -rf "/Applications/PondoSweep.app"
  ditto "$APP" "/Applications/PondoSweep.app"
  echo "Instalado em /Applications/PondoSweep.app"
fi

if [ "${1:-}" = "--dmg" ]; then
  VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
  DMG="$ROOT/dist/PondoSweep-$VERSION.dmg"
  STAGE="$ROOT/.build/dmg"
  rm -rf "$STAGE" "$DMG"
  mkdir -p "$STAGE"
  ditto "$APP" "$STAGE/PondoSweep.app"
  ln -s /Applications "$STAGE/Applications"
  cp "$ROOT/docs/TESTERS.txt" "$STAGE/Leia-me · Read me.txt"
  hdiutil create -volname "PondoSweep" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
  rm -rf "$STAGE"
  (cd "$ROOT/dist" && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
  echo "DMG criado em $DMG ($(du -h "$DMG" | cut -f1))"
fi

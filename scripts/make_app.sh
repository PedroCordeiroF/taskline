#!/usr/bin/env bash
# Compila o app (Apple Silicon), monta o Kuroe.app com assinatura ad-hoc e gera dist/taskline-macos.zip.
set -euo pipefail
cd "$(dirname "$0")/.."

# Versão: variável VERSION (a Release usa a etiqueta) ou a mesma do app do iPhone.
VERSION="${VERSION:-$(sed -n 's/.*MARKETING_VERSION: *"\(.*\)".*/\1/p' TasklineIOS/project.yml)}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Versão inválida: '$VERSION'" >&2; exit 1; }
[[ "$BUILD_NUMBER" =~ ^[0-9]+$ ]] || { echo "Número de build inválido" >&2; exit 1; }

flags=(-c release --arch arm64 --package-path TasklineMac)
swift build "${flags[@]}"
bin="$(swift build "${flags[@]}" --show-bin-path)/TasklineMac"

app=dist/Kuroe.app
rm -rf dist
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/taskline"

# Ícone Selo · Capuz. O nome do arquivo mudou de propósito: avisos usavam o ícone antigo guardado pelo macOS.
iconutil -c icns assets/icon/AppIcon.iconset -o "$app/Contents/Resources/KuroeIcon2.icns"
# Fontes abertas embutidas (com as licenças).
cp -R assets/fonts "$app/Contents/Resources/fonts"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>taskline</string>
  <key>CFBundleIconFile</key><string>KuroeIcon2</string>
  <key>CFBundleURLTypes</key>
  <array><dict>
    <key>CFBundleURLName</key><string>app.taskline.mac</string>
    <key>CFBundleURLSchemes</key><array><string>kuroe</string></array>
  </dict></array>
  <key>CFBundleIdentifier</key><string>app.taskline.mac</string>
  <key>CFBundleName</key><string>Kuroe</string>
  <key>CFBundleDisplayName</key><string>Kuroe</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>CFBundleDevelopmentRegion</key><string>pt_BR</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCalendarsFullAccessUsageDescription</key>
  <string>O Kuroe mostra suas reuniões na agenda. Os eventos ficam só neste Mac.</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent "$app" dist/taskline-macos.zip

# Gera dist/taskline-macos.dmg (com atalho para Aplicativos, para arrastar e instalar).
dmg_stage=dist/dmg
mkdir -p "$dmg_stage"
cp -R "$app" "$dmg_stage/Kuroe.app"
ln -s /Applications "$dmg_stage/Applications"
hdiutil create -volname "Kuroe" -srcfolder "$dmg_stage" -ov -format UDZO dist/taskline-macos.dmg
rm -rf "$dmg_stage"

echo "Pronto: dist/taskline-macos.zip e dist/taskline-macos.dmg"

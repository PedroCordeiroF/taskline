#!/usr/bin/env bash
# Compila o app (Apple Silicon), monta o taskline.app com assinatura ad-hoc e gera dist/taskline-macos.zip.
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

app=dist/taskline.app
rm -rf dist
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/taskline"

# Gera AppIcon.icns (usando o desenho simplificado em 16 e 32 px).
iconset=dist/AppIcon.iconset
mkdir -p "$iconset"
sips -z 16 16     assets/icon/mac-small-1024.png --out "$iconset/icon_16x16.png" >/dev/null
sips -z 32 32     assets/icon/mac-small-1024.png --out "$iconset/icon_16x16@2x.png" >/dev/null
sips -z 32 32     assets/icon/mac-small-1024.png --out "$iconset/icon_32x32.png" >/dev/null
sips -z 64 64     assets/icon/mac-1024.png       --out "$iconset/icon_32x32@2x.png" >/dev/null
sips -z 128 128   assets/icon/mac-1024.png       --out "$iconset/icon_128x128.png" >/dev/null
sips -z 256 256   assets/icon/mac-1024.png       --out "$iconset/icon_128x128@2x.png" >/dev/null
sips -z 256 256   assets/icon/mac-1024.png       --out "$iconset/icon_256x256.png" >/dev/null
sips -z 512 512   assets/icon/mac-1024.png       --out "$iconset/icon_256x256@2x.png" >/dev/null
sips -z 512 512   assets/icon/mac-1024.png       --out "$iconset/icon_512x512.png" >/dev/null
sips -z 1024 1024 assets/icon/mac-1024.png       --out "$iconset/icon_512x512@2x.png" >/dev/null
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"
rm -rf "$iconset"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>taskline</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>app.taskline.mac</string>
  <key>CFBundleName</key><string>taskline</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>CFBundleDevelopmentRegion</key><string>pt_BR</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCalendarsFullAccessUsageDescription</key>
  <string>O taskline mostra suas reuniões na agenda. Só horário e título (ou "Ocupado") podem sincronizar.</string>
</dict></plist>
PLIST
bash ./scripts/embed_config.sh "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent "$app" dist/taskline-macos.zip

# Gera dist/taskline-macos.dmg (com atalho para Aplicativos, para arrastar e instalar).
dmg_stage=dist/dmg
mkdir -p "$dmg_stage"
cp -R "$app" "$dmg_stage/taskline.app"
ln -s /Applications "$dmg_stage/Applications"
hdiutil create -volname "taskline" -srcfolder "$dmg_stage" -ov -format UDZO dist/taskline-macos.dmg
rm -rf "$dmg_stage"

echo "Pronto: dist/taskline-macos.zip e dist/taskline-macos.dmg"

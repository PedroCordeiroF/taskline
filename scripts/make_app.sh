#!/usr/bin/env bash
# Compila o app (Apple Silicon), monta o taskline.app com assinatura ad-hoc e gera dist/taskline-macos.zip.
set -euo pipefail
cd "$(dirname "$0")/.."

flags=(-c release --arch arm64 --package-path TasklineMac)
swift build "${flags[@]}"
bin="$(swift build "${flags[@]}" --show-bin-path)/TasklineMac"

app=dist/taskline.app
rm -rf dist
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/taskline"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>taskline</string>
  <key>CFBundleIdentifier</key><string>app.taskline.mac</string>
  <key>CFBundleName</key><string>taskline</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>pt_BR</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCalendarsFullAccessUsageDescription</key>
  <string>O taskline mostra suas reuniões na agenda. Só horário e título (ou "Ocupado") podem sincronizar.</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent "$app" dist/taskline-macos.zip
echo "Pronto: dist/taskline-macos.zip"

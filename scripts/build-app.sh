#!/bin/sh
# Builds dist/FixWhy.app with OpenAI's Codex tool inside.
# Needs `npm install -g @openai/codex@0.179.0`, or CODEX_BIN=/path/to/codex.
set -eu
cd "$(dirname "$0")/.."

CODEX_BIN="${CODEX_BIN:-$(npm root -g)/@openai/codex/node_modules/@openai/codex-darwin-arm64/vendor/aarch64-apple-darwin/bin/codex}"
[ -x "$CODEX_BIN" ] || { echo "Codex not found at $CODEX_BIN" >&2; exit 1; }

swift build -c release --product FixWhy
APP=dist/FixWhy.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/FixWhy" "$APP/Contents/MacOS/FixWhy"
# Debug info holds folder names from the Mac that built the app.
strip -S "$APP/Contents/MacOS/FixWhy"
cp "$CODEX_BIN" "$APP/Contents/Helpers/codex"
cp -R LICENSE THIRD_PARTY_NOTICES.md licenses "$APP/Contents/Resources/"

WORK="$(mktemp -d)"
ICONS="$WORK/FixWhy.iconset"
mkdir "$ICONS"
cat Sources/FixWhy/Mark.swift scripts/icon.swift > "$WORK/icon.swift"
swift "$WORK/icon.swift" "$ICONS"
iconutil -c icns "$ICONS" -o "$APP/Contents/Resources/FixWhy.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>app.fixwhy.mac</string>
  <key>CFBundleName</key><string>FixWhy</string>
  <key>CFBundleExecutable</key><string>FixWhy</string>
  <key>CFBundleIconFile</key><string>FixWhy</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.0.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>NSServices</key>
  <array>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Fix with FixWhy</string></dict>
      <key>NSMessage</key><string>fixText</string>
      <key>NSPortName</key><string>FixWhy</string>
      <key>NSSendTypes</key><array><string>public.utf8-plain-text</string><string>NSStringPboardType</string></array>
      <key>NSRequiredContext</key><dict/>
    </dict>
  </array>
</dict>
</plist>
PLIST

plutil -replace CFBundleShortVersionString -string "${VERSION:-0.1.0}" "$APP/Contents/Info.plist"

# Codex keeps OpenAI's own signature. Only FixWhy is signed here.
codesign --verify "$APP/Contents/Helpers/codex"
codesign --force --sign "${SIGN_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"
echo "Built $APP"

#!/bin/sh
# Baut das Besitzer-Programm „Lumi Lizenz“ (Lizenzschlüssel ausstellen) als App: mac/build/Lumi Lizenz.app.
# Nicht Teil der DMG. Läuft nur dort, wo der private Lizenz-Schlüssel im Schlüsselbund liegt.
set -e
cd "$(dirname "$0")/.."
swift build -c release --product LumiLizenz
BIN="$(swift build -c release --show-bin-path)"
APP="build/Lumi Lizenz.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN/LumiLizenz" "$APP/Contents/MacOS/LumiLizenz"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>de.felix.taby.lizenz</string>
  <key>CFBundleName</key><string>Lumi Lizenz</string>
  <key>CFBundleExecutable</key><string>LumiLizenz</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - --timestamp=none "$APP"
echo "gebaut: $(pwd)/$APP"

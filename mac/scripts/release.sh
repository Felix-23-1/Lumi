#!/bin/sh
# Baut eine weitergebbare Lumi.dmg (Apple Silicon + Intel, ad-hoc signiert,
# ohne Apple-Entwicklerkonto/Notarisierung) mit Anleitung für Freunde.
#   mac/scripts/release.sh   → mac/build/Lumi.dmg
set -e
cd "$(dirname "$0")/.."

# Festes lokales Zertifikat (scripts/setup-signing.sh): gleiche Signatur über alle Updates, damit macOS
# Freigaben (Musik, Einkreisen, Bedienungshilfen) behält. Ohne Zertifikat abbrechen statt still ad hoc zu signieren.
IDENTITY="Taby Local Signing"
security find-identity -p codesigning | grep -q "\"$IDENTITY\"" \
  || { echo "Abbruch: Zertifikat \"$IDENTITY\" fehlt – erst scripts/setup-signing.sh ausführen." >&2; exit 1; }
SIGN_IDENTITY="$IDENTITY" ./scripts/bundle.sh
APP=build/Lumi-release.app
rm -rf "$APP"
cp -R build/Lumi.app "$APP"

# Beide Architekturen getrennt bauen (jede in einem eigenen Build-Ordner, sonst überschreibt das neue Build-System
# von Swift 6.4 die eine mit der anderen) und zu Universal-Binaries zusammenfügen.
# Der neue Apple-Linker bricht an den aws-lc-Objekten der Matrix-Bibliothek ab; mit ihr den klassischen nehmen.
LDFLAGS=""
[ -f Vendor/MatrixSDK/lib/libmatrix_sdk_ffi.a ] && LDFLAGS="-Xlinker -ld_classic"
SCRATCH_ARM=.build/universal-arm64
SCRATCH_X86=.build/universal-x86_64
for product in Taby taby-hook-relay; do
  swift build -c release --product "$product" --triple arm64-apple-macosx14.0 --scratch-path "$SCRATCH_ARM" $LDFLAGS
  swift build -c release --product "$product" --triple x86_64-apple-macosx14.0 --scratch-path "$SCRATCH_X86" $LDFLAGS
done
ARM="$(swift build -c release --triple arm64-apple-macosx14.0 --scratch-path "$SCRATCH_ARM" --show-bin-path)"
X86="$(swift build -c release --triple x86_64-apple-macosx14.0 --scratch-path "$SCRATCH_X86" --show-bin-path)"
for bin in Taby taby-hook-relay; do
  lipo -create "$ARM/$bin" "$X86/$bin" -output "$APP/Contents/MacOS/$bin"
done
# Lokale Symbole entfernen (wie bundle.sh), vor dem Signieren.
strip -x "$APP/Contents/MacOS/Taby"
# lumi-mcp ist nur ein Verweis auf Taby (die Matrix-Bibliothek soll nur einmal im Bundle liegen).
rm -f "$APP/Contents/MacOS/lumi-mcp"
ln -s Taby "$APP/Contents/MacOS/lumi-mcp"
# Sicherung: jede Binärdatei muss beide Architekturen enthalten, sonst bricht der Bau ab.
for bin in Taby taby-hook-relay; do
  archs="$(lipo -archs "$APP/Contents/MacOS/$bin")"
  case "$archs" in
    *arm64*x86_64*|*x86_64*arm64*) ;;
    *) echo "Abbruch: $bin ist nicht universal (enthält: $archs)." >&2; exit 1 ;;
  esac
done
# NOTARIZE=1: Entwickler-ID mit Hardened Runtime und Rechte-Datei (mac/Lumi.entitlements); Anleitung in docs/NOTARIZE.md.
if [ "${NOTARIZE:-0}" = 1 ]; then
  : "${DEVELOPER_ID:?NOTARIZE=1 braucht DEVELOPER_ID, z. B. \"Developer ID Application: Name (TEAMID)\"}"
  : "${NOTARY_PROFILE:?NOTARIZE=1 braucht NOTARY_PROFILE (Profil aus notarytool store-credentials)}"
  ENTITLEMENTS=Lumi.entitlements
  [ -f "$ENTITLEMENTS" ] || { echo "Abbruch: $ENTITLEMENTS fehlt." >&2; exit 1; }
  codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$APP/Contents/MacOS/taby-hook-relay"
  codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS" --sign "$DEVELOPER_ID" "$APP"
else
  codesign --force --sign "$IDENTITY" --timestamp=none "$APP/Contents/MacOS/taby-hook-relay"
  codesign --force --sign "$IDENTITY" --timestamp=none "$APP"
fi
codesign --verify --verbose=1 "$APP"
lipo -info "$APP/Contents/MacOS/Taby"

STAGE=build/dmg
rm -rf "$STAGE" build/Lumi.dmg
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/Lumi.app"
ln -s /Applications "$STAGE/Programme"
cp scripts/friend-setup.command "$STAGE/Lumi einrichten.command"
chmod +x "$STAGE/Lumi einrichten.command"
cp docs/ANLEITUNG-FREUNDE.txt "$STAGE/Erst lesen.txt"
cp docs/HANDBUCH.txt "$STAGE/Handbuch.txt"

hdiutil create -volname "Lumi" -srcfolder "$STAGE" -ov -format UDZO build/Lumi.dmg >/dev/null
rm -rf "$STAGE"
if [ "${NOTARIZE:-0}" = 1 ]; then
  # Die DMG signieren, bei Apple notarisieren (wartet auf das Ergebnis) und den Beleg anheften.
  codesign --force --timestamp --sign "$DEVELOPER_ID" build/Lumi.dmg
  xcrun notarytool submit build/Lumi.dmg --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple build/Lumi.dmg
fi
echo "fertig: $(pwd)/build/Lumi.dmg ($(du -h build/Lumi.dmg | cut -f1))"

# Deine eigene build/Lumi.app wieder mit dem lokalen Zertifikat signieren
# (der DMG-Bau oben hat sie ad hoc signiert).
./scripts/bundle.sh >/dev/null

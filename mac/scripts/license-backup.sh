#!/bin/sh
# Macht ein verschlüsseltes Lizenz-Backup: Schlüssel-Datei, „Lumi Lizenz.app“ und Anleitung in EINER Disk-Datei.
# Das Passwort tippst du selbst ein (hdiutil fragt im Terminal danach). Die Datei kannst du auf USB legen.
# Aufruf: ./scripts/license-backup.sh [Ziel.dmg]   (Standard: /Volumes/New/Lumi-Lizenz-Backup.dmg)
set -e
cd "$(dirname "$0")/.."
OUT="${1:-/Volumes/New/Lumi-Lizenz-Backup.dmg}"
[ -e "$OUT" ] && { echo "Schon vorhanden, nichts überschrieben: $OUT"; exit 1; }
[ -d "build/Lumi Lizenz.app" ] || ./scripts/license-app.sh
WORK="$(mktemp -d "${TMPDIR:-/tmp}/lumi-lizenz.XXXXXX")"
chmod 700 "$WORK"
trap 'rm -rf "$WORK"' EXIT
# Privater Schlüssel: nur in den verschlüsselten Ordner, nie in Repo oder Chat.
security find-generic-password -s lumi-license-signing-key -a Lumi -w > "$WORK/lumi-license-signing-key.txt"
[ -s "$WORK/lumi-license-signing-key.txt" ] || { echo "Kein Schlüssel im Schlüsselbund."; exit 1; }
cp -R "build/Lumi Lizenz.app" "$WORK/"
cp scripts/license-backup-anleitung.txt "$WORK/ANLEITUNG.txt"
echo "Jetzt Passwort für die Backup-Datei eingeben (wird nicht angezeigt):"
hdiutil create -quiet -encryption AES-256 -srcfolder "$WORK" -volname "Lumi Lizenz" -format UDZO -ov "$OUT"
echo "Fertig: $OUT"
echo "Den Ordner mit dem Schlüssel gibt es nur noch verschlüsselt in dieser Datei."

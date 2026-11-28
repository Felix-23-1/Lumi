# Notarisierung (Lumi für fremde Macs)

Ohne Apple-Konto ist die DMG ad hoc signiert; Gatekeeper warnt dann auf fremden Macs.
Mit `NOTARIZE=1` signiert `mac/scripts/release.sh` mit einer Entwickler-ID, mit Hardened Runtime
und den Rechten aus `mac/Lumi.entitlements`, und lässt die DMG von Apple notarisieren.

## 1. Voraussetzungen (einmalig)

1. Apple-Developer-Konto (kostenpflichtig, 99 USD/Jahr). Anmeldung mit der Apple-ID im Konto.
2. Zertifikat „Developer ID Application“ anlegen: Xcode → Settings → Accounts → Manage Certificates →
   „+“ → Developer ID Application. Es landet im Schlüsselbund dieses Macs.
   Den vollen Namen prüfen: `security find-identity -v -p codesigning` (z. B. `Developer ID Application: Name (TEAMID)`).
3. App-Passwort oder API-Schlüssel für die Notarisierung erzeugen (appleid.apple.com bzw. App Store Connect).
4. Zugangsdaten im Schlüsselbund ablegen (einmalig, fragt interaktiv):

   ```sh
   xcrun notarytool store-credentials "lumi-notary"
   ```

   Der Name `lumi-notary` ist frei wählbar; er wird als `NOTARY_PROFILE` übergeben.

## 2. Bauen und notarisieren

```sh
cd mac
NOTARIZE=1 \
DEVELOPER_ID="Developer ID Application: Name (TEAMID)" \
NOTARY_PROFILE="lumi-notary" \
./scripts/release.sh
```

Das Skript signiert `taby-hook-relay` und die App mit `--options runtime --timestamp`
(App zusätzlich mit `--entitlements Lumi.entitlements`), baut die DMG, signiert sie, ruft
`xcrun notarytool submit build/Lumi.dmg --keychain-profile … --wait` auf und heftet den Beleg mit
`xcrun stapler staple` an. Ohne `NOTARIZE=1` bleibt alles wie bisher (ad hoc).

Für die Veröffentlichung im Repository zusätzlich `./scripts/publish-dmg.sh` mit denselben
Umgebungsvariablen starten (es ruft `release.sh` auf).

## 3. Prüfen

```sh
spctl --assess --type open --context context:primary-signature -v build/Lumi.dmg
xcrun stapler validate build/Lumi.dmg
codesign --verify --deep --strict --verbose=2 build/Lumi-release.app
```

Bei einem Fehler nennt `notarytool log <id> --keychain-profile lumi-notary` den Grund.
Häufig: fehlendes `--options runtime` oder ein nicht signiertes eingebettetes Programm.

## Hinweise

- Die Rechte stehen in `mac/Lumi.entitlements`: Apple Events (Mail, Notizen) und Mikrofon.
  Kalender, Erinnerungen, Kontakte und Bildschirmaufnahme laufen über TCC und die Texte in der
  Info.plist; sie brauchen keinen Eintrag. Wer eine neue Fähigkeit mit Hardened Runtime nutzt
  (z. B. JIT, unsignierte Bibliotheken), braucht einen weiteren Eintrag und eine neue Notarisierung.
- Die Entwickler-ID und das Passwort gehören nicht ins Repository.

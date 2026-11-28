# Lizenzschlüssel

Offline prüfbar (Ed25519), keine Netzprüfung. Schlüsselpaar getrennt vom Update-Schlüssel. Alle Produktwerte (Testtage, Kauf-URL, öffentlicher Schlüssel) stehen in `LicenseConfig` (`mac/Sources/TabyCore/License/License.swift`).

1. Einmalig (in `mac/`): `swift scripts/license-keygen.swift`. Der private Schlüssel landet im Schlüsselbund, ausgegeben wird der öffentliche. Diesen in `LicenseConfig.publicKey` eintragen (ersetzt den Platzhalter) und neu bauen. Privaten Schlüssel sichern, nie ins Repo.
2. Schlüssel ausstellen: `swift scripts/license-issue.swift "Name" "mail@example.com" [Edition]`. Die ausgegebene Zeile geht an den Käufer; er trägt sie unter Einstellungen → Allgemein → Lizenz ein.
3. Kauf-URL in `LicenseConfig.buyURL` eintragen.

Ohne gültige Lizenz nach 14 Tagen: nur ein leiser Hinweis, nichts wird gesperrt.

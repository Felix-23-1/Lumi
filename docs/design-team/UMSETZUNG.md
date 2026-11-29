# Umsetzung "Ruhig" – Übergabe an den Build-Chat

> **Das vollständige Soll (genau wie das Mockup) steht in `MOCKUP-SPEC.md`.** Diese Datei hier beschreibt nur die ersten, schon geschriebenen Schritte.

Stand: ungebaut. Auf dem Mac, auf dem das geschrieben wurde, bricht der Build ab (Plugin `SwiftUIMacros` fehlt in den Command Line Tools), deshalb ist **nichts kompiliert und nichts als Snapshot gesehen**. Vorlage: `docs/design-team/mockups/5-ruhig-flow.html`.

## Bitte prüfen
```
cd mac && ./scripts/verify.sh
swift run TabyChecks --snapshots <ordner> <filter>   # Heute, Chat, Aufgaben, Kalender ansehen
```
Alle Änderungen liegen im Arbeitsordner, nichts ist committet. Vorschlag: pro Phase ein Commit (alles in `mac/Sources/TabyUI`).

## Phasen und Dateien
1. **Theme** (`Views/Components.swift`, `enum Theme`): warmes Weiß (`#F4F1EA`) für Text, gedämpfte Statusfarben, Akzent `#7B9FD4`, Animationen ruhiger (`spring` 0.42/0.86, `snappy` 0.26/0.84, `pop` 0.32/0.62). Reiner Wertetausch.
2. **Reiter-Schienen** (`Shell/IslandView.swift`): `OpenBoardTabs.group(_:)` und eine feine Trennlinie zwischen Gruppen (Tag, Kommunikation, Arbeit, Mehr, Einstellungen) als `.overlay` im `rail`. Struktur bleibt: zwei Schienen links/rechts der Notch, Ziehen, Ausblenden, „Mehr“, Split unverändert. Bewusst **keine** feste linke Seitenspalte wie im Mockup (wäre ein Umbau von Geometrie und Split).
3. **Maskottchen** (`Shell/TabyMascot.swift`): flache blaue Kugel (`MascotSkin.bodyRGB`, linearer Verlauf oben satt, unten heller), kein Glanzpunkt/Randlicht; Augen als weiße schmale Striche (`MascotSkin.eye`, `oval` zeichnet abgerundetes Rechteck), `eyeL/eyeR` 40/60; Blick wandert weit (`lookX*13`, `lookY*8`) und die Augen werden zum Rand schmaler; Körper neigt sich ±4° und rückt 1,5 pt zum Blick. Die Farbfamilie `MascotSkin.rgb` ist unverändert, damit `MascotChecks` (gleiche Helligkeit je Stimmung) und `AgentBot` weiter passen.
4. **Chat und Suche**: `LumiOrb` (Components.swift) und `InputCapsule(orb:)`, im Chat `orb: true`; Suche öffnet jetzt auch mit **⌘K** (`searchButton`, `keyboardShortcut`).

## Mögliche Stolpersteine (nicht geprüft)
- `TabyMascot.swift`: `compact`/`rgb` sind jetzt teilweise ungenutzt (nur Warnungen erwartet). Weiß-Augen auf den Stimmungsfarben (alert/orange, sleepy/grau) auf Kontrast ansehen.
- Gesicht mit Gaze bis ±13/±8: bei Diagonalblick prüfen, dass die Augen nicht aus der Kugel ragen.
- ⌘K im nicht aktivierenden Panel: prüfen, ob das Kürzel ankommt.
- `Theme.tertiary` ist jetzt deckendes Grau (`#8E939C`) statt Weiß-Alpha: auf hellen Kapseln ansehen.

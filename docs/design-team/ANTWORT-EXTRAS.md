# Antworten an den Build-Chat: Extras, Reihenfolge der Reiter, Maskottchen

## 1. Ist das Mockup final und vollständig?
Ja. Maßgeblich sind `docs/design-team/mockups/5-ruhig-flow.html` (Quelle der Wahrheit, Verhalten steht im JS) und `docs/design-team/MOCKUP-SPEC.md` (aus der Datei abgeleitet). Es gibt nichts Neueres. Bei Widerspruch gilt die HTML-Datei. Das Mockup zeigt nur eine Beispielmenge; alles darüber hinaus regeln die Regeln unten. `UMSETZUNG.md` (erste Schritte) ist durch `MOCKUP-SPEC.md` überholt; dort steht "keine feste linke Spalte", das gilt nicht mehr: die Spalte ist Soll.

## 2. Wenn die App MEHR kann als das Mockup
**Grundregel:** Extras bekommen nie neue Farben, Rahmen oder Karten. Nur diese Bausteine aus dem Mockup: Zeile `lrow`, Abschnittskopf `cap`, Eingabefeld `field`, Segment `seg`, Textknopf `link`, Knopf `btn`, Schalter `sw`, runder Knopf `xb`, Toast. Kein doppelter Titel im Inhalt (Titel und Zähler stehen nur im Kopf: Untertitel z. B. `11 Notizen`, `3 ungelesen`). Eine Seite hat höchstens **eine** Segment-Zeile.
- **Anlegen-Feld** (Notiz, Aufgabe, …): immer das `field` (40 hoch, `s2`, Radius 12, Plus-Icon, Platzhalter, Kapsel ⏎) als erstes Element der Seite, wie bei Aufgaben. Bei Liste+Detail: oben in der linken Spalte (280 breit), über den Zeilen.
- **Filter, die sich ausschließen** (Mail: Wichtig / Alle / Newsletter; Aufgaben: Ansichten Heute / Alle / …): ein `seg`. Liste+Detail: über der Liste in der linken Spalte, unter dem Anlegen-Feld. Ein separates "Wichtig"-Fenster entfällt: "Wichtig" ist ein Segment-Wert.
- **Tags / Kennzeichen:** nur Text. In der Zeile als `#tag` in `t3`, 12 pt, am Ende der Metazeile. Tag-Filter: eine waagerecht scrollende Zeile aus Textknöpfen `link` unter dem Segment, aktiver Tag Akzent + 600, kein Chip, kein Rahmen.
- **Aktualisieren** (Mail, Notion, Netzwerk): runder 28-pt-Knopf (`xb`, Symbol arrow.clockwise, Tooltip) ganz rechts in der obersten Zeile der Seite, bzw. neben "Suchen ⌘K" im Kopf; Stand als Text im Untertitel (`Zuletzt aktualisiert 08:55`). Beim Laden dreht das Symbol langsam (1 s), bei reduzierter Bewegung nur Deckkraft.
- **Aufgaben:** Gruppen = `cap`-Köpfe (ÜBERFÄLLIG, HEUTE, SPÄTER, wie Mockup; weitere Gruppierungen aus der "Ansicht" dieselben Köpfe). Stand (Offen / In Bearbeitung / Info fehlt): Text in der Meta + 6-pt-Punkt, Akzent bei "In Bearbeitung", Warnfarbe bei "Info fehlt", bei "Offen" kein Punkt. Fokus: "Jetzt beginnen" als primärer `btn` (28 hoch) rechts in der Zeile bei Hover/Auswahl; läuft ein Fokus, steht ganz oben eine Zeile mit Akzentpunkt, Aufgabentitel und Zeit (tabellarische Ziffern) mit `link` "Pause"/"Beenden". Kein Fokus-Kasten.
- **Notizen:** Liste+Detail wie Mailspalte (Titel 600 wenn "neu/offen", Zeit rechts, Vorschau). Markdown-Editor im Detail ohne Rahmen, Hintergrund `s2` nur beim Fokus (2-pt-Akzentring wie `field`). Notiz an Aufgabe/Termin: Metazeile unter dem Titel (`t3`, 12) mit `link`.
- **Wenn etwas nicht passt:** nicht pro Zeile Knöpfe stapeln. Seltene Aktionen kommen in ein Kontextmenü oder ein `…`-Menü (runder 28-pt-Knopf) rechts im Kopf der Seite. Leerzustand: ein Satz in `t2` (z. B. `Alles erledigt. Gut.`).
- Abstände: Seitenrand 28, Abschnittsabstand 26, Zeilenhöhe 38, in der linken Liste Zeilen mit 8/12 Innenabstand und 2 Abstand dazwischen (wie Mockup).

## 3. Eigene Reihenfolge der Reiter, frei verschiebbar
Geändert (Wunsch des Nutzers, Dezember 2026): Reiter lassen sich frei verschieben, auch in eine andere Gruppe.
- Grundgruppen in fester Reihenfolge: **Tag, Kommunikation, Arbeit, Mehr**, dann eigene Gruppen, **System** immer zuletzt. Ohne eigene Anordnung liegt jeder Reiter in seiner Spec-Gruppe (MOCKUP-SPEC §3.3).
- Geändert (Dezember 2026): Eigene Gruppen lassen sich anlegen („Neue Gruppe“ am Reiter-Rechtsklick oder in Einstellungen → Notch), benennen (Gruppenkopf in den Einstellungen ist ein Textfeld; auch die Grundgruppen lassen sich umbenennen, leer = Standardname) und auflösen (Reiter gehen in ihre Spec-Gruppe zurück). Gespeichert in `tabGroupNames` („N=Name“, eigene ab 5). Gestaltung wie die Grundgruppen: `cap`-Kopf, keine neuen Farben oder Rahmen.
- Einstellungen → Notch: Reiter per Ziehen ordnen (Griff `line.3.horizontal`), `···` als Weg ohne Ziehen (Nach oben/unten, In Gruppe). Keine Pfeil-Knöpfe pro Zeile.
- Ziehen: Ein Reiter, der auf einem anderen Reiter abgelegt wird, steht danach vor ihm und gehört zu dessen Gruppe (z. B. Kalender unter Heute in „Tag“). Auf einem Gruppenkopf abgelegt, wird er der erste Reiter dieser Gruppe.
- Gespeichert wird in `tabOrder` mit Gruppenmarkern (`group:N` vor den Reitern der Gruppe). Ohne Marker (alte Reihenfolgen) und für neue Reiter gilt die Spec-Gruppe. ⌘1…N und Alt+↑/↓ folgen der Reihenfolge der Spalte.
- **System/Einstellungen** bleibt unten und ist nicht verschiebbar; nichts lässt sich nach System ziehen.
- Eine leere Gruppe blendet ihren Kopf aus (und nimmt dann keine Reiter mehr an, bis zurückgesetzt wird).
- Ausblenden (bestehend): Ausgeblendete Reiter verschwinden aus ihrer Gruppe und stehen im Menü-Eintrag `···` (Symbol ellipsis) direkt über „System“; dort auch „Reiter anordnen …“.
- Optionale Reiter (z. B. Mail nur wenn aktiviert) fehlen einfach in ihrer Gruppe.
- Einstellungen → Notch: Ein/Aus der Reiter und „Reiter-Reihenfolge zurücksetzen“ (setzt Reihenfolge und Gruppen auf Standard). Angeordnet wird nur durch Ziehen in der Notch.

## 4. Maskottchen oben abgeschnitten
Im Mockup liegt die Kugel **nicht** in der Spalte, sondern als eigene Ebene über der Insel (`position:absolute`, z-index über der Spalte): offen Treffer 38 × 38 bei x 13 / y 17, gezeichnet 32 pt, die Spalte hat oben 76 pt frei. Die Ebene darf nicht von der Spalte (oder deren Hintergrund/Clip) beschnitten werden. In SwiftUI: Maskottchen als `overlay` auf der Insel oben links statt innerhalb der Spalten-VStack, ohne `clipShape`/`clipped()` auf den Eltern, mit `padding` rundum für Neigung und Augenbewegung.

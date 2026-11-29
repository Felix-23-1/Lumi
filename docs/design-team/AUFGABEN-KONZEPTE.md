# Aufgaben: vier Konzepte für eine ruhigere Seite

Stand: 29. 11. 2026. Mockups in `docs/design-team/mockups/` (auch über `index.html` erreichbar):

| Nr. | Datei | Idee in einem Satz |
|---|---|---|
| 1 | `aufgaben-1-heute.html` | Nur Heute ist offen, Später und Ohne Datum liegen zugeklappt darunter, alle Filter im „…“-Menü. |
| 2 | `aufgaben-2-satz.html` | Ein Feld legt an, sucht und filtert („Angebot morgen 15 Uhr 30 Min #kunde“), darunter nur eine Filterzeile. |
| 3 | `aufgaben-3-detail.html` | Liste links, Details rechts wie in Mail und Notizen; nichts klappt auf. |
| 4 | `aufgaben-4-tasten.html` | Ein Schalter „Ansicht“ mit gespeicherten Ansichten, dazu Tasten und „/“-Befehle. |

Alle vier nutzen nur die Ruhig-Bausteine (Zeile, `cap`, `field`, `seg`, `link`, `btn`, `xb`, Toast) und die Tokens aus `5-ruhig-flow.html`. Das Menü hat die Fläche der ⌘K-Palette (`s3`, Radius 12). Klickbar sind: abhaken mit Ring und Strich plus Rückgängig, Details öffnen, schnell anlegen, Ansicht wechseln, Stand, Priorität, Neu planen, Fokus starten, pausieren und beenden, Heute planen, Rechtsklick-Menü und Ziehen zum Sortieren.

## Ausgangslage

Heute stapeln sich auf der Seite fünf Bedienzeilen, bevor die erste Aufgabe kommt: Feld mit 3 Symbolmenüs, Sonne und „Ansicht“, dann Segment, Tag-Zeile, Kategorie-Zeile und Fokus-Zeile. Bei 560 pt Höhe bleiben so nur 4 bis 6 Aufgaben sichtbar.

**Klicks heute (zum Vergleich):** anlegen mit Datum 3 (Feld, Datumsmenü, Datum), abhaken 1, Fokus 2 (aufklappen, Jetzt beginnen), Stand ändern 3 (aufklappen, Menü, Wert), finden 1 bis 3 (Segment, Tag oder Kategorie) oder scrollen.

---

## Konzept 1 · Heute zuerst

**Idee:** Die Seite beantwortet zuerst die Frage „Was ist heute dran?“. Überfällige Aufgaben stehen mit Warnpunkt oben in Heute, nicht in einer eigenen Gruppe. Alles andere ist zugeklappt.

**Sichtbar:** das Feld mit einem einzigen Kalender-Symbol (Datum, Dauer, Wiederholung in einem Menü), die Fokus-Zeile, wenn ein Fokus läuft, der Kopf „Heute 7“ mit dem Textknopf „Heute planen“ direkt daneben, die Heute-Zeilen, dann „Später 3“ und „Ohne Datum 2“ zugeklappt, jeweils mit einer Vorschau der nächsten Aufgabe. Ganz unten „Erledigt anzeigen“.

**Versteckt:** Gruppieren, Fällig, Stand, Kategorie, Kennzeichen und Quelle liegen im „…“-Menü im Kopf. Ein aktiver Filter erscheint als eine Zeile „Gefiltert: Arbeit ×“. Stand, Priorität, Dauer, Neu planen, Ordner, Kennzeichen und Notiz klappen in der Zeile auf. „Jetzt beginnen“ erscheint beim Überfahren.

| Aufgabe | Klicks |
|---|---|
| Anlegen mit Datum | 1 + Tippen („Zahnarzt morgen 10 Uhr“), oder 3 über das Kalendermenü |
| Abhaken | 1 |
| Fokus starten | 1 (Knopf erscheint beim Überfahren) |
| Stand ändern | 2 (aufklappen, Stand) oder Rechtsklick und Wert |
| Aufgabe finden | 0 für heute; 1 für Später (aufklappen); sonst ⌘K |

**Vorteile:** am ruhigsten, nah an der heutigen Technik (Gruppen und Aufklappen gibt es schon), passt zur Notch: ein kurzer Blick reicht. Mit „Heute planen“ steht der Knopf dort, wo er wirkt.
**Nachteile:** Wer viel in Später arbeitet, klappt öfter auf. Filter sind einen Klick weiter weg als heute.

## Konzept 2 · Ein Satz, ein Filter

**Idee:** Tippen ersetzt Klicken. Das Feld versteht Datum, Uhrzeit, Dauer, Wiederholung, `#kennzeichen`, `@kategorie` und `!`/`!!`/`!!!` als Priorität. Eine Vorschau unter dem Feld zeigt sofort, was erkannt wurde, und dieselbe Eingabe filtert die Liste („Schon vorhanden? 1“). Nur `#kunde` oder `@arbeit` getippt filtert, statt anzulegen.

**Sichtbar:** das Feld ohne Symbole, die Vorschauzeile, eine Filterzeile aus Segment (Heute, Woche, Alle, Erledigt) und rechts dem Textknopf „Filter“ mit den aktiven Filtern als „#kunde ×“, dann die Gruppen. „Heute planen“ ist ein Knopf im Kopf.

**Versteckt:** Gruppieren, Stand, Kategorie, Kennzeichen und Quelle stehen im Menü „Filter“. Beim Aufklappen einer Zeile lässt sich die Aufgabe als Satz ändern („morgen 9 Uhr“ anhängen und ⏎), darunter dieselben Eigenschaften wie in Konzept 1.

| Aufgabe | Klicks |
|---|---|
| Anlegen mit Datum | 0 + Tippen (das Feld hat beim Öffnen den Fokus) |
| Abhaken | 1 |
| Fokus starten | 1 (beim Überfahren) |
| Stand ändern | 2 (aufklappen, Stand) |
| Aufgabe finden | 0 + Tippen im selben Feld |

**Vorteile:** am wenigsten Klicks, eine Zeile weniger als heute, Duplikate fallen beim Anlegen auf. Passt zu einem Assistenten, der ohnehin Sprache versteht (der Satz wird im Code erkannt, nicht vom Modell).
**Nachteile:** Wer die Wörter nicht kennt, sieht weniger Hinweise auf Möglichkeiten; die Vorschauzeile muss das auffangen. Erkennung von Wörtern wie „Mi“ oder „Do“ braucht gute Tests.

## Konzept 3 · Liste und Detail

**Idee:** Wie Mail und Notizen: links eine 268 pt schmale Liste, rechts alle Eigenschaften der gewählten Aufgabe. Ein Klick wählt, nichts verschiebt sich.

**Sichtbar:** links Feld, Segment (Heute, Alle, Erledigt), Fokus-Zeile, Gruppen mit kurzer Meta (Uhrzeit oder Punkt). Rechts Titel (direkt bearbeitbar), Herkunft, „Jetzt beginnen“, dann Fällig mit „Neu planen“, Dauer, Wiederholung, Stand als drei Textknöpfe, Priorität, Ordner, Kennzeichen, bei Notion die Zuordnung des Notion-Stands, darunter die Notiz.

**Versteckt:** Filter und Gruppieren im Symbolknopf im Kopf; Löschen und Kategorie im „…“ des Details und im Rechtsklick-Menü.

| Aufgabe | Klicks |
|---|---|
| Anlegen mit Datum | 1 + Tippen; danach ist die neue Aufgabe rechts gewählt |
| Abhaken | 1 |
| Fokus starten | 2 (wählen, Jetzt beginnen), 1 wenn schon gewählt |
| Stand ändern | 2 (wählen, Stand); ↑↓ wechselt ohne Klick |
| Aufgabe finden | ⌘K oder Segment „Alle“ und scrollen |

**Vorteile:** alle Eigenschaften auf einen Blick, Notizen haben Platz, kein Springen der Liste.
**Nachteile:** 268 pt sind eng, Titel werden gekürzt; in einer 680 pt breiten Insel wirkt die Seite dichter als heute. Für den schnellen Blick in der Notch ist das mehr Fläche, als nötig ist.

## Konzept 4 · Tasten und Ansichten

**Idee:** Ein einziger Schalter „Ansicht ▾ V“ im Kopf ersetzt Segment, Tag-Zeile und Kategorie-Zeile. Er enthält feste Ansichten (Heute, Diese Woche, Alle, Arbeit, Notion-Tickets, Info fehlt, Erledigt, Tasten 1 bis 7), „Aktuelle Ansicht speichern …“ und darunter Gruppieren und alle Filter. Die gewählte Zeile zeigt ihre Tasten.

**Sichtbar:** Feld („/ für Befehle“), Fokus-Zeile, Gruppen, eine leise Tastenleiste am Fuß (J K wählen, X erledigt, F Fokus, S Stand, D neu planen, V Ansicht, / Befehl).

**Versteckt:** Befehle im Feld nach „/“ (Heute planen, Fokus, Stand, Neu planen, Ansicht, Erledigt, Notion, Löschen). Details per ⏎ oder zweitem Klick.

| Aufgabe | Klicks / Tasten |
|---|---|
| Anlegen mit Datum | 0 Klicks: N, Tippen, ⏎ |
| Abhaken | 1 Klick oder X |
| Fokus starten | F |
| Stand ändern | S (wechselt Offen → In Bearbeitung → Info fehlt) |
| Aufgabe finden | V und Ziffer, ⌘K, oder J/K |

**Vorteile:** sehr schnell für Vielnutzer, eigene Ansichten ersetzen das wiederholte Filtern, eine einzige Bedienstelle für alles Filtern.
**Nachteile:** Mit der Maus nicht schneller als Konzept 1; die Tastenleiste ist neue Lernlast. Tasten in einer Notch-Insel brauchen Fokus im Fenster (Systemfrage, am echten Mac prüfen).

---

## Vergleich in Zahlen

| | Heute | 1 Heute zuerst | 2 Ein Satz | 3 Liste+Detail | 4 Tasten |
|---|---|---|---|---|---|
| Bedienzeilen über der Liste | 5 | 1 (Feld) | 2 (Feld, Filterzeile) | 2 (Feld, Segment) | 1 (Feld) |
| Anlegen mit Datum | 3 | 1 | 0 | 1 | 0 |
| Abhaken | 1 | 1 | 1 | 1 | 0 bis 1 |
| Fokus starten | 2 | 1 | 1 | 1 bis 2 | 0 |
| Stand ändern | 3 | 2 | 2 | 2 | 0 |
| Finden | 1 bis 3 | 0 bis 1 | 0 | 1 | 0 bis 1 |
| Sichtbare Aufgaben ohne Scrollen | 4 bis 6 | 9 bis 10 | 8 bis 9 | 9 (links) | 10 |

## Empfehlung

**Konzept 1 „Heute zuerst“ als Grundlage, mit dem Satz-Verständnis aus Konzept 2 und den Tasten aus Konzept 4 als stille Extras.**

Warum:
- Die Notch ist ein Ort für den kurzen Blick. Konzept 1 zeigt beim Öffnen genau die Aufgaben von heute und sonst fast nichts, und es spart die meisten Bedienzeilen (5 → 1).
- Das Feld versteht schon in Konzept 1 Sätze („morgen 10 Uhr 15 Min“). Die Vorschauzeile aus Konzept 2 („⏎ anlegen: Angebot · Morgen 15:00 · 30 Min“) sollte übernommen werden, weil sie zeigt, was erkannt wurde; dann darf das Kalender-Symbol bleiben, muss aber nicht benutzt werden.
- Die Tasten aus Konzept 4 (X, F, S, ⏎, ⌫) kosten keinen Platz und helfen Vielnutzern; die Tastenleiste am Fuß lassen wir weg.
- Der Umbau ist klein: Gruppen, Aufklappen und Menüs gibt es schon. Es fallen Zeilen weg, es kommt keine neue Struktur dazu. Konzept 3 würde die Seite grundsätzlich umbauen und ist in 680 pt Breite zu eng.

## Alles bleibt erreichbar

| Fähigkeit | 1 Heute zuerst | 2 Ein Satz | 3 Liste+Detail | 4 Tasten |
|---|---|---|---|---|
| Anlegen mit Dauer, Wiederholung, Datum | Satz im Feld oder Kalendermenü im Feld | Satz im Feld mit Vorschau | Satz im Feld, dann rechts ändern | Satz im Feld |
| Stand (Offen / In Bearbeitung / Info fehlt) | Zeile aufklappen, Rechtsklick | Zeile aufklappen, Rechtsklick, Filter | Detail rechts, Rechtsklick | Taste S, Details, Rechtsklick, `/stand` |
| Priorität | aufklappen, Rechtsklick | `!`/`!!`/`!!!` im Satz, aufklappen | Detail rechts | Taste P, Details, Rechtsklick |
| Kennzeichen und Kategorien/Ordner | aufklappen („Ordner“, „+ Kennzeichen“), Filter im „…“ | `#tag`, `@kategorie`, Menü „Filter“ | Detail rechts, Filter im Kopf | Ansicht-Menü, Details |
| Notizen | aufgeklappte Zeile | aufgeklappte Zeile | Detail rechts | Details (⏎) |
| Jetzt beginnen, Pause, Beenden | Knopf beim Überfahren; Fokus-Zeile oben | wie 1 | Detail rechts; Fokus-Zeile links | Taste F, `/fokus`; Fokus-Zeile |
| Heute planen | Textknopf neben „Heute“ | Knopf im Kopf | Knopf im Kopf | Taste H, `/heute planen` |
| Neu planen | aufklappen, Rechtsklick | aufklappen, Satz ändern | Detail rechts | Taste D, `/neu planen` |
| Bearbeiten, Löschen, Rückgängig | aufklappen, Rechtsklick; Toast mit Rückgängig | dazu Satz ändern | Titel direkt, „…“, ⌫ | ⏎, ⌫, Toast |
| Abhak-Animation | Ring und Strich, Zeile faltet sich zusammen (alle vier gleich) | ← | ← | ← |
| Notion und Apple Erinnerungen, Notion-Stand-Zuordnung | Quelle in der Meta; „Quelle“ in den Eigenschaften mit „Zuordnung“ | wie 1 | Detail rechts | wie 1 |
| Quellen-Filter | „…“-Menü › Quelle | Menü „Filter“ | Filter im Kopf | Ansicht-Menü, Ansicht „Notion-Tickets“ |
| Erledigt und archiviert | „Erledigt anzeigen“ unten, „…“-Menü | Segment „Erledigt“ | Segment „Erledigt“ | Ansicht „Erledigt“ (Taste 7) |
| Gruppieren (Fälligkeit, Kategorie, Stand, Kennzeichen, Keine) | „…“-Menü | Menü „Filter“ | Filter im Kopf | Ansicht-Menü |
| Filter (Quelle, Fällig, Stand, Tag) | „…“-Menü, Zeile „Gefiltert: …“ | Segment + Menü „Filter“ + `#tag` | Segment + Filter im Kopf | Ansicht-Menü, gespeicherte Ansichten |
| Ziehen zum Sortieren | ja; zwischen Gruppen wird neu geplant (alle vier gleich) | ← | ← | ← |
| Kontextmenü | Rechtsklick auf jede Zeile (alle vier gleich) | ← | ← | ← |

## Offen und im Mockup nur angedeutet

- Datum frei wählen, neue Kategorie und neues Kennzeichen zeigen im Mockup nur einen Hinweis.
- ⌘K zeigt im Mockup nur einen Hinweis; gemeint ist die bestehende Palette.
- Ob Tasten in der Notch-Insel ankommen, ohne den Fokus anderer Apps zu stören, muss am echten Mac geprüft werden.

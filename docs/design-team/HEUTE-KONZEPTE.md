# Heute – vier ruhige Aufbauten

Stand: 29. November. Grundlage: Rückmeldung zur heutigen Heute-Seite (alles in einem Block, „Was jetzt?“ und Tagesplan unnötig).
Mockups: `mockups/heute-1-zeitfluss.html`, `heute-2-spalten.html`, `heute-3-zeitleiste.html`, `heute-4-eins.html` (auch in `mockups/index.html`).
Alle vier nutzen nur die Ruhig-Bausteine (Zeile, Abschnittskopf, Segment-freie Textknöpfe, Kapselknopf, runder Knopf, Toast). Keine Karten, keine neuen Farben.

Gemeinsam für alle vier:
- Kopf (76 pt): „Heute“, Datum, rechts `···`, „Suchen ⌘K“, Schließen. Das `···`-Menü enthält die seltenen Dinge: Meeting mitschreiben (ohne Termin), Briefing erneut anhören / neu erstellen, Aufgabe anlegen, Arbeitszeiten ändern, Feierabend jetzt, Kalender auswählen.
- Oben immer: Gruß (26 pt) und Zusammenfassung (`t2`, ein Satz).
- Arbeitszeit-Zeile: 6-pt-Punkt plus Text, z. B. „Arbeitszeit 9:00–17:30 · noch 4 Std. 50 Min“ (am Wochenende: „Wochenende · Arbeit hat frei bis Montag, 9:00“).
- Briefing ist **eine** Zeile: runder Knopf Vorlesen/Pause, „Briefing“ + erster Satz, Laufzeit, Textknopf „Gelesen“. Nach „Gelesen“ verschwindet die Zeile; erneut hören über `···`.
- Laufender Fokus und laufende Mitschrift sind je eine Zeile mit Punkt, Titel, Zeit (tabellarische Ziffern) und „Pause“/„Beenden“. Kein Kasten.
- Aufgaben haben den Abhak-Ring; beim Darüberfahren erscheint „Fokus · 25 Min“ rechts in der Zeile.
- „Mitschreiben“ steht als Textknopf am nächsten (oder laufenden) Meeting.
- Leerer Tag (Schalter „Leerer Tag“ über der Insel): ein Satz „Alles frei für heute“ plus „Aufgabe anlegen“ und „Lumi fragen“. Der alte Tipp „… dann plant Lumi sie in freie Zeiten“ entfällt, weil Lumi nicht mehr plant.

---

## 1 · Zeitfluss (`heute-1-zeitfluss.html`)
**Idee:** Der Tag als drei Zeitabschnitte. Man liest von oben nach unten, was jetzt dran ist, was bis zum nächsten Termin kommt und was später folgt.

**Reihenfolge:**
1. Gruß, Zusammenfassung, Arbeitszeit
2. JETZT: laufender Fokus/Mitschrift oder „Fokuszeit ohne Ablenkung“ mit „Fokus starten · 25 Min“, Briefing-Zeile, überfällige Aufgaben (Warnpunkt)
3. ALS NÄCHSTES: alles mit Uhrzeit bis einschließlich zum nächsten Termin (mit „Mitschreiben“)
4. SPÄTER HEUTE: restliche Termine und Aufgaben nach Uhrzeit, Aufgaben ohne Uhrzeit am Ende
5. VORBEI (zugeklappt): vergangene Termine

**Versteckt:** vergangene Termine (zugeklappt), seltene Aktionen im `···`.

**Pro:** beantwortet „Was jetzt?“ ohne eigenen Knopf; klare Gruppen mit gleichem Zeilenraster; Überfälliges ist sichtbar, aber nicht laut; wächst gut mit mehr Daten.
**Contra:** Termine und Aufgaben stehen gemischt (Termine erkennbar am kurzen Strich statt am Ring); bei sehr vollen Tagen wird „Später heute“ lang.

## 2 · Zwei Spalten (`heute-2-spalten.html`)
**Idee:** Ein schmaler Kopfstreifen für den Zustand, darunter zwei getrennte ruhige Listen. Nah an der jetzigen Seite und an MOCKUP-SPEC, aber sortiert.

**Reihenfolge:**
1. Gruß, Zusammenfassung
2. Streifen: Arbeitszeit links, „Fokus starten · 25 Min“ rechts
3. Fokus-/Mitschrift-Zeile (wenn aktiv), Briefing-Zeile
4. Links: ÜBERFÄLLIG (nur wenn vorhanden), AUFGABEN · rechts: TERMINE (Zeit, Titel, „in 1 Std. 20 Min“; unter dem nächsten Meeting „Mitschreiben“)

**Versteckt:** Ort und Dauer der Termine (schmale Spalte zeigt nur Countdown oder Dauer), seltene Aktionen im `···`.

**Pro:** vertraut, geringer Umbau; Aufgaben und Termine sauber getrennt; alles auf einen Blick ohne Scrollen.
**Contra:** schmale Spalten kürzen lange Titel; der zeitliche Zusammenhang (Aufgabe vor dem Termin) ist nicht sichtbar; zwei Spalten mit unterschiedlicher Länge wirken bei vielen Einträgen unruhig.

## 3 · Zeitleiste (`heute-3-zeitleiste.html`)
**Idee:** Eine einzige Liste nach Uhrzeit, gerahmt von der eigenen Arbeitszeit (Arbeitsbeginn … Feierabend). Eine Jetzt-Linie zeigt die Stelle im Tag und trägt den Fokus. Passt zur Haltung „ich plane meinen Tag selbst“.

**Reihenfolge:**
1. Gruß, Zusammenfassung, Arbeitszeit
2. Briefing-Zeile
3. ÜBERFÄLLIG (wenn vorhanden)
4. ABLAUF: 9:00 Arbeitsbeginn · Termine und Aufgaben mit Uhrzeit · JETZT-Linie mit Fokus · … · 17:30 Feierabend (Vergangenes gedimmt)
5. OHNE UHRZEIT: Aufgaben ohne Zeit

**Versteckt:** nichts Wichtiges; seltene Aktionen im `···`.

**Pro:** stärkster Zeitbezug, Arbeitszeit ist sichtbar statt nur Text; man sieht Lücken und plant selbst; leerer Tag zeigt trotzdem den Rahmen.
**Contra:** Aufgaben ohne Uhrzeit landen in einem zweiten Block; längste Seite (scrollt bei vollem Tag); die Arbeitszeit steht doppelt (Zeile oben und Rahmen).

## 4 · Eine Sache (`heute-4-eins.html`)
**Idee:** Nur das Nächste groß. Eine Aufgabe als „Jetzt“ mit Fokus-Knopf, darunter der nächste Termin. Alles andere liegt einen Klick entfernt.

**Reihenfolge:**
1. Gruß, Zusammenfassung, Arbeitszeit
2. Briefing-Zeile (und Mitschrift-Zeile, wenn aktiv)
3. JETZT: eine Aufgabe groß (20 pt), Abhak-Ring, Meta, „Fokus starten · 25 Min“ und „Andere Aufgabe“; läuft der Fokus, steht hier die große Zeit mit Pause/Beenden
4. ALS NÄCHSTES: der nächste Termin mit „Mitschreiben“
5. Textknöpfe „Aufgaben 4 · Termine 3 · Überfällig 1“, die jeweils die Liste darunter aufklappen

**Versteckt:** alle Listen (ein Klick), seltene Aktionen im `···`.

**Pro:** am ruhigsten; klare Handlung; gut für kurze Blicke in die Notch.
**Contra:** Lumi wählt die „Jetzt“-Aufgabe (einfache Regel: früheste Uhrzeit, sonst Reihenfolge) – das ist ein Rest von „Lumi plant für dich“; Überblick über den Tag kostet Klicks.

---

## Empfehlung
**Konzept 1 · Zeitfluss.** Es löst alle drei Punkte der Rückmeldung zugleich: „Was jetzt?“ wird überflüssig, weil der Abschnitt JETZT die Frage beantwortet; es plant nichts, sondern ordnet nur nach den Uhrzeiten, die der Nutzer selbst gesetzt hat; und aus einem Block werden drei klar benannte Abschnitte mit gleichem Zeilenraster.
Übernehmen aus Konzept 3: am Ende von „Später heute“ eine leise Feierabend-Zeile (`17:30 Feierabend`), damit die Arbeitszeit spürbar wird.
Ausweichlösung bei wenig Umbauzeit: Konzept 2 (kleinster Schritt von heute).

## Wo jedes beibehaltene Element liegt

| Element | 1 Zeitfluss | 2 Zwei Spalten | 3 Zeitleiste | 4 Eine Sache |
|---|---|---|---|---|
| Gruß + Zusammenfassung | oben | oben | oben | oben |
| Arbeitszeit / freier Tag | Zeile unter dem Gruß | Streifen links | Zeile unter dem Gruß + Rahmen im Ablauf | Zeile unter dem Gruß |
| Fokus starten (25 Min) | JETZT, erste Zeile | Streifen rechts | an der Jetzt-Linie | im JETZT-Block (zur Aufgabe); leerer Tag: unter dem Leerzustand |
| Laufender Fokus | JETZT, erste Zeile | unter dem Streifen | an der Jetzt-Linie | große Zeit im JETZT-Block |
| Briefing vorlesen / Pause / Gelesen | JETZT | unter dem Streifen | über dem Ablauf | unter dem Gruß |
| Meeting mitschreiben | am nächsten Meeting + `···` | unter dem nächsten Meeting + `···` | am nächsten Meeting + `···` | ALS NÄCHSTES + `···` |
| Nächstes Meeting | ALS NÄCHSTES | TERMINE, Akzentpunkt mit Countdown | im Ablauf mit Countdown | ALS NÄCHSTES |
| Aufgaben heute, abhaken | Als Nächstes / Später heute | AUFGABEN | Ablauf + Ohne Uhrzeit | JETZT + Liste „Aufgaben“ |
| Termine heute | Als Nächstes / Später heute / Vorbei | TERMINE | Ablauf | Liste „Termine“ |
| Überfällig | JETZT, Warnpunkt | ÜBERFÄLLIG über Aufgaben | ÜBERFÄLLIG über Ablauf | Liste „Überfällig“ mit Warnpunkt |
| Leerzustand + Aufgabe anlegen / Lumi fragen | unter JETZT | unter dem Streifen | unter dem Ablauf | an Stelle von JETZT |
| `···`-Menü | Kopf | Kopf | Kopf | Kopf |

**Entfernt:** „Was jetzt?“ gibt es in keinem Konzept mehr. Der Tagesplan (Segment „Heute | Tagesplan“ und die automatische Planung) ist überall weg; damit hat die Seite auch kein Segment mehr. Der Play/Pause-Knopf, der bisher neben dem Segment stand, sitzt jetzt direkt in der Briefing-Zeile.

---

## Version b (3b Zeitleiste, 4b Eine Sache)
Neue Dateien `mockups/heute-3b-zeitleiste.html` und `mockups/heute-4b-eins.html`; die alten bleiben.
- **Briefing nur einmal am Tag:** Die Zeile erscheint nur morgens, solange es noch nicht gehört wurde. Nach dem Vorlesen bis zum Ende oder nach „Gelesen“ ist sie für den Rest des Tages weg, auch aus dem `···`-Menü. Standard ist der Mittagszustand ohne Briefing; der Schalter „Briefing schon gehört“ über der Insel zeigt den Morgenzustand.
- **Fokus leise:** Statt der gefüllten Akzentkapsel gibt es den Textknopf „Fokus 25 Min“ (`t2`, kleines Timer-Symbol). In 3b steht er rechts an der Jetzt-Linie, in 4b unter der Jetzt-Aufgabe. Der laufende Fokus ist eine ruhige Zeile (Punkt ohne Pulsieren, Zeit, Pause, Beenden). Der Hover-Knopf in Aufgabenzeilen ist ebenfalls nur Text.
- **Voller Tag um 11:20:** 6 Termine plus ein ganztägiger (Geburtstag Lena), darunter ein vergangener (Standup), zwei direkt hintereinander (1:1 mit Jonas, danach der Kundentermin Müller mit Teams-Link und „Mitschreiben“). Dazu 8 Aufgaben: 2 überfällig, 3 mit Uhrzeit, 3 ohne, 1 erledigt.
- 3b: Ganztägiges steht oben im Ablauf, „17:30 Feierabend“ schließt ihn ab. 4b: Unter JETZT stehen der laufende und der nächste Termin; „Aufgaben 5 · Termine 7 · Überfällig 2“ öffnen die vollen Listen.

## Version 3c (Zeitleiste, ruhiger) – Wahl des Nutzers, leiser gemacht
Neue Datei `mockups/heute-3c-zeitleiste.html`; 3b bleibt. Gleiche Daten und Schalter.
- Kopf: Gruß plus **eine** Zeile, „Noch 5 Termine und 7 Aufgaben · 6 Std. 10 Min bis Feierabend“. Die eigene Arbeitszeit-Zeile entfällt.
- Überfällig: eine leise Zeile „● 2 überfällig ›“, aufklappbar. Vergangenes (Arbeitsbeginn, Standup): eine Zeile „Vorbei · 1 ›“. Die Liste beginnt dadurch nahe bei jetzt.
- Keine Abschnittsköpfe im Ablauf, nur „Ohne Uhrzeit“. Zeiten tabellarisch in `t3`; Akzent nur an der Jetzt-Linie.
- Termine ohne Strich, nur ein 6-pt-Punkt in `t3`; Aufgaben haben den Ring. Ort und Countdown nur beim laufenden und nächsten Termin. Dauer, „Fokus“ (Aufgabe) und „Mitschreiben“ (laufendes/nächstes Meeting) erscheinen beim Darüberfahren oder Tastaturfokus.
- Zeilen 42 hoch, mehr Abstand. Fokus bleibt der leise Link „Fokus 25 Min“ an der Jetzt-Linie; Briefing nur im Morgenzustand; `···` unverändert.

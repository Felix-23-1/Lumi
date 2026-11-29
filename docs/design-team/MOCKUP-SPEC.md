# Lumi "Ruhig" – Bauanleitung (Soll-Zustand = Mockup)

**Quelle der Wahrheit:** `docs/design-team/mockups/5-ruhig-flow.html` (im Browser öffnen: `cd docs/design-team/mockups && python3 -m http.server 8765`, dann `http://127.0.0.1:8765/5-ruhig-flow.html`). Bei jedem Zweifel gilt das Mockup, nicht diese Beschreibung. Alle Maße in pt = CSS-px des Mockups.
Nicht Teil der App (nur Mockup-Bühne): Desktop-Hintergrund, Menüleiste, Dock, Knopfleiste unten links ("Flow ansehen", "Hell"), Infofeld unten rechts, Mauszeiger-Punkt `.ptr`, Untertitel `.fcap`, Tooltip-Bühne.
Erste Umsetzungsschritte (Theme, Maskottchen-Look, Trennlinien, Chat-Kugel, ⌘K) stehen in `UMSETZUNG.md`. **Dieses Dokument beschreibt das ganze Ziel**, auch was dort bewusst noch nicht gebaut wurde (feste linke Seitenspalte).

---
## 1. Designprinzipien
- Eine Akzentfarbe (gedämpftes Blau). Alles andere neutral. Status nur über Text und kleinen Punkt (6 pt). Keine bunten Chips, kein Glow, keine Stimmungseffekte auf der Insel.
- Nur zwei Schriftgewichte: 400 und 600. Schrift: System (SF Pro).
- Eine Bewegungsfamilie: Dauern **180 / 320 / 520 ms**, Easing `cubic-bezier(.22,.7,.2,1)` ("ease"); Feder `cubic-bezier(.34,1.14,.5,1)` nur beim Öffnen/Schließen der Insel.
- Das Maskottchen ist der einzige kräftige Farbpunkt.
- Kein Feature fällt weg (Projektregel): alles, was die App heute kann, bleibt erreichbar.

## 2. Tokens
| Token | Dunkel | Hell |
|---|---|---|
| Insel offen (`--isl`) | `#050506` | `#FBFBFC` |
| Fläche 1 `s1` | `#101114` | `#FFFFFF` |
| Fläche 2 `s2` (Zeilen-Hover, Kapseln, aktive Reiter) | `#17181C` | `#F0F1F4` |
| Fläche 3 `s3` (Hover auf s2, Palette, Toast, Schalter aus) | `#202228` | `#E4E6EB` |
| Text | `#F4F1EA` | `#16181D` |
| Text 2 (`t2`) | `#B4B8C0` | `#4A4F59` |
| Text 3 (`t3`, Metadaten, Platzhalter) | `#8E939C` | `#636874` |
| Akzent | `#7EA6E8` | `#2F5FB8` |
| Text auf Akzent | `#0B0C0E` | `#FFFFFF` |
| Warnpunkt | `#D9958B` | `#B4584D` |
| Haarlinie | weiß 8 % | schwarz 8 % |
Geschlossene Notch ist immer `#000`, auch im Hell-Modus. Fokusring: 2 pt Akzent, 2 pt Abstand, Radius 6.
Radien: Insel offen unten 26, geschlossen unten 12; Zeilen/Reiter 8; Kapseln und Pillen 999; Eingabefeld 12; Palette 14; Toast 12; Avatar-Bubble Nutzer 14.
Schatten Insel offen: Haarlinie + `0 24 60 schwarz 45 %` + `0 8 20 schwarz 30 %`.
Typo: Seitentitel 600 17/24 · Lead (Heute) 400 26/32, Laufweite -0,2 · Fließtext 400 13/20 · Meta 400 12 · Abschnittskopf ("cap") 600 11/16 UPPERCASE Laufweite +0,5, `t3` · Tastenkürzel-Kapsel 600 10, Rahmen Haarlinie, Radius 4.

## 3. Insel
### 3.1 Geschlossen (Notch)
- 340 × 32, Hintergrund `#000`, unten Radius 12, Haarlinie 1 pt. Hover: Breite 352.
- Links Maskottchen (26 pt gezeichnet, Treffer 34 × 34, Position x 5 / y -1). Mitte: wechselnder Text (12 pt, `#E8E6E1`), alle 6 s Überblenden (320 ms Fade + 5 pt Hochgleiten): `14° · Sonnig in Bonn` → `Zahnarzt 11:00 · in 25 Min` → `N Aufgaben offen`. Rechts Zahl offener Aufgaben (600 12, tabellarische Ziffern, 14 pt vom Rand).
- Klick/Enter/Leertaste öffnet.
### 3.2 Offen
- **800 × 680**, Radius unten 26, Hintergrund `--isl`. Öffnen: Breite/Höhe 520 ms mit Feder, Radius 520 ms ease; Inhalt blendet nach 80 ms in 180 ms ein; das Geschlossen-Layout blendet in 120 ms aus. Schließen: umgekehrt, Esc, Klick außerhalb, Chevron-Knopf.
- Maskottchen wandert beim Öffnen mit Feder nach links oben: 38 × 38 Treffer, Position x 13 / y 17, gezeichnet 32 pt.
- Bei zu kleinem Fenster: die ganze Insel skaliert `min(1, (Breite-32)/800, (Höhe-24)/680)` (Ursprung oben Mitte); nichts darf abgeschnitten werden.
### 3.3 Aufbau offen
```
┌ Seitenspalte 64 (hover: 208) ┬ Hauptbereich ───────────────────────────┐
│ (oben 76 pt frei: Kugel)      │ Kopf 76 pt: Titel+Untertitel | Suchen ⌘K │ ✕/˄
│ Gruppen + Reiter              │ Seite (scrollt), Innenabstand 28/4/28/36 │
│ … push …  System/Einstellungen│                                           │
└───────────────────────────────┴───────────────────────────────────────────┘
```
**Seitenspalte** (`rail`): 64 breit, Innenabstand 76 oben / 12 seitlich / 24 unten, Hintergrund `--isl`. **Bei Hover oder Tastaturfokus** wächst sie in 320 ms auf **208** (Hintergrund `s1`, Schatten rechts), Beschriftungen blenden in 180 ms ein; Seite bleibt an ihrer Stelle (Spalte überlagert, schiebt den Inhalt nicht).
- Gruppen (Kopfzeile 24 hoch, 600 11 UPPERCASE `t3`; eingeklappt nur eine 14 pt lange Haarlinie bei x 25, ausgeklappt der Gruppenname): **Tag** (Heute, Chat) · **Kommunikation** (Nachrichten, Mail, Agenten) · **Arbeit** (Aufgaben, Notizen, Kalender) · **Mehr** (Musik, Mods, Netzwerk, Notion) · Abstand (`push`) · **System** (Einstellungen). Gesamt **13 Reiter**.
- Reiter: 34 hoch, Radius 8, Icon 16 pt (Kontur 1,5, runde Enden), Abstand Icon–Text 12, Innenabstand 12, Text `t2`; Hover Text `text`. Aktiv: Icon Akzent, Text `text` + 600.
- **Aktiv-Indikator:** ein 34 hohes Rechteck (Radius 8, `s2`; ausgeklappt `s3`) mit 2 pt breitem Akzentbalken links (8 pt Inset oben/unten), gleitet per `translateY` in 320 ms ease zum aktiven Reiter.
- Icons (SF-Symbole-Entsprechung): Heute sun.max · Chat bubble.left · Nachrichten paperplane · Mail envelope · Agenten cpu/Roboter · Aufgaben checkmark.circle · Notizen note.text · Kalender calendar · Musik music.note · Mods puzzlepiece · Netzwerk wifi · Notion Quadrat mit N · Einstellungen slider.horizontal.3.
- Aufmerksamkeitspunkt (wie heute `needsAttention`): 6 pt Akzentpunkt oben rechts am Icon (Agenten wartet, Mail/Nachrichten antworten, Update am Zahnrad).
**Kopf (76 pt):** links Titel (600 17) + darunter Untertitel (12, `t3`); beim Seitenwechsel blendet er in 180 ms mit 4 pt Hochgleiten neu ein. Rechts: Pille "Suchen ⌘K" (28 hoch, `s2`, Hover `s3`) und runder 28-pt-Knopf mit Chevron-nach-oben (schließt).
Untertitel je Seite: Heute `Samstag, 28. November` · Chat `Frag Lumi – sie sagt, was sie getan hat` · Nachrichten `N ungelesen` · Mail `N ungelesen` · Agenten `1 wartet auf dich` · Aufgaben `N offen` · Notizen `N Notizen` · Kalender `Heute, 4 Termine` · Musik `Läuft auf diesem Mac` · Mods `2 aktiv` · Netzwerk `Verbunden` · Notion `Zuletzt synchronisiert 08:55` · Einstellungen `Darstellung und Verhalten`.

## 4. Seitenwechsel und Einblendung
- Neue Seite: 320 ms ease, von `translateY(±8 · Richtung)` + Fade; alte Seite 180 ms zu `translateY(∓8)` + Fade, dann entfernt. Richtung = Reihenfolge in der Spalte (nach unten = +1).
- Beim ersten Öffnen: jedes Element der Seite ("Stagger") 320 ms `translateY(12) → 0` + Fade, Verzögerung `160 ms + 30 ms × Index`.
- Alt+↑/↓ wechselt zyklisch die Seite (Reihenfolge der Spalte inkl. Einstellungen). Esc schließt in Schichten: Flow/Zuhören → Palette → Insel.

## 5. Bausteine
**Listenzeile** (`lrow`): min. 38 hoch, Innenabstand 10 (ragt per -10 Außenrand über die Textkante), Radius 8, Hover `s2` in 180 ms; Titel einzeilig mit Auslassung; Meta rechts 12 pt `t3`, max. 45 % Breite, rechtsbündig. Meta-Punkt 6 pt Akzent vor dem Text; Warnung = Punkt in Warnfarbe.
**Aufgabenzeile:** vorne Ring-Knopf 22 pt (Ring 20, Kontur `#646A74` 1,5; Hover Kontur Akzent). Abhaken: 1. Ring zeichnet sich in Akzent (Strichversatz 320 ms), 2. Haken zeichnet sich (180 ms, Verzögerung 200 ms), 3. Text bekommt eine Durchstreichlinie von links nach rechts (320 ms, +120 ms) und färbt sich `t3`, Meta 50 % Deckkraft, 4. nach 620 ms faltet die Zeile auf Höhe 0 + Fade (320 ms), die übrigen Zeilen gleiten nach, 5. nach 1000 ms Toast `Erledigt: <Titel>` mit "Rückgängig" (3,4 s). Das Maskottchen reagiert mit "freut sich" (1,2 s) und Nicken.
**Eingabefeld** (`field`): 40 hoch, Radius 12, `s2`, Innenabstand 14/8, Icon 16 + Textfeld + Tastenkapsel (⏎); Fokus: 2 pt Akzentring (180 ms).
**Knöpfe:** 28 hoch, Pille, `s2` (Hover `s3`), 600 12, Druck `scale(.97)`; primär: Akzent mit `Text auf Akzent`, Hover 8 % heller. Textknopf "link": Akzent, 600 12, Hover `s2`.
**Schalter:** 34 × 20 Pille, aus `s3`, an Akzent, weißer Knopf 16 pt, 320 ms Verschiebung 14 pt. **Segment:** Pille `s2`, Segmente 24 hoch, aktiv `s3` + 600.
**Fortschrittsbalken:** 3 hoch, `s3`, Füllung Akzent. **Toast:** unten Mitte 18 pt über Rand, `s3`, Radius 12, Schatten, 320 ms Fade + 6 pt.
**Liste + Detail** (Notizen, Mail, Nachrichten): zwei Spalten, links 280 breit (Zeilen: Absender/Titel 600 wenn ungelesen sonst 400 mit Akzentpunkt vor ungelesenen, Zeit rechts 11 pt `t3`, darunter Vorschau 12 pt `t3`), Abstand 32, rechts Detail (Titel 600 17, Meta 12 `t3`, Absätze `t2`, max. 440 breit, Knöpfe unten). Auswahl wechselt Detail in 180 ms mit 6 pt Hochgleiten; Auswahl markiert gelesen.

## 6. Seiten (Inhalt wie im Mockup, Beispieldaten sind Platzhalter für echte Daten)
1. **Heute:** Lead `Guten Morgen.` (26), darunter `Drei Termine und N offene Aufgaben. Als Nächstes: Zahnarzt um 11:00.` (`t2`, max. 520). Zwei Spalten (Verhältnis 1,15 : 1, Abstand 48, oben 28): links "AUFGABEN" (bis 4 offene, nicht "Später"; leer: `Alles erledigt. Gut.`), rechts "TERMINE" (Zeit 46 breit tabellarisch, Titel, Dauer).
2. **Chat:** siehe 7.
3. **Nachrichten / Mail / Notizen:** Liste + Detail. Mail-Detailknöpfe `Antwort entwerfen` (primär) und `Als Aufgabe merken`; Notiz: `Bearbeiten`.
4. **Agenten:** Abschnitte "Wartet auf dich" (Status-Punkt, Text `Code-Agent möchte „bericht.md“ ändern`, Links `Zulassen`/`Ablehnen`), "Läuft" (Zeile + Fortschrittsbalken), "Fertig" (grauer Punkt).
5. **Aufgaben:** Eingabefeld `Neue Aufgabe …` (⏎ legt an, Toast `Aufgabe angelegt: …`), Gruppen "Überfällig", "Heute", "Später" als Abschnittsköpfe mit Zeilen.
6. **Kalender:** Abschnitt "HEUTE" mit Zeit + Titel + Meta (Warnpunkt bei Konflikt); darunter Satz `Design-Review und Kundencall überschneiden sich ab 14:30. Lumi hat das im Code geprüft, nichts wurde verschoben.`; Knöpfe `Review auf 15:30` (primär) und `Ignorieren`. (Konflikt-Prüfung bleibt Code, nicht Modell.)
7. **Musik:** Cover 108 (Radius 16), "LÄUFT GERADE", Titel 600 17, Künstler `t2`, Balken max. 360, Tasten ⏮ ❚❚/▶ ⏭ (36 pt rund), darunter "ALS NÄCHSTES" Liste.
8. **Mods:** "INSTALLIERT" mit Zeilen (Name, Beschreibung 12 `t3`, Schalter); Knopf `Bibliothek durchsuchen`.
9. **Netzwerk:** "DIESER MAC" (WLAN, Latenz, VPN – Status-Punkt, Wert rechts), "GERÄTE IM NETZ".
10. **Notion:** "QUELLEN" (Status-Punkt, Name, Stand), "ZULETZT GEÄNDERT".
11. **Einstellungen:** Zeilen mit Segment/Schalter: Darstellung (Dunkel/Hell), Bewegung (System/Reduziert), Hinweise von Lumi (Schalter), darunter "TASTATUR": Suche und Befehle ⌘K · Seite wechseln Alt ↑ ↓ · Zurück, schließen Esc.
(Wo die App mehr kann als das Mockup, bleibt der bestehende Inhalt; er bekommt nur die Tokens, Zeilen-/Kopf-/Abstandsstile von oben.)

## 7. Chat
- Verlauf: Spalte, Abstand 16, scrollt sanft nach unten. Nutzer-Nachricht rechtsbündig, max. 70 %, `s2`, Radius 14, Innenabstand 8/14. Lumi-Nachricht links: Kugel 22 pt + Text (max. 560, Farbe `text`), optional darunter Zusatzzeile 12 pt `t3` (z. B. `Geprüft im Code, nichts geändert.`). Neue Nachrichten: 320 ms Fade + 8 pt Hochgleiten.
- Antwort-Ablauf: nach 280 ms erscheinen drei Tipp-Punkte (5 pt, `t3`, 1,3 s Wellen), nach 1,1 s ersetzt Streaming die Punkte: Wort für Wort (alle ~42 ms, jedes Wort 180 ms Fade), danach die Zusatzzeile. Danach Maskottchen "freut sich".
- **Eingabe als Pille:** 54 hoch, Radius 999, Hintergrund `rgba(58,58,60,.85)` mit Blur 14, Schatten `0 8 24 schwarz 28 %` (hell: weiß, Haarlinie, Schatten blau-grau 10 %), Innenabstand 10 links/12 rechts, Abstand 12: Kugel 32 pt (atmet) · Textfeld 14 pt, Platzhalter `Frag Lumi ...` in `#9A9A9E` · Kapsel ⏎ · runder Senden-Knopf 28 (grau `s3`, mit Text Akzent). Während Lumi antwortet: Kugel in "denkt". Fokus: 2 pt Akzentring. Mikrofon-/Gespräch-/Skill-Knöpfe der heutigen App bleiben (rechts in der Pille).

## 8. Suche / Befehle (⌘K)
- Öffnen: ⌘K oder Pille "Suchen ⌘K"; bei geschlossener Insel öffnet sie die Insel und danach die Palette (nach 380 ms).
- Overlay: schwarz 42 % (180 ms Fade). Palette 540 breit, oben 76, mittig, `s3`, Radius 14, Schatten `0 24 64 schwarz 55 %` + Haarlinie; Einblendung `scale(.97) → 1` + Fade 180 ms.
- Eingabezeile 48 hoch: Lupe 16, Textfeld 15 pt `Aufgaben, Notizen, Termine, Mails, Befehle …`, Kapsel `Esc`. Liste max. 330 hoch; Zeilen 36 hoch, Icon 16, Titel (Treffer-Teil Akzent + 600), Meta rechts (Art oder Datum). Gruppenköpfe 600 11 UPPERCASE `t3`.
- **Auswahl-Highlight** (weiß/Text 8 %, Radius 8) gleitet per `translateY` in 180 ms zwischen den Zeilen (Pfeiltasten, Maus-Hover). Beim Öffnen/Tippen erscheinen Zeilen gestaffelt (320 ms, 30 ms Schritt, +60 ms).
- Leere Eingabe: Gruppe "Vorschläge" (Neue Aufgabe anlegen, Fokus starten (25 Min), Hell/Dunkel umschalten, Frage an Lumi stellen) und "Seiten" (Aufgaben, Kalender, Notizen, Mail). Mit Text: Treffer aus Befehlen, Seiten, Aufgaben, Notizen, Terminen, Mails, Nachrichten (Alle Wörter müssen vorkommen; Wertung: beginnt mit +3, enthält +2, Aufgabe/Befehl +1; max. 8) und immer als letzte Zeile `Lumi fragen: <Text>` (öffnet Chat und sendet). Keine Treffer: `Nichts gefunden.` Fußzeile: `↑↓ wählen · ⏎ öffnen · Esc zurück`.
- Treffer springt zur Seite und hebt die Zeile 1,9 s mit Akzent-18-%-Hintergrund hervor. In der App: bestehende Suche (`GlobalSearchView`, Dateien, Vault) bleibt Datenquelle; Befehle/Seiten kommen dazu.

## 9. Maskottchen (zentral, wie Referenzbild)
**Zeichnung (Einheitenraum 40 × 40):**
- Körper: Kreis Mitte (20,20), r 18, Radialverlauf cx 50 % cy 36 % r 72 %: `#2E84F0` → `#3489F3` (55 %) → `#3A8DF5`.
- Innenschein: Kreis Mitte (20,22), r 20, auf den Körper (r 18) beschnitten, Radialverlauf cx 50 % cy 108 % r 62 %: `#8CCBFF` Deckkraft .8 → `#5FAEFF` .32 (60 %) → `#5FAEFF` 0. Er liegt unten, die Kugel wirkt unten heller.
- Kein Glanzpunkt, kein Randlicht, kein Mund. Dezenter Schein außen `0 0 2 rgba(8,66,118,.7)`.
- Augen: zwei weiße Striche, jeweils Rechteck 3 × 7,2, Radius 1,5, um 6° gedreht; Ruhe-Mittelpunkte x 19,3 und 28,7, y 14,6 (also Augenpaar leicht rechts oben); als Gruppe auf r 17 beschnitten und mit Weichzeichner 0,28 leicht geglättet.
- Größen: Notch 26 pt · Insel-Kopf 32 pt · Chat-Avatar 22 pt · Eingabepille 32 pt.
**Zustände (nur Augen/Atmung):**
| Zustand | Auslöser | Darstellung |
|---|---|---|
| ruhig | Standard | atmet (6 s, Skala 1 → 1,05), blinzelt |
| schaut | Maus bewegt sich / Palette offen | Augen folgen |
| denkt | Lumi antwortet | Augen Höhe ×0,7, Blick nach links oben pendelnd, Puls 2,6 s (Skala 1,07, Deckkraft .78) |
| freut sich | Aufgabe erledigt, Antwort fertig | Augen werden Bögen `M-2.4 1.4 q2.4-3.6 4.8 0` (Strich 1,8), 1,2–1,5 s |
| hört zu | Langdruck (650 ms) | Augen Höhe ×1,25, Ring (1,5 pt `#8FD3FF`, 2 pt Inset) pulsiert 2,8 s zwischen 65 % und 25 %, endet nach 5 s/Esc |
Hover: Augen Höhe ×1,14, Tooltip `Lumi fragen` nach 350 ms. Blinzeln: alle 2,4–7 s, Augenhöhe auf ×0,12 für 140 ms, 20 % Doppelblinzeln nach 260 ms.
**Blick und Rollen (Kugeloberfläche):**
- Blickvektor `g = (dx, dy)/Abstand × min(1, Abstand/300)` zum Zeiger (ab 300 pt volle Auslenkung); beim Hover bleibt der Blick am Zeiger; ohne Maus (4 s) alle 3–6 s zufälliger kleiner Blick (35 % zurück zur Mitte).
- Augenmitte `f = F0 + g × 11` mit `F0 = (4, -5,4)`, Länge auf 11,5 begrenzt. Kugelprojektion: `θ = asin(fx / (18×0,95))`, `φ = asin(fy / (18×0,95))`; Skala x = `max(0,45, cos θ)`, y = `max(0,72, cos φ)`; Augenabstand `9,4 × Skala x`; Drehung `6° − (fx − 4)/18 × 18°`. Heißt: am Rand werden die Augen schmaler und rücken zusammen, sie bleiben innerhalb der Kugel.
- "Rollen": Körper verschiebt sich nur `g × 0,5 pt`; Innenschein gegenläufig `−g × 3,2 pt`; der ganze Kopf `g × 1,6 pt` (geschlossen ×0,8) und dreht `g.x × 7°`.
- Federn: Augen Steifigkeit 250, Dämpfung 26 (≈ 100 ms Nachlauf); Körper 56 / 12 (≈ 220 ms); Nick-Dip 120 / 14. Bei sehr schneller Mausbewegung (> 1,8 pt/ms) 300 ms lang weichere Augenfeder (60 / 12,5): sie "hinken hinterher".
**Interaktion:** Klick = Boing (Skala 1,06/0,94 → 0,97/1,04 → 1, 320 ms) und **öffnet den Chat** (Insel öffnet sich direkt auf Chat, Eingabe fokussiert); Doppelklick = Augen rollen einmal im Kreis (760 ms, Radius 0,8); Langdruck = Zuhören; Abhaken = Nicken (Augen und Kopf kurz nach unten, 300 ms); Antwort fertig = kurzer Ruck zurück zur Mitte; Palette offen = Blick zur Suchzeile. **Reduzierte Bewegung:** kein Tracking, keine Neigung, nur Deckkraft-/Augenformwechsel.
**Treffer-Fläche** immer ≥ 34 × 34 pt, Figur nie abschneiden (genug Rand um die Figur).

## 10. Reduzierte Bewegung
Bei "Bewegung reduzieren" (System oder Einstellung): keine Verschiebungen/Federn, nur Fades (180–320 ms); Stagger wird zu einfachem Einblenden; Maskottchen ohne Blick-Tracking; Tipp-Punkte ersetzt durch `Lumi schreibt …`; Streaming schneller (8 ms/Wort).

## 11. Abnahme (Mockup-Rundgang, alles muss gleich aussehen)
1. Notch klicken → Insel wächst weich, Reiter links, Kopf `Heute`.
2. Mit der Maus auf die Spalte → sie klappt auf 208, Reiter `Aufgaben` → Indikator gleitet, Seite wechselt mit Versatz.
3. Aufgabe abhaken → Ring, Haken, Strich, Zeile faltet zu, Toast, Kugel nickt.
4. ⌘K, `bericht` tippen → Treffer, Highlight gleitet, Enter springt zur Aufgabe.
5. Kugel klicken → Chat, Frage `Was steht heute an?` → Punkte, Streaming, Kugel freut sich.
6. Augen folgen der Maus in alle Richtungen, bleiben in der Kugel, Doppelklick lässt sie kreisen.
Vergleich: Mockup und App nebeneinander; Snapshots per `swift run TabyChecks --snapshots <ordner> <filter>`.

## 12. Zuordnung zur heutigen App
| Mockup | Heute in der Swift-App | Hinweis |
|---|---|---|
| Feste linke Spalte mit 13 Reitern (64 → 208 bei Hover) | Zwei Schienen links/rechts der Notch in `OpenBoard.rail` (`IslandView.swift`), Geometrie `IslandMetrics.bandHeight`, Ziehen/Ausblenden/„Mehr“/Split | **größter Umbau.** Ziel ist die Spalte. Funktionen erhalten: Umsortieren per Ziehen in der Spalte, Ausblenden → Eintrag "Mehr" (Menü) unten, Split/Seitenfläche, `⌘1…N`, Aufmerksamkeitspunkt, Tooltips mit Kürzel |
| Kopf mit Titel + Untertitel + Suchen + Schließen | `header(kind:…)` in `OpenBoard.card` | Tokens/Abstände angleichen; Suche öffnet jetzt auch mit ⌘K |
| Seiten, Zeilen, Abschnittsköpfe | `TodayView`, `TasksView`, … | `Theme`-Tokens (Phase 1) + Zeilenstil, Abstände 28 pt außen |
| Maskottchen | `TabyMascot.swift` (Canvas) | Look in Phase 3 angepasst; Blickprojektion und Federn aus Abschnitt 9 gegen die bestehende `MascotPose`/`MascotSpring` abgleichen |
| ⌘K-Palette | `GlobalSearchView` / `SearchPanel` | zur Palette (Abschnitt 8) umbauen, Datenquellen behalten |
| Chat-Pille | `InputCapsule` in `ChatView.inputRow` | Phase 4: Kugel; Höhe 54 und Material noch angleichen |
Empfohlene Reihenfolge für den Rest: (a) Seitenspalte + Kopf, (b) Seitenwechsel-Animation + Stagger, (c) Palette, (d) Chat-Pille/Streaming, (e) Feinschliff Maskottchen. Jeder Schritt ein Commit, nach jedem `verify.sh` und Snapshots.

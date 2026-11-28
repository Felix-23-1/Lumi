# Finalkonzept 4: „Stille Dichte“ (Power-User, Tastatur zuerst)

Stand 28.11.2026. Phase 2 der Design-Review. Nur Konzept, kein Code geändert.
Grundlage: A (`A-visual-motion.md`), B (`B-ux-flows.md`), C (`C-brand-mascot.md`), D (`D-system-a11y.md`, mein Entwurf) und der Ist-Stand in `mac/Sources/TabyUI`.
Kontrastwerte sind WCAG-2.x-Verhältnisse, von mir berechnet, auch für Hex-Werte aus A und C. „Annahme“ markiert, was nicht belegt oder getestet ist.

---

## 1. Kreuz-Review A bis D

**A – Lumi Obsidian**
- Stärkste Idee: konzentrische Radien (Innen = Außen − Abstand), drei Tempi statt acht Dauern, „max. 2 Akzentfarben gleichzeitig“, Datum als Text statt Pille.
- Risiko: Zeile 40 pt und Body 14 pt widersprechen hoher Dichte (B, D). Glas-Ebene (`glassEffect` erst macOS 26, App-Minimum 14) kostet Kontrast und Aufwand. Marke „Lumi Glow“ = Bernstein kollidiert mit C (Perlenblau, im Code bereits die idle-Farbe). Gemessen: Hell-Bernstein `#B7791F` hat nur 3,6 : 1 auf Weiß und 3,3 : 1 auf `#F5F5F7`, fällt als Text durch.
- Weg damit: Glas-Ebene, Kapsel-Zeilen, dauerhaften Rand-Glow (Annahme: Performance, nicht geprüft).

**B – Lumi Stufen**
- Stärkste Idee: 13 Reiter auf 5 Ziele plus ⌘K-Palette, Zustände Zu/Peek/Karte/Offen/Fokus, sichtbare Kürzel, Proaktivität nur an Arbeitsgrenzen, „Lumi spricht erst, wenn ich frage“ als Schalter.
- Risiko: Reiter-Umbau greift tief in `TabyTab`, `TabPairs`, Statuszeilen. ⌥Leertaste und ⌘⌥Leertaste kollidieren mit Launchern bzw. Finder-Suche (Annahme für ⌘⌥Leertaste, B nennt selbst nur Launcher). Einzeltasten (J/K, G dann H) kollidieren mit Texteingabe und VoiceOver-Navigation (Annahme). Keine Aussagen zu Kontrast, Fokusring, Zielgrößen.
- Weg damit: Drag-and-Drop auf die Notch und Zwei-Finger-Gesten als Kern (Annahme: Nutzen unbelegt für Zielgruppe), Tipp-Karten standardmäßig an.

**C – Perle am Rand**
- Stärkste Idee: feste Haltung (nie strafen, Ruhe im Fokus), Zustandsautomat mit zweiter Achse „Glimmen“, Korall statt Alarmrot, Stimmungsfarben nur als Fläche/Glow, nie als Text.
- Risiko: 12 Farbrollen plus 10 Stimmungsfarben neben den Statusfarben ergeben Farbrauschen (Widerspruch zu A „2 Akzente“). Zwei Rottöne: Korall `#ED8C84` für Fehler vs. Gefahr `#FF6B6B` (A) bzw. `#FF7A73` (D). Marke Perlenblau bleibt, ist aber als UI-Akzent nicht ausgearbeitet.
- Weg damit: Streicheln/love, Körnung, Sounds/Haptik und Hero-Illustration in der Arbeitsoberfläche (bleiben nur im Onboarding).

**D – Systemkonzept (meins)**
- Stärkste Idee: gemessene Kontraste, Fokusring-Standard, Dichtestufen 28/34/42, prüfbare A11y-Checkliste.
- Eigener Fehler: `cardInset` 12 statt 10 widerspricht der konzentrischen Logik von A und rechnet 574 statt 578 pt Inhaltsbreite. Sechs Kalenderformen sind zu viel. Umrandete Filter-Chips (`borderStrong`) erhöhen Chrome, gegen „Struktur spüren, nicht sehen“.
- Weg damit: 12-pt-Inset, Orange als eigene Kategorie, Umriss an Status-Chips.

---

## 2. Finalkonzept

### 2.1 Name und Leitidee

**„Stille Dichte“.** Viel Information, wenig Lärm: die Insel verschmilzt mit der Notch, Inhalt wird über Helligkeit und Abstand gestuft, jede Aktion hat eine Taste, und Farbe ist nur dort laut, wo etwas zählt (Fälligkeit, Konflikt, Fehler).

Sechs Regeln:
1. **Eine Zeile, eine Aussage.** Maximal ein Chip pro Zeile; Datum ist Text mit Symbol (A), Stand steht nicht doppelt (D).
2. **Struktur spüren, nicht sehen** (Linear, siehe D): Flächen und Abstand statt Linien; Rand nur an Bedienelementen.
3. **Zwei Akzente gleichzeitig** (A): Markenblau (Auswahl/Fokus) plus höchstens eine Statusfarbe.
4. **Farbe nie allein** (HIG): jeder Status hat Symbol und Text.
5. **Tastatur zuerst, Maus gleichwertig** (B): jede Aktion hat Kürzel, sichtbar in der Zeile.
6. **Ruhe vor Ausdruck** (C): im Fokus, Termin und Mitschrift nur Fehler; Lumi straft nie.

### 2.2 Übernommen

| Aus | Übernommen | Verweis |
|---|---|---|
| A | Insel `#000`, konzentrische Radien, 3 Tempi, „max. 2 Akzente“, Datum als Text, Lila für „Info fehlt“ (Orange entfällt), Reduce-Motion-Pfad, Kantenlicht als statische 1-pt-Linie | `A-visual-motion.md` Abschnitte 3 und 5 |
| B | 5 Ziele + ⌘K-Palette, Zustände Zu/Peek/Karte/Offen/Fokus, Kürzel-Tabellen (⌘1…⌘4, ⌘K, Leertaste, ⏎, ⌘⏎, Esc, `?`), Kürzel sichtbar, Proaktivität an Grenzen, Intent-Erkennung im Code (Modell nur formulieren) | `B-ux-flows.md` 3.2, 3.3, 6 |
| C | Perlenblau `#75AEF5` als Marke und UI-Akzent, Perlweiß `#F4F1EA` als Textfarbe, Haltung und Tonlagen, Ruhe-Zustände unterdrücken Reaktionen, Mood nie als Textfarbe, Korall nur als Maskottchen-Farbe, Stimmung „Zuhören“ mit rotem Punkt | `C-brand-mascot.md` 3.1 bis 3.3 |
| D | Hex-Token-Schichten, Statusfarben mit Kontrasten, Fokusring, Dichtestufen, Zielgrößen, Checkliste | `D-system-a11y.md` 3 bis 6 |

Bewusst nicht übernommen: Glas (A), Reiter-Umbau in Phase 1 (B, siehe Umsetzung), Streicheln/Sounds (C).

### 2.3 Token-Set

Kontraste: Text auf `surface1` falls nicht anders vermerkt; Status-Chip = Farbe über 16 % (dunkel) bzw. 12 % (hell) Eigenfarbe auf der Fläche.

#### Flächen, Ränder, Akzent

| Token | Dunkel | Hell | Hinweis |
|---|---|---|---|
| `shell` | `#000000` | `#000000` | Notch/Insel-Streifen, immer schwarz |
| `canvas` | `#0B0C0E` | `#F5F5F7` | Grund |
| `surface1` | `#121316` | `#FFFFFF` | Karte (ersetzt `Theme.card` ≈ `#0E0F11`) |
| `surface2` | `#1A1C20` | `#EDEEF1` | Hover/Auswahl, Eingabe |
| `surface3` | `#23262B` | `#E2E4E9` | Toast, Palette, Menü |
| `hairline` | Weiß 8 % | Schwarz 8 % | dekorativ |
| `edgeLight` | Verlauf Weiß 14 % → 0 % über 24 pt, 1 pt (A) | entfällt | statisch, nur Insel-Oberkante |
| `borderStrong` | `#646A74` (3,4 : 1 auf surface1, 3,1 auf surface2) | `#767C87` (ca. 4 : 1 auf Weiß) | nur Eingabe, Häkchen-Ring, Filter-Chip aus |
| `accent` (Perlenblau) | `#75AEF5` (8,1 : 1; auf surface2 7,4; auf surface3 6,6) | `#1F5FD1` (5,8 : 1 auf Weiß, 5,3 auf canvas) | Auswahl, Fokusring, primäre Aktion |
| `onAccent` | `#0B0C0E` (8,5 : 1 auf accent) | `#FFFFFF` (5,8 : 1) | Text auf Akzentfläche |
| `focusRing` | = `accent`, 2 pt, 2 pt Abstand | = `accent` | ≥ 3 : 1 gegen beide Nachbarn |

#### Text (warm, C)

| Token | Dunkel | Kontrast surface1 (surface3) | Hell | Kontrast Weiß (canvas) |
|---|---|---|---|---|
| `text` | `#F4F1EA` | 16,5 (13,5) | `#16181D` | 17,8 (16,3) |
| `textSecondary` | `#B4B8C0` | 9,3 (7,6) | `#4A4F59` | 8,2 (7,6) |
| `textTertiary` | `#8E939C` | 6,0 (4,9) | `#636874` | 5,6 (5,1) |
| `textDisabled` | `#6B7078` | 3,7 | `#9AA0AA` | 2,6 (ausgenommen, zusätzlich Wortlaut „nicht verfügbar“) |

Regel: Kein Text unter `textTertiary`; kein Weiß-Alpha-Text mehr.

#### Status (Text/Symbol auf Fläche · auf Chip)

| Token | Dunkel | Hell | Symbol + Verwendung |
|---|---|---|---|
| `danger` | `#FF7A73` (7,3 · 5,8) | `#C5221F` (5,8 · 4,8) | ! Überfällig, Löschen, Fehler (Maskottchen-Korall bleibt nur dort) |
| `warning` | `#FFC25C` (11,6 · 8,2) | `#8A5A00` (5,9 · 5,0) | ◷ Heute fällig, Konflikt, Zeitnähe |
| `success` | `#5BE08F` (11,1 · 7,9) | `#13703A` (6,2 · 5,2) | ✓ erledigt |
| `info` | `#6CA8FF` (7,7 · 5,9) | `#1F5FD1` (5,8 · 4,9) | ▶ In Bearbeitung, Hinweis |
| `needsInfo` | `#B79CFF` (8,2 · 6,2) | `#6B45C9` (6,3 · 5,3) | ? Info fehlt (A: Lila statt Orange) |
| `catTeal` | `#53D8D0` (10,7 · 7,7) | `#0A706B` (5,9 · 5,0) | Kalender ICS, Kategorien |

Orange entfällt. Mood-Farben (C) leuchten als Punkt/Glow der Perle, nie als Text, nie als Zeilenfarbe.

Kalenderquelle: Form + Name statt Farbe allein, vier Formen: ● Lokal/Microsoft (Ring vs. voll), ■ Apple, ◆ Notion, ▲ ICS/CalDAV (Annahme: reicht für typische Nutzung; weitere Quellen als Buchstabe).

#### Abstand, Radien, Typo

| Skala | Wert |
|---|---|
| Abstand (4-pt) | `s0` 2 · `s1` 4 · `s2` 8 · `s3` 12 · `s4` 16 · `s5` 24 · `s6` 32 |
| Insel-Rand `cardInset` | **10** (bleibt, konzentrisch zu Insel 26) |
| Radien | Insel 26 (`rShell`, wie `IslandView`) · Karte 16 (= 26 − 10) · Zeile/Menü/Eingabe-klein 8 · Eingabe/Toast/Palette 12 · Chip/Segment Kapsel · Tastenkappe 4 |
| Typo | Display 26 Medium Rounded · Titel 17 Semibold · Headline 13 Semibold · Body 13 · Callout 12 Medium · Caption 11 Medium · Micro 10 (nur Glyph in 20-pt-Steuerelement) |
| Textgröße | Regler 100/115/130/150 % (`Theme.scale`), A schlägt 92/100/110 vor, ich nehme die HIG-Richtung „bis 200 %, wo möglich“ |
| Tempi (A, mit D) | `snappy` 0,24 s · `standard` 0,38 s · `soft` 0,55 s (Fed.), Reduce Motion: 120-ms-Fade, `pop` entfällt |
| Elevation | E0 canvas · E1 surface1 + hairline · E2 surface2 (Menü, Popover) + Schatten 0 8 24 / 50 % · E3 surface3 (Toast, Palette) + Schatten 0 12 32 / 60 % |

Korrektur zu D: Inhaltsbreite = 622 − 2 × 10 − 2 × 12 = **578 pt**.

### 2.4 Komponenten

Allgemein: Fokus = 2-pt-`focusRing`, nur bei Tastaturfokus; Hover nie allein; Ziele ≥ 28 pt (nie < 24, WCAG 2.5.8).

| Komponente | Aufbau | Zustände (Ruhe · Hover · Fokus · Ausgewählt · Deaktiviert · Laden · Fehler) |
|---|---|---|
| **Karte** | `flat` E1, r 16, Innen 12; `tone(status)` nur für Konflikt/Fokus/Fehler: Tönung 8 % + 3-pt-Balken + Symbol | Fokus: Ring außen; Ausgewählt: surface2 + Balken `accent`; Laden: Skelettzeilen, Reduce Motion statisch; Fehler: `tone(danger)` |
| **Zeile** | Normal 34 pt (Kompakt 28, Luftig 42): Häkchen 18 (Ziel 28) · Titel Body · Meta Caption (Dauer, #Tag) · **ein** Chip · Datum als Text mit Symbol; Kürzel rechts nur bei Hover/Fokus | Hover: surface2 + ⋯; Fokus: Ring innen; Ausgewählt (⇧): Balken `accent`; Erledigt: durchgestrichen + `success`-Häkchen; Laden: Drehpunkt; Fehler: `danger`-Symbol + Hilfetext |
| **Chip** | Status-Chip (nicht klickbar): Tönung + Symbol + Text, Caption, Höhe 22; Filter-Chip (Schalter): surface2, ausgewählt = `text`-Pille mit ✓ | Fokus: Ring; Deaktiviert: `textDisabled`; Überlauf: „+2“ |
| **Eingabe** | Höhe 36, r 12, surface2, Umriss `borderStrong` 1 pt, Label immer vorhanden | Fokus: Umriss `focusRing` 2 pt (heute Weiß 22 % ≈ 2 : 1); Fehler: Umriss `danger` + Symbol + Text; Laden: Punkte, bei Reduce Motion Text „Lumi schreibt …“ |
| **Toast** | E3, max. 360, Symbol + 1 Zeile + Aktion („Rückgängig“), 8 s, Pause bei Hover/Fokus | VoiceOver aktiv: kein Auto-Ausblenden (HIG), Esc schließt; Fehler bleibt; max. 3 gestapelt |
| **Bestätigungskarte** (`ConfirmationCards.swift`) | `tone(warning/danger)`, Symbol, Titel, Folgen in 1 bis 2 Sätzen, Knöpfe: sicher (primär, Anfangsfokus) · Alternative · gefährlich zuletzt | Unwiderruflich (Import, Löschen ohne Papierkorb): zweistufig; Fokus gefangen, Esc = Abbrechen, `.isModal`/Alert-Semantik |
| **Palette** (neu, B) | E3, r 12, 560 × max 420, Eingabe + Ergebnisliste, Kürzel rechts | Fokus Eingabe, ↑↓ Auswahl (`accent`-Balken), ⏎ ausführen, Vorschau-Zeile „Aufgabe · morgen 10:00 · #arbeit“ |

### 2.5 Layout-Raster der Insel

Basis `IslandLayout.swift`: `openWidth` 622, Seitenfeld 220, Kopf 40, Lücke 4, unten 12, Streifen `max(Notchhöhe, 32)`, Inhaltshöhe `min(0,7 × Bildschirmhöhe − 110, 820)`, mindestens 380.

```
  Breite 622 (Normal)              842 (Seitenfeld/Split)
 ┌──────────────────────────┐   ┌──────────────┬───────────────────────┐
 │ Reiterstreifen ≥ 32      │   │ Seitenfeld   │ Inhalt 578            │
 │ 10│ Kopf 40            │10│   │ 220          │                       │
 │ 10│ Inhalt 578 (12 Pad)│10│   │              │                       │
 │ 12 unten                 │   └──────────────┴───────────────────────┘
 └──────────────────────────┘
```

| Zustand (B) | Breite | Höhe | Spalten |
|---|---|---|---|
| Zu / Peek | `closedWing`/`peekWing` | Notchhöhe + Ticker | – |
| Karte / Erfassen | 420 bis 520 | 90 bis 420 | 1 |
| Offen Normal | 622 | 380 bis maxContent | 1 Liste, Heute-Bento 2 × 283 (Lücke 12) |
| Offen + Seitenfeld | 842 | wie Normal | 220 + 578 |
| Textgröße ≥ 130 % | 622 | bis 820 | 1, Chips umbrechen |

Heute-Bento nach B: 1 Fokus-Karte, 1 Hinweis, 5 Aufgaben, 3 Termine; der redundante Tagessatz entfällt, wenn Sektionen Zähler zeigen (Annahme: Nutzer vermissen ihn nicht).

### 2.6 Tastaturkonzept

Modell: **Globale Einstiege** öffnen etwas, **⌘-Kürzel** wechseln Ziele, **Einzeltasten** gelten nur, wenn eine Liste den Fokus hat und kein Textfeld aktiv ist. Bei laufendem VoiceOver sind Einzeltasten aus (Annahme: sonst Konflikt mit VO-Befehlen), alle Aktionen bleiben als `accessibilityAction`.

| Kürzel | Wirkung | Quelle/Hinweis |
|---|---|---|
| `⌃⌥Leertaste` | Insel öffnen, Palette fokussiert (Erfassen/Suche/Frage) | B schlug ⌥Leertaste vor; Konflikt mit Launchern, daher Standard geändert (Annahme: ⌃Leertaste scheidet aus, da Eingabequellenwechsel) |
| `⌃⌥F` · `⌃⌥E` · `⌃⌥Q` | Fokus start/stop · erklären · einkreisen (K bleibt Alias) | B 6.1 |
| `⌘K` | Palette (in der Insel) | B |
| `⌘1 … ⌘4` | Heute, Planen, Eingang, Lumi | B |
| `↑ ↓`, `⇧↑ ↓` | Auswahl, Mehrfachauswahl; `J K` nur als Option „Vim-Tasten“ (Standard aus) | B 6.2, Änderung wegen Texteingabe |
| `␣` | Abhaken | B |
| `⏎` · `⌘⏎` | primär · sekundär („Jetzt beginnen“ · „Mit Dauer …“) | B |
| `D` · `S` · `T` | Fälligkeit · Stand · Kennzeichen setzen | Annahme: neu, in Palette alternativ |
| `⌘⌫` · `⌘Z` | Löschen mit Rückgängig | HIG |
| `Esc` | eine Ebene zurück, zuletzt schließen | B |
| `?` | Kürzel-Übersicht (nur sichtbarer Kontext) | B |
| `⌘,` · `⌘P` | Einstellungen · anheften | B |

Fokusreihenfolge: Reiter → Kopfaktionen → Eingabe → Liste → Seitenfeld. Beim Öffnen Fokus in die Insel, beim Schließen zurück zur vorherigen App (Annahme: das `NSPanel` kann Key-Fenster werden, zu prüfen). Kürzel erscheinen als Tastenkappen rechts in Zeile und Palette (Raycast-Muster, siehe D Quelle 6).

### 2.7 Maskottchen (minimal)

- Als Punkt/Perle (≤ 18 pt) in der geschlossenen Notch und im Kopf (20 pt Avatar): Farbe = Stimmung, Glimmen = Dringlichkeit (C).
- Kein Rand-Glow auf der Insel im Normalzustand; nur `alert`/`error` leuchten einmal kurz (A/C, dann ruhig).
- Fokus: Ring statt Mimik; Mitschrift: roter Punkt plus Text „Aufnahme läuft“.
- Keine Illustration in Listen, Toasts, Chat-Zeilen; große Perle nur in Leerzuständen und Onboarding.
- Einstellung Reaktionen: Lebhaft · Ruhig (Standard) · Nur Hinweise (C). Streicheln/love bleibt, ist in „Nur Hinweise“ aus.

### 2.8 Wireframes

Inhaltsbreite 578 pt; ▌ = Fokus; ● = ausgewählt.

**1. Planen: Aufgaben dicht mit Detail (Normal, 34 pt)**
```
┌ Reiter:  Heute  ▌Planen  Eingang  Lumi │  ⌘K Suchen … ───────────────────┐
│ Planen   (Aufgaben) Kalender Notizen          5 offen   ▦ Heute planen ☰ │
│ ＋ Neue Aufgabe …   ⏱25′  ↻  📅                         ⏎ Anlegen         │
│ (Alle)  Arbeit  Privat  ＋                                   Filter: 0   │
│ ⌄ IN BEARBEITUNG 2                                                       │
│ ○ Angebot prüfen            25′  #kunde        ◷ Mi 14. Okt.             │
│▌○ Bericht schreiben         45′                                 ▶ läuft  │
│      ⏎ Beginnen   ␣ Erledigt   D Datum   ⌘⌫ Löschen                      │
│ ⌄ INFO FEHLT 1                                                           │
│ ○ Rechnung Nr. 4711                 ◷ Morgen                  ? Info fehlt│
│ ⌄ OFFEN 2                                                                │
│ ○ Steuerunterlagen                  ! Überfällig · Fr 9. Okt.            │
│ ○ Zahnarzt anrufen                  ◷ Heute 11:00                        │
└──────────────────────────────────────────────────────────────────────────┘
```
Gegenüber heute: Zeile 34 statt ca. 40 pt, ein Chip statt zwei (Stand-Chip entfällt in der Gruppierung), Kürzel nur am Fokus, Datum als Text (A).

**2. Palette ⌘K (Power-User)**
```
┌──────────────────────────────────────────────────────────────┐
│ ⌘K  morgen 10 zahnarzt anrufen #privat▌                      │
│ ─────────────────────────────────────────────────────────── │
│ ●＋ Aufgabe anlegen · morgen 10:00 · #privat            ⏎    │
│   📅 Als Termin anlegen                                ⌘⏎    │
│   ✦ Frage an Lumi: „morgen 10 zahnarzt …“              ⌥⏎    │
│   Befehle:  Fokus 25′ ⌃⌥F · Heute planen · Musik: Pause      │
│ ↑↓ wählen   ⏎ ausführen   Esc zurück      Erkannt: Erfassen  │
└──────────────────────────────────────────────────────────────┘
```
Intent-Erkennung im Code (B 3.3); Fehlklassifikation per ↑↓ korrigierbar; Vorschau liest VoiceOver vor.

**3. Kalender mit Konflikt (kompakt)**
```
┌ ● ┬ Notch ┬ 5 ┐  (geschlossen: Perle + Zähler, Zu-Zustand)
┌───────────────────────────────────────────────────────────────┐
│ Planen  Aufgaben (Kalender) Notizen         (Heute)[7 Tage] ↻ │
│ ┃⚠ Knapp hintereinander                                       │
│ ┃ Überschneidet „Standup“ (Heute 09:30–09:45), 5′.            │
│ ┃ [▌Abbrechen]  [Verschieben …]  [Trotzdem speichern]  Esc    │
│ HEUTE  So 11. Okt.                                            │
│ ●  09:30–09:45  Standup                         Lokal         │
│ ⚠  09:40–10:10  Neuer Termin (Entwurf)                        │
│ ■  12:30–13:30  Mittag mit Lena                 Apple         │
│ ◆  15:00–16:00  Design-Review                   Notion        │
└───────────────────────────────────────────────────────────────┘
```
Konfliktkarte ca. 96 statt 130 pt, `alert`-Rolle, Anfangsfokus auf der sicheren Aktion; der Entwurf steht direkt unter der Karte.

### 2.9 Umsetzungsreihenfolge SwiftUI (`mac/Sources/TabyUI`)

1. **Tokens** in `Views/Components.swift` (`enum Theme`): Hex-Semantik (Fläche, Text, Status, `accent`), Abstände, Radien, Typo, Tempi, `Color(light:dark:)` plus `colorSchemeContrast`. Alle Weiß-Alpha-Texte (z. B. Zähler 35 %, Häkchen-Ring 32 %, Eingaberand 22 %) ersetzen. Mapping alt → neu als Tabelle im Code-Kommentar.
2. **Fokus**: `focusRing`-Modifier, an `Chip`, `Capsule`-Knöpfe, Zeile, Eingabe (`focused`-Zweig in `Components.swift`) anwenden.
3. **Zeile und Chip**: Dichtestufe (Einstellung), Datum als Text, Stand-Chip-Regel, Sektionskopf vereinheitlichen; betrifft die Ansichten Aufgaben, Heute, `CalendarView.swift`.
4. **Radien/Inset** in `Shell/IslandLayout.swift` und `IslandView.swift` (26/16/8), `cardInset` bleibt 10.
5. **Kürzel**: `onKeyPress`/`keyboardShortcut` an Listen und Reiterleiste (`IslandView.swift`), `?`-Overlay, Tastenkappen. Globale Kürzel in den bestehenden Einstellungen konfigurierbar lassen.
6. **Palette** als neue Ansicht (Nähe `Views/GlobalSearchView.swift`, Annahme: bestehende Suche erweiterbar).
7. **Bestätigungskarte/Toast** in `Views/ConfirmationCards.swift`: Reihenfolge der Knöpfe, Alert-Semantik, Ansagen.
8. **Hell/Dunkel + Regler** (Textgröße, Kontrast, Bewegung, Dichte), Hell zunächst nur für abgelöste Fenster.
9. **Reiter-Reduktion (B)** zuletzt und separat (`Contracts/Tabs.swift` `TabyTab`, `Shell/TabPairs.swift`), weil sie Migration braucht; die Tokens, Zeilen und Kürzel gelten schon für die heutigen Reiter.
10. **Maskottchen**: Glimmen-Achse und Zustände `fokus`, `zuhoeren`, `dusk` erst danach (C 3.2).

### 2.10 Risiken

| Risiko | Gegenmaßnahme |
|---|---|
| Bernstein (A) vs. Perlenblau (C) als Marke | Entscheid hier: Blau; Bernstein nur `warning`/Heute |
| Dichte vs. Ruhe | Dichtestufe wählbar, Standard Normal 34 pt (Annahme, Nutzertest nötig) |
| Einzeltasten kollidieren mit Eingabe/VoiceOver | Nur bei Listenfokus ohne Textfeld, bei VoiceOver aus, Vim-Tasten Opt-in |
| Globale Kürzel kollidieren mit Systemfunktionen | Konflikterkennung im Onboarding (B), Standard `⌃⌥Leertaste` (Annahme, ungetestet) |
| `NSPanel` bekommt Tastaturfokus und VoiceOver nicht wie erwartet | Prototyp mit Accessibility Inspector und echtem VoiceOver vor Schritt 5; Quellenlage dünn (D Quelle 12) |
| Reiter-Reduktion bricht Gewohnheiten | Schritt 9 getrennt, alte Namen auf neue Ziele abbilden |
| Hell-Palette nur rechnerisch geprüft | Hell zuerst nur für Fenster, Snapshots beider Modi |
| Statusfarben vs. Mood-Farben verwechselbar (Korall, Rot) | Mood nur als Perle/Glow, Status nur in Listen; Korall nie in UI-Text |
| Keine Nutzertests, Zeilenhöhen und Zeilenzahlen geschätzt | Pilot mit 3 bis 5 Power-Nutzern, Dichte-Telemetrie lokal (Annahme) |

### 2.11 Test

1. **Visuell:** `cd mac && swift run TabyChecks --snapshots <ZIELORDNER> [FILTER]` rendert die UI als PNG (Aufruf laut `Sources/TabyChecks/main.swift`; Zielordner ist Pflicht, Filter optional, z. B. `aufgaben`). Vorher/Nachher je Reiter, Hell und Dunkel, Dichte Kompakt/Normal/Luftig, Textgröße 100 und 150 %. Annahme: die vorhandenen Snapshot-Namen lassen sich filtern; Hell/Dunkel braucht ggf. neue Snapshot-Fälle.
2. **Kontrast:** Skript über alle Token-Paare (Text × Flächen, Status × Chip, Rand/Fokus × Nachbarn) mit WCAG-Formel; Grenzwerte 4,5 : 1 Text, 3 : 1 Rand/Fokus/Symbole, 7 : 1 angestrebt für `textTertiary` bei kleinem Text (HIG). Ergebnis als Tabelle ablegen. Zusätzlich echte Pixel aus den Snapshots messen (Chip-Tönung, Glow), weil Alpha-Überlagerungen nicht aus Hex folgen.
3. **Barrierefreiheit manuell:** Accessibility Inspector, VoiceOver-Durchgang je Reiter, Full Keyboard Access, „Kontrast erhöhen“, „Bewegung reduzieren“, „Transparenz reduzieren“ (Checkliste D Abschnitt 6).
4. **Regression:** `swift run TabyChecks` ohne Argument (bestehende Prüfungen) und `./scripts/verify.sh` nach jedem Schritt aus 2.9.

---

Grenzen: keine Nutzertests, keine Messung am echten Mac. Quellenlage wie in A, B, C, D ausgewiesen (teils Suchzusammenfassungen, Reddit/Pinterest nicht erreichbar). Hex-Werte und Kontraste sind berechnet, nicht im Prototyp gesehen.

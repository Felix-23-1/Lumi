# FINAL 1 – „Obsidian Glow“

Phase 2 der Design-Review. Basis: A (Visual/Motion, mein Entwurf), B (UX „Lumi Stufen“), C (Marke „Perle am Rand“), D (System „Stille Dichte“).
Nur Konzept, kein Code geändert. Alle Zahlen zu Kontrast stammen aus D und wurden nicht neu gemessen (Annahme: D hat korrekt gerechnet).

---

## 1. Kreuz-Review

**A – Visual & Motion „Lumi Obsidian“ (eigener Entwurf)**
- Stärkste Idee: Glas nur für die Steuerebene, Inhalt opak; Morph der Notch zur Insel in einer Form; Kantenlicht.
- Risiko/Widerspruch: Standard-Akzent Bernstein `#FFC857` kollidiert mit C (Marke = Perlenblau, Bernstein = alert) und mit D (Akzent `#7AA7FF`). Fokus in Bernstein widerspricht C (Fokus = Lagune). Insel-Radius 28 vs. D 26, Body 14 pt vs. D 13 pt, Fläche `#0E0F12` vs. D `#121316`. Die Tab-Leiste mit 6+ Icons ignoriert B (5 Ziele).
- Wegfallen: Bernstein als Dauer-Akzent, eigene Typo-Skala (D ist genauer), Radius-Tabelle, Schriftgrößen-Regler ×0,92/1/1,1 (D: 100–150 %).

**B – UX „Lumi Stufen“**
- Stärkste Idee: 5 Hauptziele + ⌘K, klar benannte Notch-Zustände (Zu · Peek · Karte · Erfassen · Offen · Fokus), proaktiv nur an Arbeitsgrenzen.
- Risiko: Reiter-Reduktion greift tief in `TabyTab`, Statuszeilen und `TabPairs` ein (von B selbst als Aufwand genannt). Wirkung der Proaktivität ist als Hypothese markiert (R1 ist eine Entwicklerstudie, kein Beleg für Lumi-Nutzer). ⌥Leertaste kollidiert mit Launchern.
- Wegfallen: G-Sequenzen (Linear-Stil) und ⌘1–4 gleichzeitig – eins reicht; Zusatzkürzel ⌃⌥F in der ersten Stufe.

**C – Marke „Perle am Rand“**
- Stärkste Idee: Farbe = Art der Stimmung, Glimmen = Dringlichkeit; Ruhe-Zustände (Fokus, Zuhören) unterdrücken alles außer error; keine Streaks, keine Strafe.
- Risiko: Perlenblau-Weltbild (Notch-Schwarz `#0A0A0C`, Perlweiß `#F4F1EA`, Karte `#1B1B20`) widerspricht D (`#000`, `#F2F3F5`, `#121316`); warmes Weiß ist ungetestet gegen D-Kontrastwerte (Annahme: ≥ 14:1, plausibel, nicht gemessen). Drei neue Stimmungen plus Glimmen-Achse = mehr Pflege.
- Wegfallen: Körnung 1–2 % auf Flächen der Insel (Konflikt mit „Reduce Transparency“ und Performance), Sounds/Haptik in Phase 1, Kaffeetasse/Mond/Stift-Requisiten bis die Kernstimmungen sitzen.

**D – System „Stille Dichte“**
- Stärkste Idee: prüfbares Token-Set mit Kontrastzahlen, Farbe nie einziger Träger, Dichtestufen, Reduce-Motion-Regeln.
- Risiko: „Struktur spüren, nicht sehen“ lässt keinen Platz für Licht/Glow; D kennt keine Glas-Ebene und keine Mood-Farbe. 6 + 5 Kategoriefarben sind für die Insel immer noch viel. Dichte Zeilen (28–34 pt) kollidieren mit dem Klickziel-Gedanken, wenn Hover-Aktionen erst beim Darüberfahren erscheinen (VoiceOver braucht Aktionen).
- Wegfallen: dritte Dichtestufe „Luftig“ am Anfang; `motionBase` easeInOut neben Federn (siehe Motion unten).

**Hauptwidersprüche, die dieses Finale entscheidet**
1. Kontrast vs. Glow → Glow ist Deko, nie Hintergrund von Text (Abschnitt 4).
2. 5 Ziele vs. 13 Reiter → B gewinnt; alte Reiter laufen über Palette/Mehr.
3. Akzentfarbe: Marke Perlenblau (C) = UI-Akzent in D-Variante `#7AA7FF`; Bernstein nur noch alert.
4. Fokusfarbe: Lagune (C), nicht Bernstein (A).

---

## 2. Leitidee

**Die Insel ist schwarzer Stein, Lumi ist die Lichtquelle.**
Der Stein (Inhalt) bleibt ruhig, opak und lesbar (D). Alles „Licht“ geht von der Perle links in der Notch aus: Sie färbt einen schmalen Rand-Schein, setzt eine Lichtrichtung (von links oben) für alle Kanten und zeigt mit **Farbe = Art, Glimmen = Dringlichkeit** (C), was gerade los ist. Eine Glas-Ebene gibt es nur für Steuerung (A). Alles bewegt sich als eine Form aus der Notch (A), mit dem Verhalten von B.

Drei Regeln:
1. **Licht ist Information, nie Text-Hintergrund.** Text steht immer auf opakem Stein.
2. **Eine Farbe pro Moment.** Die Perle bestimmt die Stimmungsfarbe; UI-Akzent und Status kommen aus D.
3. **Ruhe schlägt Effekt.** Fokus, Zuhören, Termin: Glow gedimmt, keine Einlagen (C), Ticker pausiert (D).

---

## 3. Übernommenes mit Dateiverweis

| Aus | Übernommen | Stelle |
|---|---|---|
| A | Material-Ebenen (Obsidian/Stein/Glas), Glas nur Tab-Leiste, Eingabe, Fokus; Morph-Öffnen; Kantenlicht; Chat: Lumi ohne Blase, Ereigniskarte | `A-visual-motion.md` §3, §4.3 |
| B | 5 Ziele (Heute, Planen, Eingang, Lumi, Mehr/⌘K), Notch-Zustände, Peek mit 2 Schnellaktionen, proaktiv nur an Grenzen, Erfassen per Kürzel, Frag-Lumi in der Palette | `B-ux-flows.md` §3.1–3.3, §5, §6 |
| C | Stimmungstabelle inkl. `fokus`, `zuhoeren`, `dusk`, Glimmen-Achse, Drosselung (Lebhaft/Ruhig/Nur Hinweise), Tonlagen, Perle-Größen (Punkt/Notch/Karte/Hero) | `C-brand-mascot.md` §3.1–3.4 |
| D | Flächen, Text, Status, Spacing, Radien, Typo, Elevation, Dichte, Raster, Komponentenzustände, A11y-Liste | `D-system-a11y.md` §3.1, §3.2, §4–6 |

Aufgelöste Konflikte: Fläche = D (`#121316`), Schale = `#000000`, Radius Insel 26 (D), Typo = D, Mood-Farben = C, Akzent/Status = D, Zustände/IA = B, Material/Motion = A.

---

## 4. Licht- und Materialmodell

**Ebenen (von unten nach oben)**

| Ebene | Inhalt | Material |
|---|---|---|
| L0 Schale | Notch-Streifen und Insel-Hülle | `#000000`, immer (D) |
| L1 Canvas/Stein | Hintergrund hinter Karten, Listen, Chat | `canvas`/`surface1`, opak |
| L2 Erhöht | gewählte Zeile, Popover | `surface2`, opak |
| L3 Glas | Tab-Leiste, Eingabekapsel, Fokus-Karte, Palette | macOS 26: `glassEffect(.regular)`; macOS 14/15: `.ultraThinMaterial` + Weiß 8 %. Kein Glas auf Glas |
| Licht | Mood-Glow, Kantenlicht | nur Deko (siehe unten) |

**Licht-Regeln**
1. **Quelle:** Perle links in der Notch. Ein radialer Schein (Lumi-Stimmungsfarbe, 8–10 % Deckkraft, Radius ≈ 160 pt) sitzt in der oberen linken Ecke der Insel auf L0, **hinter** den Karten (Karten sind opak, Schein sieht man nur im Rand/Kopfbereich von 12 pt).
2. **Kantenlicht:** 1 pt Innenstrich oben, Weiß 14 % → 0 % über 24 pt; nur oben und links (Lichtrichtung).
3. **Kein Text auf Licht.** Kopfzeile (Titel, Zähler) liegt auf `canvas` mit Sicherheitsabstand; Kontrast wird gegen `canvas` gerechnet, nicht gegen den Schein (D-Werte bleiben gültig).
4. **Stärke = Dringlichkeit** (C): ruhig 6 %, alert 14 % mit einmaligem Ring, Fokus 4 % (gedimmt, Lagune), error 12 % Korall einmalig.
5. **Fallbacks:** Transparenz reduzieren / Kontrast erhöhen → Glas wird `surface3` opak, Schein aus, Kantenlinie `borderStrong` (D). Bewegung reduzieren → Schein statisch (Farbwechsel ohne Atmen).
6. **Kein „Clear“-Glas**, keine Körnung auf der Insel (aus C gestrichen, Performance und Reduce Transparency).

---

## 5. Farben (Hex, dunkel + hell)

Dunkel gilt für die Insel. Hell gilt für abgelöste Fenster und optional die Insel-Fläche (Einstellung „Insel: Dunkel/Hell/System“, Standard Dunkel, D). Schale ist immer `#000000`.

| Rolle | Dunkel | Hell | Quelle |
|---|---|---|---|
| Schale | `#000000` | `#000000` | D |
| Canvas | `#0B0C0E` | `#F5F5F7` | D |
| Surface 1 | `#121316` | `#FFFFFF` | D |
| Surface 2 | `#1A1C20` | `#EDEEF1` | D |
| Surface 3 (Glas-Fallback) | `#23262B` | `#E2E4E9` | D |
| Rand stark | `#646A74` | `#767C87` | D |
| Text | `#F2F3F5` | `#16181D` | D |
| Text sekundär | `#B4B8C0` | `#4A4F59` | D |
| Text tertiär | `#8E939C` | `#636874` | D |
| UI-Akzent / Fokusring | `#7AA7FF` / `#8DB4FF` | `#2557D6` | D |
| Danger / Warning / Success / Info | `#FF7A73` / `#FFC25C` / `#5BE08F` / `#6CA8FF` | `#C5221F` / `#8A5A00` / `#13703A` / `#1F5FD1` | D |
| Cat Purple / Teal / Orange | `#B79CFF` / `#53D8D0` / `#FF9650` | `#6B45C9` / `#0A706B` / `#B3470A` | D |

**Lumi-Licht (nur Glow, Perle, Illustration – nie Textfarbe)**

| Stimmung | Hex | Quelle |
|---|---|---|
| idle (Marke) | `#75AEF5` | C |
| thinking | `#B699EB` | C |
| alert | `#D79F4C` | C |
| happy | `#6FC082` | C |
| love | `#E68AAF` | C |
| error | `#ED8C84` | C |
| sleepy | `#9BADC1` | C |
| fokus | `#54BBD2` | C |
| zuhören | `#75AEF5` + roter Punkt | C |
| dusk | `#A4A3E2` | C |

Hell: Glow wird in hellen Fenstern nicht gezeigt (die Perle sitzt dort nicht an der Notch); Marke dort als Perle 22–28 pt auf `canvas`.
Annahme: Die Glow-Hex-Werte sind für dunklen Grund gerechnet (C); auf `#000` visuell prüfen.

---

## 6. Typografie

Übernommen aus D (kein Eigenbau mehr): SF Pro, Zahlen/Timer SF Rounded + `monospacedDigit`.

| Stil | Größe/Gewicht | Einsatz |
|---|---|---|
| display | 26 / Medium Rounded | Fokus-Timer, Leerzustand |
| title | 17 / Semibold | Reiterkopf („Heute“, „Planen“) |
| headline | 13 / Semibold | Kartentitel, primäre Knöpfe |
| body | 13 / Regular | Zeilen, Eingabe, Chat |
| callout | 12 / Medium | Zeilen-Meta |
| caption | 11 / Medium | Chips, Zähler, Sektionskopf (Versalien +0,5) |
| micro | 10 / Semibold | nur Symbole in 20-pt-Steuerelementen |

Ergänzung aus A: In der **geschlossenen Notch** ist die Zahl rechts `caption`-Größe Rounded Bold, die Mittenzeile `callout`. Kein Text unter 11 pt.
Textgröße-Regler 100/115/130/150 % (D).

---

## 7. Informationsarchitektur (aus B)

| Ziel | Inhalt | Kürzel |
|---|---|---|
| **Heute** | Fokus-Karte, ein Hinweis, ≤ 5 Aufgaben, ≤ 3 Termine, Meeting-Abschnitt | ⌘1 |
| **Planen** | Segmente Aufgaben · Kalender · Notizen (ersetzt `TabPairs`) | ⌘2 |
| **Eingang** | Mail, Nachrichten, Agenten-Freigaben | ⌘3 |
| **Lumi** | Chat, Erklär-/Einkreisen-Verlauf | ⌘4 |
| **Mehr (⌘K)** | Musik, Netzwerk, Notion, Mods, Verbindungen, Einstellungen | ⌘K |

Entscheidung gegenüber B: **nur ⌘1–4**, keine G-Sequenzen in Stufe 1. Zustände Zu · Peek · Karte · Erfassen · Offen · Fokus wie B §5, mit festen Licht-Rollen:

| Zustand | Licht |
|---|---|
| Zu | Perle + 6-%-Schein in Stimmungsfarbe, sonst nichts |
| Peek | Schein wie Zu, Karte mit 2 Schnellaktionen |
| Karte | Schein bei alert 14 %, Ring einmal |
| Offen | Kantenlicht + Schein im Kopf, Glas nur Leiste/Eingabe |
| Fokus | Lagune 4 %, keine Einlagen, Ring statt Zahl |

---

## 8. Maskottchen als Lichtquelle

- **Position:** links in der Notch (22–28 pt); in der offenen Insel bleibt sie im Kopf links (gleiche Position, Morph hält die Figur fest, wie `TabyMascot` sie heute zeichnet).
- **Rollen:** (1) Stimmungsanzeige (C-Tabelle), (2) Lichtquelle (Schein, Kantenlicht), (3) Handlungsankündigung: Perle bewegt sich 80 ms vor dem Inhalt (A), (4) Zustandsanker im Chat (Avatar 28 pt).
- **Dringlichkeit über Glimmen** (C): Atemtempo idle 4,8 s, Fokus im Takt der Restzeit, alert einmaliger Ring.
- **Ruhe-Regeln** (C): Fokus, Zuhören, Termin unterdrücken alles außer error; höchstens eine ungebetene Reaktion je 10 Minuten; Drosselung Lebhaft/Ruhig/Nur Hinweise.
- **Kein Streak, keine Strafe.**
- **Bewegung reduzieren:** Farbwechsel plus Abzeichen, kein Atmen (C, D).
- **Barrierefreiheit:** Perle `accessibilityHidden` oder kurzes Label; Stimmung steht zusätzlich als Text/Symbol im UI, nie nur als Glow (D).

---

## 9. Motion

| Token | Wert | Einsatz |
|---|---|---|
| `fast` | 120 ms easeOut | Hover, Chips, Press-Scale 0,97 |
| `base` | Feder (0,34 / 0,86) = D `motionSpring` | Listen, Tabs, Karten |
| `soft` | Feder (0,42 / 0,85) | Notch ↔ Insel Morph, Fokus-Ende |
| `pop` | bouncy 0,45 | nur Abhaken |

Entscheidung: D `motionBase` (easeInOut 200 ms) entfällt zugunsten `base`-Feder; reduziert die heutigen 8 Einzeldauern auf 4 Tokens.

1. **Morph statt Fade:** Notch → Insel ist eine Form (`IslandShape` federt Breite/Höhe/Radien); Inhalt +60 ms ein, 80 ms aus.
2. **Kausalkette beim Abhaken:** Kreis füllt sich (180 ms), Zeile faltet nach 350 ms, Zahl in der Notch zählt (`numericText`).
3. **Neue Nachricht:** Notch wölbt sich 3 pt, Mittenzeile rollt – nur für bestätigte Kanäle (C-Regel „fordert nie“).
4. **Atmen statt Blinken:** nichts blinkt > 3×/s; Aufnahme-Punkt langsam, bei Reduce Motion statisch + Text „Aufnahme läuft“ (D).
5. **Ticker:** ein Element, pausiert bei Hover/Fokus und im Fokusmodus (B P9, D).
6. **Reduce Motion:** 120-ms-Einblenden, keine Skalierung, Glow statisch.
7. Nur `transform/opacity/mask` animieren; Blur-Radien nie.

---

## 10. Wireframes

### 10.1 Geschlossene Notch

```
Ruhe (≈ 200 pt):                Mit Inhalt (≈ 360 pt):
┌▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓┐           ┌▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓┐
│ (◕‿◕)        ☐ 3 │           │ (◕‿◕)  Zahnarzt 11:00 · in 25 Min  ⚠ 1 ☐ 3 │
└▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓┘           └▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓┘
  ·· Schein 6 % idle blau          · Mitte = EINE Zeile (B-Priorität)
                                   · rechts Symbol + Zahl (nie nur Zahl)
Fokus:  │ (◕_◕)  Präsentation üben          ◔ 14:32 │   Ring Lagune, Schein 4 %
Alert:  │ (◕o◕)  Anna: Kurze Frage …        ●  3 │   Schein 14 %, Ring 1×
```

### 10.2 Aufgaben (Planen → Segment Aufgaben)

```
┌▓ Schale #000 ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓┐
│ (◕‿◕)·· Schein                                                │
│  ░[ Heute ⌘1 ][ Planen ⌘2 ][ Eingang ⌘3 ][ Lumi ⌘4 ][ ⋯ ⌘K ]░│  Glas
│                                                               │
│  Planen   (Aufgaben)(Kalender)(Notizen)           ▶ Heute planen │
│  ░ Neue Aufgabe …                    ⏳  ⟳  📅   (＋) ░         │  Glas
│  [Alle] Arbeit  Privat  ＋                                     │
│ ┌ surface1 ─────────────────────────────────────────────────┐ │
│ │ IN BEARBEITUNG 2                                          │ │
│ │ ○ Angebot prüfen         Mi 14.10.         ▶ Läuft         │ │  34 pt Zeile
│ │ ○ Bericht schreiben                        ▶ Läuft         │ │
│ │ INFO FEHLT 1                                              │ │
│ │ ○ Rechnung Nr. 4711      Morgen            ? Info fehlt    │ │
│ │ OFFEN 2                                                   │ │
│ │ ○ Steuerunterlagen       ◷ Heute 11:00                     │ │
│ └───────────────────────────────────────────────────────────┘ │
│  ↑↓ wählen · ␣ abhaken · ⏎ Beginnen                            │  Kürzel sichtbar
└▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓┘
```
Max. 2 Chips je Zeile (D); „Morgen“ neutral, nur „Heute“ (Warning) und „Überfällig“ (Danger) farbig; jede Farbe mit Symbol.

### 10.3 Chat (Lumi)

```
┌▓ Schale ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓┐
│ (◕‿◕)·· Schein                                                │
│  ░[ Heute ][ Planen ][ Eingang ][ [Lumi] ][ ⋯ ]░             │
│  ● claude-sonnet-4.5 ⌄                      🗑 Verlauf leeren  │
│                                    ┌────────────────────────┐ │
│                                    │ Was steht heute an?    │ │ surface2
│                                    └────────────────────────┘ │
│  (◕‿◕) Drei Termine, zwei Aufgaben – die Steuererklärung ist  │ ohne Blase,
│        überfällig.                                            │ Avatar nur am
│                                    ┌────────────────────────┐ │ Absatzanfang
│                                    │ Erinnere mich morgen   │ │
│                                    │ um 8 an den Wochenplan.│ │
│                                    └────────────────────────┘ │
│        ┌ ✓ Aufgabe angelegt: Wochenplan      ↶ Rückgängig ┐   │ Ereigniskarte
│        └──────────────────────────────────────────────────┘   │ (Success + Haken)
│  (◕‿◕) Erledigt – ich erinnere dich morgen um 08:00.          │
│  ░ Weiterschreiben …                    🎙   ⌘⏎  (↑) ░        │ Glas
└▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓┘
```
Während Denken: Perle thinking (`#B699EB`), Schein wandert leicht, Punkte wachsen aus dem Avatar; Tonlage nach C (kurz, ein Gedanke).

---

## 11. Umsetzungsreihenfolge SwiftUI (mac/Sources/TabyUI)

Reihenfolge nach geringem Risiko zuerst; jeder Schritt einzeln lieferbar.

1. **Tokens:** `Views/Components.swift` (`enum Theme`) auf D-Semantik umstellen (Flächen, Text, Status, Spacing, Radien, Typo, Motion); Weiß-Alpha-Texte entfernen; `Color(light:dark:)` + `colorSchemeContrast`.
2. **Komponenten:** gleiche Datei (`Chip`, `Banner`, `CardModifier`, `SectionHeader`, `InputCapsule`) plus `Views/FocusCard.swift`: Chip-Regeln (≤ 2, Symbol+Text), Fokusring, Press-Scale.
3. **Licht/Material:** `Shell/IslandView.swift` (Hülle, Kopf), `Shell/IslandShape.swift` (Radius 26, Kantenlicht), neuer `GlassBar`-Modifier in `Components.swift` (macOS 26 `glassEffect`, sonst Material) für Tab-Leiste und `InputCapsule`.
4. **Maskottchen:** `Shell/TabyMascot.swift`, `Shell/MascotEffects.swift`: neue Zustände `fokus`, `zuhoeren`, `dusk`, Glimmen-Achse, Glow-Ausgabe als Wert für `IslandView` (ein Datenfluss: Mood → Schein).
5. **Notch-Zustände:** `Shell/IslandStateMachine.swift`, `Shell/IslandStore.swift`, `Shell/IslandLayout.swift` (Statuszeilen, Peek mit Schnellaktionen, ein Ticker-Element).
6. **IA-Umbau:** `Contracts/Tabs.swift` (`TabyTab` auf 5 Ziele + Mehr, Migration alter Werte), `Shell/TabPairs.swift` entfällt, `Views/TabContentView.swift`, `Views/TodayView.swift`, `Views/TasksView.swift` (Segmente), `Views/ChatView.swift` (Lumi ohne Blase, Ereigniskarte), `Views/GlobalSearchView.swift` → Palette ⌘K.
7. **Dichte und A11y:** Zeilen mit Dichtestufe, VoiceOver-Aktionen statt Hover-Knöpfen, Textgröße-Regler, Hell-Variante für Fenster (`Views/SettingsView.swift`, `Views/Settings/`).
8. **Politur:** Haptik/Sound optional, Onboarding-Neuschnitt (`Views/OnboardingView.swift`) nach B §7.

---

## 12. Test

Nach jedem Schritt: `cd /Volumes/New/Lumi/Lumi/mac && swift run TabyChecks` (Logik-Checks), danach

```
swift run TabyChecks --snapshots /tmp/lumi-snaps
swift run TabyChecks --snapshots /tmp/lumi-snaps Chat      # optionaler FILTER laut main.swift
```

Prüfliste für die Snapshots (visuell, vor/nach vergleichen):
- Geschlossen (Ruhe, Inhalt, Fokus, alert), Aufgaben (gruppiert), Chat, Heute mit Fokus-Karte, Kalender-Konflikt.
- Dunkel, Hell (abgelöste Fenster), Textgröße 150 %.
- Varianten „Transparenz reduzieren“ und „Kontrast erhöhen“, falls Snapshot-Harness Environment setzen kann (Annahme: nicht geprüft, in `Sources/TabyChecks` nachsehen).
- Kontrast mit Accessibility Inspector, nicht nur per Auge.

Offen: Ob `--snapshots` Bewegung (Morph, Glow-Atmen) zeigt – Snapshots sind Standbilder; Motion braucht manuellen Lauf am echten Mac mit Notch.

---

## 13. Risiken

| Risiko | Gegenmaßnahme |
|---|---|
| IA-Umbau (Schritt 6) ist groß und bricht gespeicherte Reiter-Einstellungen | Migration alter `TabyTab`-Werte, Schritt 1–5 zuerst ausliefern |
| Glow vs. Kontrast | Text nie auf Schein, Kontrast gegen `canvas`; Schein ≤ 14 % |
| `glassEffect` nur macOS 26+, App ab macOS 14 | Material-Fallback, beide per Snapshot prüfen (Annahme: macOS-14-Rendering ist schlechter) |
| Dauer-Animation (Atmen) kostet auf Intel-Macs | Schein als einzelne Ebene, nur Opacity animieren, bei Batterie/Reduce Motion statisch |
| Zu viele Stimmungen (10 Farben) wirken bunt | Max. eine Stimmungsfarbe + UI-Akzent sichtbar; Fokus und Zuhören unterdrücken Rest |
| Perlweiß (C) vs. D-Text | D-Text `#F2F3F5` gewählt; C-Wärme optional später prüfen |
| Proaktivität (B) und „fordert nie“ (C) widersprechen sich teils | Gelöst: proaktive Karten nur an Übergängen und nur für selbst gesetzte Termine/bestätigte Kanäle; globaler Schalter „Lumi spricht erst, wenn ich frage“ |
| ⌥Leertaste kollidiert mit Launchern | Konflikterkennung im Onboarding, Alternative ⌃⌥Leertaste |
| Hover-Aktionen unsichtbar für VoiceOver/Tastatur | `accessibilityAction` + Tastenkürzel sichtbar (D) |
| Keine Nutzertests, keine Messung | Alle Zahlen (Dauern, Schein-Prozent) sind Startwerte, per A/B am echten Mac zu justieren |

**Nicht geprüft:** Nichts davon wurde gebaut oder gerendert; Hex-Werte der Glow-Farben auf `#000` und die Lesbarkeit der Kantenlicht-Verläufe sind Annahmen. `TabyChecks`-FILTER-Namen für einzelne Snapshots wurden nicht ermittelt.

# Designkonzept A – Visual & Motion: „Lumi Obsidian“

Autor: Senior UI-/Visual-Designer (Fokus Motion, Material, Typografie). Stand: 28.11.2026.
Nur Konzept, kein Code geändert.

---

## 1. Ist-Stand (Bilder, Theme in `Views/Components.swift`, `Shell/IslandView.swift`)

Gesichtet: README, ANLEITUNG, `docs/images/chat.png`, `aufgaben-stand.png`, `heute-fokus.png`, `Theme`, `IslandShape`, Teile von `IslandView`/`TabyMascot`.

**Stärken**
- Die Insel ist konsequent fast schwarz (`Theme.card` ≈ #0E0F11) und verschmilzt mit der Hardware-Notch. Das ist die richtige Grundentscheidung.
- Eigene `IslandShape` mit konkaven „Ohren“ (Notch-Fortsatz) und `.continuous`-Radien: wirkt hardware-nah.
- Feder-Animationen sind schon zentral definiert (`spring 0.38/0.78`, `snappy`, `pop`), Reduce-Motion wird teils beachtet.
- Maskottchen ist ein Canvas-Charakter mit Stimmungen (`MascotMood` → Hautfarbe, Glow). Das ist ein echtes Alleinstellungsmerkmal.
- Statusfarben (Rot/Amber/Grün/Blau) sind in Hell-auf-Dunkel gut lesbar. Textstufen 94/74/62 % Weiß sind kontrastsicher.

**Schwächen**
1. **Material-Monokultur:** alles ist `white.opacity(0.06 … 0.18)` auf Schwarz. Es gibt keine Tiefenebenen (Insel → Karte → Chip → Fokus-Karte sehen gleich „flach“ aus). Die Fokus-Karte (braun/goldener Verlauf) ist der einzige Ausreißer und wirkt deshalb schmutzig statt hochwertig.
2. **Zu viele Pillen:** In „Aufgaben“ konkurrieren Datum-Pille, Status-Pille, Kategorie-Chips, Filter-Chips, „Heute planen“, Plus-Knopf. Alle sind Kapseln, alle ähnlich groß. Keine Hierarchie „was ist jetzt wichtig“.
3. **Farbe ohne System:** 7 Akzentfarben (rot, amber, grün, blau, lila, teal, orange) werden semantisch gemischt (Blau = „Morgen“ *und* „In Bearbeitung“; Orange = „Info fehlt“; Amber = „Heute“). Orange und Amber sind kaum unterscheidbar.
4. **Typografie:** durchgehend `system(size: 10…15)` mit vielen Einzelgrößen (9, 10, 10.5, 11, 12, 12.5, 13, 14, 15, 16, 18, 20, 26). Keine Skala, `.rounded` nur vereinzelt. Kleinste Texte (9–10 pt) liegen unter dem, was auf Retina ohne Anstrengung lesbar ist.
5. **Chat:** Nutzerblasen und Assistenten-Text sind fast gleich grau; Assistent hat keine Identität (Maskottchen fehlt im Chat). Werkzeug-Aktionen („Aufgabe angelegt“) sind schwach als Ereignis markiert.
6. **Kein Licht-Modell:** keine Kantenlichter, keine Innen-Schatten, kein Reaktionsverhalten auf Cursor. Dadurch wirkt die App neben macOS Tahoe (Liquid Glass) „älter“.
7. **Motion uneinheitlich:** Übergänge benutzen viele Einzel-`easeOut`-Dauern (0.1/0.12/0.2/0.22/0.25) neben Federn. Es fehlt ein erkennbares Bewegungsprinzip, das Notch-Öffnen, Tabwechsel und Listen zusammenbindet.
8. Es gibt nur Dunkel. Für die Insel selbst richtig (Notch ist schwarz), aber Settings/Onboarding/Meeting-Fenster brauchen ein helles Gegenstück.

---

## 2. Recherche (Trends und Referenzen)

**Ehrlicher Hinweis zur Methodik:** Es stand WebSearch/WebFetch zur Verfügung, kein interaktiver Browser. Apple-HIG-Seite wurde direkt gelesen (WebFetch). Dribbble, Pinterest, Behance, Mobbin, Awwwards und Reddit wurden nur über Suchergebnisse gesichtet (Reddit: kein verwertbarer r/macapps-Thread gefunden; Dribbble-/Mobbin-Seiten selbst nicht geöffnet, daher keine Aussagen über Einzelbilder). Zahlen aus 2026 sind knapp; die Liquid-Glass-Debatte stammt überwiegend aus 2025. Quellen mit Vendor-Interesse (Rive/Lottie) sind als solche markiert.

| # | Referenz | Was übernehmbar ist |
|---|----------|--------------------|
| 1 | Apple HIG „Materials“ – https://developer.apple.com/design/human-interface-guidelines/materials.md (gelesen) | Liquid Glass nur für die **Control-/Navigationsebene**, nie für Inhalte; sparsam einsetzen; „Regular“-Variante bei viel Text, „Clear“ nur über Medien, dann **35 % Dimm-Layer**; Vibrancy-Farben statt fester Grautöne; dickere Materialien für feine Typografie. |
| 2 | WWDC25 „Meet Liquid Glass“ – https://developer.apple.com/videos/play/wwdc2025/219/ | Glas auf Glas vermeiden (verschachteltes Glas wird zu Vibrant-Fill). Gruppen von Glas-Elementen in einen Container. |
| 3 | WWDC25 „Get to know the new design system“ – https://developer.apple.com/videos/play/wwdc2025/356/ | Konzentrische Formen (Innenradius = Außenradius − Abstand), Kapsel-Steuerelemente, Hierarchie über Ebenen statt Rahmen. |
| 4 | Apple „What’s new – Design“ – https://developer.apple.com/design/whats-new/ | Laufende Liquid-Glass-Korrekturen (laut Suchtreffer letzter Eintrag 8.6.2026). Vor Umsetzung prüfen, ob sich Materials/Color/Tab-bar-Regeln geändert haben. |
| 5 | NotchNook (Rezension MacStories) – https://www.macstories.net/reviews/notchnook-and-mediamate-two-apps-to-add-a-dynamic-island-to-the-mac/ | Links/rechts der Notch lebende Inhalte (Cover + Waveform) = „Live Activity“-Muster; Datei-Ablage per Drop. Lumi nutzt dieses Muster schon, sollte es gestalterisch schärfen. |
| 6 | Boring.Notch – https://korben.info/en/boring-notch-macbook-notch-finally-useful.html | Offene, ruhige Mini-Dashboard-Insel; zeigt, dass Zurückhaltung gegenüber Effekten gewinnt. |
| 7 | Atoll (Open Source, nennt Alcove als Vorbild für „Minimalistic Mode“) – https://github.com/Atoll-Labs/Atoll | Live Activities (Fokus, Aufnahme, Akku) als **einheitliche Kompakt-Layouts** (Icon links, Wert rechts). |
| 8 | Alcove – https://alternativeto.net/software/alcove/about | Fließende Übergänge, Swipe-Gesten, HUD-Ersatz in der Notch; Benchmark für Öffnen/Schließen-Choreografie. |
| 9 | DynamicNotch (Open Source) – https://github.com/jackson-storm/dynamicnotch | Schwebende Kapsel als Fallback für Macs ohne Notch. |
| 10 | Apple Developer Forums „Live activities/dynamic island on macOS“ – https://developer.apple.com/forums/thread/834361 | Apple rät von einer wörtlichen Dynamic-Island-Kopie auf dem Mac ab (Menüleisten-Extra als natives Muster). Konsequenz: Lumi sollte Mac-typisch (Cursor, Tastatur, Hover) statt iPhone-typisch gestaltet sein. |
| 11 | Dribbble Dynamic-Island-Shots (Raul Dronk) – https://dribbble.com/rauldronk/shots | Morph-Übergänge Kapsel → Karte mit Inhalts-Cross-Fade, Fortschritts-Indikatoren in der Kapsel. Nur über Suchtreffer gesehen, nicht im Detail geprüft. |
| 12 | Critique Liquid Glass (MacRumors) – https://www.macrumors.com/2025/09/17/ios-26-liquid-glass-critiques/ | Lesbarkeitsprobleme von Glas über unruhigem Hintergrund → Lumi braucht **opake Text-Rückwand**. |
| 13 | Infinum „Liquid Glass – sleek, shiny and questionably accessible“ – https://infinum.com/blog/apples-ios-26-liquid-glass-sleek-shiny-and-questionably-accessible/ | Kontrast-Mindestwerte (WCAG) behalten; Text nie direkt auf Refraktion. |
| 14 | Rive „as a Lottie alternative“ (Vendor-Blog) – https://rive.app/blog/rive-as-a-lottie-alternative | Zustandsgesteuerte Maskottchen (idle/listening/success/error) statt linearer Clips. Lumi hat das bereits nativ in Canvas; Prinzip „App-State steuert, Figur reagiert“ beibehalten. |
| 15 | Raycast Design-Analyse – https://blakecrosley.com/guides/design/raycast | Tastatur-zuerst, Vibrancy, System-Akzentfarben, feine Press-Skalierung (Raycast/Things 3). |

**Trend-Fazit (aus 1–15):**
- Glas = Steuerungs-Ebene, Inhalt = ruhige, opake Fläche. Gegenbewegung zu „alles ist Glas“.
- Ein Akzent pro Zustand, Farbe trägt Bedeutung, nicht Dekoration.
- Kapsel-/Konzentrik-Geometrie, weiche Federn, Morphing statt Ein-/Ausblenden.
- Maskottchen/Persönlichkeit als Zustandsanzeige, nicht als Deko.

---

## 3. Konzept „Lumi Obsidian“

### Leitidee
Die Insel ist ein Stück **polierter Obsidian**, das aus der Notch „wächst“: tiefschwarz, matt, mit einem feinen Licht, das **von Lumi selbst ausgeht**. Lumi (das Maskottchen) ist die Lichtquelle: Ihre Stimmung färbt einen sehr weichen Rand-Schein der gesamten Insel. Kein buntes Chip-Meer, sondern **eine Farbe pro Moment**.

Drei Regeln:
1. **Eine Ebene Glas, der Rest Stein.** Nur Tab-Leiste, Eingabekapsel und der Fokus-Timer sind „Glas“; Listen/Chat sind matte, opake Flächen.
2. **Ein Akzent pro Zustand.** Das Maskottchen bestimmt die Akzentfarbe, Status wird über Form und Symbol, nicht nur Farbe, getragen.
3. **Eine Bewegung.** Alles bewegt sich als Feder aus der Notch heraus (Morph), nie als beliebiges Ein-/Ausblenden.

### Farbpalette

Die Insel selbst ist immer dunkel (Hardware-Notch ist schwarz). „Hell“ gilt für Fenster außerhalb der Insel (Einstellungen, Onboarding, Meeting-Fenster, Menüleisten-Popover).

| Rolle | Dunkel (Insel) | Hell (Fenster) | Hinweis |
|---|---|---|---|
| Insel-Grund (Obsidian) | `#000000` | – | Pixel-gleich zur Notch, ohne Verlauf am Oberrand |
| Fläche 1 (Karten) | `#0E0F12` | `#F5F5F7` | ersetzt `Theme.card` |
| Fläche 2 (erhöht) | `#17181C` | `#FFFFFF` | Zeilen bei Hover, Eingabe |
| Fläche 3 (Glas-Tint) | `#FFFFFF` @ 8 % + Material | `#FFFFFF` @ 70 % + Material | nur Tab-Leiste, Eingabe, Fokus |
| Haarlinie | `#FFFFFF` @ 8 % | `#000000` @ 8 % | 0,5 pt, oben stärker (Kantenlicht, s. u.) |
| Text primär | `#F5F5F7` | `#1D1D1F` | |
| Text sekundär | `#B4B6BE` | `#515154` | ≥ 7:1 auf Fläche 1 (Dunkel) |
| Text tertiär | `#8E919B` | `#6E6E73` | nur für Metadaten ≥ 11 pt |
| Akzent „Lumi Glow“ (Standard) | `#FFC857` | `#B7791F` | warmes Bernstein, die Marke |
| Akzent Fokus | `#FFB020` | `#B45309` | Timer-Ring, läuft |
| Akzent Erfolg | `#4ADE80` | `#15803D` | |
| Akzent Info/Aktiv | `#6AA8FF` | `#1D4ED8` | |
| Akzent Warnung (fällig heute) | `#FF9F43` | `#C2410C` | klar orange, nicht Amber |
| Akzent Gefahr (überfällig) | `#FF6B6B` | `#B91C1C` | |
| Akzent Info fehlt | `#B794F6` | `#6D28D9` | Lila, damit nicht mehr mit Orange verwechselbar |

Regel: **max. 2 Akzentfarben gleichzeitig sichtbar** (Zustandsfarbe + Fokus oder Warnung). Alle Status-Pillen werden zu **Symbol + Text in Akzent auf `Akzent @ 14 %`**, Datum-Pillen werden **kein** Chip mehr, sondern Text (sekundär) mit Symbol.

Mood → Glow (vorhanden in `MascotMood`, hier nur festgelegt, welche Farbe auf die Insel scheint): idle Bernstein, thinking Blau, alert Rot, success Grün, listening Lila.

### Typografie
- Familie: **SF Pro** mit `design: .rounded` für Zahlen und Überschriften (freundlich, passt zum Maskottchen); Fließtext **SF Pro Text** (Standard). Zahlen immer `monospacedDigit`.
- Skala (statt 13 Einzelgrößen: 6 Stufen):

| Stufe | Größe/Gewicht | Einsatz |
|---|---|---|
| Display | 28 / Bold Rounded | Timer, große Zahl rechts in offener Notch |
| Titel | 18 / Semibold Rounded | Reiter-Titel („Aufgaben“) |
| Body | 14 / Regular | Aufgabentitel, Chat-Text |
| Body-Strong | 14 / Semibold | aktive Aufgabe, Buttons |
| Meta | 12 / Medium | Datum, Status, Chip-Text |
| Label | 11 / Semibold, Versalien +4 % Spur | Gruppenköpfe |

- **Kein Text unter 11 pt.** Heutige 9–10-pt-Texte (Zähler, Chip-Symbole) werden Symbole ohne Text oder 11 pt.
- Dynamic Type wird nicht unterstützt (macOS), stattdessen Einstellung „Textgröße: Klein/Normal/Groß“ (×0.92/1/1.1) im Theme.

### Formensprache und Radien
Konzentrik nach WWDC25 (Referenz 3): **Innenradius = Außenradius − Abstand**.

| Element | Radius |
|---|---|
| Insel (Offen) | unten 28 pt, Ohren-Radius wie heute (`IslandShape`) |
| Insel (geschlossen) | unten 12 pt (Notch-Hardware ≈ 10–12) |
| Karte auf Insel | 18 pt (Abstand 10 → konzentrisch zu 28) |
| Zeile/Eingabe | Kapsel (voll rund) |
| Chip/Status | Kapsel, Höhe 22 |
| Checkbox/Kreis | 22 pt Kreis (Aufgabe), 1,5 pt Rand |
| Maskottchen-Avatar im Chat | Kreis 28 |

Raster: 4-pt-Basis, Innenabstand der Insel 14, Zeilenhöhe 40 (Klickfläche ≥ 32).

### Material
- **Ebene 0 – Obsidian:** vollflächiges `#000`. Darauf ein **Kantenlicht**: 1 pt Innenstrich oben, Verlauf `Weiß 14 % → 0 %` über 24 pt Höhe (simuliert polierte Kante), plus sehr weicher Glow in Lumi-Farbe (Radius 40, 10 % Deckkraft) am unteren Rand, der mit der Stimmung atmet.
- **Ebene 1 – Stein (Inhalt):** `#0E0F12` opak. Listen, Chat, Karten. Nie transparent (Referenzen 12/13: Text braucht opake Rückwand).
- **Ebene 2 – Glas (Steuerung):** SwiftUI `glassEffect(.regular)` auf macOS 26+, Fallback `.ultraThinMaterial` + `#FFFFFF @ 8 %` auf macOS 14/15 (Lumi unterstützt ab macOS 14). Nur für: Tab-Leiste, Eingabekapsel, Fokus-Karte, schwebende „Jetzt beginnen“-Aktion. **Kein Glas auf Glas** (Referenz 2).
- „Clear“-Glas wird **nicht** verwendet (Inhalt dahinter ist immer schwarz; Clear bringt hier nichts und kostet Kontrast).
- Schatten nur im offenen Zustand: `0 8 24 @ 45 % Schwarz` (wie heute) plus 0,5 pt Außenkante `Weiß 6 %`, damit die Insel auf dunklen Wallpapers nicht verschwindet.
- Reduce Transparency/Increase Contrast: Glas → `#1C1D22` opak, Haarlinie 20 %.

### Motion-Prinzipien
1. **Morph statt Fade.** Geschlossene Notch → offene Insel ist *eine* Form, die ihre Breite/Höhe/Radien federt (`spring(response 0.42, damping 0.82)`); Inhalt blendet versetzt ein (+60 ms, 180 ms, `easeOut`) und aus (80 ms), damit nichts „durchscheint“.
2. **Drei Tempi, sonst nichts:** *Snappy* 0,24 s (Taps, Chips), *Standard* 0,38 s (Listen, Tabs), *Soft* 0,55 s (Öffnen/Schließen, Fokus-Ende). Alle `.spring`, Dämpfung 0,72 / 0,78 / 0,85. Ersetzt die 8 Einzel-Dauern.
3. **Die Figur führt.** Das Maskottchen bewegt sich 80 ms *vor* dem Inhalt (Blick/Nicken), Antworten im Chat entstehen aus ihrer Position (Tippen-Punkte wachsen aus dem Avatar).
4. **Ursache → Wirkung am gleichen Ort.** Abhaken: Kreis füllt sich (Strichanimation 180 ms), Haptik `.alignment` auf dem Trackpad, Zeile faltet nach 350 ms zusammen und die Zahl rechts in der geschlossenen Notch zählt mit `contentTransition(.numericText())` runter. Es entsteht **eine** sichtbare Kausalkette.
5. **Atmen statt blinken.** Wartezustände (Denken, Zuhören) = 3,2 s Sinus des Glows (±6 % Deckkraft), nie harte Blinks.
6. **Reduce Motion:** Morph → 150-ms-Cross-Fade, Atmen aus, Zahlen ohne Rollen.
7. **Performance-Grenze:** nur `transform/opacity/mask` animieren; Blur-Radien nicht animieren (teuer). Maskottchen weiter als `Canvas`.

Micro-Interactions (Auswahl): Hover auf Zeile → Fläche 2 + Aktionsknöpfe gleiten 6 pt ein; Press-Scale 0,97; Tab-Wechsel → Glas-Kapsel gleitet (`matchedGeometryEffect`) statt neu zu erscheinen; Nachricht kommt an → geschlossene Notch wölbt sich 3 pt nach unten (Gummi-Effekt) und Mittenbereich rollt nach oben; Fokus-Ende → Ring „pulst“ einmal, Maskottchen hüpft.

---

## 4. Schlüsselscreens (Wireframes)

Legende: `▓` Obsidian, `░` Glas, `█` Akzent, `○` Kreis, Maße in pt (Insel 640 × variabel, Notch real ≈ 200 × 32).

### 4.1 Geschlossene Notch (Höhe 32, Breite ≈ 360 bei Aktivität)

```
Ruhe (nur Notch, 200 pt):
 ┌▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓┐
 │ (◕‿◕)                      3 │
 └▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓┘
   links: Lumi 22 pt, Glow = Stimmung      rechts: offene Aufgaben, 14 pt Rounded Bold

Mit Inhalt (Wetter/Mod/Nachricht, 360 pt, Mitte rollt vertikal):
 ┌▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓┐
 │ (◕‿◕)  ☀ 14°  Sonnig in Bonn           ·          3 │
 └▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓┘
   ↑ Textmitte: 12 pt Medium, max. 1 Zeile, wechselt alle 6 s (Roll-Up 0,38 s)

Fokus läuft (Ring statt Zahl):
 │ (◕_◕)   Präsentation üben          ◔ 14:32 │      Ring 18 pt, Bernstein
Nachricht (Wölbung +3 pt, Punkt in Akzent):
 │ (◕o◕)   Anna: Kurze Frage zum …        ●  3 │
```

Regeln: Maximal **ein** Inhalt in der Mitte; Zahl rechts nie farbig außer bei „überfällig“ (dann `#FF6B6B` Punkt links der Zahl). Hover ≥ 150 ms öffnet leicht (Vorschau +8 pt), Klick öffnet ganz.

### 4.2 Aufgaben (offene Insel)

```
┌▓ Obsidian ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓┐
│  ░ ▣Heute  ☑Aufgaben  ✎Notizen  💬Chat  ▦Kalender  ⋯  ░  (Glas)   │
│                                                                    │
│  Aufgaben  ·  5 offen                       [▶ Heute planen]  ⚙    │
│ ┌░ Eingabe ░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░ (＋)┐ │
│ │  Neue Aufgabe …                           ⏳ Dauer  ⟳  📅     │ │
│ └░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░┘ │
│  [ Alle ]  Arbeit  Privat  ＋        ← 1 aktiver Filter = weiße Kapsel│
│                                                                    │
│  ┌ Stein #0E0F12 ──────────────────────────────────────────────┐   │
│  │ IN BEARBEITUNG · 2                                          │   │
│  │ ◉ Angebot prüfen            📅 Mi 14.10.      ▶ Läuft  25 min│   │
│  │ ○ Bericht schreiben                           ▶ Läuft        │   │
│  │ ─────────────────────────────────────────────────────────── │   │
│  │ INFO FEHLT · 1                                              │   │
│  │ ○ Rechnung Nr. 4711          Morgen           ◇ Info fehlt   │   │
│  │ ─────────────────────────────────────────────────────────── │   │
│  │ OFFEN · 2                                                   │   │
│  │ ○ Steuerunterlagen           ● Heute 11:00    (rot nur wenn  │   │
│  │                                                überfällig)   │   │
│  └──────────────────────────────────────────────────────────────┘   │
└▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓┘
```

Änderungen gegenüber heute:
- Fälligkeit = Text mit Symbol (Meta, sekundär); nur „Heute“ (Orange) und „Überfällig“ (Rot) bekommen Farbe. „Morgen“ ist **nicht** mehr blau.
- Status: nur **ein** Chip pro Zeile, und zwar der Zustand, der Handlung verlangt (Läuft = Bernstein, Info fehlt = Lila). „Offen“ hat keinen Chip.
- Gruppenköpfe Label-Stufe, Haarlinie statt Abstand; Gruppen kollabieren mit Soft-Feder.
- Aktionen (▶ ★ ✎ 🗑) erscheinen nur bei Hover/Fokus, gleiten 6 pt ein.
- Eine primäre Aktion pro Bild: „Heute planen“ (Glas-Kapsel). Plus-Knopf in Eingabe wird erst bei Text aktiv (Bernstein).

### 4.3 Chat

```
┌▓ Obsidian ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓┐
│  ░ ▣Heute  ☑Aufgaben  ✎Notizen  [💬Chat]  ▦Kalender  ⋯  ░          │
│                                                                    │
│   ● claude-sonnet-4.5  ⌄                           🗑 Verlauf leeren│
│                                                                    │
│                                        ┌─────────────────────────┐ │
│                                        │ Was steht heute an?     │ │  Nutzer:
│                                        └─────────────────────────┘ │  Fläche 2, rechts, Kapsel-Ecken
│   (◕‿◕)  Drei Termine, zwei Aufgaben –                              │  Lumi: Avatar 28, Text direkt
│          und die Steuererklärung ist                               │  auf Obsidian (kein Kasten)
│          überfällig.                                               │
│                                        ┌─────────────────────────┐ │
│                                        │ Erinnere mich morgen    │ │
│                                        │ um 8 an den Wochenplan. │ │
│                                        └─────────────────────────┘ │
│          ┌─ ✓ Aufgabe angelegt: Wochenplan ──── ⌘Z Rückgängig ─┐   │  Aktion = Karte, grüner
│          └──────────────────────────────────────────────────────┘   │  Haken, Rückgängig-Knopf
│   (◕‿◕)  Erledigt – ich erinnere dich morgen um 08:00.             │
│                                                                    │
│  ┌░░ Glas-Kapsel ░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░┐   │
│  │ Weiterschreiben …                         🎙   ⌘⏎  (↑)     │   │
│  └░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░┘   │
└▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓┘
```

- Nutzer-Blasen werden **Fläche 2**, nicht mehr gleich grau wie Lumis Antworten; Lumi spricht **ohne Blase** (Text 14 pt, Zeilenhöhe 1,45, Max. Breite 520), dadurch klare Rollen und weniger visuelles Rauschen.
- Avatar (Maskottchen) erscheint beim ersten Absatz einer Antwort und trägt die Stimmung (denkt = Blau, fertig = Grün); beim Tippen wachsen die drei Punkte aus dem Avatar.
- Werkzeug-Aktionen werden eigene Ereigniskarten (Symbol, Ergebnis, Rückgängig) – das ist die zentrale Vertrauensfläche.
- Modellname als kleines Glas-Menü, Statuspunkt grün/rot.
- Senden-Knopf: inaktiv `#FFFFFF @ 14 %`, aktiv Bernstein mit dunklem Pfeil (Kontrast ≥ 4,5:1).

---

## 5. Begründungen pro Entscheidung

| Entscheidung | Begründung / Quelle |
|---|---|
| Insel reines `#000` + Kantenlicht | Verschmelzung mit Hardware-Notch (Ist-Stand-Stärke); Kantenlicht gibt Tahoe-typische „Politur“ ohne Transparenz. Referenzen 5–8 zeigen identische Notch-Verschmelzung. |
| Glas nur für Steuerung, Inhalt opak | HIG Materials (Ref. 1): Glas nicht im Inhalts-Layer, sparsam; Kritik an Lesbarkeit (Ref. 12, 13). |
| Kein Glas auf Glas, kein „Clear“ | WWDC25 (Ref. 2) und HIG: Clear nur über Medien; Lumi hat keine Medien dahinter. |
| Fallback `.ultraThinMaterial` | App-Mindestversion macOS 14; `glassEffect` erst macOS 26. |
| Eine Akzentfarbe pro Zustand, Status per Symbol+Form | Ist-Schwäche 3; Barrierefreiheit (nicht nur Farbe); Raycast/Things-Zurückhaltung (Ref. 15). |
| Orange (heute) / Lila (Info fehlt) trennen | Amber/Orange waren fast identisch (Ist-Schwäche 3). |
| Mood-Glow als Marken-Merkmal | Alleinstellung ggü. NotchNook/Alcove/Atoll (Ref. 5, 7, 8), die Medien/System-HUDs zeigen; Lumi hat Persönlichkeit. Zustandsgesteuerte Figur = Rive-Muster (Ref. 14, Vendor-Quelle, deshalb nur das Prinzip übernommen, kein Tool-Wechsel). |
| SF Rounded für Zahlen/Titel, 6-Stufen-Skala, ≥ 11 pt | Ist-Schwäche 4; Rounded passt zur Figur; Zahlen in der Notch sind kleine Display-Elemente. |
| Konzentrische Radien | WWDC25 (Ref. 3) und `IslandShape` hat schon passende Ohren. |
| Morph + 3 Tempi | Ist-Schwäche 7; Alcove/Dribbble-Muster (Ref. 8, 11): Form wächst, Inhalt folgt. |
| Mac-typisch (Hover, ⌘-Kürzel, Tastatur) statt iPhone-Kopie | Apple-Forum-Hinweis (Ref. 10); Raycast (Ref. 15). |
| Nutzerblase ja, Lumi-Antwort ohne Blase | Chat-Schwäche 5; reduziert Chrome, Rollen werden über Form (Blase vs. Fließtext) und Avatar erkennbar. |
| Reduce-Motion/Transparency-Pfad | HIG-Hinweis zu Systemeinstellungen (Ref. 1). |

---

## 6. Umsetzungs-Hinweise (nur Vorschlag, nichts geändert)

1. `Theme` erweitern: Tokens `surface0/1/2`, `hairline`, `accent*` (Dunkel/Hell), Typo-Stufen (`Theme.font(.title)`), 3 Animationen (`snappy/standard/soft`).
2. Neuer `GlassBar`-Modifier (macOS 26: `glassEffect`, sonst Material) – einziger Ort für Glas.
3. `IslandShape`-Morph beibehalten; nur Radien/Tempo vereinheitlichen.
4. Status-Chips in `Components.swift` (`Chip`, `Banner`) auf „Symbol+Text, Akzent @ 14 %“ umstellen; Datums-Pille entfernen.
5. Chat: Avatar-Zeile und Ereigniskarte als neue Komponenten.

**Nicht geprüft / Risiken:** Farbwerte und Kontraste sind per Kopf/Näherung gesetzt, nicht mit einem Kontrast-Tool gemessen (Hex vor Übernahme prüfen). Kantenlicht-Glow und `glassEffect` wurden nicht im Prototyp getestet; Performance bei Dauer-Atmen auf Intel-Macs offen. Trendaussagen für 2026 stützen sich auf wenige Suchtreffer (viel Material von 2025).

# D – Designsystem, Dichte, Barrierefreiheit: Konzept „Stille Dichte“

Rolle: Senior Product-/Design-Systems-Designer. Stand: 28.11.2026. Nur Recherche und Konzept, es wurde kein Code geändert.
Kontrastwerte sind nach WCAG-2.x-Formel (relative Luminanz) selbst berechnet; Chip = Farbe mit 16 % (dunkel) bzw. 12 % (hell) Deckkraft über der Fläche.

---

## 1. Ist-Stand-Audit

Gelesen: README, ANLEITUNG, 6 Screenshots (Aufgaben, Kalender-Konflikt, Heute/Fokus u. a.), `Components.swift` (`enum Theme`), `IslandLayout.swift`, `IslandView.swift`; dazu Stichproben per grep über `mac/Sources/TabyUI`.

### 1.1 Vorhandene Tokens

| Bereich | Ist | Bewertung |
|---|---|---|
| Fläche | `card` = rgb(.055,.059,.067) ≈ #0E0F11; `raised` = Weiß 6 %, `capsule` 9 %, `*Hover` 10 %/15 % | Nur Weiß-Alpha-Stufen, kein heller Modus, keine echten Hex-Tokens |
| Text | Weiß 94 % / 74 % / 62 % | Auf #0E0F11 17,0 / 10,6 / 7,7 : 1, gut. Ausreißer siehe 1.3 |
| Akzent/Status | red, amber, green, blue, purple, teal, orange (feste RGB) | Gute Dark-Werte (Text auf Chip 5,7 bis 8,6 : 1), aber kein Hell-Gegenstück, `blue` doppelt belegt (Lokal und Microsoft) |
| Abstand | `Theme.pad = 12`, `cardInset 10`, `cardPadding 12`, `bottomInset 12`, sonst ad hoc (2, 3, 4, 5, 6, 7, 8, 9, 10 …) | Keine Skala |
| Radien | `Theme.radius = 18`, Schale 26, im Code 10 (31×), 12 (25×), 14 (13×), 16 (5×), 8, 9, 7, 5, 4 … | 11 verschiedene Werte, nur einer als Token |
| Schrift | Ausschließlich `.system(size:)`: 11 pt 267×, 12 pt 236×, 13 pt 131×, 10 pt 64×, 9 pt 9×, dazu 10,5 / 11,5 / 12,5 | Keine Textstile; 9 pt liegt unter dem HIG-Minimum für macOS (10 pt) |
| Bewegung | `spring` .38/.78, `snappy` .24/.72, `pop` .30/.45 (federnd) | Reduce Motion wird an ca. 30 Stellen beachtet, aber nicht zentral im Token |
| Elevation | Kein Token; Rand als Weiß 6 bis 8 %, Schatten nur lokal | Dunkel auf dunkel trägt die Tiefe nur über Alpha-Ränder |

### 1.2 Inkonsistenzen (aus Screenshots und Code)

1. Kalender: Quelle wird nur über Farbe (Balken plus Chip) codiert. „Lokal“ und „Microsoft“ teilen sich Blau, Apple ist Rot und kollidiert mit der Fehlerfarbe.
2. Aufgaben nach Stand gruppiert: Die Zeile zeigt zusätzlich den Stand-Chip („In Bearbeitung“ unter der Gruppe „IN BEARBEITUNG“). Das ist redundant und kostet Platz.
3. Zeilenhöhe: Aufgabenzeilen sind in „Aufgaben“ ca. 50 px und in „Heute“ ca. 49 px hoch (Screenshot, etwa 40 pt geschätzt), die Kalenderkarten ca. 70 px. Es gibt keine definierte Dichtestufe.
4. Sektionsköpfe uneinheitlich: Aufgaben = Chevron + VERSALIEN + Zähler; Heute = farbiges Symbol + VERSALIEN + Zähler; Kalender = farbiges „Heute“ + Datum. Drei Muster für dieselbe Rolle.
5. Header-Aktionen: „Heute planen“ als Text-Knopf neben einem reinen Symbol (Filter); im Kalender nur Symbole plus Segment-Chips. Primär/sekundär ist nicht unterscheidbar.
6. Chips haben zwei Familien: gefüllte Kapsel mit Tönung (Status) und neutrale Kapsel (Filter „Alle/Arbeit“). Beide sehen fast gleich aus, bedeuten aber „Zustand“ vs. „Schalter“.
7. Karten: Heute nutzt getönte Verlaufskarte (Fokus, Tagessatz), Aufgaben flache Zeilen, Kalender Tönung pro Quelle. Drei Kartenstile ohne Regel.

### 1.3 Kontrast, Fokus, Tastatur, VoiceOver

| Befund | Wert | Norm | Schwere |
|---|---|---|---|
| Zähler/Hilfstext Weiß 35 % (`Components.swift` Z. 339, 345) | ca. 3,2 : 1 | WCAG 1.4.3: 4,5 : 1 für Text unter 18 pt | hoch |
| Häkchen-Ring unmarkiert: Weiß 32 % | ca. 2,9 : 1 | WCAG 1.4.11: 3 : 1 für Bedienelement-Grenzen | hoch |
| Eingabefeld-Fokus: Rand Weiß 22 % | ca. 2 : 1 | 1.4.11 / Fokus sichtbar | hoch |
| Deaktivierte Knöpfe: `opacity(0.4)` | unter 3 : 1 | von 1.4.3 ausgenommen, aber ohne zweite Kennzeichnung | niedrig |
| Rand Weiß 6 bis 8 % an Karten | ca. 1,3 : 1 | rein dekorativ, darf so bleiben | ok |
| Text 9 pt (9 Stellen), 10 pt (64 Stellen) | | HIG macOS: Minimum 10 pt, Standard 13 pt | mittel |
| Textgröße fest, kein Skalierungsregler | | HIG: nach Möglichkeit mindestens 200 % vergrößerbar (macOS hat kein Dynamic Type, also eigener Regler nötig) | mittel |
| Tastatur: nur ca. 10 Stellen mit `focusable`/`onKeyPress`/`onExitCommand` | | Full Keyboard Access (HIG) | hoch |
| Fokusring an Knöpfen/Zeilen: In Stichprobe nur Hover-Zustand, kein eigener Fokuszustand | | WCAG 2.4.7 (AA), 2.4.13 (AAA) | hoch |
| VoiceOver: ca. 170 `accessibility*`-Stellen, gute Labels an Reitern, Schaltern, Häkchen („Erledigt/Abhaken“), Schalter mit Wert „an/aus“; 125 `.help`-Tooltips | | Gute Basis; Hover-Hilfe ersetzt kein Label | ok |
| Reduce Motion: an ca. 30 Stellen (Symboleffekte, Übergänge) | | Gut; federnde `pop` sollte ganz entfallen | ok |
| Zielgrößen: Symbol-Knöpfe visuell 20 bis 26 pt (Kopfzeile), Ziel nicht überall gesichert | | WCAG 2.5.8 AA: mind. 24×24; HIG macOS: Standard 28, Minimum 20 | mittel |
| Farbe als einziger Träger (Kalenderquelle, Fälligkeit „Heute/Morgen“) | | HIG: nicht nur Farbe; WCAG 1.4.1 | mittel (Chips haben Text, Kalenderbalken nicht) |

### 1.4 Dichte der Listen (Screenshots)

- „Aufgaben“ (574 pt nutzbare Breite) zeigt 5 Aufgaben plus 3 Gruppenköpfe plus Eingabe plus Filter-Chips in 380 pt Höhe; pro Zeile maximal 2 Chips. Das Raster ist sauber, aber die Zeile ist mit ca. 40 pt für eine Tastaturliste zu locker; Raycast/Linear arbeiten bei 28 bis 32 pt.
- „Heute“ bündelt Fokuskarte, Tagessatz, zwei Sektionen; der Tagessatz („2 Aufgaben offen, 1 überfällig“) wiederholt die Zähler der Sektionen und frisst ca. 60 pt.
- Kalender: Konfliktkarte (ca. 130 pt) verdrängt auf 380 pt Höhe fast zwei von drei Terminen; sie ist optisch korrekt (Warnsymbol, Text, sicherer Standard „Abbrechen“ als primär), braucht aber `alert`-Semantik und eine kompaktere Variante.

---

## 2. Recherche (Stand Ende 2026)

Methode: WebSearch und WebFetch. Quellen sind unten einzeln als „gelesen“ (Seite abgerufen) oder „Treffer“ (nur Suchzusammenfassung) markiert.

| # | Referenz | URL | Erkenntnis für Lumi | Status |
|---|---|---|---|---|
| 1 | Linear, „Behind the latest design refresh“ | https://linear.app/now/behind-the-latest-design-refresh | „Struktur spüren, nicht sehen“: Trennlinien weicher, Navigation dimmen, Icons kleiner, keine farbigen Icon-Hintergründe, Grau wärmer und weniger gesättigt, kompakte Tabs. Gilt direkt für Lumis Sektionsköpfe und Chips. | gelesen |
| 2 | Linear, „How we redesigned the Linear UI“ und Changelog 2024-03-20 / 2026-03-12 (UI-Refresh) | https://linear.app/blog/how-we-redesigned-the-linear-ui · https://linear.app/changelog/2026-03-12-ui-refresh | Themen auf LCH statt HSL, wenige Basisvariablen (Grund, Akzent, Kontrast) erzeugen alle Flächen; Elevation für Flächen/Dialoge; mehr Kontrast im Standard, Inbox dichter. Vorbild für Lumis 3-Parameter-Tokens. | Treffer (Details Dichte unbelegt; „13 px“-Zahl nur aus Drittblog, nicht verwendet) |
| 3 | Apple HIG „Accessibility“ | https://developer.apple.com/design/human-interface-guidelines/accessibility.md | macOS: Schrift Standard 13 / Minimum 10 pt; Steuerelemente Standard 28 / Minimum 20 pt; ca. 12 pt Abstand um Knöpfe mit Rand; Kontrast 4,5 : 1 bis 17 pt; „Increase Contrast“ bedienen; nicht nur Farbe; Full Keyboard Access; zeitgesteuerte UI vermeiden; Reduce Motion: Federn straffen, Bewegung durch Einblenden ersetzen; bei schwer rückholbaren Aktionen zweimal bestätigen. | gelesen |
| 4 | Apple HIG „Dark Mode“, „Color“, „Typography“ | https://developer.apple.com/design/human-interface-guidelines/dark-mode.md · …/color.md · …/typography.md | Dark Mode nutzt höheren Kontrast für Vordergrund; eigene Farben mit mind. 4,5 : 1, bei kleinem Text 7 : 1 anstreben; Farben in hell, dunkel und erhöhtem Kontrast prüfen; Textstile statt feste Größen. | Treffer |
| 5 | W3C, „What’s new in WCAG 2.2“ und „Understanding 1.4.3“ | https://www.w3.org/WAI/standards-guidelines/wcag/new-in-22/ · https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html | 2.4.11 Fokus nicht verdeckt (AA), 2.4.13 Fokus-Erscheinung (AAA), 2.5.8 Zielgröße mind. 24×24 (AA); 1.4.3: 4,5 : 1 / 3 : 1 groß; 1.4.11 Nicht-Text 3 : 1. | gelesen (1.4.3) / Treffer (2.2-Neuheiten, Sekundärquellen) |
| 6 | Raycast, „A technical deep dive into the new Raycast“ und Design-Analyse | https://raycast.com/blog/a-technical-deep-dive-into-the-new-raycast · https://blakecrosley.com/guides/design/raycast | Eigene Listenzeilen und Kürzel, weil Standardkomponenten für Tastatur-zuerst nicht taugen; kompakte, gleichförmige Zeilen, hochkontrastige Auswahl, Kürzel inline sichtbar statt nur im Tooltip. Lumi hat 125 Tooltips, aber kaum sichtbare Kürzel. | Treffer (Drittanalyse ist sekundär) |
| 7 | Things 3 (Vergleich „warme Produktivität“) | https://claudskills.com/skills/desktop-utility-design/SKILL.md | Größere Ziele, rundere Ecken, weiche Schatten; Gegenpol zu Raycast. Dient nur als Einordnung (wählbare Dichte), nicht als Beleg. Todoist-Quelle: keine brauchbare gefunden. | Treffer, schwach |
| 8 | Notion Calendar / Cron | https://blakecrosley.com/guides/design/notion-calendar · https://www.notion.com/blog/introducing-notion-calendar | Minimale Oberfläche, Tastatur trägt die Komplexität; Doppelbuchung ist die Motivation für zusammengeführte Kalender. Wie Konflikte dargestellt werden, war nicht auffindbar, deshalb Lumi-eigene Lösung (Abschnitt 6). | Treffer, Konfliktdarstellung unbelegt |
| 9 | Arc (Sidebar und Command-Bar) | https://blakecrosley.com/blog/design-study-arc · https://tidbits.com/2023/05/01/arc-will-change-the-way-you-work-on-the-web/ | Chrome in eine schmale, ausblendbare Leiste; Kommandoleiste sucht über alles. Passt zu Lumis Seitenfeld (220 pt) und einem globalen Befehl „Gehe zu …“. | Treffer |
| 10 | Bento-Leitfäden 2026 | https://www.saasframe.io/blog/designing-bento-grids-that-actually-work-a-2026-practical-guide | Jede Kachel hat eine Aufgabe; Größen als Vielfache einer Einheit; gleiche Lücken; Radius 16 bis 24; Dunkel in Schichten (z. B. #050505 / #0d0d0d / #141414), Marke nur als Akzent, 1-px-Rand; Kontrast in beiden Themes prüfen. | Treffer (Hex-Werte aus Tutorials, nicht normativ) |
| 11 | SwiftUI-Token-Guides | https://dev.to/swift_pal/swiftui-design-system-a-complete-guide-to-building-consistent-ui-components-2025-299k · https://www.designsystemscollective.com/building-a-swiftui-design-system-part-1-color-2ea75035e691 · https://swift-engineer.pages.dev/03-design-hig/design-tokens | Drei Schichten Primitive, Semantik, Komponente; nur Semantik veröffentlichen; Asset-Catalog mit Varianten Hell/Dunkel/hoher Kontrast statt Invertieren; im Dunkeln entsättigter Grund, hellerer Akzent. | Treffer |
| 12 | DynamicNotchKit und Notch-Apps | https://github.com/MrKai77/DynamicNotchKit · https://alternativeto.net/software/casement-for-mac/about/ | Notch-Overlays sind meist `NSPanel`; macOS verschluckt Klicks in der Notch-Zone; keine Dokumentation zu VoiceOver/Tastaturfokus gefunden. Casement wirbt mit VoiceOver, Tastatur, Reduce Motion, Increase Contrast (Herstellerbehauptung). Lumi muss das also selbst prüfen. | Treffer, Lücke benannt |
| 13 | Mobbin Toast-Muster | https://mobbin.com/explore/web/ui-elements/toast | Etwa 59 Beispiele, gruppiert nach Bestätigung, Fehler, Hochladen, Anlegen, Kopieren; Login-Wand, Details nicht sichtbar. Nur zur Bestätigung, dass „Rückgängig“-Toast Standard ist. | nur Teaser |

Nicht erreichbar bzw. nicht belegt (ehrlich):
- Reddit: WebFetch hat die Domain blockiert. Keine Community-Meinungen belegt.
- Dribbble: Seite lieferte leeren Inhalt (JavaScript). Pinterest nicht versucht (Anmeldung/Bot-Schutz zu erwarten). Es gibt deshalb keine Dribbble-/Pinterest-Moodboards als Beleg.
- Mobbin: nur Teaser hinter Login.
- Todoist und Things: keine Primärquellen gefunden; Aussagen zu ihnen sind nur Einordnung.
- Wie Raycast/Linear exakte Zeilenhöhen setzen: nicht primär belegt, die 28/34/40 pt unten sind meine Setzung auf Basis HIG (Steuerelement 28) und Eigenmessung der Screenshots.

---

## 3. Konzept: „Stille Dichte“

**Leitidee.** Lumi sitzt neben der Arbeit und darf nicht schreien. Die Insel verschmilzt mit der schwarzen Notch; Inhalt wird über Helligkeit gestuft, nicht über Rahmen und Farbflächen. Ruhig im Normalzustand, dicht auf Wunsch, laut nur bei Konflikt, Fehler oder Bestätigung.

Fünf Regeln:
1. Struktur spüren, nicht sehen (Linear): Flächen und Abstand statt Linien; Rand nur dort, wo er ein Bedienelement abgrenzt (3 : 1).
2. Farbe ist Bedeutung, nie einziger Träger: jede Statusfarbe hat Form oder Symbol plus Text.
3. Eine Zeile, eine Aufgabe: nie mehr als zwei Chips; was die Gruppe schon sagt, steht nicht noch einmal in der Zeile.
4. Tastatur zuerst, Maus gleichwertig: jeder Weg per Pfeil, Return, Leertaste, Esc; Kürzel stehen sichtbar rechts, nicht nur im Tooltip.
5. Bewegung ist Zugabe: Reduce Motion ersetzt Federn durch 120-ms-Einblenden.

Die Schale (Insel, Notch-Streifen) bleibt immer #000000, weil sie mit der Hardware verschmelzen muss. „Hell“ gilt für abgelöste Fenster (Notizen, Einstellungen, Erklär-Fenster) und optional für die Inhaltsfläche der Insel (Einstellung „Insel: Dunkel/Hell/System“, Standard Dunkel).

### 3.1 Token-Set

Drei Schichten: Primitive (Rohwerte, nur im Theme-File), Semantik (`Theme.surface1`, `Theme.textSecondary` …), Komponente (`Row.height`). Im Code als Asset-Catalog-Colors mit Varianten Hell / Dunkel / jeweils „Hoher Kontrast“ oder als `Color(light:dark:)` mit `@Environment(\.colorSchemeContrast)`.

#### Flächen und Ränder

| Token | Dunkel | Hell | Hinweis |
|---|---|---|---|
| `shell` | #000000 | #000000 | Notch/Insel-Streifen, nicht umstellen |
| `canvas` | #0B0C0E | #F5F5F7 | Grund hinter Karten |
| `surface1` (Karte) | #121316 | #FFFFFF | ersetzt `Theme.card` (#0E0F11) |
| `surface2` (erhöht, Zeile gewählt, Popover) | #1A1C20 | #EDEEF1 | ersetzt `raised` |
| `surface3` (Hover, Toast, Dialog) | #23262B | #E2E4E9 | ersetzt `capsuleHover` |
| `borderSubtle` | Weiß 8 % | Schwarz 8 % | dekorativ, darf unter 3 : 1 |
| `borderStrong` (Eingabe, Häkchen-Ring, Chip-Umriss) | #646A74 | #767C87 | dunkel 3,4 : 1 auf surface1 und 3,1 : 1 auf surface2; hell ca. 4 : 1 auf Weiß |
| `focusRing` | #8DB4FF | #2557D6 | dunkel 8,9 : 1 auf surface1; hell 6,2 : 1 auf Weiß |
| `accent` | #7AA7FF | #2557D6 | dunkel 7,8 : 1, hell 6,2 : 1 auf Weiß; Knopftext #0B0C0E auf Akzent 8,2 : 1 |

#### Text (auf surface1; Werte auf canvas/surface2/surface3 in Klammern, dunkel)

| Token | Dunkel | Kontrast dunkel | Hell | Kontrast hell (auf Weiß / canvas / surface2) |
|---|---|---|---|---|
| `text` | #F2F3F5 | 16,7 (17,6 / 15,4 / 13,7) | #16181D | 17,8 / 16,3 / 15,3 |
| `textSecondary` | #B4B8C0 | 9,3 (9,8 / 8,6 / 7,6) | #4A4F59 | 8,2 / 7,6 / 7,1 |
| `textTertiary` (Meta, Zähler) | #8E939C | 6,0 (6,3 / 5,5 / 4,9) | #636874 | 5,6 / 5,1 / 4,8 |
| `textDisabled` | #6B7078 | 3,7 | #9AA0AA | 2,6 (ausgenommen, zusätzlich durchgestrichen oder „nicht verfügbar“ in Hilfetext) |

Regel: Kein Text unter `textTertiary`. Das ersetzt das Weiß-35-%-Muster (3,2 : 1).

#### Status- und Kategoriefarben (Text bzw. Symbol auf surface1; „Chip“ = auf eigener Tönung)

| Token | Dunkel | auf Fläche | auf Chip (16 %) | Hell | auf Weiß | auf Chip (12 %) | Form-Partner |
|---|---|---|---|---|---|---|---|
| `danger` | #FF7A73 | 7,3 | 5,8 | #C5221F | 5,8 | 4,8 | Ausrufezeichen, „Überfällig“ |
| `warning` | #FFC25C | 11,6 | 8,2 | #8A5A00 | 5,9 | 5,0 | Dreieck / Uhr |
| `success` | #5BE08F | 11,1 | 7,9 | #13703A | 6,2 | 5,2 | Haken |
| `info` | #6CA8FF | 7,7 | 5,9 | #1F5FD1 | 5,8 | 4,9 | Info-Kreis / Play |
| `catPurple` | #B79CFF | 8,2 | 6,2 | #6B45C9 | 6,3 | 5,3 | Raute |
| `catTeal` | #53D8D0 | 10,7 | 7,7 | #0A706B | 5,9 | 5,0 | Dreieck |
| `catOrange` | #FF9650 | 8,6 | 6,5 | #B3470A | 5,5 | 4,6 | Frage / „Info fehlt“ |

Kalenderquellen bekommen Form statt zweitem Blau: Lokal = Kreis (`info`), Apple = Quadrat (`danger` wird dafür nicht mehr genutzt, stattdessen `catOrange`), Notion = Raute (`catPurple`), ICS = Dreieck (`catTeal`), CalDAV = Sechseck (`success`), Microsoft = Kreis mit Rand (`info`, gefüllt vs. Ring). Rot bleibt dem Status vorbehalten.

#### Abstand (4-pt-Raster)

| Token | pt | Verwendung |
|---|---|---|
| `s0` | 2 | Symbol-zu-Text in Chips |
| `s1` | 4 | Chip-Innen vertikal, enge Gruppen |
| `s2` | 8 | Zeilen-Innen horizontal, Lücke zwischen Chips |
| `s3` | 12 | Karteninnenabstand (`cardPadding`), Lücke zwischen Karten, Inselrand (`cardInset` 10 wird 12) |
| `s4` | 16 | Abstand zwischen Sektionen |
| `s5` | 24 | große Gruppen, Leerzustand |
| `s6` | 32 | Leerzustand-Illustration, Setup |

#### Radien

| Token | pt | Verwendung |
|---|---|---|
| `rXS` | 4 | Tastenkappe (Kürzel-Anzeige), Zähler-Badge |
| `rS` | 8 | Zeile (Hover/Auswahl), Menüeintrag, kleine Knöpfe |
| `rM` | 12 | Eingabe, Karte, Konfliktkarte, Toast |
| `rL` | 16 | Bento-Kachel, Fokuskarte |
| `rShell` | 26 | Insel (schon so) |
| `rPill` | ∞ | Chips, Segmente, Knopf mit Text |

Abbildung Alt → Neu: 7/8/9/10 → 8; 12/14 → 12; 16/18 → 16; 4/5 → 4. `Theme.radius = 18` entfällt.

#### Typografie (SF Pro; Zahlen/Timer SF Rounded mit `monospacedDigit`)

| Stil | Größe/Gewicht | Zeilenhöhe | Ersetzt | Verwendung |
|---|---|---|---|---|
| `display` | 26 / Medium Rounded | 30 | 24/26 pt | Fokus-Timer, Leerzustand |
| `title` | 17 / Semibold | 22 | 15/16/18/20 pt | Reiterkopf („Aufgaben“, „Guten Morgen“) |
| `headline` | 13 / Semibold | 18 | 13 semibold | Kartentitel, primäre Knopftexte |
| `body` | 13 / Regular | 18 | 13 regular | Zeilentitel, Eingabe, Chat |
| `callout` | 12 / Medium | 16 | 12 pt (236×) | Zeilen-Meta, sekundäre Knöpfe |
| `caption` | 11 / Medium | 14 | 11 pt (267×) | Chips, Zähler, Zeit, Sektionskopf (Versalien +0,5 Spreizung) |
| `micro` | 10 / Semibold | 12 | 9/10 pt | nur Symbolinhalt in 20-pt-Steuerelementen (HIG-Minimum), nie Fließtext |

Regeln: 9 pt entfällt. Rhythmus Titel : Body : Meta = 17 : 13 : 11. Textgröße-Regler (Einstellungen → Darstellung): 100 % / 115 % / 130 % / 150 % als Faktor `Theme.scale` auf alle Stile, Höhen wachsen mit (Zeilenhöhe = max(Min, Zeilenhöhe der Schrift + 2·s1)). Größer als 150 % wird die Insel höher gescrollt, nicht breiter.

#### Elevation (dunkel: Helligkeit statt Schatten)

| Stufe | Fläche | Rand | Schatten | Verwendung |
|---|---|---|---|---|
| E0 | canvas | keiner | keiner | Grund |
| E1 | surface1 | `borderSubtle` | keiner | Karte, Zeile |
| E2 | surface2 | `borderSubtle` 12 % + oben 1 px Weiß 6 % | 0 8 24 Schwarz 50 % | Popover, Menü, Tooltip |
| E3 | surface3 | wie E2 | 0 12 32 Schwarz 60 % | Toast, Bestätigungskarte, Kommando-Palette |

Hell: gleiche Stufen, Schatten 0 1 2 / 0 4 12 / 0 8 24 in rgba(16,24,40, .08/.12/.16). Bei Reduce Transparency/Increase Contrast: keine Verläufe oder Materialien, Rand `borderStrong`.

#### Bewegung

| Token | Wert | Bei Reduce Motion |
|---|---|---|
| `motionFast` | 120 ms easeOut | gleich |
| `motionBase` | 200 ms easeInOut | 120 ms Einblenden, keine Skalierung/Verschiebung |
| `motionSpring` | spring(.34, .86) (straffer als `spring` heute) | entfällt, `motionFast` |
| `pop` (bouncy .45) | nur Belohnung beim Abhaken | entfällt |

#### Größen (Zielgrößen, in Zeilen/Symbolen)

- Symbol-Knopf: Ziel 28×28 (HIG-Standard), sichtbar 20 bis 24. Nie unter 24×24 (WCAG 2.5.8), nie unter 20 (HIG-Minimum).
- Häkchen: sichtbar 18, Ziel 28×28 (Zeile mindestens 28 hoch).
- Chip: sichtbar 22 hoch, wenn klickbar Ziel 28 hoch.
- Abstand zwischen klickbaren Zielen ohne Rand: mind. 8 pt (HIG empfiehlt ca. 12 bei Rand).

### 3.2 Dichtestufen (Einstellung „Dichte“)

| Stufe | Zeile | Zeilen sichtbar in 380 pt (nach Abzug Kopf/Eingabe/Filter ca. 250 pt) | Wann |
|---|---|---|---|
| Kompakt | 28 pt | ca. 9 | Tastatur-Profis, kleine Bildschirme |
| Normal (Standard) | 34 pt | ca. 7 | Ausgewogen |
| Luftig | 42 pt | ca. 6 | Maus/Touch-Pad, Things-Stil |

Heute ca. 40 pt, ca. 6 Zeilen. Gewinn Kompakt: +50 % Zeilen bei gleicher Insel. Kompakt entfällt nicht unter 28 (HIG-Standard für Steuerelemente).

---

## 4. Komponenten mit Zuständen

Legende Zustände: Ruhe · Hover · Fokus (Tastatur) · Gedrückt · Ausgewählt · Deaktiviert · Laden · Fehler.
Allgemein: Fokus = 2-pt-`focusRing`, 2 pt Abstand, folgt dem Radius; nie nur Hover.

### 4.1 Karte (`Card`)

Varianten: `flat` (E1, Standard, ersetzt getönte Verläufe), `tone(status)` (Tönung 8 % plus Linksbalken 3 pt in Statusfarbe plus Symbol, nur für Konflikt/Fokus/Fehler), `bento` (rL).
- Ruhe: surface1, `borderSubtle`, innen `s3`.
- Hover (nur wenn klickbar): surface2.
- Fokus: Ring außen. Ausgewählt: surface2 plus 3-pt-Balken `accent`.
- Fehler/Warnung: `tone`, Titel in Statusfarbe, `role: alert`.
- Laden: Skelett-Zeilen (surface2, kein Schimmer bei Reduce Motion), Text „Lädt …“ für VoiceOver.

### 4.2 Zeile (`Row`) – Liste

Aufbau (Normal 34 pt): [Häkchen 18] · Titel (body, 1 Zeile, Kürzung hinten) · Meta (caption textTertiary: Dauer, #Kennzeichen) · bis zu 2 Chips · Kürzel/Aktion nur bei Hover/Fokus.
- Ruhe: transparent. Hover: surface2, `rS`; rechts erscheinen ⋯ und sichtbare Kürzel („⏎ Öffnen · ␣ Erledigt“).
- Fokus: Ring innen (Zeile hat Platz), kein Zusatz-Hover nötig.
- Ausgewählt (Mehrfach, ⇧): surface2 plus Balken `accent`.
- Erledigt: Titel textTertiary durchgestrichen plus Häkchen gefüllt `success` (nicht nur Farbe: Strich).
- Überfällig: Chip `danger` mit „!“ plus Datum, keine rote Zeile.
- Laden/Ändern (z. B. Notion-Rücksync): Häkchen ersetzt durch 14-pt-Drehpunkt, `accessibilityValue: „wird gesendet“`.
- Fehler: Zeile bleibt, Symbol `danger` + Tooltip „Nicht gespeichert, erneut versuchen“, Fokus bleibt in der Zeile.
- Gruppiert nach Stand: Stand-Chip entfällt (Befund 1.2/2).

### 4.3 Chip (`Chip`)

Zwei klar getrennte Familien:
- Status-Chip (nicht klickbar): Tönung 16 % + Symbol + Text, caption 11 pt, Höhe 22, rPill. Text in Statusfarbe, Kontrast Tabelle 3.1 (min 5,8 dunkel / 4,8 hell).
- Filter-Chip (Schalter): neutral surface2 + `borderStrong`-Umriss (1,4.11), Höhe 22 sichtbar / Ziel 28; ausgewählt = gefüllt `text` auf `canvas`-Text (Weiß-Pille wie heute, 17,6 : 1) plus Häkchen-Symbol (nicht nur Farbwechsel); `accessibilityAddTraits(.isToggle)` bzw. `.isSelected`.
- Fokus: Ring. Hover: surface3. Deaktiviert: textDisabled, Umriss gestrichelt.
- Obergrenze: 2 Chips je Zeile, danach „+2“-Chip mit Tooltip/Popover.

### 4.4 Eingabe (`Field`)

- Ruhe: surface2, Umriss `borderStrong` (1 pt), Platzhalter `textTertiary` (6,0 : 1).
- Fokus: Umriss `focusRing` 2 pt (ersetzt Weiß 22 %), Hintergrund unverändert.
- Fehler: Umriss `danger` 2 pt plus Symbol plus Text unter dem Feld („Dauer muss eine Zahl sein“), `accessibilityLabel` bündelt Hinweis.
- Deaktiviert: textDisabled, Umriss `borderSubtle`.
- Laden (z. B. Modell denkt): Drei-Punkte-Anzeige wie heute, bei Reduce Motion statischer Text „Lumi schreibt …“.
- Immer sichtbare Beschriftung (Label oder `accessibilityLabel`); Platzhalter ist kein Label.

### 4.5 Toast (`Toast`)

E3, `rM`, max. 360 pt breit, unten mittig in der Insel (nicht in der Notch), Symbol + 1 Zeile + optional Aktion („Rückgängig“).
- Erfolg/Info: 8 s sichtbar, Pause bei Hover/Fokus, wird per `AccessibilityNotification.Announcement` angesagt.
- VoiceOver aktiv: nicht automatisch ausblenden (HIG: zeitgesteuerte UI minimieren), schließt mit Esc oder „Schließen“.
- Fehler: bleibt, bis geschlossen; `danger`-Symbol, Aktion „Erneut versuchen“.
- Stapel: max. 3, ältere werden zu „+n weitere“.
- Reduce Motion: Einblenden statt Hochfahren.

### 4.6 Bestätigungskarte (`ConfirmCard`)

Für Konflikt („Knapp hintereinander“), Löschen, Import („Aus Datei importieren“), Mitschrift „Alle“.
- Aufbau: `tone(warning|danger)`, Symbol, Titel (headline), 1 bis 2 Sätze Folgen („Überschneidet sich mit ‚Standup‘ (Heute 09:30–09:45)“), Knopfreihe.
- Reihenfolge der Knöpfe: sichere Aktion zuerst und mit Anfangsfokus (primär, weiß), dann Alternative (ghost), die gefährliche zuletzt in `danger`-Tönung, nie als Standard.
- Schwer rückholbar (Löschen ohne Papierkorb, Import, alle Daten): zweiter Schritt (Text bestätigen oder zweiter Klick im Zustand „Sicher?“, 5 s, ohne Zeitdruck bei VoiceOver). HIG verlangt zweifache Bestätigung.
- Fokus gefangen in der Karte, Esc = Abbrechen, `accessibilityAddTraits(.isModal)` bei Import/Löschen, `alert`-Rolle beim Konflikt.
- Zustände Knopf: Ruhe, Hover (heller), Fokus (Ring), Gedrückt (−6 % Helligkeit), Deaktiviert (textDisabled, Grund im Hilfetext), Laden (Drehpunkt, Text bleibt).

---

## 5. Layout-Raster der geöffneten Insel

Maße aus `IslandLayout.swift`: Breite `openWidth` 622; Seitenfeld `sidePaneWidth` 220; Kopf `headerHeight` 40; Karten-Abstand oben 4; Rand unten 12; Reiterstreifen `bandHeight = max(Notchhöhe, 32)`; maximale Inhaltshöhe = min(0,7 × Bildschirmhöhe − 110, 820), nie unter 380 (`TabLayout.maxContentHeight`).

```
x:  0        12                                        610   622
    |  shell (#000)                                         |
    |  [ Reiterstreifen (Notch-Höhe, min 32), Reiter links/rechts der Notch ] |
y:  +--------------------------------------------------------+
    | 12 | Kopf 40: Titel (17) · Zähler · Aktionen rechts      | 12 |
    |    | 4 pt Lücke                                         |    |
    | 12 | Inhalt (574 nutzbar) 8-pt-Raster, Lücke 12        | 12 |
    |    | scrollt ab maxContent (380 … 820)                 |    |
    |    | 12 pt unten                                        |    |
    +--------------------------------------------------------+
```

- Nutzbare Breite = 622 − 2 × 12 = 598 außen; Inhalt mit Kartenpadding 12: 574. Gilt als Basis für 2-Spalten (je 281, Lücke 12) und 3-Spalten (je 183, Lücke 12) im Bento.
- Bento-Regel: Kacheln sind Vielfache von 1/3-Spalten; Höhen als Vielfache von 8. Eine große Kachel je Reiter (Fokus, Tagesplan, Konflikt), Rest kleine.
- Responsive:

| Zustand | Breite | Höhe | Spalten | Verhalten |
|---|---|---|---|---|
| Kompakt/Erfassen (`captureWidth`) | 520 | 90 bis 420 | 1 | Erklären/Einkreisen, Einzelspalte |
| Normal | 622 | 380 bis maxContent | 1 (Liste) / 2 (Heute-Bento) | Standard |
| Vergrößert (`expanded`) | 622 | bis 820 | wie Normal | mehr Zeilen, gleiche Breite |
| Geteilt/Seitenfeld | 622 + 220 = 842 | wie Normal | Seitenfeld fest 220 + Inhalt 574 | Einstellungen-Navigation, zweiter Reiter |
| Großer Text (≥ 130 %) | 622 | bis 820 | 1 | Chips umbrechen in zweite Zeile, Bento wird 1-spaltig |

- Auf kleinen Bildschirmen (13″ Air ca. 956 pt hoch → maxContent ca. 559) gilt dasselbe, scrollt früher. Notch-Zone: Reiter und Inhalt nie im mittleren Notch-Bereich; Klicks dort schluckt macOS (siehe Quelle 12).

---

## 6. Barrierefreiheits-Checkliste (prüfbar)

**Kontrast und Farbe**
- [ ] Text ≥ 4,5 : 1 in allen Flächenstufen, Hell und Dunkel (Tabelle 3.1); großer/fetter Text ≥ 3 : 1.
- [ ] Bedienelement-Grenzen, Häkchen-Ring, Eingaberand, Fokusring ≥ 3 : 1 (1.4.11); `Weiß 32 %`/`22 %` entfernt.
- [ ] Kein Weiß-35-%-Text mehr. Alle Alpha-Tokens durch Hex ersetzt.
- [ ] Status nie nur durch Farbe (Symbol/Form/Text): Chips, Kalenderquelle, Überfällig, Häkchen, Konflikt.
- [ ] Sonderfälle: „Kontrast erhöhen“ (`colorSchemeContrast`) → `borderStrong` überall, Tönungen 0 %, Text +1 Stufe; „Transparenz reduzieren“ → keine Verläufe/Materialien.

**Tastatur und Fokus**
- [ ] Jedes interaktive Element per Tab/Pfeil erreichbar; Reihenfolge Reiter → Kopfaktionen → Eingabe → Liste → Seitenfeld.
- [ ] Sichtbarer 2-pt-Fokusring an allen Elementen (2.4.7), nicht verdeckt von Kopf oder Toast (2.4.11); Toast darf Fokus nicht überdecken (Position oder Scroll-Padding).
- [ ] Liste: ↑↓ bewegen, ⏎ öffnen, ␣ erledigt, ⌘⌫ löschen (mit Rückgängig), ⌘Z, Esc schließt Popover, dann Insel.
- [ ] Insel öffnen/schließen per globalem Kürzel und per VoiceOver-Aktion („Insel öffnen“); nicht nur Klick/Hover. Beim Öffnen Fokus in die Insel (Panel muss Key-Fenster werden können), beim Schließen zurück zur vorherigen App.
- [ ] Fokusfalle nur bei Bestätigungskarte; Esc löst sie.
- [ ] Kürzel sichtbar in der Zeile/Menü; Konflikte mit Systemkürzeln vermeiden (HIG).
- [ ] Full Keyboard Access (Systemeinstellung) getestet.

**VoiceOver**
- [ ] Insel = eine Gruppe „Lumi“ (`.accessibilityElement(children: .contain)`), Reiter mit Auswahl-Merkmal (vorhanden), Sektionsköpfe als `.isHeader` für Rotor-Navigation.
- [ ] Geschlossene Notch: ein zusammenfassendes Element („Lumi, 5 offene Aufgaben, 2 ungelesene Nachrichten“), kein Durchlaufen jeder Ticker-Zeile; Wetter/Mod-Text als `accessibilityValue`.
- [ ] Jede Zeile ein Element mit Label „Titel, Stand, fällig …“ und Aktionen (`accessibilityAction`: Erledigt, Beginnen, Löschen) statt Hover-Knöpfe.
- [ ] Zustandsänderungen ansagen: Toast, Konflikt, „Fokus gestartet“, Timer nur bei Start/Ende und alle 5 Minuten, nicht sekündlich.
- [ ] Konfliktkarte `alert` mit Anfangsfokus auf dem sicheren Knopf.
- [ ] Reine Symbolknöpfe haben Label und Hilfe; Tooltip ersetzt Label nicht.
- [ ] Bilder/Maskottchen `accessibilityHidden` bzw. kurzes Label; Timer-Ring als `accessibilityValue`.

**Bewegung und Zeit**
- [ ] Reduce Motion zentral im Token (3.1), `pop`/Symboleffekte aus, Übergänge Fade.
- [ ] Kein sich selbst entfernender Inhalt, den man nicht pausieren kann (Ticker: Pause bei Hover/Fokus, Tastenkürzel zum Anhalten; Toast siehe 4.5).
- [ ] Nichts blinkt häufiger als 3×/s (Aufnahme-Punkt pulsiert langsam, bei Reduce Motion statisch plus Text „Aufnahme läuft“).

**Zielgrößen und Text**
- [ ] Alle Ziele ≥ 28 pt (Ziel) bzw. nie < 24×24 (2.5.8); Abstände ≥ 8 pt.
- [ ] Kein Text unter 11 pt (10 pt nur Glyphen), Textgrößen-Regler 100 bis 150 %, Layout bricht um statt abzuschneiden.
- [ ] Sprache gesetzt (Deutsch), Fehlertexte beschreiben Ursache und nächsten Schritt.

**Prüfung:** Xcode Accessibility Inspector (Kontrast, Elemente), VoiceOver-Durchgang je Reiter, Full Keyboard Access, „Kontrast erhöhen“, „Bewegung reduzieren“, „Transparenz reduzieren“, Hell/Dunkel, Textgröße 150 %.

---

## 7. Wireframes

Breite 574 pt Inhalt, Zeichen = Struktur, nicht maßstäblich. ● = Auswahl, ▌ = Fokus, ⚠ = Warnung.

### 7.1 Aufgabenliste, dicht (Normal, 34 pt)

```
┌───────────────────────────────────────────────────────────────────────────┐
│ Aufgaben  5 offen                          [▦ Heute planen]  [☰ Ansicht] │ Kopf 40
│ ┌───────────────────────────────────────────────────────────────────────┐ │
│ │ ＋ Neue Aufgabe …                          ⏱ 25′   ↻   📅      ⏎ Anlegen│ │ Eingabe 36
│ └───────────────────────────────────────────────────────────────────────┘ │
│ (Alle)  Arbeit  Privat  ＋                                      Filter: 2 │ Chips 28
│                                                                           │
│ ⌄ IN BEARBEITUNG 2                                                        │ Sektion 24
│ ○ Angebot prüfen                  25′  #kunde     ⏰ Mi 14. Okt.          │ Zeile 34
│▌○ Bericht schreiben               45′                                     │ Fokus-Zeile
│     ⏎ Öffnen   ␣ Erledigt   ⌘⌫ Löschen                      ▶ Beginnen   │  (nur bei Fokus)
│ ⌄ INFO FEHLT 1                                                            │
│ ○ Rechnung Nr. 4711                      ⏰ Morgen            ? Info fehlt│ max. 2 Chips
│ ⌄ OFFEN 2                                                                 │
│ ○ Steuerunterlagen                       ⚠ Überfällig · Fr 9. Okt.       │
│ ○ Zahnarzt anrufen                       ⏰ Heute 11:00                   │
└───────────────────────────────────────────────────────────────────────────┘
```
Änderungen gegenüber heute: Zeile 34 statt ca. 40 pt (Kompakt 28), Stand-Chip entfällt in der Gruppe nach Stand (nur bei „Gruppierung: keine“), Kürzel erscheinen am fokussierten Eintrag, Zähler in `textTertiary`, Sektionskopf einheitlich (Chevron + Versalien + Zähler), Eingabe mit `borderStrong`. Tastatur: ↑↓ Zeile, ← → Gruppe zu/auf, ⌘N Eingabe, / Filter.

### 7.2 Kalender mit Konflikt

```
┌───────────────────────────────────────────────────────────────────────────┐
│ Kalender                          (Heute) [7 Tage]  ↻   ✕                 │
│ ┌─▌─────────────────────────────────────────────────────────────────────┐ │
│ │▌⚠ Knapp hintereinander                                    ← Statusrolle│ │ ConfirmCard (alert)
│ │▌Überschneidet sich mit „Standup“ (Heute 09:30–09:45).                 │ │
│ │▌[ Abbrechen ]   [ Verschieben … ]   [ Trotzdem speichern ]            │ │ Fokus: Abbrechen
│ └───────────────────────────────────────────────────────────────────────┘ │
│ HEUTE  So 11. Okt.                                                        │
│ ● Standup               09:30–09:45                          ● Lokal      │
│ ⚠ Neuer Termin (Entwurf) 09:40–10:10    ← zeigt Überschneidung 5′         │ Konflikt-Zeile
│ ■ Mittag mit Lena       12:30–13:30                          ■ Apple      │
│ ◆ Design-Review         15:00–16:00                          ◆ Notion     │
└───────────────────────────────────────────────────────────────────────────┘
```
- Konfliktkarte kompakt: 2 Zeilen plus Knopfreihe (ca. 96 statt 130 pt); der Terminentwurf steht direkt darunter, so sieht man beide Beteiligten.
- Quelle = Form + Name (Kreis/Quadrat/Raute/Dreieck), Farbe zusätzlich; Rot nur für Fehler.
- Zeitangaben `callout`, `textSecondary` (9,3 : 1); Heute-Kopf in `warning` mit Symbol.
- VoiceOver liest: „Warnung: Knapp hintereinander. Überschneidet sich mit Standup, heute 9:30 bis 9:45. Knopf Abbrechen.“ Esc = Abbrechen.

### 7.3 Einstellungen (Seitenfeld 220 + Inhalt 574)

```
┌─────────────────────┬─────────────────────────────────────────────────────┐
│ Einstellungen   ⌕   │ Darstellung                                         │
│                     │ ┌─────────────────────────────────────────────────┐ │
│ ▌Darstellung        │ │ Insel           (Dunkel) Hell  System           │ │ Segment-Chips
│  Allgemein          │ │ Dichte          Kompakt (Normal) Luftig         │ │
│  Notch              │ │ Textgröße       ◀ 100 % ▶     Vorschau: Aa      │ │
│  Konten             │ │ Kontrast        Folgt System  ▾                 │ │
│  Verbindungen       │ │ Bewegung        Folgt System  ▾                 │ │
│  Musik              │ └─────────────────────────────────────────────────┘ │
│  Tastenkürzel       │ Sicherungen                                         │
│  Sicherungen        │ ┌─────────────────────────────────────────────────┐ │
│  Updates            │ │ Alles exportieren …              [ Exportieren ]│ │
│                     │ │ Aus Datei importieren …          [ Importieren ]│ │ → ConfirmCard 2-stufig
│ 8 Gruppen · ↑↓ ⏎    │ └─────────────────────────────────────────────────┘ │
└─────────────────────┴─────────────────────────────────────────────────────┘
```
- Zeile „Label links (Breite ca. 160), Steuerelement rechts“; Schalter mit Wert „an/aus“ (vorhanden), `InfoTip` bleibt, bekommt Label.
- Seitenfeld ist Liste mit Pfeiltasten und Fokusring, aktiver Eintrag mit Balken `accent` plus `.isSelected`.
- Gruppen in Karten (E1) statt Trennlinien; Texteingaben immer mit sichtbarem Label.
- Abgelöstes Einstellungsfenster folgt `System`; die Insel kann abweichen (Standard dunkel).

---

## 8. Begründung mit Quellen

| Entscheidung | Warum | Quelle |
|---|---|---|
| Schale immer #000000, Inhalt wählbar | Insel muss mit der Notch-Hardware verschmelzen; Dunkel ist Standard, Hell nur für Fenster/Option | Praxis der Notch-Apps (12), Apple Dark Mode (4) |
| Hex-Tokens statt Weiß-Alpha | Messbar prüfbar (WCAG), hell/dunkel/Kontrast als Varianten | SwiftUI-Token-Guides (11), HIG Color (4) |
| 3-Schichten-Tokens | Nur Semantik im Code verwenden; Linear leitet Flächen aus wenigen Variablen ab | (11), Linear LCH (2) |
| Elevation per Helligkeit (+ Rand), Schatten nur ab E2 | Auf Schwarz sind Schatten unsichtbar; Bento-Guides nutzen Schichten #050505/#0d0d0d/#141414 | Bento (10), Linear (2) |
| Struktur über Fläche und Abstand, weichere Ränder | „Structure should be felt, not seen“ | Linear (1) |
| Icons klein, ohne farbige Hintergrundflächen | Weniger visuelles Rauschen in Sektionsköpfen | Linear (1) |
| Textstile 17/13/12/11, Minimum 10 | HIG macOS: 13 Standard, 10 Minimum; Hierarchie über Größe und Gewicht | HIG (3, 4) |
| Ziele 28/24/20 | HIG Steuerelement 28 (Min 20); WCAG 2.5.8: 24×24 | HIG (3), WCAG (5) |
| Kontrast ≥ 4,5 : 1 Text, 3 : 1 Rand/Fokus | WCAG 1.4.3/1.4.11; HIG: Increase Contrast bedienen | WCAG (5), HIG (3) |
| Dichtestufen 28/34/42 | Raycast dicht und tastaturgetrieben, Things luftig; Nutzer wählen, Standard in der Mitte | (6), (7), eigene Setzung |
| Kürzel sichtbar | Raycast zeigt Kürzel inline; Lumi hat 125 Tooltips und kaum sichtbare Kürzel | (6) |
| Form + Farbe bei Kalenderquellen | HIG: nicht nur Farbe; 1.4.1 | HIG (3) |
| Toast ohne Zwangs-Ausblenden bei VoiceOver | HIG: zeitgesteuerte UI vermeiden | HIG (3) |
| Bestätigungskarte mit sicherem Standard, zweistufig bei Unwiderruflichem | HIG Assistive Access: bei schwer rückholbaren Aktionen zweimal bestätigen; Lumis Konfliktkarte macht das schon richtig | HIG (3) |
| Reduce Motion zentral | HIG: Federn straffen, Bewegung durch Fade ersetzen | HIG (3) |
| Bento 2/3 Spalten, gleiche Lücken, Radius 12 bis 16 | Kacheln als Vielfache einer Einheit, gleichmäßige Lücken | Bento (10) |
| Fokusring statt Hover | WCAG 2.4.7/2.4.13; Tastatur-Zuerst wie Raycast, Arc, Notion Calendar | (5), (6), (8), (9) |

Grenzen dieses Konzepts:
- Quellen 2, 4, 6 bis 12 sind Suchzusammenfassungen oder Drittanalysen, nicht die Primärseiten (siehe Status-Spalte). Aussagen darüber sind mit Vorsicht zu lesen.
- Keine Nutzertests, keine Messung mit echtem VoiceOver. Hell-Werte sind nur rechnerisch geprüft, nicht visuell auf der Insel erprobt.
- Offen: ob die `NSPanel`-Insel per Tastatur Fokus erhält und wie VoiceOver sie in der Notch-Zone anspricht, muss im Prototyp mit dem Accessibility Inspector und realem VoiceOver geprüft werden (Quelle 12 liefert dazu nichts).
- Die Zeilenhöhen (28/34/42) und Zeilenzahlen sind meine Setzung bzw. Schätzung aus Screenshots (ca. 1,16 px/pt), nicht gemessen.

## 9. Einführungsreihenfolge (nur Empfehlung, kein Code)

1. `Theme` auf Hex-Semantik umstellen (flächen, text, status), Weiß-35/32/22-Stellen entfernen, `focusRing` und Fokuszustand in Knopf/Zeile/Eingabe.
2. Spacing-, Radius-, Typo-Token einführen, 9-pt-Texte und 11 Radien migrieren; Sektionskopf vereinheitlichen.
3. Zeile mit Dichtestufe, Chip-Familien, Stand-Chip-Regel, Kalenderformen.
4. Toast/ConfirmCard formalisieren, `alert`-Semantik, Ansagen.
5. Hell-Variante für Fenster, Text-Regler, Kontrast-erhöhen-Varianten, VoiceOver-/Tastatur-Durchgang und Accessibility-Inspector-Bericht.

# FINAL 3 – „Perle“: Lumi als ruhiger Begleiter durch den Tag

Stand: 28.11.2026. Phase 2 der Design-Review. Nur Konzept, kein Code geändert.
Grundlage: [A-visual-motion.md](A-visual-motion.md), [B-ux-flows.md](B-ux-flows.md), [C-brand-mascot.md](C-brand-mascot.md) (eigenes), [D-system-a11y.md](D-system-a11y.md). Annahmen sind mit **(Annahme)** markiert.

---

## 1. Kreuz-Review (je Konzept max. 5 Zeilen)

**A – Obsidian (Visual & Motion)**
- Stärkste Idee: Die Figur ist die Lichtquelle der Insel; „Morph statt Fade“, drei Tempi, „Figur führt 80 ms vor dem Inhalt“.
- Widerspruch: A setzt **Bernstein** als Marken-Akzent („Lumi Glow“ `#FFC857`) und **Rot** für alert; im Code ist die Perle im Ruhezustand **blau** (idle 255°), alert bernstein. Zudem hat A eine eigene Palette parallel zu D.
- Risiko: `glassEffect`/Kantenlicht nicht geprüft (A gibt das selbst zu); macOS-27-Beta schwächt Liquid Glass ab (siehe C, Quelle Rogue Amoeba).
- Wegfallen: Farbwerte aus A zugunsten der gemessenen Tokens aus D; Amber als Marken-Akzent; eigene Mood-Glow-Tabelle (idle Bernstein, thinking Blau).

**B – Stufen (UX)**
- Stärkste Idee: 5 Ziele + ⌘K, klare Zustände Zu/Peek/Karte/Erfassen/Offen/Fokus, Proaktivität nur an **Arbeitsgrenzen**.
- Widerspruch: B lässt Lumi „von sich aus“ sprechen; gegen C (nie unaufgefordert) ist das nur an Grenzen und mit Schalter vereinbar. B nennt „Maskottchen links in Zu“ als Selbstverständlichkeit, definiert aber keine Mimik je Zustand.
- Risiko: Reiter-Reduktion von 13 auf 5 greift tief in `TabyTab`, `TabPairs` und Statuszeilen; ⌥Leertaste kollidiert (B nennt es selbst). Schwellen der Proaktivität sind Hypothesen **(Annahme)**.
- Wegfallen: Onboarding-„Trainingsräder“ als eigenes System (zu groß für jetzt), Erfolgsmessung per Telemetrie (Lumi sammelt keine Daten).

**C – Marke (eigenes Konzept)**
- Stärkste Idee: feste Stimme, vier Tonlagen; Zustandssystem mit zweiter Achse „Glimmen = Dringlichkeit“; keine Streaks, keine Strafe.
- Risiko: Neue Zustände (fokus, zuhoeren, dusk) ohne die Notch-Rollen aus B wären unverbunden; mein Nebelgrau `#A9ABB3` ist schwächer als Ds `#B4B8C0`.
- Wegfallen: eigene Texttöne (D gewinnt), „Töne“ als Pflicht (bleibt optional), Dock-Badge-Thema.

**D – Stille Dichte (System & A11y)**
- Stärkste Idee: gemessene Hex-Tokens (Flächen, Text, Status mit Form-Partner), Prüfliste mit Kontrastwerten, Reduce Motion zentral.
- Widerspruch: D nimmt `#7AA7FF` als Akzent, A Bernstein, C Perlenblau `#75AEF5`; Dichtestufen (3) und „Hoher Kontrast“-Varianten erhöhen den Umfang stark.
- Risiko: Kontrastwerte selbst gerechnet, nicht mit Werkzeug geprüft; Maskottchen als `accessibilityHidden` verschenkt die emotionale Ebene für VoiceOver-Nutzer.
- Wegfallen: Dichtestufen-Einstellung in der ersten Runde (eine Dichte reicht), Hell-Variante der Insel selbst.

**Aufgelöste Widersprüche (Entscheidungen für Final 3)**

| Frage | A | B | C | D | **Entscheidung** |
|---|---|---|---|---|---|
| Marken-Akzent | Bernstein | – | Perlenblau | `#7AA7FF` | **Perlenblau**, UI-Akzent = D `#7AA7FF` (Perle `#75AEF5`, fast gleich) |
| Alert | Rot | – | Bernstein | Gefahr rot | **Bernstein = Hinweis, Rot/Korall nur Fehler/überfällig** |
| Fokus-Farbe | Bernstein | – | Türkis | – | **Türkis (Lagune)**; Amber bleibt für „heute fällig“ |
| Textfarben | eigene | – | eigene | gemessen | **D** |
| Proaktiv | – | an Grenzen | nie ungefragt | – | **Nur an Grenzen, max. 1 Karte je 10 Min, globaler Schalter „erst fragen“** |
| Maskottchen für VoiceOver | – | – | – | versteckt | **Kurzes Label mit Stimmung** („Lumi, ruhig“) |

---

## 2. Finalkonzept 3 – „Perle“

### 2.1 Name und Leitidee

**Perle** (Arbeitstitel der Gestaltungsrichtung; Produktname bleibt **Lumi**).

**Leitidee:** *Lumi ist die Perle am Rand deines Tages: ein ruhiges Licht, das mit dem Tag atmet.* Sie führt durch alle Bildschirme, ohne im Weg zu stehen, und kennt vier Tageslichter: Morgen, Tag, Abend, Nacht. Sie leuchtet für Wichtiges, wird still im Fokus und geht abends mit dir schlafen. Kein Streak, kein Zähler, keine Strafe.

Haltung (fest): nie ungebeten Aufmerksamkeit fordern, nie strafen, immer sagen was getan wurde und was als Nächstes geht, nie übertreiben.

### 2.2 Übernommenes (mit Dateiverweis)

| Aus | Übernommen | Wo es in Perle wirkt |
|---|---|---|
| A | Insel = Obsidian, Figur als Lichtquelle (A §3 Leitidee) | Glow der Perle färbt eine schmale Kante der Insel |
| A | Drei Tempi snappy 0,24 / standard 0,38 / soft 0,55 s (A §Motion 2) | alle Perlen-Übergänge |
| A | „Die Figur führt“, 80 ms vor dem Inhalt (A §Motion 3) | Perle blickt/nickt vor Tab-Wechsel und Karte |
| A | „Atmen statt blinken“, 3,2 s Sinus (A §Motion 5) | thinking/zuhoeren; bei Fokus der langsamere 4,8-s-Atem aus dem Code |
| A | Eine Glasebene, max. 2 Akzente gleichzeitig (A §Farbpalette) | Tab-Leiste, Eingabe; Perle + ein Status |
| B | 5 Ziele + ⌘K, Zustände Zu/Peek/Karte/Erfassen/Offen/Fokus (B §3.2, §5) | Perle zeigt in jedem Zustand eine feste Rolle (2.4) |
| B | Proaktiv nur an Arbeitsgrenzen, Initiative bei Lumi, Entscheidung beim Nutzer (B §3.1) | Tagesstart, vor Termin, nach Fokus, Feierabend |
| B | „Ein nächstes Ding“ in Zu/Peek; Stecknadel mit Grund (B §5) | Mittelzeile; Perle zeigt „Wartet auf Antwort“ per Blick |
| D | Hex-Tokens Flächen/Text/Status, `borderStrong`, `focusRing` (D §3.1) | gesamte Farbwelt (2.5) |
| D | Status nie nur Farbe (D §Regel 2, §6) | Stimmung = Farbe **plus** Abzeichen/Mimik |
| D | Reduce Motion zentral, nichts blinkt > 3×/s, Ticker pausierbar (D §6) | Perlen-Bewegung bei „Bewegung reduzieren“ aus |
| D | Fehlertexte: Ursache und nächster Schritt (D §6) | Micro-Copy 2.7 |
| C | Stimme + Tonlagen, 7 Stimmungen plus fokus/zuhoeren/dusk, Anti-Cringe-Regeln | 2.3, 2.7 |

### 2.3 Stimmungssystem: Stimmung × Tageslicht

Zwei Ebenen, die sich nie widersprechen:

**Ebene 1 – Stimmung (Ereignis/Zustand).** Bestimmt Farbton der Perle, Mimik und Abzeichen. Basis ist der vorhandene `MascotMood` (idle, thinking, alert, happy, love, error, sleepy), erweitert um **fokus**, **zuhoeren**, **dusk** (aus C). Rangfolge wie im Code: Ziehen > Streicheln > Schwindel > Klick-Einlage > Zustandsstimmung > Tageslicht.

| Stimmung | Auslöser | Hex Perle | Abzeichen (Nicht-Farbe-Träger) | Bewegung | Dauer |
|---|---|---|---|---|---|
| idle | Standard | `#75AEF5` | – | Atmen 4,8 s, Blick, Lidschlag | dauernd |
| thinking | Modellanfrage, Werkzeug läuft | `#B699EB` | drei Punkte | Blick oben links; ab 4 s Punkte-Reigen („Denkpause als Spiel“) | bis Antwort |
| alert | Termin ≤ 10 Min, neu überfällig, Freigabe nötig | `#D79F4C` | „!“ | ein Aufleuchten + Ring, danach Glimmen | 2,6 s dann dezent |
| happy | Aufgabe erledigt, Fokusrunde geschafft | `#6FC082` | ✓ | Hüpfer; Konfetti nur bei letzter Aufgabe | 2,6 s |
| love | Streicheln, 3. Klick | `#E68AAF` | – | Augen zu, Schwingen | 1,9 s |
| error | Aktion fehlgeschlagen | `#ED8C84` | ✗ | einmal zucken, Blick nach unten | 2,6 s |
| sleepy | 5 Min Ruhe (Insel zu), Nacht | `#9BADC1` | „z“ | flach, sehr langsam | bis Interaktion |
| **fokus** | Fokus-Timer läuft | `#54BBD2` | Ring | halbe Lider, Atem langsam, **keine Einlagen** | Timerdauer |
| **zuhoeren** | Mitschrift, Sprachfrage, Einkreisen | `#75AEF5` | roter Punkt + Text „Aufnahme“ | leichte Neigung, ruhige Augen | Aufnahme |
| **dusk** | Feierabend bestätigt | `#A4A3E2` | Mond | dimmt über 3 s, Augen zu | bis morgen |

**Ebene 2 – Tageslicht (Uhrzeit, nur Halo und Gruß, nie Farbton der Perle).** Aus dem vorhandenen Tageszeit-Code (`night 0–5, morning 6–8, day 9–20, evening 21–23`) wird eine sanfte Tönung des **Glows um die Perle und der Kantenlicht-Linie der Insel**:

| Tageslicht | Zeit | Halo-Tönung | Verhalten |
|---|---|---|---|
| Morgen | 6–8 | warmes Gold `#F2C879` @ 14 % | gähnt (wie im Code), Gruß „Guten Morgen“, Tagesstart-Karte |
| Tag | 9–17 | neutral, nur Stimmungsfarbe | Standard |
| Abend | 18–20 | Bernstein-Rosé `#E8A87C` @ 10 % | Feierabend-Hinweis möglich (nur Frage) |
| Nacht | 21–5 | Dämmerviolett `#A4A3E2` @ 10 %, ab 0 Uhr sleepy | Schlafmütze, leiser Ton |

**Rechenregel (Annahme):** Halo = Mischung aus Stimmungsfarbe (80 %) und Tageslicht (20 %), damit Stimmung immer lesbar bleibt.

**Regeln gegen Druck (verbindlich):** kein Streak, kein Zähler für Tage, keine Punkte, keine Strafe für verpasste Tage; Lumi „verhungert“ nie. Höchstens eine ungebetene Reaktion je 10 Min. Im Fokus, Termin und Mitschrift darf nur **error** (und Freigabe-Karten) Ruhe brechen. Drosselung in Einstellungen: *Lebhaft · Ruhig (Standard) · Nur Hinweise* plus Schalter „Lumi spricht erst, wenn ich frage“ (B §11).

### 2.4 Die Perle führt durch alle Screens (Rolle je Zustand/Reiter)

| Ort (B) | Perle | Beispiel |
|---|---|---|
| Zu | links 24 pt, Farbe + Glow = Stimmung | Termin bald: bernsteinfarben, ein Ring |
| Peek | blickt zur Maus, hält den Satz „Zahnarzt 11:00 in 25 Min“ | Schnellaktion „Erledigt“ löst happy aus |
| Karte (Tagesstart, vor Termin, nach Fokus) | 48 pt links neben dem Titel | Karte spricht in Lumis Stimme (2.7) |
| Heute | 28 pt im Kopf neben Grußzeile | Gruß nach Tageslicht |
| Planen | Perle nur im **Leerzustand** groß (96 pt); sonst keine | „Nichts offen.“ |
| Eingang | Perle trägt Briefumschlag bei ungelesenen | Umschlag-Requisit, bestehend |
| Lumi (Chat) | Avatar-Zeile 24 pt; Antwort „wächst“ aus ihr (A §4.3) | thinking → Antwort |
| Erfassen (⌥Leertaste oder anderes Kürzel) | Perle „nickt“, wenn Eingabe erkannt wird | Vorschau „Aufgabe · morgen 10:00“ |
| Fokus | fokus-Stimmung, Ring um Perle statt Timer-Karte als Hauptanker | stumm, Pause per Peek |
| Feierabend | Hero 160 pt, dusk | siehe W3 |

Barrierefreiheit der Figur: Label „Lumi, ruhig/aufmerksam/schläft“ als `accessibilityLabel`, Stimmungswechsel nur bei alert/error ansagen (D §6). Die Perle trägt nie Information, die nicht auch als Text vorhanden ist.

### 2.5 Farbwelt (Hex)

Flächen und Text **nach D** (gemessene Kontraste), Marke und Stimmungen aus dem Code (OKLCH L 0,74 / C 0,12, selbst gerechnet), Tageslicht neu.

| Rolle | Hex | Quelle |
|---|---|---|
| Shell/Notch | `#000000` | A, D |
| Canvas | `#0B0C0E` | D |
| Karte `surface1` | `#121316` | D |
| Erhöht `surface2` | `#1A1C20` | D |
| Hover/Toast `surface3` | `#23262B` | D |
| Text | `#F2F3F5` | D |
| Text sekundär | `#B4B8C0` | D |
| Text tertiär | `#8E939C` | D |
| Rand stark | `#646A74` | D |
| Fokusring | `#8DB4FF` | D |
| UI-Akzent | `#7AA7FF` | D |
| Perle idle / Marke | `#75AEF5` | C/Code |
| thinking | `#B699EB` | C/Code |
| alert / Hinweis | `#D79F4C` | C/Code |
| happy / Erfolg | `#6FC082` | C/Code |
| love | `#E68AAF` | C/Code |
| error (Perle) | `#ED8C84` | C/Code |
| sleepy | `#9BADC1` | C/Code |
| fokus | `#54BBD2` | C neu |
| dusk | `#A4A3E2` | C neu |
| Tageslicht Morgen | `#F2C879` | neu **(Annahme)** |
| Tageslicht Abend | `#E8A87C` | neu **(Annahme)** |
| Überfällig/Gefahr (Text/Symbol) | Wert aus D-Status-Tabelle | D |

Stimmungsfarben sind **Flächen und Glow, keine Textfarben**. Kontrast der Perlenfarben auf `#000000` ist hoch (L 0,74), Text bleibt D-Weiß. Neue Töne (Lagune, Tageslicht) mit Kontrast-Werkzeug auf Insel prüfen **(Annahme: nicht gemessen)**.

### 2.6 Icon

- **App-Icon:** Notch-Schwarz-Squircle, **eine** Perle in `#75AEF5`, zwei dunkle Augen-Pillen, leicht schiefes Lächeln, Lichtpunkt oben links. Aufbau in drei Ebenen (Hintergrund, Perle, Highlight) für Icon Composer; die Silhouette trägt, der Glaseffekt ist Zugabe (macOS-27-Beta schwächt ihn ab). Hell: Perle auf `#E9EEF8`; getönt: Perle in Systemfarbe.
- **Menüleiste:** Kreis mit zwei ausgestanzten Augen (Template), alert = kleiner Punkt oben rechts. Ersetzt das heutige Squircle in `MenuBarIcon`.
- **Kein Dock-Badge.** Bei „Kontrast erhöhen“: Perle mit 2-pt-Rand `#F2F3F5` im Hintergrund-Pfad **(Annahme)**.

### 2.7 Micro-Copy (10 Beispiele)

Stimme: du, Ich-Form, kurz, trocken-warm. Fehler: Ursache plus Schritt. Keine Emojis, keine Ausrufe-Ketten.

1. **Tagesstart (Morgen):** „Guten Morgen. Soll ich dir den Tag zusammenstellen?“ – „Ja“ · „Später“ · „Heute nicht“.
2. **Tagesstart ohne Einträge:** „Heute ist noch nichts eingetragen. Fang mit einer Zeile an, ich sortiere danach.“
3. **Leerzustand Aufgaben:** „Nichts offen. Schreib etwas auf, wenn dir etwas einfällt.“ + „Aufgabe anlegen“.
4. **Leerzustand Kalender:** „Keine Termine heute. Der Tag gehört dir.“
5. **Vor Termin (Karte):** „Zahnarzt in 10 Minuten. Soll ich die Agenda bereitlegen?“ – „Ja“ · „Nein“.
6. **Fokus beendet:** „25 Minuten sind um. Fertig oder noch Zeit?“ – „Fertig“ · „15 Min mehr“.
7. **Fehler Modell:** „Ich erreiche das Modell gerade nicht. Deine Daten sind sicher. Prüf die Verbindung oder wechsle in den Einstellungen auf Apple Intelligence.“
8. **Fehler Berechtigung:** „Dafür brauche ich Zugriff auf deine Kontakte. Du kannst ihn unter Systemeinstellungen → Datenschutz → Kontakte erlauben. Alles andere läuft weiter.“
9. **Abend (Frage, nie Zwang):** „Es ist spät. Willst du den Tag abschließen?“ – „Feierabend“ · „Noch nicht“.
10. **Feierabend (Offenes übrig):** „Zwei Dinge sind noch offen. Soll ich sie auf morgen legen?“ – „Auf morgen“ · „Lass sie da“. Alles erledigt: „Drei Aufgaben erledigt, nichts mehr offen. Gute Nacht.“

### 2.8 Wireframes (ASCII)

**W1 – Notch zu, vier Tageslichter (B-Zustand „Zu“)**

```
 Tag, idle              ╭──────────────────────────────────────────────╮
                        │ (◕‿◕)  Zahnarzt 11:00 in 25 Min      ☐ 3  ⚠1 │
                        ╰──────────────────────────────────────────────╯
 Morgen (gold-Halo)     │ (◕‿◕)~ Guten Morgen · Tagesstart bereit  ☐ 4 │   gähnt
 Fokus (türkis, Ring)   │ (‿)◯   Präsentation üben          14:32 ▮▮   │   still
 Abend (rosé-Halo)      │ (◕‿◕)  Feierabend? ·                  ☐ 1    │
 Nacht (violett)        │ (-‿-)z                                ☐ 1    │   Mütze
 Perle 24 pt links; Mitte: genau EINE Zeile; rechts Symbol + Zahl.
 Reduce Motion: kein Atmen/Gähnen, nur Farbwechsel + Abzeichen.
```

**W2 – Leerzustand Aufgaben (Planen → Aufgaben)**

```
 ╭──────────────────────────────────────────────────────╮
 │ Heute  [Planen]  Eingang  Lumi  Mehr          ⌘K  ⚙  │
 │ Aufgaben · Kalender · Notizen                         │
 │                                                        │
 │                       ◕‿◕                              │
 │                 Perle 96 pt, blau                      │
 │                                                        │
 │            Nichts offen.                               │
 │            Schreib etwas auf, wenn dir                 │
 │            etwas einfällt.                             │
 │                                                        │
 │            [ Aufgabe anlegen  ⌥␣ ]                     │
 ╰──────────────────────────────────────────────────────╯
 Perle nur im großen Leerzustand. Listenzeilen ohne Figur.
```

**W3 – Feierabend (Karte → offen, dusk)**

```
 ╭──────────────────────────────────────────────────────╮
 │ Feierabend                              So. 11. Okt.  │
 │                                                        │
 │              ( ◡ ‿ ◡ )   Mond                          │
 │              Perle 160 pt, violett, Licht dimmt 3 s    │
 │                                                        │
 │   Geschafft       3 Aufgaben                           │
 │   Fokus           1 h 15 Min                           │
 │   Noch offen      2 Dinge                              │
 │                                                        │
 │   Zwei Dinge sind noch offen.                          │
 │   Soll ich sie auf morgen legen?                       │
 │                                                        │
 │        [ Lass sie da ]    [ Auf morgen ]               │
 │                                                        │
 │   Gute Nacht.                                          │
 ╰──────────────────────────────────────────────────────╯
 Kein Vergleich mit gestern, kein Streak.
```

### 2.9 Umsetzungsreihenfolge in SwiftUI (Empfehlung)

Pfade relativ zu `mac/Sources/TabyUI/`. Jede Stufe einzeln auslieferbar; vorher `./scripts/verify.sh`.

1. **Tokens (D + A)** – `Views/Components.swift` (`Theme`): Hex-Semantik aus 2.5, Tempi snappy/standard/soft, `focusRing`. Voraussetzung für alles andere.
2. **Icon** – `Shell/AppIconArt.swift`: App-Icon (Perle statt Smiley), `MenuBarIcon` auf Kreis. Geringer Aufwand, größter Wiedererkennungsgewinn.
3. **Stimmungen erweitern** – `Shell/IslandLayout.swift` (`MascotMood`: fokus, zuhoeren, dusk), `Shell/TabyMascot.swift` (`MascotSkin.hue`, Posen), `Shell/MascotProps.swift` (Tageslicht-Tönung neben `DayPart`).
4. **Regeln gegen Aufdringlichkeit** – `Shell/IslandStore.swift`/`IslandStateMachine.swift`: Ruhe-Zustände unterdrücken Reaktionen, Drosselung (1 je 10 Min), Schalter „erst fragen“ (Einstellungen).
5. **Notch-Rollen (B)** – `Shell/IslandView.swift`: Zu = eine Mittelzeile, Symbol + Zahl rechts; Peek/Karte mit Perle 48 pt. **Reiter-Reduktion (B) als separates Vorhaben**, nicht Teil von Perle.
6. **Texte** – Pass über `Views/DayStartView.swift`, `DayEndView.swift`, `FocusCard.swift`, Leerzustände in `Views/*` und Fehlermeldungen im Kern nach 2.7.
7. **Leerzustand/Hero-Perle** – kleine Komponente in `Views/Components.swift` („MascotEmptyState“), eingesetzt in Aufgaben, Kalender, Notizen, Feierabend.
8. **Optional zuletzt** – Haptik (`NSHapticFeedbackManager`, nur Trackpad), Töne (Standard aus).

### 2.10 Risiken

| Risiko | Typ | Gegenmaßnahme |
|---|---|---|
| Wirkt kitschig oder „zu niedlich“ | **Cringe** | Anti-Cringe-Regeln (C): keine Ausrufe-Ketten, kein „Hihi“, Humor höchstens einmal je Tag; Texte gegenlesen; Tonlagen-Tabelle |
| Perle lenkt im Fokus ab | **Ablenkung** | fokus ohne Einlagen und ohne Blick zur Maus; Drosselung; nur error bricht |
| Dauerbewegung in der Notch zieht Blick | **Ablenkung** | geschlossen ruhig (`still`, 15 fps wie im Code); Atem nur sehr langsam; Reduce Motion aus |
| Tageslicht-Tönung wirkt dreckig/ungewollt | Visuell | max. 10–14 % Halo, nur Glow, per Snapshot prüfen |
| Farbe allein trägt Stimmung | A11y | immer Abzeichen/Mimik + Label (D) |
| Neue Töne unter Kontrast-Mindestwerten | A11y | mit Werkzeug messen **(Annahme: heute nicht geprüft)** |
| Zu viel Vorhaben gleichzeitig (B-Umbau, A-Material) | Umfang | Perle läuft **ohne** Reiter-Reduktion; Reihenfolge 2.9 |
| Persönlichkeit geht im Modell-Text verloren | Konsistenz | Stimmregeln in Systemprompt aufnehmen **(Annahme: Prompt-Ort nicht geprüft)** |

### 2.11 Test per `swift run TabyChecks --snapshots`

Aufruf laut `TabyChecks/main.swift`: `swift run TabyChecks --snapshots DIR [FILTER]` (aus `mac/`).

1. Vor der Umsetzung Basis rendern: `swift run TabyChecks --snapshots /tmp/perle-vorher` (Ausgabeordner anlegen).
2. Nach jeder Stufe erneut mit neuem Ordner rendern und vergleichen. Pro Stimmung (10), pro Tageslicht (4), in Größen Punkt/Notch/Karte/Hero.
3. Filter nutzen, z. B. `... --snapshots DIR Maskottchen` (**Annahme:** Filter greift auf Titel der Snapshot-Fälle, Name vorher in `MascotChecks.swift`/`ShellChecks.swift` prüfen).
4. Neue Prüffälle in `Shell/MascotChecks.swift` (reine Funktionen, wie vorhanden): Rangfolge Ruhe-Zustände, Drosselung 10 Min, Tageslicht-Halo-Mischung 80/20, alle Stimmungen haben Abzeichen, kein Zustand ohne Label.
5. Sichtprüfung: Kontrast der Perle/Halo auf `#000000`, Reduce-Motion-Variante, „Kontrast erhöhen“, 18-pt-Punktgröße lesbar.
6. A11y: VoiceOver liest „Lumi, …“ einmal; Stimmungswechsel nur alert/error.

### 2.12 Nicht geprüft

Kein Code geändert, keine Snapshots gerendert, keine Nutzertests. Alle Hex-Werte der Stimmungen aus den Code-Parametern gerechnet, nicht gemessen; Tageslicht-Töne sind Vorschläge. Aussagen zu A, B, D stammen aus den Dokumenten, nicht aus Nachrechnen.

# FINAL 2 – „Lumi Stufen“ (Finalkonzept, Phase 2)

Stand: 2026-11-28 · Autor: UX (Team B) · Nur Konzept, kein Code geändert.
Grundlage: `B-ux-flows.md` (IA, Flows, Quellen R1–R15 dort), `A-visual-motion.md`, `C-brand-mascot.md`, `D-system-a11y.md`.
Markierung: **[Annahme]** = nicht belegt, im Pilot oder per Snapshot zu prüfen.

---

## 1. Kreuz-Review

**A – „Lumi Obsidian“ (Visual/Motion)**
- Stärkste Idee: Morph statt Fade (Notch und Insel sind *eine* Form), drei Tempi, „eine Ebene Glas, der Rest Stein“.
- Risiko/Widerspruch: Marken-Akzent Bernstein `#FFC857` und Timer-Amber widersprechen C (Marke = Perlenblau `#75AEF5`, Fokus = Lagune). Kontraste laut A selbst nur „per Kopf“ gesetzt. `glassEffect` nur macOS 26+, Fallback nötig.
- Wegfallen: Amber als Markenfarbe; „Maskottchen färbt den Rand-Schein der ganzen Insel“ (zu viel Dauerreiz, kollidiert mit D „Farbe ist nie einziger Träger“).

**B – „Lumi Stufen“ (UX, mein Konzept)**
- Stärkste Idee: 5 Ziele + ⌘K, proaktiv nur an Arbeitsgrenzen, ein „nächstes Ding“ in Zu/Peek.
- Risiko: Reduktion 13→5 greift tief in `TabyTab`; ⌥Leertaste-Konflikte; Intent-Erkennung in der Palette; Schwellen der Proaktivität sind **[Annahme]** (Studie R1 nur IDE, n = 15).
- Wegfallen: Wisch-/Ziehgesten und Datei-Drop im Kern (Scope), zweites Kürzel-Set G+Buchstabe in Version 1.

**C – „Lumi, die Perle am Rand“ (Marke/Maskottchen)**
- Stärkste Idee: Haltung „fordert nie Aufmerksamkeit, straft nie“; Zustände `fokus`, `zuhoeren`, `dusk`; Tonlagen mit Anti-Cringe-Regeln.
- Risiko: Stimmungsfarben (idle, thinking, alert, …) sind viele Farben, D will Farbe nicht als alleinigen Träger; Rosa „love“ und Konfetti kollidieren mit „ruhig“ im Fokus. Neue Töne Lagune/Dämmerviolett sind **[Annahme]**, nicht gemessen.
- Wegfallen: Sound/Haptik in der ersten Stufe; Mütze/Konfetti-Extras bis nach Kern-IA.

**D – „Stille Dichte“ (System/A11y)**
- Stärkste Idee: Hex-Tokens mit gemessenem Kontrast, `borderStrong`/`focusRing`, Dichtestufen (Zeile 28/34/42 pt), prüfbare Checkliste.
- Risiko: Alles auf einmal (Hell-Variante, Text-Regler, 11 Radien migrieren) bindet Kapazität, bevor die IA steht. D-Surfaces (`#121316`) weichen von A (`#0E0F12`) und C (`#1B1B20`) ab.
- Wegfallen: Hell-Variante und Text-Regler aus Phase 1 (erst nach IA-Umbau); Kategoriefarben `catPurple/catTeal/catOrange` als Dauerfarben in der Liste (zu bunt für „ein nächstes Ding“).

**Entscheidungen bei Widerspruch**
| Thema | Entscheidung | Grund |
|---|---|---|
| Fläche | D-Tokens (`#121316` / `#1A1C20` / `#23262B`) | einziges Set mit gemessenen Kontrasten |
| Marke/Akzent | C Perlenblau für Maskottchen und Zu-Zustand; UI-Akzent D `#7AA7FF` (blau-verwandt) | ein Blau statt zwei Gelb/Blau-Systemen |
| Fokus | C Lagune `#54BBD2` (nicht Amber) | Amber bleibt „Hinweis“ (C `alert`) |
| Motion | A (Morph, drei Tempi) | trägt die Zustandslogik aus B |
| Ton | C | B liefert Karten, C die Sätze |

---

## 2. Name und Leitidee

**Lumi Stufen.** *Ein ruhiges Licht, zwei Stufen tief.*
Lumi zeigt in der Notch das eine, was jetzt zählt (Stufe 0), hält fünf Hauptziele bereit (Stufe 1) und versteckt alles Übrige hinter ⌘K (Stufe 2, NN/g: höchstens zwei Ebenen). Lumi meldet sich selbst an Arbeitsgrenzen und schweigt im Fokus; der Chat ist ein Ziel, nicht der Eingang.

---

## 3. Übernommen (mit Dateiverweis)

| Aus | Übernommen |
|---|---|
| `A-visual-motion.md` §3 Motion | Morph Notch→Insel als eine Form; Tempi Snappy 0,24 / Standard 0,38 / Soft 0,55 s; Figur bewegt sich 80 ms vor dem Inhalt; Reduce Motion = 150-ms-Cross-Fade; Typo-Skala (6 Stufen, SF Rounded für Zahlen), kein Text < 11 pt |
| `A-visual-motion.md` §3 Material | Glas nur für Tab-Leiste, Eingabe, Fokus-Karte; Inhalt opak (Fallback ohne Transparenz) |
| `C-brand-mascot.md` §3.1/3.2 | Vier Haltungsregeln, Tonlagen, Zustände `fokus`, `zuhoeren`, `dusk`, Stimmungs-Hexwerte; Micro-Copy §3.5 als Vorlage |
| `C-brand-mascot.md` §3.3 | Perlenblau `#75AEF5`, Perlweiß `#F4F1EA` für Text auf Karten mit Maskottchen-Bezug |
| `D-system-a11y.md` §3.1 | Token-Set (Flächen, Text, Status mit Kontrastwerten, `focusRing`, `borderStrong`), Schale immer `#000000` |
| `D-system-a11y.md` §3.2, §6 | Dichtestufe Normal (34 pt) als Standard, Kompakt 28; Kontrast-/Tastatur-Checkliste als Abnahme |
| `B-ux-flows.md` | IA 5+⌘K, Zustände, Flows, Kürzel, Onboarding mit Trainingsrädern, Metriken |

---

## 4. Informationsarchitektur (radikal einfach)

**Fünf Hauptziele + ⌘K.** Keine weiteren Reiter.

| Ziel | Kürzel | Inhalt (Segmente) | Ersetzt |
|---|---|---|---|
| **Heute** | ⌘1 | Jetzt (Fokus/Meeting) · ein Hinweis · max. 5 Aufgaben · max. 3 Termine | today, Fokus, Meeting-Block, Tagesplan |
| **Planen** | ⌘2 | ( Aufgaben ) ( Kalender ) ( Notizen ), Liste links, Detail rechts | tasks, calendar, notes, notion-Quelle, `TabPairs` |
| **Eingang** | ⌘3 | Mail, Nachrichten, Agenten-Freigaben | mail, messages, agents |
| **Lumi** | ⌘4 | Chat, Erklär-Verlauf | chat |
| **Mehr** | ⌘, / ⌘K | Musik, Netzwerk, Mods, Verbindungen, Sicherungen, Einstellungen (Palette-Kategorien, kein Reiter in der Leiste) | music, network, mods, settings |

Regeln: Musik-Player nur im Peek und per Palette. Agenten-Freigabe erscheint als Karte (hält offen). Meetings und Fokus sind **Zustände**, keine Reiter. **Eingang** erscheint erst, wenn eine Verbindung existiert (Trainingsräder, B §7).
Palette-Eingabe wird im Code in Befehl, Erfassen oder Frage sortiert (Modell nur zum Formulieren).

---

## 5. Notch-Zustände

Mapping auf `IslandMode` (closed, peek, open, flash, greeting, capture) plus Fokus-Variante; Halte-Flags unverändert.

| Zustand | Inhalt | Maskottchen (C) | Motion (A) |
|---|---|---|---|
| **Zu** | links Perle, Mitte *eine* Zeile, rechts Symbol+Zahl | `idle` atmet 4,8 s; `sleepy` nach 5 Min | Standard |
| **Peek** (Hover 150 ms) | nächstes Ding + 2 Aktionen + Plus | `alert` nur bei Termin ≤ 10 Min | Snappy, Inhalt +60 ms |
| **Karte** (flash/greeting) | Titel, Text, ≤ 3 Knöpfe; nie im Fokus/Meeting/Tippen | je Anlass; `error` ohne Dauerrot | Soft |
| **Erfassen** | Feld + Vorschau-Chip | `thinking` nur wenn Modell nötig | Morph |
| **Offen** | 4 Ziele + Inhalt, ⌘K | blickt zum Inhalt, klein | Soft, Morph aus der Notch |
| **Fokus** | Zu: Countdown rechts, Fokus-Titel Mitte; Peek: Pause/Stopp/Kaffee; alle Karten stumm außer Freigabe | `fokus` (Lagune, halb gesenkte Lider) | Atem im Takt, ohne Blur-Animation |
| **Zuhören** (Meeting/Sprache) | roter Punkt + Zeit, Peek: Aufgabe!/Stopp | `zuhoeren`, roter Punkt bleibt | Atmen 3,2 s |

---

## 6. Drei Kernflows (kurz, Details in `B-ux-flows.md` §4)

**A Morgenstart.** Erster Mac-Gebrauch 5–11 Uhr → Karte „Guten Morgen. 3 Aufgaben, 1 überfällig, erster Termin 10:30.“ (leer: kein Briefing, stattdessen Eingabe) → ⏎ „Tag planen“ → Vorschlag-Karte (Annehmen ⏎ / Ändern / Verwerfen) → ⏎ „Jetzt beginnen“ → Fokus. **2 Aktionen** statt 4–5. Ton C: „Guten Morgen. Heute ist es ruhig.“

**B Schnellerfassung.** ⌥Leertaste → Feld → „Zahnarzt anrufen morgen 11“ → Vorschau-Chip `Aufgabe · morgen 11:00` (Tab wechselt Art) → ⏎ speichert (Perle `love`, 1,9 s), ⌘⏎ + nächste, Esc verwirft (⌘Z 10 s). Konflikt gelb mit Alternative. **3 Aktionen, 0 Mausklicks.**

**C Meeting.** −10 Min Karte „Gleich: Jour fixe“ [Beitreten ⏎] → einmal „Mitschreiben? Nur ich / Alle (Zustimmung) / Nein“ → Zuhören-Zustand, Karten stumm, [Aufgabe!] → Ende: „3 Aufgaben gefunden“ [Prüfen ⏎], „Sicher“ vorgewählt, nichts ungefragt, nichts ohne Bestätigung gesendet.

---

## 7. Farben und Typografie (final)

Schale immer `#000000`. Werte aus D (gemessen), C (Marke/Stimmung), A (Typo).

| Rolle | Dunkel | Quelle |
|---|---|---|
| Schale/Notch | `#000000` | D |
| Fläche 1 Karte | `#121316` | D |
| Fläche 2 erhöht | `#1A1C20` | D |
| Fläche 3 Hover/Toast | `#23262B` | D |
| Rand stark | `#646A74` | D |
| Text primär / sekundär / tertiär | `#F2F3F5` / `#B4B8C0` / `#8E939C` | D |
| Marke (Perle, idle) | `#75AEF5` | C |
| UI-Akzent, Fokusring | `#7AA7FF` / `#8DB4FF` | D |
| Fokus-Zustand | `#54BBD2` | C **[Annahme: Kontrast prüfen]** |
| Hinweis/alert | `#D79F4C` (alternativ D `warning` `#FFC25C`) | C/D **[Annahme: ein Wert festlegen]** |
| Überfällig/Gefahr | `#FF7A73` + Symbol „!“ | D |
| Erfolg | `#5BE08F` + Haken | D |
| Denken | `#B699EB` | C |
| Ruhe/Feierabend | `#A4A3E2` | C |

Typografie (A): SF Pro Text für Fließtext, **SF Pro Rounded** für Zahlen/Titel; Skala Display 28 · Titel 18 · Body 14 · Body-Strong 14/600 · Meta 12 · Label 11 (Versalien). Zahlen `monospacedDigit`. Nie unter 11 pt. Textgrößen-Regler später.
Farbe nie allein: jeder Status = Symbol + Text (D). Max. 2 Chips pro Zeile, Zeile 34 pt (D Normal).

---

## 8. Maskottchen-Rolle

Die Perle ist **der Status der Notch**, nicht Dekoration und nicht Gesprächspartnerin.
- Sie *zeigt* (Zustand = Stimmung, Zu-Notch links), sie *redet nicht* im Fokus.
- Sie führt Bewegung 80 ms vor dem Inhalt (A) und färbt **nur sich selbst** und den Timer-Ring, nicht die ganze Insel.
- Haltung C: nie fordernd, nie strafend, kein Ausrufezeichen, keine Emojis in ihren Sätzen.
- Konfetti nur bei der letzten Aufgabe des Tages; Rosa `love` nur nach eigener Handlung (Erfassen, Streicheln), nie in Fokus oder Meeting.

---

## 9. Wireframes (ASCII)

**9.1 Zu / Peek**
```
Zu:    ┌─────────────────────────────────────────────┐
       │ (◕‿◕) ▕NOTCH▏  Zahnarzt 11:00 · in 25 Min  ☐3 ⚠1 │
       └─────────────────────────────────────────────┘
Peek:  ┌─────────────────────────────────────────────┐
       │ (◕‿◕) ▕NOTCH▏                         ☐3 ⚠1 │
       │ Als Nächstes: Zahnarzt anrufen · 11:00       │
       │ [✓ Erledigt ⏎] [▶ Fokus ⌃⌥F] [＋ Erfassen ⌥␣] │
       └─────────────────────────────────────────────┘
```

**9.2 Offen: Heute**
```
┌───────────────────────────────────────────────────────────┐
│ Guten Morgen · So 11. Okt.            ⌘K Suchen   ⌘, ⚙︎    │
│ [ Heute ⌘1 ] [ Planen ⌘2 ] [ Eingang ⌘3 ] [ Lumi ⌘4 ]      │
│ ┌ Jetzt ────────────────────────────────────────────────┐ │
│ │ ◔ Fokus · Präsentation üben      15:00   ⏸  ■  ☕      │ │
│ └───────────────────────────────────────────────────────┘ │
│ Heute: 2 offen, 1 überfällig. Steuererklärung zuerst?      │
│   [Jetzt beginnen ⏎]  [Später]                             │
│ AUFGABEN 3                                                 │
│ ○ Steuererklärung abschicken       ! überfällig 9. Okt.    │
│ ○ Zahnarzt anrufen                 ◷ heute 11:00           │
│ ○ Präsentation üben                ◷ heute                 │
│ TERMINE 3 (zu: nächster 15:00 Jour fixe)                   │
└───────────────────────────────────────────────────────────┘
```

**9.3 Palette ⌘K**
```
┌───────────────────────────────────────────────────────┐
│ ⌘K  Was möchtest du tun?▌                              │
│ Zuletzt                                                │
│  ▶ Fokus starten: Steuererklärung              ⌃⌥F      │
│  ＋ Aufgabe erfassen                            ⌥␣      │
│ Gehe zu                                                │
│  Planen · Kalender   |  Eingang · Mail                 │
│  Mehr: Musik · Mods · Verbindungen · Einstellungen ⌘,   │
│ Frage an Lumi: „Was ist heute noch frei?“        ⏎      │
└───────────────────────────────────────────────────────┘
```

---

## 10. Umsetzungsreihenfolge in SwiftUI (`mac/Sources/TabyUI`)

Jeder Schritt einzeln baubar, zuerst Snapshot, dann Abnahme.

1. **Theme/Tokens** (`Views/Components.swift` `Theme`): Hex-Tokens aus §7, Weiß-Alpha-Stellen ersetzen, `focusRing`/Fokuszustand. Basis für alles andere (D §9 Schritt 1).
2. **Typo/Spacing-Token** + Sektionskopf vereinheitlichen; Zeilenhöhe 34 pt (Views).
3. **IA-Umbau**: `TabyTab` auf 5 Ziele abbilden (Migration alter rawValues), `IslandLayout.lines(tab:)` anpassen, `TabPairs` zum festen Liste/Detail-Layout, `SidePane.swift` wiederverwenden.
4. **⌘K-Palette** (neues View in `Shell`), Intent-Erkennung als reine Funktion in `TabyCore` testbar; Kürzel-Anzeige rechts.
5. **Zustände**: Peek mit Inhalt und Aktionen (`PeekActions` erweitern, `IslandMetrics.peekExtraHeight` anheben), Fokus-Variante in `ClosedIndicator`, Karten-Sperre im Fokus/Meeting/Tippen in `IslandStateMachine.showFlash`; Zustandsautomat bleibt timerfrei und in `ShellChecks` testbar.
6. **Morph und Tempi** (`IslandShape`, `IslandView`): drei Federn, Reduce Motion.
7. **Maskottchen** (`TabyMascot.swift`, `MascotChecks.swift`): neue Zustände `fokus`, `zuhoeren`, `dusk`; Glow nur Perle/Ring.
8. **Onboarding und Tipps**, dann Dichtestufen, Hell-Variante, Text-Regler.

---

## 11. Test per Snapshots

Befehl (aus `mac/`): `swift run TabyChecks --snapshots DIR [FILTER]` rendert die UI als PNG (`Sources/TabyChecks/main.swift`, `Contracts/Snapshots.swift`).
- Pro Schritt Vorher/Nachher-Snapshots in `DIR` ablegen, FILTER auf betroffene View (z. B. Heute, Peek, Palette).
- Abnahme je Snapshot: (1) Kontrast nach D §6 (Accessibility-Inspector bzw. Kontrast-Tool, Werte in §7 sind **[Annahme]** bis gemessen), (2) max. 2 Chips pro Zeile, (3) kein Text < 11 pt, (4) Status immer mit Symbol.
- Logik (Intent-Erkennung, Karten-Sperre, Zustandswechsel) über die vorhandenen `TabyChecks`-Prüfungen (`ShellChecks`, `ViewChecks`) mit `now`-Eingabe ohne Warten.
- Nicht per Snapshot prüfbar: Hover-Zeiten, Gefühl der Karten-Timing, Berechtigungsdialoge → Handtest am echten Mac (`docs/HANDTEST.md`).

---

## 12. Risiken

| Risiko | Gegenmaßnahme |
|---|---|
| Tiefer Eingriff in `TabyTab` und Statuszeilen | Mapping-Tabelle alt→neu, Migration der gespeicherten Reiter und `TabPairs`-Einstellung, schrittweise (zuerst Alias, dann Entfernen) |
| Proaktive Karten zu häufig/zu selten **[Annahme]** | Max. 6 Karten/Tag, Schalter „Lumi spricht erst, wenn ich frage“, Pilot messen (Beachtungsrate ≥ 50 %, B §9) |
| ⌥Leertaste-Konflikt | Konflikterkennung im Onboarding, Alternative ⌃⌥Leertaste |
| Farbkollision Marke/Akzent/Fokus | Eine Tokenquelle (§7), Snapshot-Prüfung |
| Kontrastwerte ungemessen (Lagune, Bernstein) | Messen vor Übernahme; Fallback auf D-Statusfarben |
| `glassEffect` nur macOS 26+ | Fallback `.ultraThinMaterial` oder opak (Reduce Transparency) |
| Scope-Druck (A/C/D wollen viel) | Phase 1 nur Schritte 1–5; Sound, Hell-Variante, Gesten, Datei-Drop später |
| Keine Nutzertests bisher | 5er-Tests (Erfassen, Mail finden, Meeting-Zustimmung, Peek verstehen) vor Schritt 6 |

# B – UX-Konzept „Lumi Stufen“ (Informationsarchitektur, Flows, Interaktion)

Stand: 2026-11-28 · Rolle: Senior UX (IA, Flows, Interaktionsdesign) · Nur Recherche und Konzept, kein Code geändert.

## 0. Kurzfassung

**Leitidee: „Erst ruhig, dann ein Schritt tiefer, nie mehr als zwei Stufen.“**
Lumi zeigt in der Notch das Wichtigste von selbst (Stufe 0), die Insel hat nur noch **fünf Hauptziele** (Stufe 1), alles andere liegt hinter **⌘K** (Stufe 2). Lumi spricht zum richtigen Zeitpunkt von sich aus (Tagesstart, vor Terminen, nach dem Fokus), nie mitten in einer Aufgabe. Der Chat ist ein Werkzeug unter mehreren, nicht der Haupteingang.

Die Kernentscheidungen:
1. Reiter von 13 auf **5 + Palette** reduzieren.
2. **Eine Eingabe für alles** (⌘K / globaler Kurzbefehl): Erfassen, Suchen, Befehle, Frage an Lumi.
3. Notch-Zustände klar benennen und jedem eine feste Aufgabe geben: **Zu · Peek · Karte · Offen · Fokus**.
4. Proaktivität an **Arbeitsgrenzen** koppeln (Studie: 52 % Beachtung nach Commit vs. 62 % Abweisung mitten in der Arbeit).
5. Onboarding in **drei Minuten-Schritten** mit „Trainingsrädern“ (Kernfunktionen zuerst, Rest später freigeschaltet).

---

## 1. Ist-Analyse (aus Code, Doku, Screenshots)

Quellen: `README.md`, `docs/ANLEITUNG.md`, `docs/ROADMAP.md`, `docs/images/*.png` (angesehen: tagesstart, heute-fokus, meeting-gleich, mods), `TabPairs.swift`, `IslandStateMachine.swift`, `IslandLayout.swift`.

### 1.1 Befund-Übersicht

| # | Problem | Beleg | Schwere |
|---|---------|-------|---------|
| P1 | **Reiter-Überladung.** `TabyTab` kennt 13 Ziele: today, chat, agents, network, messages, mail, tasks, notes, notion, calendar, music, mods, settings. Die Anleitung gruppiert sie in „Täglich / Planen / Kommunikation / Extras“ plus „Mehr“. Musik, Netzwerk, Notion, Agenten sind für die meisten Nutzer selten, stehen aber gleichrangig. | `IslandLayout.swift` Statuszeilen je Reiter (`lines(tab:)`), ANLEITUNG „Die Notch-Leiste“ | hoch |
| P2 | **Heute ist ein Sammelbecken.** Fokus-Timer, Tagessatz, Aufgaben, Termine, Meeting-Abschnitt, „Spontan mitschreiben“, Musik-Player (Zurück/Pause/Weiter), Vorlesen, Suche, Tagesplan-Umschalter. Der Screenshot `heute-fokus.png` zeigt oben bereits 3 Icons, 2 Segmente, 2 Karten, bevor die erste Aufgabe kommt. | ANLEITUNG „Heute und Fokus“, „Meetings – Immer erreichbar“, „Player … oben auf Heute“ | hoch |
| P3 | **Entdeckbarkeit mächtiger Funktionen.** Erklären (Ctrl+Option+E), Einkreisen (Ctrl+Option+K), Schnellerfassung, „Jetzt beginnen“ (erst Aufgabe antippen, dann Menü), Reiter-Paare (`TabPairs`: nur in Einstellungen) sind nur in Anleitung/Einstellungen sichtbar. Nichts in der Oberfläche verrät sie. | ANLEITUNG „Tastenkürzel“, `TabPairs.defaults` | hoch |
| P4 | **Zwei Kürzel mit gleichem Buchstaben, verschiedener Wirkung** (E = Erklären, K = Einkreisen; beide Ctrl+Option). Schwer zu merken, kein Bezug zur Funktion in der UI. | README „Erklären“, „Einkreisen“ | mittel |
| P5 | **Klickwege.** Aufgabe starten: Insel öffnen → Heute/Aufgaben → Aufgabe antippen → „Jetzt beginnen“ (4 Schritte). Meeting-Notizen: Karte → „Termin-Notiz öffnen“ → Mitschreiben (3+). Schnellerfassung existiert (`.capture`) ist aber Roadmap-Paket 1, nicht als Hauptweg positioniert. | ROADMAP Paket 1; `IslandStateMachine.openCapture` | mittel |
| P6 | **Zustände der Notch nicht lesbar.** Sechs Modi (closed, peek, open, flash, greeting, capture) plus Halte-Flags (typing, agentPending, promptPending, pinned, busy). Für Nutzer entscheidend: „Wann schließt sie?“ Regel ist implizit: Maus raus → 0,7 s zu, außer 5 Haltegründe. Anheften (`pinned`) ist unauffällig. | `IslandTiming.leaveClose = 0.7`, `isHeldOpen` | mittel |
| P7 | **Peek ist kaum eigenständig nützlich.** Peek zeigt nur etwas größere Notch (`peekWing 90`, `peekExtraHeight 8`) plus Medien-/Beitreten-Knöpfe. Ein Zwischenzustand mit echtem Mehrwert (nächste Aufgabe, nächster Termin, Schnellaktion) fehlt. | `IslandMetrics.peek*`, `PeekActions` | mittel |
| P8 | **Rechte Seite der Zu-Notch = nur Zahl.** `ClosedIndicator.count(n, overdue)` ohne Bedeutung (Aufgaben? Nachrichten? Freigabe?). Priorität „Freigabe > Denken > Fokus > Timer > Aufgaben“ ist sinnvoll, aber nicht erklärt. | `StatusRules.indicator` | niedrig–mittel |
| P9 | **Laufband (Ticker) überfrachtet.** Termin, Musik, Timer, Mod-Texte, bis zu 3 Chats, eigener Text rollen in einer 22-pt-Zeile durch. Ablenkung in Konflikt mit „Ruhe im Fokus“. | `StatusRules.tickerLines`, `tickerHeight 22` | mittel |
| P10 | **Onboarding.** Ein Einrichtungsassistent „führt durch Zugang, Kalender, Mitteilungen und Kurzbefehle“ und kommt bei jedem Start wieder. Das ist eine Berechtigungs-Checkliste, kein Wertversprechen. Erst API-Schlüssel (OpenRouter), Freigaben (Bedienungshilfen, Bildschirmaufnahme, Mikrofon) als Hürde vor dem ersten „Aha“. | ANLEITUNG Kopfabsatz | hoch |
| P11 | **Tastaturbedienung.** Dokumentiert sind nur globale Kürzel (Erklären, Einkreisen, ⌘B/⌘I im Editor, Esc). Keine Tastenwege für Reiterwechsel, Aufgabe abhaken, „Jetzt beginnen“, Insel öffnen/schließen (`toggle` existiert, Kürzel nicht dokumentiert). | ANLEITUNG | hoch |
| P12 | **Tagesstart-Karte** (`tagesstart.png`) fragt „Soll ich dein Briefing vorbereiten?“ mit 3 Antworten, obwohl „Heute ist noch nichts eingetragen“ gilt. Frage ohne Mehrwert: Ja öffnet vermutlich leeres Briefing. | Screenshot | mittel |
| P13 | **Mods-Reiter** (`mods.png`): Bibliothek mit Rechte-Chips, aber 3 Buttons oben (Importieren, Skill, Mod), „0 aktiv“. Für Einsteiger ist das Entwicklerfläche im Hauptmenü. | Screenshot | niedrig |
| P14 | **Stärken (erhalten):** Logik im Code, Modell nur formulierend; Fokus-Karte mit klarem Timer; Meeting-Zustimmungsflow mit roter Punktanzeige; Flash-Dauer 15 s bei Aktionskarten; Zustandsautomat ohne Timer, testbar. | ANLEITUNG, `IslandStateMachine` | – |

### 1.2 Kernthese
Lumi hat **Funktionsbreite eines Betriebssystems** auf **Fläche einer Notch**. Das Problem ist nicht fehlende Funktion, sondern fehlende **Priorisierung pro Moment**. Lösung: Die Insel zeigt je Tageszeit/Kontext das *eine nächste Ding*, alles andere ist per Tastatur in einem Schritt erreichbar.

---

## 2. Recherche (Stand Ende 2026)

Tabelle mit Quelle und Konsequenz für Lumi. Alle Seiten wurden am 2026-11-28 abgerufen bzw. per Suche geprüft, soweit nicht anders vermerkt.

| # | Quelle | Erkenntnis | Konsequenz für Lumi |
|---|--------|-----------|---------------------|
| R1 | [arXiv 2601.10253 – Developer Interaction Patterns with Proactive AI (JetBrains, IUI ’26)](https://arxiv.org/abs/2601.10253) | 5-Tage-Feldstudie, 15 Entwickler, 229 Eingriffe: an Arbeitsgrenzen (nach Commit) 52 % Beachtung, mitten in der Aufgabe 62 % abgewiesen; gut getimte Vorschläge brauchten ~45 s statt ~101 s zum Verstehen. | Proaktive Karten nur an **Übergängen** (Tagesstart, Fokus-Ende, vor Termin, Termin-Ende), nie während Fokus/Tippen. |
| R2 | [Evil Martians – Don’t just slap on a chatbot](https://evilmartians.com/chronicles/dont-just-slap-on-a-chatbot-building-ai-that-works-before-you-ask) | KI soll im Arbeitsablauf helfen statt in separatem Chat; Vorschläge optional, annehmbar/ablehnbar; „Anwenden / Rückgängig“; Nutzer behält die Entscheidung. | Lumi-Vorschläge als **Karte mit Annehmen/Ändern/Verwerfen + Rückgängig**; Chat als Nachfrage-Werkzeug. |
| R3 | [Atlassian – AI user experience patterns](https://www.atlassian.com/blog/development/ai-user-experience-patterns) | Chat ist Standard, aber nicht optimal: Kontextwechsel, Prompt-Aufwand; ambiente, inline Hilfe wird Muster. | Chat bleibt, wird aber **nach hinten** (Reiter 5 + „Frag Lumi“ in ⌘K). |
| R4 | [UX Collective – AI’s text trap](https://uxdesign.cc/ais-text-trap-moving-towards-a-more-interactive-future-7035bbc4aaa5) | Reine Textschnittstellen bremsen; interaktive Elemente (Chips, Karten, direkte Manipulation) sind schneller. | Antworten als **Karten mit Knöpfen** („Erledigt“, „In 10 Min“), nicht als Fließtext. |
| R5 | [Apple HIG – Live Activities / Dynamic Island](https://developer.apple.com/design/human-interface-guidelines/live-activities) (Seite per Fetch nur als Rumpf lesbar; Inhalt über Suchtreffer und Entwicklerdokumentation bestätigt) | Drei Darstellungen **compact / minimal / expanded**; compact hat *eine* verbundene Aussage links+rechts; expanded erst auf Berührung/Halten oder wenn der Nutzer handeln muss; Inhalte entfalten sich vorhersagbar. | Lumi-Zustände **Zu ≙ compact**, **Peek/Karte ≙ expanded bei Bedarf**, **Offen ≙ expanded auf Anfrage**; links+rechts der Zu-Notch als **ein** Satz lesbar. |
| R6 | [Apple Developer – Displaying live data with Live Activities](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities) | Live Activities nur für zeitlich begrenzte, laufende Dinge (Fokus-Timer, Meeting läuft); danach sofort entfernen. | **Fokus** und **Meeting läuft** sind die einzigen „Live-Zustände“, beide enden sichtbar. |
| R7 | [Superhuman – How to build a remarkable command palette](https://blog.superhuman.com/how-to-build-a-remarkable-command-palette/) | Ein Kürzel überall; eine Palette für *alle* Befehle; Kürzel neben jedem Befehl zeigen (lernen beim Benutzen); kontextbezogen sortieren nach Relevanz/Zuletzt. | **⌘K-Palette** als einziges Verzeichnis; Kürzel rechts anzeigen. |
| R8 | [Superhuman Help – Shortcuts und Cmd+K](https://help.superhuman.com/article/478-superhuman-command) | Onboarding sagt: „Du musst Kürzel nicht auswendig lernen, Cmd+K zeigt sie.“ | Onboarding-Satz übernehmen: „Drück ⌘K, Lumi zeigt dir alles.“ |
| R9 | [Linear – Command menu Changelog](https://linear.app/changelog/2019-12-18-new-command-menu) und [Linear – Navigating](https://linear.app/enablement/guide/navigating-linear) | Befehlsmenü als Kernkomponente; Zwei-Tasten-Sequenzen (G dann I); Kürzel erscheinen in Tooltips; kontextuelles Menü nah am Auslöser. | Zwei-Tasten-Sequenz **G + Buchstabe** für Ziele, Tooltips zeigen Kürzel. |
| R10 | [Things – Quick Entry (Cultured Code)](https://culturedcode.com/things/support/articles/2249437/) | Globales Erfassen unabhängig von der aktiven App, Standardkürzel direkt in Liste/Tag, optional Autofill (Link der aktuellen Seite). | **Schnellerfassung** global, Standard AN, mit Autofill „aktuelle Mail/Seite“ als Option. |
| R11 | [Raycast Manual – Hotkeys](https://manual.raycast.com/hotkey) | Globale Hotkeys starten Befehle auch im Hintergrund; automatische Konflikterkennung. | Kürzel-Konflikterkennung beim Onboarding (Ctrl+Option+E/K liegen sonst gern im Weg). |
| R12 | [NN/g – Progressive Disclosure](https://www.nngroup.com/articles/progressive-disclosure/) | Häufiges zuerst, Seltenes auf Anfrage; **maximal zwei Ebenen**; mehrere Wege zu Sekundärem „selten gut“. | **Stufe 0 / 1 / 2**, nicht mehr; Reiter-Paare und Reiterleiste vereinfachen. |
| R13 | [NN/g – Training Wheels User Interface](https://www.nngroup.com/articles/training-wheels-user-interface/) | Anfangs nur Kernfunktionen: schneller, mehr gelernt, höhere Zufriedenheit; später 52 % schneller bei Profiaufgaben (Carroll). | **Onboarding-Stufen**: Woche 1 nur Heute/Erfassen/Fokus; Rest wird nach Gebrauch eingeblendet. |
| R14 | [Pendo – Progressive disclosure in onboarding](https://www.pendo.io/pendo-blog/onboarding-progressive-disclosure/) und [UXPin 2026](https://www.uxpin.com/studio/blog/what-is-progressive-disclosure/) | Funktionen stufenweise einführen, kontextgebundene Hinweise statt Tour. | Kontext-**Tipps** (einmalig, an der Stelle, wo die Funktion nützt) statt Vorab-Tour. |
| R15 | [MacUpdate – NotchNook vs. Alcove 2026](https://www.macupdate.com/comparisons/notchnook-vs-alcove-whats-the-best-macbook-notch-app-in-2026), [Product Hunt – The Boring Notch](https://www.producthunt.com/products/theboringnotch) | Notch-Apps punkten mit Ablage (Dateien), Musik, Kalender, schnellen Gesten; Kritik an wiederholten Berechtigungsabfragen (iMore/Digital Trends). | Berechtigungen **erst im Moment des Nutzens** anfragen, nicht als Block am Start. |

### Nicht erreichbar / eingeschränkt (ehrlich)
- **Reddit** (`reddit.com/r/macapps`): WebFetch blockiert („unable to fetch“). Nutzerstimmen zu Notch-Apps daher nur indirekt über R15.
- **Mobbin** (`mobbin.com/explore/...`): HTTP 404 (Login-/Pfadproblem); keine Screens ausgewertet.
- **Dribbble, Pinterest:** nicht abgerufen (Bildplattformen, ohne Login kein verlässlicher Textinhalt). Visuelle Referenzen müssen von Team A (Visual) kommen.
- **Apple HIG Live Activities:** Seite lieferte beim Fetch nur Titelzeile (JS-Seite). Inhalte aus Suchtreffern und Entwicklerdokumentation; HIG-Text vor Umsetzung direkt prüfen. Treffer zu „WWDC 2026 / Dynamic Island auf Mac“ waren nicht verifizierbar und wurden nicht verwendet.
- **NN/g zu Command Palettes:** kein eigener NN/g-Artikel gefunden; stattdessen Superhuman/Linear (Herstellerquellen). Blakecrosley-Analysen (Sekundärquellen, z. B. „50-ms-Ziel“) nicht als Fakt übernommen.
- R1 ist eine **Entwickler-IDE-Studie** (n = 15); Übertragbarkeit auf Aufgaben-Assistenten ist Hypothese und wird über die Metriken in Abschnitt 9 geprüft.

---

## 3. Konzept „Lumi Stufen“

### 3.1 Prinzipien
1. **Ein nächstes Ding.** Zu und Peek zeigen immer *eine* priorisierte Aussage („Zahnarzt 11:00 in 25 Min“), nicht eine Zahl.
2. **Zwei Stufen** (NN/g): Stufe 1 = fünf Ziele; Stufe 2 = Palette. Kein dritter Level.
3. **Initiative bei Lumi, Entscheidung beim Nutzer.** Karten mit Annehmen/Ändern/Verwerfen, immer Rückgängig.
4. **Grenzen, nicht Unterbrechungen.** Proaktiv nur an Übergängen; im Fokus, Meeting, Tippen: still (heute schon teilweise so, ANLEITUNG „Erklären“).
5. **Tastatur zuerst, Maus gleichwertig.** Jede Aktion hat Kürzel, sichtbar im UI (Superhuman/Linear).
6. **Berechtigung im Moment des Nutzens.**

### 3.2 Neue Informationsarchitektur

Von 13 Reitern auf **5 Hauptziele + Palette**:

| Neu | Inhalt (vorher) | Begründung |
|-----|-----------------|-----------|
| **1 Heute** | Heute (schlanker), Fokus-Karte, Meeting-Abschnitt, Tagesstart/Feierabend als Karten, Vorlesen | Nur „nächste Dinge“: max. 1 Fokus-Karte, 1 Hinweis, 5 Aufgaben, 3 Termine. Musik-Player raus (wandert in Peek). |
| **2 Planen** | Aufgaben · Kalender · Notizen als **Segmente** im selben Reiter (statt 3 Reiter + Paare) | Ersetzt `TabPairs` (notes+tasks, calendar+tasks): Standard-Layout „Liste links, Detail rechts“ ohne Konfiguration. |
| **3 Eingang** | Mail · Nachrichten · Agenten-Freigaben · (Notion-Aufgaben als Quelle in Planen) | Alles, was *von außen* kommt, ein Ort. Badge = Anzahl, die Antwort braucht. |
| **4 Lumi** | Chat (+ Erklären-Verlauf, Einkreisen-Verlauf) | Unverändert, aber als eine Station, nicht Zentrum. |
| **5 Mehr** (⌘K-Eintritt) | Musik, Netzwerk, Notion-Zuordnung, Mods, Verbindungen, Einstellungen, Sicherungen | Stufe 2: Palette mit Kategorien; Seltenes verschwindet aus der Leiste (NN/g). |

Regeln:
- **Musik:** Mini-Player nur im Peek (wenn Musik läuft) und in der Palette („Musik: Pause“). Eigener Reiter entfällt; Dienst-Verwaltung bleibt in Einstellungen.
- **Agenten:** Kein Reiter. Freigabe erscheint als **Karte** (Zustand Karte, `agentPending` hält offen) und im Eingang; heute erzwingt `agentRequest` den Agenten-Reiter, künftig Karte mit Zustimmen/Ablehnen in einem Klick.
- **Netzwerk/Notion/Mods:** nur über Palette und Einstellungen.
- **Meetings und Fokus** sind keine Reiter, sondern **Zustände** (Abschnitt 5) mit Einstiegen in Heute, Peek und Palette.

Beschriftung der Leiste: Symbol + Wort + Kürzel-Hinweis beim Hover (`⌘1`…`⌘4`).

### 3.3 „Frag Lumi“ statt Chat-first
In ⌘K entscheidet Lumi nach der Eingabe:
- beginnt mit `/` oder passt auf Befehl → Befehl („Fokus 25“),
- Datum/„morgen“, Aufgabenformulierung → **Erfassen** (Vorschau: „Aufgabe · morgen 10:00 · #arbeit“, Enter bestätigt),
- Frage (endet auf ? / ≥ 4 Wörter ohne Befehl) → **Frage an Lumi** (Antwort als Karte, „Im Chat weiterführen“).
Entscheidung im Code, Modell nur zum Formulieren (bestehender Grundsatz laut ROADMAP).

---

## 4. Die drei Kern-User-Flows

### Flow A – Morgenstart (proaktiv, an der Grenze „Mac wird benutzt“)

Ziel: In unter 20 Sekunden wissen, was heute zählt, ohne einen Klick auf einen Reiter.

1. **Auslöser:** erster Tastendruck/Maus nach Aufwachen, Zeit zwischen 5 und 11 Uhr, noch nicht heute gezeigt (Code, kein Modell).
2. **Zustand Karte (Begrüßung, 6 s, bleibt bei Hover):** Maskottchen + „Guten Morgen. 3 Aufgaben, 1 überfällig, erster Termin 10:30.“ (Fakt aus Code). Wenn *nichts* eingetragen ist (P12): keine Frage, stattdessen „Heute ist frei. Was steht an?“ mit Eingabefeld (→ Flow B).
3. Knöpfe: **[Tag planen ⏎]** · **[Später 30 Min]** · **[Nicht heute]**.
4. **Tag planen:** Insel öffnet auf **Heute** mit Vorschlag-Karte: „Ich habe Zahnarzt 11:00 fixiert, ‚Präsentation üben‘ auf 14:00–14:45 gelegt. Passt das?“ → **Annehmen ⏎ / Ändern / Verwerfen**.
5. Nach Annehmen: eine Zeile „Fertig. Los mit ‚Steuererklärung abschicken‘?“ → **[Jetzt beginnen ⏎]** startet den Fokus (Flow-Übergang), Insel schließt.
6. **Fehlerfälle:** keine Kalenderfreigabe → Karte „Kalender verbinden“ nur an dieser Stelle (Berechtigung im Moment des Nutzens); Modell offline → alle Fakten und Konfliktprüfung laufen im Code weiter, nur der Satz wird als Standardtext ausgegeben.
7. **Klickzahl:** Heute 4–5 (Insel öffnen, Heute, Aufgabe, Menü, Beginnen) → neu **2** (⏎ auf Karte, ⏎ auf „Jetzt beginnen“).

### Flow B – Schnellerfassung (jederzeit, Tastatur)

Ziel: Gedanke in unter 5 Sekunden festgehalten, ohne Kontextwechsel.

1. **Auslöser:** globaler Kurzbefehl **⌥Leertaste** (konfigurierbar; Konflikterkennung wie Raycast R11). Zustand `capture` (existiert): Feld unter der Notch, Fokus sofort im Feld.
2. Tippen, z. B. „Zahnarzt anrufen morgen 11“. Live-**Vorschau-Chip** unter dem Feld: `Aufgabe · morgen 11:00`. Mit Tab wechselt man die Art (Aufgabe → Notiz → Termin), Ziffern/Datum werden im Code erkannt.
3. **⏎** speichert, Maskottchen zeigt `love`-Stimmung (existiert: `itemAdded → love`), Feld fährt zu. **⌘⏎** speichert und lässt das Feld für die nächste Zeile offen (Mehrfacherfassung).
4. Optional **Autofill** (Things, R10): ⌘⇧V fügt Link/Betreff der aktuell offenen Mail/Seite an. Nur nach einmaliger Freigabe.
5. **Esc** verwirft (Entwurf bleibt 10 s per ⌘Z abrufbar).
6. **Konflikt** (z. B. Terminüberschneidung): Chip wird gelb, Text „Überschneidet ‚Jour fixe‘ 15:00. [Trotzdem] [Verschieben auf 16:30]“ (Konfliktprüfung ist bereits Code, ANLEITUNG „Kalender und Konflikte“).
7. **Klickzahl:** heute Insel öffnen → Reiter → Plus → Felder (≥ 5) → neu **Kürzel + Text + ⏎** (3 Aktionen, 0 Mausklicks).

### Flow C – Meeting (vor, während, nach)

Ziel: Bei Meetings nichts vergessen, ohne Einwilligungs- und Datenschutzregeln aufzuweichen.

1. **10 Min vorher:** Zustand Karte (Aktionskarte, 15 s): „Gleich: Jour fixe, 15:00–16:00. Agenda liegt in der Termin-Notiz.“ Knöpfe **[Beitreten ⏎]** · **[Agenda ansehen]** · **[Schließen]**. Im Peek erscheint „Beitreten“ bereits (`PeekActions.join` existiert).
2. **Beitreten** öffnet den Call-Link. Lumi fragt *einmal*: „Mitschreiben?“ → **[Nur ich]** · **[Alle (Zustimmung nötig)]** · **[Nein]**. Bei „Alle“: Checkbox „Alle Teilnehmer wissen Bescheid“ + Kopier-Satz für den Call-Chat (wie ANLEITUNG). Ohne Haken kein Start.
3. **Während:** Zustand **Fokus-Variante „Meeting läuft“**: Zu-Notch zeigt roten Punkt + Zeit; Peek zeigt **[Aufgabe!]** (auch per Sprache) und **[Stopp]**. Keine Flash-Karten (still).
4. **Aufgabe!** markiert die Stelle mit Zeitstempel; nichts wird ungefragt angelegt.
5. **Ende (Grenze!):** Termin vorbei oder Stopp → Karte: „Jour fixe beendet. 3 Aufgaben gefunden.“ **[Prüfen ⏎]** öffnet Liste „Sicher (vorgewählt) / Unklar“ mit Zitat. **⏎ übernimmt**, Leertaste schaltet einzelne um.
6. Danach: „Zusammenfassung als Mail-Entwurf?“ **[Entwurf]** · **[Nein]**. Nichts wird gesendet.
7. **Fehlerfälle:** Mikro/Bildschirmaufnahme fehlt → Karte erklärt genau diesen Schritt mit Systemlink; Erkennung fällt aus → Notiz bleibt mit Agenda, rote Punktanzeige erlischt sichtbar.

---

## 5. Notch-Zustände

Gemappt auf den vorhandenen Zustandsautomaten (`IslandMode`: closed, peek, open, flash, greeting, capture + Halte-Flags). **Keine neue Architektur nötig**, nur klare Rollen und ein sichtbarer „Fokus“-Zustand (heute `ClosedIndicator.focus`).

| Zustand | Auslöser | Zeigt | Verlässt durch | Nutzer-Erwartung |
|---------|----------|-------|----------------|------------------|
| **Zu** (closed) | Standard | Links Maskottchen (Stimmung), Mitte **eine** Zeile (Priorität: Freigabe > Termin <15 Min > Fokus > Wetter/Mod), rechts **Zahl mit Symbol** (☐ 3 / ⚠ 1 überfällig) | Hover (Peek), Klick/⌥Leertaste | „Ruhig, zeigt nur, was jetzt zählt.“ |
| **Peek** | Hover 0,15 s (`peekDwell`) | Nächste Aufgabe/Termin als Satz + **zwei Schnellaktionen** (Erledigt / Beitreten / Musik Pause) + Plus-Knopf (Erfassen) | Maus raus 0,12 s, Klick → Offen | „Ein Blick, ein Klick.“ (heute fast leer, P7) |
| **Karte** (flash/greeting) | Ereignis an Grenze | Titel, Text, **max. 3 Knöpfe**, Timer-Balken | Aktion, 6 s / 15 s mit Aktion, Esc | „Lumi fragt höflich.“ Nie im Fokus/Meeting/Tippen |
| **Erfassen** (capture) | ⌥Leertaste | Eingabefeld + Vorschau-Chip | ⏎, Esc | „Schreib einfach.“ |
| **Offen** (open) | Klick, ⌘⌥Leertaste, G-Sequenz | 5 Ziele + Inhalt; Palette ⌘K | Esc, Klick außen, Maus raus 0,7 s (außer gehalten) | „Arbeitsfläche.“ Haltegründe sichtbar als Stecknadel |
| **Fokus** | „Jetzt beginnen“ / Fokus-Befehl | Zu: Countdown rechts, Fokus-Titel Mitte; Peek: Pause/Stopp/Kaffee; **alle Karten stumm** außer Freigabe | Timer-Ende → Karte „Fertig oder noch Zeit?“ | „Lumi hält mir den Rücken frei.“ |

Verbesserungen:
- **Stecknadel-Symbol** in der offenen Insel sichtbar mit Tooltip „Offen halten (⌘P)“; Zustand erklärt, *warum* sie offen bleibt („Wartet auf Antwort“) statt stillschweigend (P6).
- **Rechte Seite** nie nur eine Zahl: Symbol + Zahl; Reihenfolge der Priorität im Tooltip.
- **Laufband begrenzen:** maximal **ein** Element gleichzeitig, wechselt nicht automatisch während Fokus (P9).
- **Reduce Motion** wie bei Musik-Effekt: Übergänge ohne Feder (Bewegung reduzieren existiert schon für Effekt).
- Hover-Fehlauslösung: Peek erst nach 150 ms **und** wenn Maus nicht nur durchfährt (Geschwindigkeitsschwelle) – Prüfpunkt im Usability-Test.

### Zustandsdiagramm (ASCII)

```
            Hover 150ms          Klick / ⌥Leertaste*
   ┌──────┐ ───────────▶ ┌──────┐ ──────────────────▶ ┌───────┐
   │  Zu  │              │ Peek │                     │ Offen │
   └──┬───┘ ◀─────────── └──────┘ ◀────────────────── └───┬───┘
      │      Maus raus                 Esc / Maus raus     │
      │                                    (0,7 s)         │ „Jetzt beginnen“
      │ Ereignis an Grenze                                 ▼
      ▼                                              ┌───────────┐
  ┌───────┐  Aktion/Timeout                          │   Fokus   │
  │ Karte │ ─────▶ Zu/Peek                           │ (Zu+Timer)│
  └───────┘                                          └─────┬─────┘
  ⌥Leertaste ─────▶ [Erfassen] ──⏎/Esc──▶ Zu               │ Timer-Ende
                                                  Karte „Fertig?“
  * Karten sind im Fokus, im Meeting und beim Tippen gesperrt.
```

---

## 6. Tastatur- und Gestenkonzept

### 6.1 Globale Kürzel (konfigurierbar, mit Konflikterkennung)

| Kürzel | Funktion | Vorher |
|--------|----------|--------|
| **⌥ Leertaste** | Erfassen (Zustand capture) | Roadmap Paket 1 |
| **⌘⌥ Leertaste** | Insel öffnen/schließen (`toggle`) | undokumentiert |
| **⌃⌥E** | Markierten Text erklären | wie bisher |
| **⌃⌥K → ⌃⌥ ?** | Einkreisen und fragen: Vorschlag, auf **⌃⌥Q** („Question“) legen, um E/K-Verwechslung zu beenden; K bleibt als Alias | P4 |
| **⌃⌥F** | Fokus auf nächste Aufgabe starten/stoppen | neu |

### 6.2 In der offenen Insel

| Kürzel | Funktion |
|--------|----------|
| **⌘K** | Palette (Befehle, Suche, Erfassen, Frage) – schließt mit ⌘K/Esc |
| **⌘1 … ⌘4** | Heute, Planen, Eingang, Lumi |
| **G dann H/P/E/L/M** | Linear-Stil: Heute, Planen, Eingang, Lumi, Mehr |
| **↑ ↓ / J K** | Auswahl in Listen |
| **Leertaste** | Aufgabe abhaken (Haken wie im UI) |
| **⏎** | Primäre Karten-Aktion (z. B. „Jetzt beginnen“) |
| **⌘⏎** | Sekundäre Aktion (z. B. „Mit Dauer …“) |
| **⌘P** | Anheften |
| **⌘,** | Einstellungen |
| **Esc** | Eine Ebene zurück, zuletzt schließen |
| **?** | Kürzel-Übersicht (Overlay, listet nur sichtbare Kontexte) |

### 6.3 Lernen beim Benutzen (Superhuman R7/R8, Linear R9)
- Jeder Befehl in der Palette zeigt rechts sein Kürzel.
- Tooltips an Knöpfen nennen das Kürzel; nach Tastaturbenutzung blenden Knöpfe Kürzel-Chips ein.
- **Tipp-Karte** (einmalig, an Grenze): nach 3. Mausweg zu Erfassen: „Schneller: ⌥Leertaste.“ Max. 1 Tipp/Tag, abschaltbar.

### 6.4 Gesten (Trackpad/Maus)
- **Klick** auf Notch: öffnen. **Rechtsklick**: Kontextmenü (Erfassen, Fokus, Stumm 1 Std., Einstellungen) – heute nicht definiert.
- **Zwei-Finger-Wischen nach unten** auf der Zu-Notch: Öffnen (ähnlich Notification Center); **nach oben** in der offenen Insel: Schließen.
- **Ziehen einer Datei/Text auf die Notch:** Erfassen mit Inhalt (Hinweis: Dateiablage ist bei NotchNook/Boring Notch ein Hauptnutzen, R15). Schlägt Team A/C zur Priorisierung vor, nicht Teil des Kerns.
- **Barrierefreiheit:** alle Gesten haben Tastatur-/Menüpfad; VoiceOver-Reihenfolge links→Mitte→rechts; Peek/Karten lesen den Satz vor.

---

## 7. Onboarding

Ziel: **erster Nutzen in 3 Minuten**, ohne Schlüssel-Hürde; Berechtigungen kontextbezogen (R13, R14, R15). Heute: Assistent mit Zugang/Kalender/Mitteilungen/Kurzbefehlen, kommt bei jedem Start (P10).

### Schritte (je ein Bildschirm, überspringbar, nie blockierend)
1. **Willkommen (15 s):** Maskottchen winkt, Satz: „Ich sitze in deiner Notch und halte dir den Tag frei.“ Animation zeigt Zu → Peek → Offen. Button **Los** (⏎).
2. **Erste Aufgabe live (30 s):** Das Feld **ist** die Schnellerfassung: „Was steht heute an?“ Nutzer tippt, ⏎, Lumi zeigt die Aufgabe in der Notch **in Echtzeit** (Aha). Kürzel ⌥Leertaste wird eingeblendet und kann getestet werden.
3. **Wie willst du Lumi benutzen? (20 s):** drei Kacheln: *Nur lokal (Apple Intelligence)* · *Mit eigenem Modell (OpenRouter-Schlüssel)* · *Später*. Ohne Antwort läuft alles Code-basierte weiter (Fakten, Konflikte, Tagesstart). Schlüsseleingabe hier ist **optional**.
4. **Kalender (optional, 30 s):** „Damit ich Termine und Konflikte kenne.“ Systemdialog erst nach Klick. Wenn verweigert: Lumi arbeitet ohne.
5. **Zwei Kürzel merken (20 s):** ⌥Leertaste und ⌘K; Konflikterkennung läuft jetzt (R11).
6. **Fertig:** Zusammenfassung mit Haken (erste Aufgabe, Kalender, Modell) und **Checkliste „Entdecken“** in Einstellungen/Heute-Fuß (max. 5 Punkte).

### Training Wheels (R13)
- **Woche 1:** Leiste zeigt *Heute, Planen, Lumi*. **Eingang** erscheint, sobald eine Verbindung eingerichtet ist. **Mehr** bleibt in ⌘K.
- **Kontext-Freigaben, einmal und am Ort:** Mikrofon/Bildschirmaufnahme beim ersten Meeting-Mitschreiben bzw. ersten Einkreisen; Bedienungshilfen beim ersten Erklären. Jede Anfrage erklärt in 1 Satz, *was* Lumi damit tut und *was nicht* (nur Text, nie Ton).
- **Einmal-Tipps** statt Tour, max. 1 pro Tag: Erfassen, Fokus, Meeting-Mitschreiben, Palette.
- **Wieder öffnen:** Assistent nicht bei jedem Start; nur Checkliste bleibt (P10 behoben). „Einrichtung öffnen“ bleibt in Einstellungen und Menüleiste.

---

## 8. Wireframes (ASCII)

### 8.1 Zu / Peek

```
Zu:        ┌─────────────────────────────────────────────┐
           │ (◕‿◕)   ▕ NOTCH ▏  Zahnarzt 11:00 · 25 Min  ☐3 ⚠1│
           └─────────────────────────────────────────────┘

Peek:      ┌─────────────────────────────────────────────┐
           │ (◕‿◕)   ▕ NOTCH ▏                     ☐3 ⚠1 │
           ├─────────────────────────────────────────────┤
           │ Als Nächstes: Zahnarzt anrufen · 11:00       │
           │  [✓ Erledigt ⏎]  [▶ Fokus]  [＋ Erfassen ⌥␣]  │
           └─────────────────────────────────────────────┘
```

### 8.2 Karte (Meeting gleich)

```
┌───────────────────────────────────────────────────────┐
│ ▦  Gleich: Jour fixe        in 10 Min · 15:00–16:00    │
│    Agenda liegt in der Termin-Notiz.                   │
│    [Beitreten ⏎]  [Agenda ansehen]  [Schließen Esc]    │
└───────────────────────────────────────────────────────┘
```

### 8.3 Erfassen

```
┌───────────────────────────────────────────────────────┐
│ ＋ Zahnarzt anrufen morgen 11▌                          │
│   ┌──────────────────────────────────┐                 │
│   │ Aufgabe · morgen 11:00 · #privat │  Tab: Art wechseln│
│   └──────────────────────────────────┘                 │
│   ⏎ Speichern   ⌘⏎ + nächste   Esc Verwerfen            │
└───────────────────────────────────────────────────────┘
```

### 8.4 Offen: Heute

```
┌─────────────────────────────────────────────────────────────────┐
│ Guten Morgen · So 11. Okt.                  🔍⌘K   ⚙︎⌘,   📌⌘P     │
│ [ Heute ⌘1 ] [ Planen ⌘2 ] [ Eingang ⌘3·2 ] [ Lumi ⌘4 ]          │
├─────────────────────────────────────────────────────────────────┤
│ ┌ Jetzt ──────────────────────────────────────────────────────┐ │
│ │ ◔ Fokus · Präsentation üben          15:00   ⏸  ■  ☕        │ │
│ └─────────────────────────────────────────────────────────────┘ │
│ ┌ Lumi ───────────────────────────────────────────────────────┐ │
│ │ 2 offen, 1 überfällig. Steuererklärung zuerst?              │ │
│ │ [Jetzt beginnen ⏎]  [Später]                                 │ │
│ └─────────────────────────────────────────────────────────────┘ │
│ AUFGABEN 3                                                      │
│ ○ Steuererklärung abschicken          ⚠ überfällig 9. Okt.      │
│ ○ Zahnarzt anrufen                    ◷ heute 11:00             │
│ ○ Präsentation üben                   ◷ heute                   │
│ TERMINE 3   (eingeklappt: nächster 15:00 Jour fixe)             │
└─────────────────────────────────────────────────────────────────┘
```

Weg: Tagesplan-Segment, Vorlesen, Musik-Player, „Spontan mitschreiben“ wandern in ⌘K/Peek. Heute zeigt max. 1 Hinweis-Karte (P2).

### 8.5 Offen: Planen (Segmente, Liste + Detail)

```
┌─────────────────────────────────────────────────────────────────┐
│ [Heute] [ Planen ] [Eingang] [Lumi]            ◉ Ansicht ▾  ⌘K  │
│ ( Aufgaben ) ( Kalender ) ( Notizen )     ← Segmente, ⌘[ ⌘]      │
├──────────────────────────────┬──────────────────────────────────┤
│ ○ Steuererklärung    ⚠        │ Steuererklärung abschicken       │
│ ○ Zahnarzt anrufen   ◷ 11:00  │ Fällig: überfällig 9. Okt.       │
│ ○ Präsentation üben  ◷ heute  │ Dauer 45 Min · #privat           │
│ …                             │ Notiz: …                          │
│                               │ [Jetzt beginnen ⏎] [Verschieben]  │
└──────────────────────────────┴──────────────────────────────────┘
```
Detailseite ersetzt die konfigurierbaren Reiter-Paare (`TabPairs`), Standard bleibt, ohne Einstellung.

### 8.6 Palette (⌘K)

```
┌───────────────────────────────────────────────────────┐
│ ⌘K  Was möchtest du tun?▌                              │
├───────────────────────────────────────────────────────┤
│ Zuletzt                                                │
│  ▶ Fokus starten: Steuererklärung              ⌃⌥F      │
│  ＋ Aufgabe erfassen                            ⌥␣      │
│ Gehe zu                                                │
│  Planen · Kalender                              G K     │
│  Eingang · Mail                                 G E     │
│  Mehr · Musik · Mods · Verbindungen · Einstellungen ⌘,  │
│ Frage an Lumi                                           │
│  „Was ist heute noch frei?“                      ⏎      │
└───────────────────────────────────────────────────────┘
```

### 8.7 Fokus (Zu-Notch)

```
┌─────────────────────────────────────────────────────┐
│ (◕‿◕)  ▕NOTCH▏  Präsentation üben          ◔ 15:00   │
└─────────────────────────────────────────────────────┘
Peek:   [ ⏸ Pause ]  [ ■ Stopp ]  [ ☕ Pause 5 ]
```

---

## 9. Erfolgsmessung

Messung nur lokal (Datenschutz-Grundsatz von Lumi; Telemetrie optional, abschaltbar und ohne Inhalte). Zielwerte sind Startwerte, nach Pilot (n ≈ 10–15) zu kalibrieren, weil die Quellenlage (R1) aus IDE-Kontext stammt.

| Metrik | Messung | Ziel |
|--------|---------|------|
| **Time-to-first-value** | Start → erste in der Notch sichtbare eigene Aufgabe | < 3 Min (Median) |
| **Erfassungszeit** | Kürzel gedrückt → gespeichert (`capture` → ⏎) | Median < 6 s |
| **Erfassungsanteil per Kürzel** | Erfassungen per ⌥␣ / alle | > 60 % nach Woche 2 |
| **Klicks bis „Jetzt beginnen“** | Tastenanschläge/Klicks ab Notch zu | ≤ 2 |
| **Beachtungsrate proaktiver Karten** | Annehmen ∪ Ändern / angezeigte Karten (R1: 52 % an Grenzen) | ≥ 50 %; Abweisung < 35 % |
| **Karten im falschen Moment** | Karte erscheint, Maus/Tastatur-Aktivität < 2 s zuvor oder Fokus aktiv | 0 im Fokus; < 5 % sonst |
| **Palette-Nutzung** | Sitzungen mit ⌘K / Sitzungen mit geöffneter Insel | > 40 % nach Woche 4 |
| **Reiterwechsel pro Sitzung** | Wechsel zwischen Hauptzielen | sinkt um ≥ 30 % ggü. Ist |
| **Entdeckung Schlüsselfunktionen** | Anteil Nutzer, die Erfassen, Fokus, Erklären in Woche 1 benutzt haben | ≥ 70 % / 50 % / 30 % |
| **Onboarding-Abschluss** | Schritte 1–2 erledigt / gestartet | ≥ 85 %; Abbruch pro Schritt sichtbar |
| **Berechtigungs-Zustimmung** | Zustimmungsquote kontextbezogen vs. früher am Start | +20 Prozentpunkte |
| **Fehlbedienung** | ungewolltes Peek/Öffnen (Peek < 400 ms, dann Maus raus) | < 15 % aller Peeks |
| **Subjektiv (SUS-Kurzform, 5 Fragen)** | nach 2 Wochen | ≥ 80 |
| **Ruhe** | Karten pro Tag (Median) | ≤ 6 |

Qualitative Tests (je 5 Personen): (1) Erfassen ohne Anleitung, (2) „Finde Mail und beantworte“ nach Reduktion der Reiter, (3) Meeting-Zustimmungsflow, (4) Peek-Verstehen („Was zeigt dir die Notch gerade?“).

---

## 10. Begründung mit Quellen (kurz)

| Entscheidung | Warum | Quelle |
|--------------|-------|--------|
| 5 Ziele + Palette | Zwei Ebenen, Häufiges zuerst, Seltenes auf Anfrage | R12, R7 |
| Palette als einzige „Alles“-Stelle | Ein Mentalmodell, Kürzel lernbar | R7, R8, R9 |
| Karten nur an Grenzen | Beachtung 52 % vs. 62 % Abweisung mitten in der Aufgabe | R1 |
| Karten mit Annehmen/Ändern/Verwerfen + Rückgängig | Nutzer behält Entscheidung | R2 |
| Chat nach hinten, Antwort als Karte | Chat-Overhead, interaktive Elemente | R3, R4 |
| Zu/Peek/Offen = compact/expanded/expanded-auf-Bedarf | Vorhersagbares Entfalten, begrenzte Live-Zustände | R5, R6 |
| Schnellerfassung global, Autofill optional | Things-Standard | R10, R11 |
| Onboarding mit Trainingsrädern, Freigaben im Kontext | Schneller lernen, weniger Abbrüche, Kritik an Permission-Fluten | R13, R14, R15 |

---

## 11. Risiken, offene Punkte, Abstimmung

- **Reiter-Reduktion** greift in `TabyTab` und alle Statuszeilen (`lines(tab:)`) ein; Migration: alte Reiter-Namen auf neue Ziele abbilden (`musik → Mehr/Palette` etc.), `TabPairs` entfällt bzw. wird Standardlayout. Umsetzungsaufwand mit Entwicklung klären.
- **⌥Leertaste** kollidiert in manchen Setups (Spotlight-Alternativen, Alfred, Raycast). Konflikterkennung im Onboarding Pflicht; Alternative ⌃⌥Leertaste.
- **Proaktivitäts-Schwellen** (z. B. Uhrzeitfenster, „Grenze erkannt“) sind Hypothesen, im Pilot messen; globaler Schalter „Lumi spricht erst, wenn ich frage“ muss existieren.
- **Palette-Intent-Erkennung** (Befehl vs. Erfassen vs. Frage) braucht Regeln im Code; Fehlklassifikation immer mit Tab/Pfeil korrigierbar.
- **Visual/Motion (Team A/C):** Zustandsübergänge, Maskottchen-Stimmung bei Karte, Fokus-Ring und Dark-Style, Dateiablage per Drag brauchen eigene Entscheidungen. Dieses Dokument legt nur Verhalten fest.
- **Nicht geprüft:** keine Nutzertests durchgeführt, keine echten Nutzungsdaten; Aussagen zu Klickzahlen sind aus Doku/Code abgeleitet, nicht gemessen. Hover-Dauern (`peekDwell`, `leaveClose`) nur aus Code gelesen, am echten Mac nicht erlebt.

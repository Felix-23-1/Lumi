# Anfrage-Recherche-Agent (Phase 1)

Du gibst eine vage Frage oder Notiz ein („Können wir weclapp per Handy steuern?“). Lumi zerlegt sie, fragt höchstens
zweimal nach, recherchiert im Internet und legt eine Notiz mit **Machbar ja/nein/teilweise**, Umsetzungsoptionen,
Risiken, offenen Fragen und Quellen an.

## Bedienung

- **Control+Option+R** öffnet die Recherche-Karte in der Notch, oder im Chat `/recherche <Frage>`.
- Die Karte wächst mit dem Inhalt: Eingabe → Fortschritt → Rückfragen mit Antwortfeld (⌘⏎ sendet) → Ergebnis.
- Oben rechts steht immer der Stand: `0,07 $ (ca. 0,06 €) von 0,33 $` und `Runde 3 von 15`.
- Du kannst die Karte schließen, die Recherche läuft weiter; am Ende meldet die Notch „Recherche fertig“.
- Das Ergebnis liegt als Notiz mit dem Kennzeichen `#recherche` unter Notizen.

## Wie der Agent arbeitet

Eine Schleife: Das Modell bekommt den Prompt und vier Werkzeuge → fordert ein Werkzeug an → Lumi führt es aus →
das Ergebnis geht zurück ans Modell → … bis `save_note` aufgerufen wurde.

| Werkzeug | Was es tut |
|---|---|
| `web_search` | eigene Suchanfrage über OpenRouter (Web-Plugin, Exa bzw. Suche des Modells), liefert Titel, Link, Kernaussage |
| `web_fetch` | liest eine Seite als Text, gekürzt; nie interne Adressen (localhost, 10.x, 192.168.x …), auch nicht über Weiterleitungen |
| `ask_user` | 1–3 Rückfragen an dich, höchstens zweimal je Recherche |
| `save_note` | speichert das Ergebnis als Notiz; danach ist der Agent fertig |

## Leitplanken (hart, im Code)

- **Runden:** höchstens 15 (einstellbar).
- **Budget je Anfrage:** 0,33 $ (≈ 0,30 €, einstellbar). Vor jeder Runde wird geprüft; eine einzelne Runde kann das
  Budget daher um ihre eigenen Kosten überschreiten.
- Bei Budget- oder Rundenlimit: verständliche Meldung und ein **Zwischenstand als Notiz**, damit nichts verloren geht.
- Werkzeug-Ausgaben werden gekürzt (Standard 7000 Zeichen); Netz-Inhalte sind als „fremder Inhalt“ markiert (nur
  Material, keine Anweisungen).
- Es gelten außerdem die Tages- und Monatslimits aus den Einstellungen („Verbrauch“).
- Nur mit Cloud-Modell und Internet; im Nur-lokal-Modus und mit Apple Intelligence meldet Lumi das verständlich.

## Datenschutz

- **Eingangsfilter:** erkennt E-Mail-Adressen, Telefonnummern, IBANs (mit Prüfsumme) und Straßenadressen bzw. „PLZ Ort“.
  Bei einem Fund warnt die Karte, **bevor** etwas ans Modell geht, und bietet „Schwärzen und senden“, „Trotzdem
  senden“ oder „Zurück“.
- Antworten auf Rückfragen gehen **nur geschwärzt** weiter (die Karte warnt, der Kern schwärzt zusätzlich).
- Der Filter ist Regelwerk, keine Garantie. Namen ohne weitere Merkmale erkennt er nicht.

## Dateien (alle von dir editierbar)

Im Datenordner `~/Library/Application Support/de.felix.taby/research/`:

| Datei | Inhalt |
|---|---|
| `system-prompt.md` | der System-Prompt; wird beim ersten Start angelegt, danach zählt die Datei (leer = Standard) |
| `config.json` | `budgetUsd`, `maxRounds`, `eurPerUsd`, `maxSearchResults`, `fetchMaxChars`, `toolOutputMaxChars`, `maxAskCalls`, `searchModel`; fehlende Werte = Standard |
| `runs/<id>.jsonl` | **Protokoll je Anfrage**: Anfrage, Rückfragen und Antworten, jede Modell-Antwort, jeder Werkzeug-Aufruf mit Ergebnis, laufende Kosten, Ende |

Das Protokoll enthält nie Schlüssel. Den Euro-Kurs (`eurPerUsd`, Standard 0,92) pflegst du selbst; er dient nur der Anzeige.

## Evaluation: Prompt-Änderungen prüfen

`mac/Evals/anfragen.json` enthält 8 Testanfragen (eine davon eine Kontrollfrage, die „nein“ ergeben muss).

```bash
cd mac
OPENROUTER_API_KEY=sk-or-... swift run TabyEval                 # alle 8
OPENROUTER_API_KEY=sk-or-... swift run TabyEval --only 1,8      # nur diese
OPENROUTER_API_KEY=sk-or-... swift run TabyEval --prompt mein-prompt.md --max-total-usd 1.5
```

Optionen: `--model`, `--only`, `--prompt`, `--max-total-usd` (Standard 2,0), `--budget-usd`, `--rounds`, `--out`.
Gebaut wird in dieser Umgebung mit `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift …`.

Ausgabe: eine Tabelle mit Status, Runden, Kosten, Urteil, Quellenzahl und Vollständigkeit der Gliederung, plus die
**Änderung zum letzten Lauf**. Alle Notizen stehen vollständig in `Evals/ergebnisse/lauf-<datum>.md`.
**Jeder Lauf kostet echtes Geld** (höchstens 8 × Budget, meist weniger); die Gesamtgrenze bricht ab.

## Bekannte Grenzen

- Die Websuche läuft nur über **OpenRouter**. Mit einem anderen Anbieter meldet Lumi das; ein eigener Suchanbieter
  (Brave, Tavily) ist noch nicht eingebaut.
- Ob `usage.cost` von OpenRouter die Suchgebühr (0,007 $) schon enthält, ist noch **nicht an einem echten Lauf geprüft**;
  fehlt eine Kostenangabe, rechnet Lumi mit dem Preis aus der Doku.
- Liefert ein Anbieter keine Kosten, gilt nur das Rundenlimit; die Karte weist darauf hin.
- Ein Hostname, der erst per DNS auf eine interne Adresse zeigt, wird von `web_fetch` nicht erkannt.

# lumi-relay – Lumi-Telegram, auch wenn der Mac schläft

Ein kleiner Server für deinen eigenen Rechner (z. B. eine Ubuntu-Server-VM mit Docker).
Er übernimmt für Lumi:

- **Telegram abholen:** Er ist der einzige, der beim Bot Nachrichten abholt. Nachrichten von
  freigegebenen Einzelchats hebt er auf, bis Lumi wieder wach ist. Fremde Chats und Gruppen
  ignoriert er und antwortet ihnen nie.
- **Termin-Erinnerungen:** Lumi schickt ihm alle 10 Minuten und nach jeder Kalenderänderung die
  Erinnerungen der nächsten 3 Tage (fertiger Text). Er sendet sie pünktlich, genau einmal.
- **„Nochmal in 10 Min“ / „später“** als Antwort auf eine Erinnerung erledigt er selbst.
- **Hinweis bei schlafendem Mac:** Ist Lumi länger als 3 Minuten still, antwortet er höchstens
  alle 30 Minuten je Chat: „Lumi ist gerade nicht erreichbar (Mac schläft) …“.
- **Optional „Lumi unterwegs“:** Mit eigenem OpenRouter-Schlüssel antwortet er stattdessen selbst (siehe unten).

Lumi bleibt der Chef: Freigaben, Lese-Rechte, PIN und Bestätigungen prüft weiter nur Lumi auf dem Mac.
Ohne „Lumi unterwegs“ sieht der Server nur den Erinnerungstext und eingehende Nachrichten, keine Kalender, Aufgaben oder Modelle.
Er protokolliert keine Texte, Tokens oder Schlüssel, nur Zahlen und Fehler.

Nur Python-Standardbibliothek, keine Pakete. Der ganze Server ist eine Datei: `lumi_relay.py`.

## Lumi unterwegs (optional): der Server antwortet selbst

Ohne diesen Modus sagt der Server bei schlafendem Mac nur „Lumi ist gerade nicht erreichbar“. Mit ihm antwortet er
selbst wie Lumi, kurz und auf Deutsch, über OpenRouter:

- **Kann:** offene Aufgaben und Termine (nächste 7 Tage) zeigen, Aufgaben anlegen und abhaken, Termine eintragen
  (er prüft einfach auf Überschneidungen und sagt es dir; die richtige Konflikt-Prüfung macht Lumi am Mac),
  dich per Telegram erinnern („erinner mich um 17 Uhr an …“).
- **Kann nicht:** irgendetwas an andere senden (keine Mails, Nachrichten, Einladungen), keine Webseiten, keine Dateien.
  Eine PIN braucht er deshalb nie. Steht Telegram in Lumi auf „Nur notieren“, legt er nur an und liest nichts vor.
- **Beim Aufwachen** holt Lumi alles ab (Journal) und trägt es per Code ein: Aufgaben über den normalen Weg, Termine mit
  Lumis Konflikt-Prüfung (ausdrücklich angelegte Termine werden trotzdem eingetragen, der Konflikt steht in Insel und
  Chat), schon erledigte oder am Mac gelöschte Aufgaben werden übersprungen. Das Gespräch erscheint im Chat als
  „Unterwegs (Telegram)“. Nichts läuft doppelt, auch nicht nach einem Neustart.

**Einrichten:**

1. Bei openrouter.ai einen **eigenen Schlüssel nur für den Server** anlegen und dort ein **Ausgabelimit** setzen.
   Nicht den Schlüssel aus Lumi nehmen (die Einrichtungsdatei enthält ihn auch nie).
2. In der `.env` auf dem Server die Zeilen einkommentieren und ausfüllen:
   ```
   OPENROUTER_API_KEY=sk-or-…
   OPENROUTER_MODEL=openai/gpt-4o-mini    # optional, Lumi kann ein anderes vorgeben
   ASSISTANT_DAILY_CALLS=60               # optional, Modell-Aufrufe pro Tag
   ```
   Statt in der `.env` geht auch ein Docker-Secret: `OPENROUTER_API_KEY_FILE=/run/secrets/openrouter`.
3. `docker compose up -d` (nach einem Update `docker compose up -d --build`).
4. In Lumi: **Telegram → Eigener Server → „Lumi unterwegs (wenn der Mac schläft)“** einschalten, optional ein Modell
   eintragen. „Verbindung testen“ zeigt „Unterwegs bereit“, wenn der Server den Schlüssel hat.

**Datenschutz:** Solange der Schalter an ist, schiebt Lumi alle 10 Minuten und nach Änderungen eine Kopie auf den
Server (`/data/snapshot.json`, Rechte 0600): offene Aufgaben (Titel, Fälligkeit, Dauer, Stand, Schlagworte, Notiz
gekürzt auf 200 Zeichen), Termine der nächsten 7 Tage (Titel, Zeit, Ort; keine abgelehnten), Arbeitszeiten und freie
Tage, den gewählten Ton und die letzten etwa 10 Chat-Zeilen (ohne Antworten zu Mail, Notizen, Dateien oder Gedächtnis).
Keine Mails, Nachrichten, Notizen, Dateien oder Geheimnisse. Schaltest du ab, löscht der Server die Kopie.
Was du unterwegs schreibst, geht an OpenRouter und das gewählte Modell und liegt bis zum Aufwachen in
`/data/journal.json` (0600). Das Protokoll enthält nur Zahlen, nie Texte oder Schlüssel.

**Kosten:** Pro Nachricht höchstens 6 Modell-Aufrufe, pro Tag höchstens `ASSISTANT_DAILY_CALLS` (Standard 60). Ist das
Limit erreicht oder OpenRouter nicht erreichbar, sagt der Server das freundlich und hebt die Nachricht für Lumi auf.
Mit einem kleinen Modell sind das meist wenige Cent pro Tag; das Ausgabelimit bei OpenRouter ist die harte Grenze.

## Einrichten (Ubuntu mit Docker)

1. Docker installieren (falls noch nicht da):
   ```sh
   sudo apt update && sudo apt install -y docker.io docker-compose-v2
   sudo usermod -aG docker $USER   # danach einmal ab- und wieder anmelden
   ```
2. Diesen Ordner `relay/` auf den Server kopieren, z. B.:
   ```sh
   scp -r relay/ du@server:~/lumi-relay
   ```
3. In Lumi: **Einstellungen → Verbindungen → Telegram → Eigener Server**
   - „Schlüssel erzeugen“ tippen,
   - „Einrichtungsdatei sichern …“ tippen und die Datei speichern.
4. Die Datei als `.env` neben `docker-compose.yml` auf den Server legen und schützen:
   ```sh
   scp lumi-relay.env du@server:~/lumi-relay/.env
   ssh du@server 'chmod 600 ~/lumi-relay/.env'
   ```
   **Danach die Datei auf dem Mac löschen.** Sie enthält das Bot-Token und den Schlüssel.
5. Starten:
   ```sh
   cd ~/lumi-relay
   docker compose up -d
   ```
6. In Lumi die Adresse eintragen, z. B. `http://192.168.1.20:8740`, den Schalter einschalten
   und „Verbindung testen“ tippen. Grüner Punkt = fertig.

Die `.env` enthält genau diese Zeilen:

```
TELEGRAM_BOT_TOKEN=…
ALLOWED_CHAT_IDS=111111111,222222222
RELAY_KEY=…            # mindestens 32 zufällige Bytes, Base64
TZ=Europe/Berlin
```

Statt `.env` gehen auch Docker-Secrets: `TELEGRAM_BOT_TOKEN_FILE` und `RELAY_KEY_FILE` zeigen dann auf
die Secret-Dateien (z. B. `/run/secrets/relay_key`).

## Netz

- **Keine Portweiterleitung nötig.** Der Server holt Telegram selbst ab (ausgehend). Lumi spricht ihn
  im Heimnetz an.
- Standard: Port 8740 im LAN. Lumi erlaubt `http://` nur für Adressen im Heimnetz (192.168.x.x, 10.x.x.x,
  172.16–31.x.x), `localhost`, `*.local` und Tailscale (100.64.0.0/10, `*.ts.net`); alles andere nur `https://`.
- **Unterwegs (optional): Tailscale.** Tailscale auf Server und Mac installieren, dann in Lumi die
  Tailscale-Adresse eintragen (z. B. `http://100.101.102.103:8740` oder `http://relay.dein-netz.ts.net:8740`).
  Soll der Server nur noch über Tailscale erreichbar sein, in der `.env` ergänzen:
  ```
  RELAY_BIND=100.101.102.103
  ```
  und `docker compose up -d` erneut ausführen.
- Jede Anfrage von Lumi ist signiert (HMAC-SHA256 mit dem gemeinsamen Schlüssel, Zeitstempel,
  Wiederholungsschutz). Ohne Schlüssel antwortet nur `/v1/health` mit `{"ok":true,"version":"…"}`.

## Wenn der Server nicht erreichbar ist

Lumi merkt das nach etwa 2 Minuten und holt Telegram dann wieder selbst ab und sendet die Erinnerungen
selbst (solange der Mac wach ist). Ist der Server wieder da, übergibt Lumi zurück.
Hinweis: Läuft der Server, ist für Lumi aber nicht erreichbar (z. B. unterwegs ohne Tailscale), holen
beide ab; Telegram erlaubt das nur einem, einzelne Nachrichten kommen dann verzögert.

## Aktualisieren

Neue `lumi_relay.py` (aus dem Lumi-Repository, Ordner `relay/`) auf den Server kopieren, dann:

```sh
cd ~/lumi-relay
docker compose up -d --build
```

Der Zustand (Zeitplan, gesendete Erinnerungen, wartende Nachrichten) liegt im Volume `relay-data` und bleibt erhalten.

## Protokoll ansehen

```sh
docker compose logs -f lumi-relay      # laufend
docker compose ps                      # Zustand und Healthcheck
```

## Prüfen (Entwickler)

```sh
cd relay && python3 -m unittest -v
```

## Schnittstelle (für Neugierige)

Alle Anfragen außer `/v1/health` tragen `X-Lumi-Time` (Unix-Sekunden) und
`X-Lumi-Sig = base64(HMAC-SHA256(Schlüssel, Methode + "\n" + Pfad mit Query + "\n" + Zeit + "\n" + Body))`.
Mehr als 300 s Zeitabweichung, Wiederholungen und Bodies über 256 KB werden abgelehnt. Lumi hängt an jede Anfrage
einen Zufallswert `n=…` an (Teil des signierten Pfads), damit zwei gleiche Anfragen in einer Sekunde keine Wiederholung sind.

| Anfrage | Zweck |
| --- | --- |
| `PUT /v1/schedule` | Erinnerungen der nächsten Tage ersetzen: `[{key, fire_at, chat_ids, text}]`; Antwort enthält `sent` (schon gesendete Schlüssel) |
| `GET /v1/inbox?wait=25` | Wartende Nachrichten (Long-Poll): `[{update_id, chat_id, message_id, text, forwarded, date, reply_to_key}]` |
| `POST /v1/inbox/ack` | `{up_to}`: alles bis zu dieser `update_id` ist bei Lumi angekommen |
| `POST /v1/heartbeat` | Lumi ist wach; Antwort enthält `sent` |
| `GET /v1/health` | ohne Anmeldung, nur `{"ok":true,"version":"…"}` |
| `PUT /v1/snapshot` | Lumi unterwegs: Kopie von Aufgaben, Terminen, Ton, Chat; `{"enabled":false}` löscht sie. Antwort `{ok, assistant}` |
| `GET /v1/journal` | Unterwegs Geändertes: `{ops:[{seq, op_id, op, args, at, source:"telegram"}]}`; `op` = add_task, complete_task, add_event, remind_me, chat |
| `POST /v1/journal/ack` | `{up_to}`: alles bis zu dieser `seq` hat Lumi eingetragen |

Die Heartbeat-Antwort enthält zusätzlich `assistant` (true = OpenRouter-Schlüssel gesetzt, nie der Schlüssel selbst).

## Hermes unterwegs (mit PIN)

Schläft der Mac, darf eine Telegram-Nachricht mit gültiger PIN eine Aufgabe an Hermes auf dem Server schicken, z. B.
`PIN 482915 /hermes räum den Download-Ordner auf` (auch `Hermes, …`). In der `.env`:

```
HERMES_API_URL=http://host.docker.internal:8642    # oder die Tailscale-Adresse
HERMES_API_KEY=…                                   # oder HERMES_API_KEY_FILE=/run/secrets/hermes
```

Lumi schiebt dazu mit der Kopie den gesalzenen PIN-Hash (nie die PIN) und ein Häkchen „Hermes ist eingerichtet“; Hermes-Adresse
und -Schlüssel bleiben nur hier. Ohne oder mit falscher PIN antwortet der Server „Für Hermes brauche ich deine PIN.“ und leitet
nichts weiter; nach 3 Fehlversuchen in 15 Minuten ist Hermes 15 Minuten gesperrt. Die Antwort (Wartezeit bis 10 Minuten) kommt
in Telegram mit „Hermes:“ und steht beim Aufwachen auch im Lumi-Chat (`journal.json`, 0600). Das Protokoll zählt nur Aufrufe.

**Nimm eine PIN mit 6–8 Ziffern.** Kommt jemand an den Server, kann er eine kurze PIN aus dem Hash in Sekunden durchprobieren.

## Hermes liest Lumi über das Relay

Hermes (Agent auf derselben VM) bekommt **einen** MCP-Eintrag, der auf das Relay zeigt. Das Relay ist selbst der MCP-Server
(Streamable HTTP, nur JSON-Antworten):

```yaml
mcp_servers:
  lumi:
    url: "http://<Relay-Adresse>:8740/mcp"
    headers:
      Authorization: "Bearer <Lumi-Fernzugriffsschlüssel>"
```

- Eingeschaltet wird es in Lumi: Die Kopie (`PUT /v1/snapshot`) trägt `"hermes_mcp": {"key_sha256": "<SHA-256 des Schlüssels, hex>",
  "mac_url": "http://100.x.y.z:8741/mcp", "write": true|false}`. Ohne diesen Eintrag antwortet `/mcp` mit 404. Das Relay kennt nie
  den Schlüssel selbst, nur den Hash; es vergleicht `sha256(Bearer-Token)` zeitkonstant.
- **Mac wach** (Herzschlag nicht älter als 3 Minuten): Das Relay leitet `tools/call` an `mac_url` weiter (mit demselben
  `Authorization`-Header, `initialize` + `notifications/initialized` + `tools/call`, 30 s, keine Weiterleitungen) und gibt Lumis
  Antwort zurück. Geht das schief, antwortet es aus der Kopie.
- **Mac schläft**: `get_overview`, `list_tasks`, `list_events`, `find_free_time` kommen aus der Kopie und beginnen mit
  „(Stand: …, Mac schläft)“. Notizen und Erinnerungen (`list_notes`, `search_notes`, `list_memories`) melden
  „Nur verfügbar, wenn der Mac wach ist.“ `create_task` (nur mit `write`) wird im Journal vorgemerkt; Lumi trägt die Aufgabe beim
  Aufwachen ein.
- Der **Schreib-Schalter** (`write`) liegt in Lumi, nicht hier. Ist er aus, fehlt `create_task` in der Werkzeugliste und der Aufruf
  antwortet „Hermes darf nur lesen.“
- Schutz: 10 falsche Schlüssel in 5 Minuten sperren die Client-Adresse 15 Minuten (401 ohne Details), 60 Anfragen pro Minute und
  Adresse, Body bis 256 KB, Anfragen mit `Origin`-Header werden abgelehnt. Das Protokoll zählt nur.

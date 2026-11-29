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

Lumi bleibt der Chef: Freigaben, Lese-Rechte, PIN und Bestätigungen prüft weiter nur Lumi auf dem Mac.
Der Server sieht nur den Erinnerungstext und eingehende Nachrichten, keine Kalender, Aufgaben oder Modelle.
Er protokolliert keine Texte, Tokens oder Schlüssel, nur Zahlen und Fehler.

Nur Python-Standardbibliothek, keine Pakete. Der ganze Server ist eine Datei: `lumi_relay.py`.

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

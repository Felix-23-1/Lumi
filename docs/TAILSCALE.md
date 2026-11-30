# Lumi über Tailscale (Hermes und n8n auf eigenen VMs)

Lumi öffnet nichts ins Internet. Über Tailscale erreichen nur Geräte aus deinem eigenen Tailnet Lumi, und nur mit Schlüssel.

## Hermes auf einer VM

1. Tailscale auf dem Mac und auf der VM anmelden (gleiches Tailnet).
2. Lumi → Einstellungen → Verbindungen → Hermes → „Hermes läuft auf einem anderen Rechner (über Tailscale)“ an.
   Lumi lauscht dann nur auf der Tailscale-Adresse dieses Macs (100.x.y.z), Port 8741, Pfad `/mcp`.
3. „Kopieren“ legt den Block samt Schlüssel in die Zwischenablage (nach 60 Sekunden wird sie geleert).
   Auf der VM in `~/.hermes/config.yaml` unter `mcp_servers:` einfügen:
   ```yaml
   mcp_servers:
     lumi:
       url: "http://100.x.y.z:8741/mcp"
       headers:
         Authorization: "Bearer <Schlüssel>"
       timeout: 60
   ```
   Format laut Hermes-Doku („MCP“, Abschnitt HTTP-Server: `url`, `headers`, `timeout`, `tools.include`).
4. In Hermes `/reload-mcp` eingeben; Hermes fragt nach, dann `/reload-mcp now` (oder `/reload-mcp always`, dann fragt er nicht mehr).
5. Standard ist „Nur lesen“. Ohne „Nur lesen“ darf Hermes Aufgaben, Notizen und Termine anlegen; was eine Bestätigung braucht (z. B. „Fakt merken“), erscheint nur als Karte in der Insel am Mac.
6. Nie übers Netz: Geheimnis-Suche, Dateien, Kurzbefehle, Webhooks, Senden (Telegram, Mail, Nachrichten), Löschen/Archivieren, Skripte und Mods, PIN, Einstellungen.
7. „Schlüssel erneuern“ macht den alten sofort ungültig. Schalter aus schließt den Zugang sofort. Im Nur-lokal-Modus bleibt er aus.

Schutz in Lumi: Bindung nur an die Tailscale-Adresse, Gegenstelle muss aus 100.64.0.0/10 kommen, 10 falsche Schlüssel in 5 Minuten sperren die Adresse für 15 Minuten, höchstens 60 Anfragen pro Minute, 256 KB pro Anfrage, 4 Verbindungen gleichzeitig. Jeder Aufruf steht im Protokoll als „Netz-MCP“ (nur Werkzeugname und ok/Fehler).

## n8n auf einer VM

- **Lumi → n8n:** Webhook mit `http://100.x.y.z:5678/webhook/…` (Tailscale) oder einer Heimnetz-Adresse eintragen. http ist nur für localhost, Heimnetz und Tailscale erlaubt; öffentliche Ziele nur https. Jeder Aufruf braucht deine Bestätigung.
- **n8n → Lumi:** Verbindungen → Webhooks → „Eingehender Webhook“ an, dann „Auch über Tailscale“ an. In n8n einen HTTP-Request-Knoten: POST an die angezeigte Adresse (`http://100.x.y.z:8737/lumi/hook`), Header `Authorization: Bearer <Token>`, Body `{"type":"task"|"note"|"notify","title":"…","body":"…"}`.

## Tailscale-ACLs: Port nur für die eine VM

In der Tailscale-Verwaltung (Access controls) die VM taggen und nur ihr die Ports erlauben. Beispiel (HuJSON):

```json
{
  "tagOwners": { "tag:hermes": ["autogroup:admin"], "tag:n8n": ["autogroup:admin"], "tag:lumi-mac": ["autogroup:admin"] },
  "grants": [
    { "src": ["tag:hermes"], "dst": ["tag:lumi-mac"], "ip": ["tcp:8741"] },
    { "src": ["tag:n8n"],    "dst": ["tag:lumi-mac"], "ip": ["tcp:8737"] },
    { "src": ["tag:lumi-mac"], "dst": ["tag:n8n"], "ip": ["tcp:5678"] }
  ]
}
```

Alte Form mit `acls`: `{"action": "accept", "src": ["tag:hermes"], "dst": ["tag:lumi-mac:8741"]}`. Wichtig: die Standardregel „alles für alle“ entfernen, sonst gilt sie weiter.

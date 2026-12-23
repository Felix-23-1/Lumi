// Seite „Verbindungen“ als zentrale Übersicht: Gruppen, Zeilen, Suche. Rein, ohne Oberfläche.
// Die Zeilen sind `ConnectionCard`s; vorhandene Karten (Messenger, Obsidian …) werden wiederverwendet.
import Foundation
import TabyCore

struct HubGroup: Equatable, Identifiable {
  let title: String
  let cards: [ConnectionCard]
  var id: String { title }
}

/// Zustand von Hermes für die Übersicht (Dateizugriff liegt in der Ansicht).
struct HermesInfo: Equatable {
  var found = false
  var connected = false
}

enum ConnectionHubLogic {
  /// Nur https; http nur für localhost, Heimnetz und Tailscale. nil = in Ordnung.
  static func webhookURLError(_ url: String) -> String? {
    let t = url.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return "Adresse fehlt." }
    // Gleiche Regel wie der Kern: https, http nur für localhost, Heimnetz und Tailscale.
    return WebhookAddress.problem(t)
  }

  static func matches(_ card: ConnectionCard, _ query: String) -> Bool {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return q.isEmpty || card.title.lowercased().contains(q) || card.detail.lowercased().contains(q)
  }

  /// Gruppen nach Suchtext; Gruppen ohne Treffer fallen weg.
  static func filtered(_ groups: [HubGroup], query: String) -> [HubGroup] {
    groups.compactMap { g in
      let cards = g.cards.filter { matches($0, query) }
      return cards.isEmpty ? nil : HubGroup(title: g.title, cards: cards)
    }
  }

  static func hub(_ s: AppState, hermes: HermesInfo = HermesInfo()) -> [HubGroup] {
    let set = s.settings
    let base = Dictionary(uniqueKeysWithValues: ConnectionLogic.cards(s).map { ($0.id, $0) })
    func card(_ id: String) -> ConnectionCard { base[id]! }

    func source(_ id: String, _ title: String, _ symbol: String, _ kind: CalendarSourceKind, _ idle: String) -> ConnectionCard {
      let n = s.calendarSources.filter { $0.enabled && $0.kind == kind }.count
      return ConnectionCard(id: id, title: title, symbol: symbol,
                            detail: n == 0 ? idle : (n == 1 ? "1 Quelle aktiv" : "\(n) Quellen aktiv"),
                            status: n == 0 ? .off : .connected, action: .panel(id))
    }
    func panel(_ id: String, _ title: String, _ symbol: String, _ detail: String, on: Bool, problem: Bool = false) -> ConnectionCard {
      ConnectionCard(id: id, title: title, symbol: symbol, detail: detail,
                     status: problem ? .problem : on ? .connected : .off, action: .panel(id))
    }
    func asPanel(_ c: ConnectionCard) -> ConnectionCard {
      ConnectionCard(id: c.id, title: c.title, symbol: c.symbol, detail: c.detail, status: c.status, action: .panel(c.id))
    }
    let notion = asPanel(card("notion"))
    func catalog(_ id: String) -> ConnectionCard {
      let e = MCPCatalog.entry(id)!
      let added = set.mcpServers.first { $0.id == MCPCatalog.serverId(e) }
      let detail = added == nil ? e.summary : (added!.enabled ? (added!.allowWrite ? "Aktiv, darf schreiben" : "Aktiv, nur lesen") : "Eingerichtet, ausgeschaltet")
      return panel("catalog-" + id, e.name, e.symbol, detail, on: added?.enabled == true)
    }

    let mailOn = set.mailEnabled
    let imap = set.mailBackend == "imap"
    let appleMail = ConnectionCard(id: "mail-apple", title: "Apple Mail", symbol: "envelope",
                                   detail: "Liest über die Mail-App dieses Macs",
                                   status: mailOn && !imap ? .connected : .off, action: .panel("mail-apple"))
    let imapCard = ConnectionCard(id: "mail-imap", title: "IMAP", symbol: "tray",
                                  detail: "Direkt beim Mail-Server, ohne Mail-App",
                                  status: mailOn && imap ? .connected : .off, action: .panel("mail-imap"))

    let microsoftOn = !set.microsoftAccount.isEmpty
    let shareOn = s.shareStates.values.contains { $0.mounted }
    let servers = set.mcpServers
    let activeServers = servers.filter(\.enabled).count
    let conn = set.connections
    let hooks = conn.webhooks
    let hooksOn = hooks.filter(\.enabled).count
    let teamAddress = conn.agentTeamURL.trimmingCharacters(in: .whitespaces)

    let messengers = ConnectionLogic.messengerCards(s.messengerAccounts, microsoftSignedIn: microsoftOn)
    var obsidian = ConnectionLogic.obsidianCard(s)
    obsidian = ConnectionCard(id: obsidian.id, title: obsidian.title, symbol: obsidian.symbol, detail: obsidian.detail,
                              status: obsidian.status, action: .panel("obsidian"))

    return [
      HubGroup(title: "Kalender und Aufgaben", cards: [
        source("cal-apple", "Apple Kalender", "calendar", .apple, "Kalender dieses Macs"),
        asPanel(card("reminders")),
        source("cal-caldav", "CalDAV", "calendar.badge.clock", .caldav, "Nextcloud, iCloud, Fastmail"),
        panel("microsoft", "Microsoft", "square.grid.2x2", microsoftOn ? set.microsoftAccount : "Outlook, Kalender und Teams", on: microsoftOn),
        notion,
        source("cal-ics", "ICS-Kalender", "link", .ics, "Kalender per Adresse (Feiertage, Vereine)"),
        catalog("todoist"),
      ]),
      HubGroup(title: "Mail und Nachrichten", cards: [appleMail, imapCard] + messengers + [
        panel("telegram", "Telegram", "paperplane", conn.telegramEnabled ? "Bot eingeschaltet" : "Lumi per Telegram-Bot erreichen",
              on: conn.telegramEnabled),
      ]),
      HubGroup(title: "Notizen und Dateien", cards: [
        obsidian,
        panel("shares", "Netzlaufwerke", "externaldrive.connected.to.line.below",
              set.networkShares.isEmpty ? "Freigaben (SMB) für die Dateisuche"
                : (shareOn ? "Verbunden" : "\(set.networkShares.count) eingerichtet, nicht verbunden"), on: shareOn),
        panel("applenotes", "Apple Notizen", "note.text", conn.appleNotesEnabled ? "Lumi darf lesen und anlegen" : "Notizen lesen und anlegen",
              on: conn.appleNotesEnabled),
      ]),
      HubGroup(title: "Agenten und Entwickler", cards: [
        card("model"),
        card("claude"),
        panel("hermes", "Hermes", "wand.and.stars",
              conn.remoteMCPEnabled ? "Über Tailscale freigegeben (anderer Rechner)"
                : hermes.connected ? "Lumi ist als MCP-Server eingetragen" : hermes.found ? "Gefunden, noch nicht verbunden" : "Nicht gefunden",
              on: hermes.connected || conn.remoteMCPEnabled),
        panel("agentteam", "Agententeam", "person.3",
              teamAddress.isEmpty ? "Aufträge an dein Agententeam geben"
                : AgentTeamAddress.problem(teamAddress) != nil ? "Die Adresse ist nicht erlaubt" : "Adresse eingetragen, jeder Auftrag mit Bestätigung",
              on: !teamAddress.isEmpty, problem: !teamAddress.isEmpty && AgentTeamAddress.problem(teamAddress) != nil),
        catalog("github"),
        catalog("gitea"),
        catalog("linear"),
      ]),
      HubGroup(title: "Automation", cards: [
        panel("shortcuts", "Apple Kurzbefehle", "square.stack.3d.up", conn.shortcutsInChat ? "Lumi darf sie im Chat starten (mit Rückfrage)" : "Im Chat aus",
              on: conn.shortcutsInChat),
        panel("webhooks", "Webhooks (n8n, Zapier, Make)", "arrow.up.right.square",
              hooks.isEmpty ? "Lumi stößt Abläufe in anderen Diensten an" : "\(hooksOn) von \(hooks.count) eingeschaltet", on: hooksOn > 0),
        catalog("homeassistant"),
      ]),
      HubGroup(title: "Musik", cards: [
        ConnectionCard(id: "music", title: "Musik", symbol: "music.note",
                       detail: s.nowPlaying == nil ? "Spotify verbinden" : "Es läuft gerade etwas",
                       status: s.nowPlaying == nil ? .off : .connected, action: .panel("music")),
      ]),
      HubGroup(title: "Schnittstellen", cards: [
        ConnectionCard(id: "mcp", title: "lumi-mcp (Lumi als Server)", symbol: "point.3.connected.trianglepath.dotted",
                       detail: set.mcpEnabled ? "Externe Agenten dürfen Lumi nutzen" : "Nicht eingeschaltet",
                       status: set.mcpEnabled ? .connected : .off, action: .open(.connect)),
        ConnectionCard(id: "mcp-servers", title: "Fremde MCP-Server", symbol: "server.rack",
                       detail: servers.isEmpty ? "Werkzeuge anderer Programme nutzen" : "\(activeServers) von \(servers.count) aktiv",
                       status: activeServers > 0 ? .connected : .off, action: .open(.connect)),
      ]),
    ]
  }
}

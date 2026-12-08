// Prüfungen und Snapshots für die zentrale Seite „Verbindungen“.
import Foundation
import SwiftUI
import TabyCore

enum ConnectionHubViewChecks {
  @MainActor static var cases: [CheckCase] {
    [
      CheckCase("Verbindungen: alle Gruppen und Dienste sind erreichbar, Kennungen eindeutig") {
        let groups = ConnectionHubLogic.hub(FakeServices(sample: false).current)
        try expectEqual(groups.map(\.title), ["Kalender und Aufgaben", "Mail und Nachrichten", "Notizen und Dateien",
                                              "Agenten und Entwickler", "Automation", "Musik", "Schnittstellen"])
        let ids = groups.flatMap(\.cards).map(\.id)
        try expectEqual(Set(ids).count, ids.count, "doppelte Zeile")
        for want in ["cal-apple", "reminders", "cal-caldav", "microsoft", "notion", "cal-ics", "catalog-todoist", "mail-apple", "mail-imap",
                     "imessage", "slack", "teams", "matrix", "telegram", "obsidian", "shares", "applenotes", "model", "claude",
                     "hermes", "catalog-github", "catalog-gitea", "catalog-linear", "shortcuts", "webhooks", "catalog-homeassistant",
                     "music", "mcp", "mcp-servers"] {
          try expect(ids.contains(want), "fehlt: \(want)")
        }
      },
      CheckCase("Verbindungen: Status aus connections.* und MCP-Katalog") {
        var s = FakeServices(sample: false).current
        func card(_ id: String) -> ConnectionCard { ConnectionHubLogic.hub(s).flatMap(\.cards).first { $0.id == id }! }
        try expectEqual(card("telegram").status, .off)
        try expectEqual(card("applenotes").status, .off)
        s.settings.connections.telegramEnabled = true
        s.settings.connections.appleNotesEnabled = true
        s.settings.connections.webhooks = [WebhookConfig(id: "w1", name: "n8n", url: "https://x.example/hook")]
        s.settings.mcpServers = [MCPCatalog.config(MCPCatalog.entry("github")!, values: ["GITHUB_PERSONAL_ACCESS_TOKEN": "t"])]
        try expectEqual(card("telegram").status, .connected)
        try expectEqual(card("applenotes").status, .connected)
        try expectEqual(card("webhooks").status, .connected)
        try expectEqual(card("catalog-github").status, .connected)
        try expectEqual(card("catalog-github").detail, "Aktiv, nur lesen")
        try expectEqual(card("catalog-gitea").status, .off)
        try expect(ConnectionHubLogic.hub(s, hermes: HermesInfo(found: true, connected: true)).flatMap(\.cards).first { $0.id == "hermes" }?.status == .connected)
      },
      CheckCase("Verbindungen: Suche filtert Zeilen und blendet leere Gruppen aus") {
        let groups = ConnectionHubLogic.hub(FakeServices(sample: false).current)
        let hit = ConnectionHubLogic.filtered(groups, query: "  tele ")
        try expectEqual(hit.map(\.title), ["Mail und Nachrichten"])
        try expectEqual(hit[0].cards.map(\.id), ["telegram"])
        try expectEqual(ConnectionHubLogic.filtered(groups, query: "").count, groups.count)
        try expect(ConnectionHubLogic.filtered(groups, query: "zzzz").isEmpty)
      },
      CheckCase("Webhook-Adresse: https überall, http nur localhost") {
        try expect(ConnectionHubLogic.webhookURLError("https://n8n.example.com/webhook/x") == nil)
        try expect(ConnectionHubLogic.webhookURLError("http://localhost:5678/webhook/x") == nil)
        try expect(ConnectionHubLogic.webhookURLError("http://127.0.0.1/x") == nil)
        try expect(ConnectionHubLogic.webhookURLError("http://example.com/x") != nil)
        try expect(ConnectionHubLogic.webhookURLError("http://100.88.1.2:5678/webhook/x") == nil, "Tailscale darf http")
        try expect(ConnectionHubLogic.webhookURLError("http://192.168.1.20/x") == nil, "Heimnetz darf http")
        try expect(ConnectionHubLogic.webhookURLError("ftp://example.com") != nil)
        try expect(ConnectionHubLogic.webhookURLError("") != nil)
        try expect(ConnectionHubLogic.webhookURLError("kein url") != nil)
      },
    ]
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    func page(_ open: String?, preview: HermesPreview?, height: CGFloat, suffix: String = "",
              fill: @escaping (inout AppState) -> Void = { _ in }) -> SnapshotSpec {
      SnapshotSpec((open.map { "settings-connections-\($0)" } ?? "settings-connections") + suffix,
                   size: CGSize(width: TabLayout.contentWidth, height: height)) {
        let fake = FakeServices()
        fill(&fake.current)
        let model = AppModel(services: fake)
        let s = fake.current
        var view = SettingsView(settings: s.settings, sources: s.calendarSources, jobs: s.jobs, page: .connections,
                                privacyState: s, hubOpen: open, hubPreview: preview)
        view.pageHeight = height - 20
        return AnyView(view.tabyPage().frame(maxHeight: .infinity, alignment: .top)
          .environmentObject(model).tabyNow(ViewChecks.now).environment(\.tabySnapshot, true))
      }
    }
    return [
      page(nil, preview: HermesPreview(), height: 1500) { s in
        s.settings.hasApiKey = true
        s.settings.mailEnabled = true
        s.settings.connections.telegramEnabled = true
        s.settings.connections.webhooks = [WebhookConfig(id: "w1", name: "n8n: Rechnung anlegen", url: "https://n8n.example.com/webhook/1")]
        s.settings.mcpServers = [MCPCatalog.config(MCPCatalog.entry("github")!)]
      },
      page("hermes", preview: HermesPreview(testOutput: "Testing server 'lumi' ...\nConnected, 18 tools discovered.", testExit: 0), height: 2000),
      page("hermes", preview: HermesPreview(), height: 2200, suffix: "-remote") { s in
        s.settings.connections.remoteMCPEnabled = true
      },
      page("hermes", preview: HermesPreview(), height: 2200, suffix: "-relay") { s in
        s.settings.connections.remoteMCPEnabled = true
        s.settings.connections.relayEnabled = true
        s.settings.connections.relayURL = "https://relay.example.com"
        s.settings.connections.relayAssistant = true
        s.settings.connections.hermesViaRelay = true
      },
      page("webhooks", preview: HermesPreview(), height: 2500) { s in
        s.settings.connections.webhooks = [WebhookConfig(id: "w1", name: "n8n auf der VM", url: "http://100.88.1.2:5678/webhook/rechnung")]
        s.settings.connections.incomingWebhook = true
        s.settings.connections.incomingWebhookTailscale = true
      },
    ]
  }
}

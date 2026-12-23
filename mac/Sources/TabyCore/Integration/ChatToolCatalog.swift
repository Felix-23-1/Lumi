// Die Werkzeuge, die der Chat dem Modell anbietet – eine Stelle für den Chat-Turn und den Handbuch-Check,
// der verlangt, dass jedes Werkzeug im Handbuch beschrieben ist.
import Foundation

extension CoreServices {
  /// Alle Werkzeuge dieses Turns; was angeboten wird, hängt an Einstellungen, Modell und Herkunft (Telegram).
  func chatToolDefs(fromTelegram: Bool, mcpRoutes: [MCPRoute]) -> [ToolDef] {
    ToolRegistry.definitions + modToolDefs() + [ModRuntime.createModTool, SkillCreation.tool] + mailToolDefs() + connectorToolDefs()
      + CoreServices.timerSearchToolDefs + filesToolDefs() + PrivateListTools.definitions + mcpToolDefs(mcpRoutes)
      + [Self.showItemToolDef, ConversationSearch.toolDef, Self.createDocumentToolDef] + (fromTelegram ? [] : [Self.handToAgentToolDef])
      + vaultToolDefs + vaultMemoryToolDefs + secretToolDefs + connectionToolDefs().filter { !(fromTelegram && $0.name.hasPrefix("team_")) }
      + (fromTelegram ? [] : skillUseToolDefs())
  }

  /// Namen aller Chat-Werkzeuge mit jedem Schalter an (Mail, Vault, Gedächtnis, Kurzbefehle, Apple Notizen, Webhook,
  /// Telegram, Hermes, Apple Intelligence). Eigene Mods (`mod_…`) und fremde MCP-Werkzeuge sind nutzerdefiniert und fehlen.
  public static func allChatToolNames() throws -> [String] {
    let clock = ControllableClock("2026-10-12T08:00")
    var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: clock, keyStore: InMemoryApiKeyStore(),
                                    systemNotifier: SinkNotifier(), plannerInterval: nil)
    opts.appleIntelligence = true
    opts.connectionSecrets = { _ in InMemoryApiKeyStore("catalog") }
    let svc = try CoreServices(options: opts)
    var c = ConnectionSettings()
    c.appleNotesEnabled = true
    c.shortcutsInChat = true
    c.telegramEnabled = true
    c.telegramAllowedChats = ["1"]
    c.hermesApiURL = "http://127.0.0.1:8642"
    c.agentTeamURL = "http://127.0.0.1:8788/mcp"
    c.webhooks = [WebhookConfig(id: "w", name: "Webhook", url: "https://example.org/hook")]
    _ = try svc.store.settings.update(SettingsPatch(
      llmModel: TabySettings.appleIntelligenceModel, vaultMemory: true, markdownVaultPath: NSTemporaryDirectory(),
      networkShares: [NetworkShare(id: "s", name: "NAS", url: "smb://nas.local/D", searchFolders: ["D"])],
      mailEnabled: true, mailLocalOnly: false, connections: c))
    // `use_skill` gibt es nur, wenn ein Skill wählbar ist; der Katalog nennt ihn trotzdem (Handbuch).
    let names = svc.chatToolDefs(fromTelegram: false, mcpRoutes: []).map(\.name).filter { !$0.hasPrefix("mod_") }
    return names.contains(SkillUse.toolName) ? names : names + [SkillUse.toolName]
  }
}

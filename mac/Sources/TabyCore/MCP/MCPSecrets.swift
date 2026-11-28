// Zugangscodes von MCP-Servern: liegen im Schlüsselbund, nie in args, Einstellungen oder Logs.
// `MCPServerConfig.secretEnv` bildet Variablenname -> Konto ab; der Wert wird erst beim Start gelesen.
import Foundation

public enum MCPSecrets {
  public static func account(serverId: String, env: String) -> String { "mcp-\(serverId)-\(env)" }

  private static func store(_ account: String) -> KeychainApiKeyStore {
    KeychainApiKeyStore(service: KeychainApiKeyStore.defaultService, account: account)
  }

  /// Nur Konten dieses Servers (`mcp-<serverId>-…`) dürfen gelesen oder gelöscht werden; sonst ließe sich über
  /// `secretEnv` ein fremdes Schlüsselbund-Konto in einen Server leiten.
  static func owns(_ config: MCPServerConfig, _ account: String) -> Bool {
    account.hasPrefix("mcp-\(config.id)-")
  }

  public static func save(_ value: String, account: String) throws { try store(account).set(value) }

  /// Werte für die Umgebung des Kindprozesses. Fehlt einer: Start verweigern (ohne den Wert zu nennen).
  public static func resolve(_ config: MCPServerConfig) throws -> [String: String] {
    var out: [String: String] = [:]
    for (name, account) in config.secretEnv ?? [:] {
      guard owns(config, account), let value = try? store(account).get(), !value.isEmpty else { throw MCPClientError.secretMissing(config.name) }
      out[name] = value
    }
    return out
  }

  /// Löscht alle Schlüsselbund-Einträge des Servers.
  public static func delete(_ config: MCPServerConfig) {
    for account in (config.secretEnv ?? [:]).values where owns(config, account) { try? store(account).delete() }
  }

  /// Sieht der Name nach einem Geheimnis aus?
  public static func looksSecret(_ name: String) -> Bool {
    let n = name.uppercased()
    return ["TOKEN", "KEY", "SECRET", "PASSWORD", "PASS", "AUTH", "CREDENTIAL", "COOKIE"].contains { n.contains($0) }
  }

  /// Einmalige Umstellung: `/usr/bin/env NAME=WERT …` mit token-artigem NAME -> Schlüsselbund + secretEnv.
  /// Gibt die bereinigten Server zurück und ob sich etwas geändert hat.
  public static func migrate(_ servers: [MCPServerConfig]) -> (servers: [MCPServerConfig], changed: Bool) {
    var changed = false
    let out = servers.map { server -> MCPServerConfig in
      guard server.command == "/usr/bin/env" else { return server }
      var s = server
      var kept: [String] = []
      var map = s.secretEnv ?? [:]
      var inAssigns = true
      for arg in server.args {
        guard inAssigns, let eq = arg.firstIndex(of: "="), eq != arg.startIndex,
              arg[..<eq].allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else {
          inAssigns = false; kept.append(arg); continue
        }
        let name = String(arg[..<eq]), value = String(arg[arg.index(after: eq)...])
        guard looksSecret(name) else { kept.append(arg); continue }
        let account = account(serverId: server.id, env: name)
        if !value.isEmpty { guard (try? save(value, account: account)) != nil else { kept.append(arg); continue } }
        map[name] = account
      }
      guard kept.count != server.args.count else { return server }
      s.args = kept; s.secretEnv = map; changed = true
      return s
    }
    return (out, changed)
  }
}

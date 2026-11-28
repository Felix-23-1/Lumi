// Dienste-Katalog für den MCP-Client: Vorlagen für bekannte Server. Reine Daten; „Hinzufügen“ baut daraus
// einen `MCPServerConfig`, den die Einstellungen im bekannten Formular zeigen.
import Foundation

public struct MCPCatalogEnv: Equatable, Sendable {
  /// Name der Umgebungsvariable, z. B. GITHUB_PERSONAL_ACCESS_TOKEN.
  public var name: String
  /// Beschriftung des Eingabefelds (Deutsch).
  public var label: String
  /// Geheimnis (Token) oder offener Wert (Adresse).
  public var secret: Bool
}

public struct MCPCatalogEntry: Equatable, Identifiable, Sendable {
  public var id: String
  public var name: String
  public var symbol: String
  public var summary: String
  /// Programmname ohne Pfad und ohne Leerzeichen (wird im PATH und üblichen Ordnern gesucht).
  public var command: String
  public var args: [String]
  /// Zusätzliche Argumente, solange „nur lesen“ gilt (Standard).
  public var readOnlyArgs: [String]
  public var env: [MCPCatalogEnv]
  /// Wie man das Programm installiert, wenn es fehlt.
  public var installHint: String
  /// Zusatzhinweis in der Zeile (z. B. „braucht Node“).
  public var note: String
}

public enum MCPCatalog {
  public static let entries: [MCPCatalogEntry] = [
    MCPCatalogEntry(
      id: "github", name: "GitHub", symbol: "chevron.left.forwardslash.chevron.right",
      summary: "Repositories, Issues und Pull Requests (offizieller Server von GitHub).",
      command: "github-mcp-server", args: ["stdio"], readOnlyArgs: ["--read-only"],
      env: [MCPCatalogEnv(name: "GITHUB_PERSONAL_ACCESS_TOKEN", label: "Zugangscode (Personal Access Token)", secret: true)],
      installHint: "Installieren: brew install github-mcp-server", note: ""),
    MCPCatalogEntry(
      id: "gitea", name: "Gitea", symbol: "externaldrive.connected.to.line.below",
      summary: "Repositories und Issues auf deinem Gitea-Server.",
      command: "gitea-mcp", args: ["-t", "stdio"], readOnlyArgs: [],
      env: [MCPCatalogEnv(name: "GITEA_HOST", label: "Adresse des Servers (https://…)", secret: false),
            MCPCatalogEnv(name: "GITEA_ACCESS_TOKEN", label: "Zugangscode", secret: true)],
      installHint: "Installieren: brew install gitea-mcp (oder go install gitea.com/gitea/gitea-mcp@latest)",
      note: "Der Server hat keinen Schreibschutz-Schalter: Lumi fragt bei jedem Schreiben nach."),
    MCPCatalogEntry(
      id: "todoist", name: "Todoist", symbol: "checkmark.circle",
      summary: "Aufgaben und Projekte in Todoist (offizieller Server von Doist).",
      command: "npx", args: ["-y", "@doist/todoist-ai@9.0.0"], readOnlyArgs: [],
      env: [MCPCatalogEnv(name: "TODOIST_API_KEY", label: "API-Token", secret: true)],
      installHint: "Braucht Node: brew install node", note: "Braucht Node."),
    MCPCatalogEntry(
      id: "homeassistant", name: "Home Assistant", symbol: "house",
      summary: "Geräte und Zustände in deinem Smart Home.",
      command: "uvx", args: ["hass-mcp==0.6.1"], readOnlyArgs: [],
      env: [MCPCatalogEnv(name: "HA_URL", label: "Adresse (http://homeassistant.local:8123)", secret: false),
            MCPCatalogEnv(name: "HA_TOKEN", label: "Langlebiger Zugangstoken", secret: true)],
      installHint: "Installieren: brew install uv", note: ""),
    MCPCatalogEntry(
      id: "linear", name: "Linear", symbol: "list.bullet.rectangle",
      summary: "Tickets und Projekte in Linear. Die Anmeldung läuft beim ersten Start im Browser.",
      command: "npx", args: ["-y", "mcp-remote@0.16.7", "https://mcp.linear.app/sse"], readOnlyArgs: [], env: [],
      installHint: "Braucht Node: brew install node", note: "Braucht Node."),
  ]

  public static func entry(_ id: String) -> MCPCatalogEntry? { entries.first { $0.id == id } }

  /// Kennung des Servers in den Einstellungen: ein Server je Vorlage.
  public static func serverId(_ entry: MCPCatalogEntry) -> String { "catalog-" + entry.id }

  /// Ordner, in denen nach dem Programm gesucht wird (derselbe PATH, den der MCP-Client dem Server gibt).
  public static let searchDirs = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]

  public static func isInstalled(_ entry: MCPCatalogEntry, home: String = NSHomeDirectory(),
                                 exists: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) -> Bool {
    (searchDirs + [home + "/.local/bin", home + "/go/bin"]).contains { exists($0 + "/" + entry.command) }
  }

  /// Der Eintrag für die Server-Liste. `/usr/bin/env` sucht das Programm im PATH. Offene Werte (Adressen) stehen als
  /// `NAME=WERT` davor; Geheimnisse nie: sie stehen im Schlüsselbund (`secretEnv`, Konto je Variable), siehe `storeSecrets`.
  public static func config(_ entry: MCPCatalogEntry, values: [String: String] = [:], readOnly: Bool = true) -> MCPServerConfig {
    let id = serverId(entry)
    let assigns = entry.env.filter { !$0.secret }.map { $0.name + "=" + (values[$0.name] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    let secrets = entry.env.filter(\.secret).map { ($0.name, MCPSecrets.account(serverId: id, env: $0.name)) }
    return MCPServerConfig(id: id, name: entry.name, command: "/usr/bin/env",
                           args: assigns + [entry.command] + entry.args + (readOnly ? entry.readOnlyArgs : []),
                           enabled: true, allowWrite: !readOnly,
                           secretEnv: secrets.isEmpty ? nil : Dictionary(uniqueKeysWithValues: secrets))
  }

  /// Schreibt die Zugangscodes aus `values` in den Schlüsselbund (Konten wie in `config`).
  public static func storeSecrets(_ entry: MCPCatalogEntry, values: [String: String]) throws {
    for v in entry.env where v.secret {
      try MCPSecrets.save(values[v.name] ?? "", account: MCPSecrets.account(serverId: serverId(entry), env: v.name))
    }
  }

  /// Vorgabe „nur lesen“ gilt, wenn der Server nicht schreiben darf.
  public static func isReadOnly(_ config: MCPServerConfig) -> Bool { !config.allowWrite }
}

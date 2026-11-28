// Einstellungen für Agenten, die Lumi startet (Harness): welcher Agent, wie er sich anmeldet,
// in welchem Modus er läuft und welche Grenzen gelten. Schlüssel liegen nie hier, nur im Schlüsselbund.
// Umsetzung in Startoptionen: Harness/AgentLaunch.swift.
import Foundation

public struct AgentConfig: Codable, Equatable, Sendable {
  public enum Kind: String, Codable, CaseIterable, Sendable { case claudeCode, codex }

  /// Anmeldung. Claude Code: subscription, apiKey, langdock, custom. Codex: chatgpt, openaiKey, langdock.
  public enum Login: String, Codable, CaseIterable, Sendable {
    case subscription, apiKey, langdock, custom, chatgpt, openaiKey
  }

  /// Modus. Bewusst ohne „alles erlauben“: Lumi startet nie ohne Rückfrage-Schutz.
  public enum Mode: String, Codable, CaseIterable, Sendable { case ask, edits, plan, auto }

  public enum ToolRule: String, Codable, CaseIterable, Sendable { case allow, ask, deny }

  /// Werkzeug-Gruppen, die die Seite einzeln einstellt.
  public enum ToolGroup: String, Codable, CaseIterable, Sendable { case read, edit, bash, web, mcp, subagents }

  public var kind: Kind
  public var login: Login
  /// Leer = Standard des Agenten. Sonst Kürzel („opus“, „sonnet“, „haiku“) oder voller Name.
  public var model: String
  public var mode: Mode
  /// Adresse für `langdock` und `custom` (ohne „/v1“). Leer = Vorgabe des Anbieters.
  public var baseURL: String
  /// Befehle laufen abgeschirmt (Claude-Code-Sandbox).
  public var sandbox: Bool
  /// Zusätzlich erlaubte Ordner (absolut). Der Arbeitsordner des Laufs ist immer erlaubt.
  public var allowedDirs: [String]
  /// Internet-Adressen, die Befehle in der Sandbox erreichen dürfen.
  public var allowedHosts: [String]
  /// Immer verboten, in jedem Modus (Regeln im Format von Claude Code, z. B. "Bash(sudo *)").
  public var denyList: [String]
  /// Lumi hält den Lauf nach so vielen Minuten an (0 = keine Grenze).
  public var maxMinutes: Int
  /// Höchstbetrag je Lauf bei Abrechnung pro Nutzung (geschätzt, 0 = keine Grenze).
  public var maxBudget: Double
  public var toolRules: [String: ToolRule]
  /// Wird an den Systemprompt des Agenten angehängt.
  public var systemPrompt: String
  /// Bei Freigaben „Für diesen Lauf merken“ anbieten.
  public var rememberPerRun: Bool

  public static let defaultDenyList = [
    "Bash(sudo *)", "Bash(git push --force *)", "Bash(git push -f *)", "Bash(rm -rf / *)",
    "Read(~/.ssh/**)", "Read(~/Library/Keychains/**)", "Edit(//System/**)", "Edit(//Library/**)",
  ]

  public static let defaultToolRules: [String: ToolRule] = [
    ToolGroup.read.rawValue: .allow, ToolGroup.edit.rawValue: .ask, ToolGroup.bash.rawValue: .ask,
    ToolGroup.web.rawValue: .allow, ToolGroup.mcp.rawValue: .ask, ToolGroup.subagents.rawValue: .deny,
  ]

  public init(kind: Kind = .claudeCode, login: Login = .subscription, model: String = "", mode: Mode = .ask,
              baseURL: String = "", sandbox: Bool = true, allowedDirs: [String] = [], allowedHosts: [String] = [],
              denyList: [String] = AgentConfig.defaultDenyList, maxMinutes: Int = 30, maxBudget: Double = 5,
              toolRules: [String: ToolRule] = AgentConfig.defaultToolRules, systemPrompt: String = "",
              rememberPerRun: Bool = true) {
    self.kind = kind; self.login = login; self.model = model; self.mode = mode; self.baseURL = baseURL
    self.sandbox = sandbox; self.allowedDirs = allowedDirs; self.allowedHosts = allowedHosts; self.denyList = denyList
    self.maxMinutes = maxMinutes; self.maxBudget = maxBudget; self.toolRules = toolRules
    self.systemPrompt = systemPrompt; self.rememberPerRun = rememberPerRun
  }

  public func rule(_ g: ToolGroup) -> ToolRule { toolRules[g.rawValue] ?? Self.defaultToolRules[g.rawValue] ?? .ask }

  /// Anmeldungen, die zu einem Agenten passen.
  public static func logins(for kind: Kind) -> [Login] {
    kind == .claudeCode ? [.subscription, .apiKey, .langdock, .custom] : [.chatgpt, .openaiKey, .langdock]
  }

  /// Modi, die ein Agent kennt (Codex hat keinen Auto-Modus wie Claude Code).
  public static func modes(for kind: Kind) -> [Mode] {
    kind == .claudeCode ? [.ask, .edits, .plan, .auto] : [.ask, .edits, .plan]
  }

  /// Schlüsselbund-Konto für den Schlüssel dieser Anmeldung (nil = kein Schlüssel nötig).
  public static func keychainAccount(_ login: Login) -> String? {
    switch login {
    case .subscription, .chatgpt: nil
    case .apiKey: "agent-anthropic-key"
    case .langdock: "agent-langdock-key"
    case .custom: "agent-custom-key"
    case .openaiKey: "agent-openai-key"
    }
  }
}

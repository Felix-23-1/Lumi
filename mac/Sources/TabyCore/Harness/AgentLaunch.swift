// Übersetzt die Agenten-Einstellungen (`AgentConfig`) in Startoptionen für Claude Code. Reine Funktion, ohne Prozess.
// Nie `bypassPermissions` oder `dontAsk`; der Schlüssel landet nur in den Umgebungsvariablen, nie in den Argumenten.
import Foundation

public enum AgentLaunch {
  public struct Plan: Equatable, Sendable {
    public var arguments: [String]
    public var set: [String: String]
    public var remove: [String]
  }

  public struct LaunchProblem: Error, Equatable, Sendable { public var message: String }

  /// unbestätigt, Handtest: Adresse des Langdock-Zugangs für Claude Code.
  static let langdockBaseURL = "https://api.langdock.com/anthropic/eu"
  static let authVariables = ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_BASE_URL"]
  static let cloudVariables = ["CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY"]

  /// Nur eine echte UUID (kein führender Bindestrich, kein Zeilenumbruch am Ende).
  static func validSession(_ s: String) -> Bool {
    s.range(of: #"\A[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}\z"#, options: .regularExpression) != nil
  }

  static func validModel(_ m: String) -> Bool {
    m.range(of: #"\A[A-Za-z0-9][A-Za-z0-9._:\[\]-]*\z"#, options: .regularExpression) != nil
  }

  /// https (http nur für den eigenen Rechner), ohne abschließendes „/“ oder „/v1“; sonst nil.
  static func normalizedBaseURL(_ raw: String) -> String? {
    guard let u = URL(string: raw), let scheme = u.scheme?.lowercased(), let host = u.host?.lowercased() else { return nil }
    guard scheme == "https" || (scheme == "http" && ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host)) else { return nil }
    var t = raw
    while t.hasSuffix("/") { t.removeLast() }
    if t.hasSuffix("/v1") { t.removeLast(3) }
    while t.hasSuffix("/") { t.removeLast() }
    return t
  }

  static func tools(_ g: AgentConfig.ToolGroup) -> [String] {
    switch g {
    case .read: ["Read", "Glob", "Grep"]
    case .edit: ["Edit", "Write", "NotebookEdit"]
    case .bash: ["Bash"]
    case .web: ["WebFetch", "WebSearch"]
    case .mcp: ["mcp__*"]  // nur für deny/ask; in --allowedTools ist es ungültig
    case .subagents: ["Agent", "Task"]  // neuere Versionen heißen „Agent“
    }
  }

  /// `workspace` = aufgelöster Lumi-Ordner; nur er bekommt `--add-dir` und Schreibrecht in der Sandbox.
  public static func claude(_ cfg: AgentConfig, prompt: String, directory: String, workspace: String, key: String?,
                            resume: String? = nil, memoryDir: String? = nil) -> Result<Plan, LaunchProblem> {
    func problem(_ m: String) -> Result<Plan, LaunchProblem> { .failure(LaunchProblem(message: m)) }
    if cfg.kind == .codex { return problem("Codex kann Lumi noch nicht starten. Wähle Claude Code.") }

    // Teil-Nachrichten: Text strömt Stück für Stück (seit Claude Code 1.0; ohne sie zeigt der Verlauf die fertigen Blöcke).
    var args = ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages"]
    args += ["--permission-mode", ["ask": "default", "edits": "acceptEdits", "plan": "plan", "auto": "auto"][cfg.mode.rawValue] ?? "default"]
    let model = cfg.model.trimmingCharacters(in: .whitespacesAndNewlines)
    if !model.isEmpty {
      guard validModel(model) else { return problem("Ungültiger Modellname.") }
      args += ["--model", model]
    }

    var allow: [String] = [], deny: [String] = [], ask: [String] = []
    for g in AgentConfig.ToolGroup.allCases {
      switch cfg.rule(g) {
      case .allow: if g != .mcp { allow += tools(g) }
      case .deny: deny += tools(g)
      case .ask: ask += tools(g)
      }
    }
    if !allow.isEmpty { args += ["--allowedTools"] + allow }
    if !deny.isEmpty { args += ["--disallowedTools"] + deny }

    // `cfg.allowedDirs` wirkt absichtlich nicht mehr: Agenten arbeiten nur im Lumi-Ordner (Entscheidung des Nutzers).
    var dirs = [workspace]
    args += ["--add-dir", workspace]
    // Gedächtnis: der Lumi-Ordner im Vault bekommt als Einziges zusätzlich Schreibrecht.
    if let memoryDir, !memoryDir.isEmpty, memoryDir != workspace {
      dirs.append(memoryDir)
      args += ["--add-dir", memoryDir]
    }

    var settings: [String: Any] = [:]
    var perms: [String: Any] = [:]
    let denyList = cfg.denyList.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    if !denyList.isEmpty { perms["deny"] = denyList }
    if !ask.isEmpty { perms["ask"] = ask }
    if !perms.isEmpty { settings["permissions"] = perms }
    if cfg.sandbox {
      let hosts = cfg.allowedHosts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
      settings["sandbox"] = ["enabled": true, "allowUnsandboxedCommands": false,
                             "network": ["allowedDomains": hosts], "filesystem": ["denyRead": ["~/.ssh", "~/Library/Keychains", "~/.aws", "~/.gnupg"], "allowWrite": dirs]] as [String: Any]
    }
    if !settings.isEmpty {
      guard let data = try? JSONSerialization.data(withJSONObject: settings, options: [.sortedKeys]),
            let json = String(data: data, encoding: .utf8) else { return problem("Die Einstellungen des Agenten lassen sich nicht übergeben.") }
      args += ["--settings", json]
    }

    let sys = cfg.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
    if !sys.isEmpty { args += ["--append-system-prompt", sys] }

    var set: [String: String] = [:]
    var remove = authVariables
    let k = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let needsKey = cfg.login == .apiKey || cfg.login == .langdock || cfg.login == .custom
    switch cfg.login {
    case .subscription: remove += ["ANTHROPIC_CUSTOM_HEADERS"] + cloudVariables
    case .apiKey, .langdock, .custom:
      if k.isEmpty { return problem("Für diese Anmeldung fehlt der Schlüssel. Trage ihn in den Einstellungen ein.") }
      if cfg.login == .apiKey { set["ANTHROPIC_API_KEY"] = k; remove = ["ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_BASE_URL"] }
      else {
        let base = cfg.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        var url = langdockBaseURL
        if cfg.login == .custom || !base.isEmpty {
          guard let n = normalizedBaseURL(base) else {
            return problem("Für diese Anmeldung fehlt eine gültige Adresse (https; http nur für localhost).")
          }
          url = n
        }
        set["ANTHROPIC_BASE_URL"] = url
        set["ANTHROPIC_AUTH_TOKEN"] = k
        remove = ["ANTHROPIC_API_KEY"]
      }
    case .chatgpt, .openaiKey: return problem("Diese Anmeldung passt nicht zu Claude Code.")
    }
    if cfg.login != .subscription { remove += cloudVariables }

    if cfg.maxBudget > 0, needsKey { args += ["--max-budget-usd", String(format: "%.2f", cfg.maxBudget)] }
    // Nur Nutzereinstellungen: `.claude/settings*.json` fremder Projekte (env, Hooks, apiKeyHelper) wirken nicht.
    if let resume {
      guard validSession(resume) else { return problem("Ungültige Sitzung.") }
      args += ["--resume=\(resume)"]
    }
    args += ["--setting-sources", "user", "--", prompt]
    return .success(Plan(arguments: args, set: set, remove: remove))
  }
}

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

  static func tools(_ g: AgentConfig.ToolGroup) -> [String] {
    switch g {
    case .read: ["Read", "Glob", "Grep"]
    case .edit: ["Edit", "Write", "NotebookEdit"]
    case .bash: ["Bash"]
    case .web: ["WebFetch", "WebSearch"]
    case .mcp: ["mcp__*"]
    case .subagents: ["Task"]
    }
  }

  public static func claude(_ cfg: AgentConfig, prompt: String, directory: String, key: String?) -> Result<Plan, LaunchProblem> {
    func problem(_ m: String) -> Result<Plan, LaunchProblem> { .failure(LaunchProblem(message: m)) }
    if cfg.kind == .codex { return problem("Codex kann Lumi noch nicht starten. Wähle Claude Code.") }

    var args = ["-p", "--output-format", "stream-json", "--verbose"]
    args += ["--permission-mode", ["ask": "default", "edits": "acceptEdits", "plan": "plan", "auto": "auto"][cfg.mode.rawValue] ?? "default"]
    let model = cfg.model.trimmingCharacters(in: .whitespacesAndNewlines)
    if !model.isEmpty { args += ["--model", model] }

    var allow: [String] = [], deny: [String] = [], ask: [String] = []
    for g in AgentConfig.ToolGroup.allCases {
      switch cfg.rule(g) {
      case .allow: allow += tools(g)
      case .deny: deny += tools(g)
      case .ask: ask += tools(g)
      }
    }
    if !allow.isEmpty { args += ["--allowedTools"] + allow }
    if !deny.isEmpty { args += ["--disallowedTools"] + deny }

    var dirs: [String] = []
    let folder: (String) -> Bool = { var d: ObjCBool = false; return FileManager.default.fileExists(atPath: $0, isDirectory: &d) && d.boolValue }
    for raw in cfg.allowedDirs {
      let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      if t.isEmpty { continue }
      let path = URL(fileURLWithPath: t).standardizedFileURL.resolvingSymlinksInPath().path
      if let p = HarnessRules.directoryProblem(path, home: NSHomeDirectory(), isFolder: folder) {
        return problem("Zusätzlicher Ordner „\(t)“: \(p)")
      }
      dirs.append(path)
    }
    if !dirs.isEmpty { args += ["--add-dir"] + dirs }

    var settings: [String: Any] = [:]
    var perms: [String: Any] = [:]
    let denyList = cfg.denyList.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    if !denyList.isEmpty { perms["deny"] = denyList }
    if !ask.isEmpty { perms["ask"] = ask }
    if !perms.isEmpty { settings["permissions"] = perms }
    if cfg.sandbox {
      let hosts = cfg.allowedHosts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
      settings["sandbox"] = ["enabled": true, "allowUnsandboxedCommands": false,
                             "network": ["allowedDomains": hosts], "filesystem": ["allowWrite": dirs]] as [String: Any]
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
    case .subscription: break
    case .apiKey, .langdock, .custom:
      if k.isEmpty { return problem("Für diese Anmeldung fehlt der Schlüssel. Trage ihn in den Einstellungen ein.") }
      if cfg.login == .apiKey { set["ANTHROPIC_API_KEY"] = k; remove = ["ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_BASE_URL"] }
      else {
        let base = cfg.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if cfg.login == .custom {
          guard let u = URL(string: base), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), u.host != nil else {
            return problem("Für diese Anmeldung fehlt eine gültige Adresse (http oder https).")
          }
        }
        set["ANTHROPIC_BASE_URL"] = base.isEmpty ? langdockBaseURL : base
        set["ANTHROPIC_AUTH_TOKEN"] = k
        remove = ["ANTHROPIC_API_KEY"]
      }
    case .chatgpt, .openaiKey: return problem("Diese Anmeldung passt nicht zu Claude Code.")
    }

    if cfg.maxBudget > 0, needsKey { args += ["--max-budget-usd", String(format: "%.2f", cfg.maxBudget)] }
    args += ["--", prompt]
    return .success(Plan(arguments: args, set: set, remove: remove))
  }
}

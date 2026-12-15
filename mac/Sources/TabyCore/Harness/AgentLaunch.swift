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

  // MARK: Version von Claude Code

  /// Ergebnis der Versionsprüfung beim Start (`claude --version`).
  public enum ClaudeVersion: Equatable, Sendable {
    case ok, tooOld(String), unreadable

    /// Ab dieser Version gelten alle Sicherheitsschlüssel (Credentials-Preset: 2.1.341; Lesesperre: 2.1.257).
    public static let minimum = [2, 1, 341]

    public static func check(_ output: String?) -> ClaudeVersion {
      guard let output, let r = output.range(of: #"\d+\.\d+\.\d+"#, options: .regularExpression) else { return .unreadable }
      let text = String(output[r])
      let v = text.split(separator: ".").compactMap { Int($0) }
      guard v.count == 3 else { return .unreadable }
      for (a, b) in zip(v, minimum) where a != b { return a > b ? .ok : .tooOld(text) }
      return .ok
    }
  }

  // MARK: Sperrlisten

  /// Orte mit Zugangsdaten und persönlichen Daten (`~` = Home). Gilt für die Sandbox (`denyRead`, `credentials.files`) und das Read-Werkzeug.
  static let protectedPaths = [
    "~/.ssh", "~/Library/Keychains", "~/.aws", "~/.gnupg", "~/.config/gh", "~/.npmrc", "~/.docker", "~/.kube", "~/.netrc",
    "~/.git-credentials", "~/.claude.json",
    "~/Library/Safari", "~/Library/Cookies", "~/Library/Messages", "~/Library/Mail",
    "~/Library/Application Support/Google/Chrome", "~/Library/Application Support/Firefox", "~/Library/Application Support/Arc",
    "~/Library/Application Support/BraveSoftware", "~/Library/Application Support/Microsoft Edge",
    "~/Library/Application Support/Taby", "~/Library/Application Support/Lumi",
    "~/Documents", "~/Desktop", "~/Library/Mobile Documents", "~/Library/CloudStorage",
  ]
  static let protectedVariables = ["GITHUB_TOKEN", "GH_TOKEN", "NPM_TOKEN", "OPENAI_API_KEY", "OPENROUTER_API_KEY"]
  static let protectedWrites = ["**/.git/hooks", "**/.git/config", "**/.claude"]

  /// Pfade, die nicht gesperrt werden dürfen, weil Arbeitsordner oder Gedächtnis darunter liegen (z. B. Vault in ~/Documents).
  static func protectedList(keeping dirs: [String]) -> [String] {
    let home = NSHomeDirectory()
    return protectedPaths.filter { p in
      let abs = p.hasPrefix("~") ? home + p.dropFirst() : p
      return !dirs.contains { $0 == abs || $0.hasPrefix(abs + "/") }
    }
  }

  /// Nur Host-Namen (Buchstaben, Ziffern, Punkt, Bindestrich, führendes „*.“); alles andere könnte eine Regel einschleusen.
  static func validHost(_ h: String) -> Bool {
    h.range(of: #"\A(\*\.)?[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?\z"#, options: .regularExpression) != nil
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

  /// Schritte (Runden) je Lauf beim Abo: etwa 20 je Dollar des eingestellten Höchstbetrags, mindestens 10.
  static func turnsPerRun(budget: Double) -> Int { max(10, Int((budget * 20).rounded())) }

  /// `workspace` = aufgelöster Lumi-Ordner; nur er bekommt `--add-dir` und Schreibrecht in der Sandbox.
  public static func claude(_ cfg: AgentConfig, prompt: String, directory: String, workspace: String, key: String?,
                            resume: String? = nil, memoryDir: String? = nil, version: ClaudeVersion = .ok,
                            hook: (relay: String, socket: String)? = nil) -> Result<Plan, LaunchProblem> {
    func problem(_ m: String) -> Result<Plan, LaunchProblem> { .failure(LaunchProblem(message: m)) }
    if cfg.kind == .codex { return problem("Codex kann Lumi noch nicht starten. Wähle Claude Code.") }
    if case .tooOld(let v) = version {
      return problem("Claude Code \(v) ist zu alt für die Sicherheitseinstellungen von Lumi. Aktualisiere auf Version 2.1.341 oder neuer (im Terminal: claude update).")
    }
    // Nicht lesbar: nur die alten, sicheren Schlüssel; neue Schlüssel würden eine alte Version still ignorieren.
    let modern = version == .ok
    // Der Auto-Modus entscheidet ein Modell; ohne Abschirmung und strenge Netzliste bieten wir ihn nicht an.
    if cfg.mode == .auto, !cfg.sandbox { return problem("Der Auto-Modus läuft nur mit der Abschirmung (Sandbox). Schalte sie ein oder wähle einen anderen Modus.") }

    // Teil-Nachrichten: Text strömt Stück für Stück (seit Claude Code 1.0; ohne sie zeigt der Verlauf die fertigen Blöcke).
    var args = ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages"]
    args += ["--permission-mode", ["ask": "default", "edits": "acceptEdits", "plan": "plan", "auto": "auto"][cfg.mode.rawValue] ?? "default"]
    let model = cfg.model.trimmingCharacters(in: .whitespacesAndNewlines)
    if !model.isEmpty {
      guard validModel(model) else { return problem("Ungültiger Modellname.") }
      args += ["--model", model]
    }

    var allow: [String] = [], deny: [String] = [], ask: [String] = []
    let hosts = cfg.allowedHosts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter(validHost)
    for g in AgentConfig.ToolGroup.allCases {
      switch cfg.rule(g) {
      // Web nie pauschal erlaubt: WebFetch nur für Hosts aus der Liste, die Suche fragt immer.
      case .allow where g == .web: allow += hosts.map { "WebFetch(domain:\($0))" }; ask += ["WebSearch"]
      case .allow: if g != .mcp { allow += tools(g) }
      case .deny: deny += tools(g)
      case .ask: ask += tools(g)
      }
    }
    if !allow.isEmpty { args += ["--allowedTools"] + allow }
    if !deny.isEmpty { args += ["--disallowedTools"] + deny }

    // `cfg.allowedDirs` wirkt absichtlich nicht mehr: Agenten arbeiten nur im Lumi-Ordner (Entscheidung des Nutzers).
    args += ["--add-dir", workspace]
    // Gedächtnis: nur lesbar. `--add-dir` macht den Ordner lesbar (Lesesperre); Schreiben sperren Regel und Sandbox.
    var memory: String?
    if let memoryDir, !memoryDir.isEmpty, memoryDir != workspace {
      memory = memoryDir
      args += ["--add-dir", memoryDir]
    }

    var settings: [String: Any] = [:]
    var perms: [String: Any] = [:]
    let kept = protectedList(keeping: [workspace] + (memory.map { [$0] } ?? []))
    var denyList = cfg.denyList.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    denyList += kept.map { "Read(\($0)/**)" } + protectedWrites.map { "Edit(\($0)/**)" }
    if let memory { denyList.append("Edit(/\(memory)/**)") }  // „//Pfad“ = absolut
    perms["deny"] = Array(NSOrderedSet(array: denyList)) as! [String]
    if !ask.isEmpty { perms["ask"] = ask }
    if modern { perms["blockReadsOutsideWorkingDirectories"] = true }
    settings["permissions"] = perms
    if cfg.sandbox {
      var network: [String: Any] = ["allowedDomains": hosts]
      var sandbox: [String: Any] = ["enabled": true, "allowUnsandboxedCommands": false,
                                    "filesystem": ["denyRead": kept, "allowWrite": [workspace], "denyWrite": protectedWrites + (memory.map { [$0] } ?? [])] as [String: Any]]
      if modern {
        network["strictAllowlist"] = true
        sandbox["failIfUnavailable"] = true
        sandbox["credentials"] = ["preset": "standard",
                                  "files": kept.map { ["path": $0, "mode": "deny"] },
                                  "envVars": protectedVariables.map { ["name": $0, "mode": "deny"] }] as [String: Any]
      }
      sandbox["network"] = network
      settings["sandbox"] = sandbox
    }
    // Eigener Lumi-Hook statt der Nutzereinstellungen (`--setting-sources` ohne Quellen lädt keine Datei, `--settings` bleibt wirksam).
    if let hook {
      settings["hooks"] = ["PermissionRequest": [["matcher": "*", "hooks": [[
        "type": "command", "command": ClaudeHookInstaller.command(relayPath: hook.relay, socketPath: hook.socket),
        "timeout": ClaudeHookInstaller.timeoutSeconds] as [String: Any]]] as [String: Any]]]
    }
    guard let data = try? JSONSerialization.data(withJSONObject: settings, options: [.sortedKeys]),
          let json = String(data: data, encoding: .utf8) else { return problem("Die Einstellungen des Agenten lassen sich nicht übergeben.") }
    args += ["--settings", json]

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
    // Das Abo hat keinen Dollarbetrag, den Claude Code zählen könnte: Die Grenze gilt dort über Schritte (unbestätigt: Handtest H14).
    else if cfg.maxBudget > 0 { args += ["--max-turns", String(turnsPerRun(budget: cfg.maxBudget))] }
    // Keine Einstellungsdateien (weder Nutzer noch Projekt): fremde Allow-Regeln, Hooks, Plugins und apiKeyHelper wirken nicht.
    if let resume {
      guard validSession(resume) else { return problem("Ungültige Sitzung.") }
      args += ["--resume=\(resume)"]
    }
    args += ["--strict-mcp-config", "--setting-sources", "", "--", prompt]
    return .success(Plan(arguments: args, set: set, remove: remove))
  }
}

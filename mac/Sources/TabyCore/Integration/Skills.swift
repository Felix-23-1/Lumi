// Skills („Mod ohne Code“): ein Mod aus Anleitung (prompt), Chat-Befehl (command) und
// erlaubten Werkzeugen. Ein Skill-Lauf ist ein normaler Chat-Durchgang (chatTurn) mit
// Anleitung im Systemprompt und eingeschränkter Werkzeugliste – keine Hintergrundarbeit.
import Foundation

extension CoreServices {
  /// Ohne eigene Werkzeugliste darf ein Skill nur diese lesenden Werkzeuge sehen.
  static let readOnlyToolPrefixes = ["list_", "get_", "show_", "search_"]

  /// Welche Werkzeuge ein Skill angeboten bekommt: genau seine Liste, sonst nur lesende.
  static func skillToolFilter(_ m: ModManifest) -> (String) -> Bool {
    let allowed = Set(m.tools ?? [])
    // Installierte Skills: nie der Präfix-Filter (er ließe auch Werkzeuge mit Netz oder aus den Verbindungen durch).
    // Eine leere Liste heißt hier „keine Werkzeuge“, und nur die enge lesende Menge ist möglich.
    if m.origin == .installed {
      let narrow = SkillCreation.allowedTools
      return { allowed.contains($0) && narrow.contains($0) }
    }
    if allowed.isEmpty {
      return { name in CoreServices.readOnlyToolPrefixes.contains { name.hasPrefix($0) } }
    }
    return { allowed.contains($0) }
  }

  /// Zusatz für den Systemprompt: die Anleitung des Skills.
  static func skillNote(_ m: ModManifest) -> String {
    if m.origin == .installed {
      return "Skill „\(m.name)“ (installiert). \(SkillUse.installedHeader)\n" + ForeignContent.wrap(m.prompt?.trimmedText ?? "")
    }
    return "Skill „\(m.name)“: \(m.prompt?.trimmedText ?? "")"
  }

  /// Nachricht des Nutzers im Verlauf: „/<command> <Eingabe>“.
  static func skillUserText(_ m: ModManifest, input: String) -> String {
    "/\(m.command ?? m.id) \(input.trimmedText)".trimmedText
  }

  /// „/befehl Text“ → freigegebener Skill und Eingabe. Unbekannter Befehl oder kein Skill: nil (normaler Chat).
  func skillCall(_ text: String) -> (id: String, input: String)? {
    guard text.hasPrefix("/") else { return nil }
    let parts = text.dropFirst().split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
    guard let word = parts.first.map({ $0.lowercased() }) else { return nil }
    let input = parts.count > 1 ? String(parts[1]) : ""
    let found = ((try? mods.all()) ?? []).first { info in
      info.manifest.kind == .skill && info.enabled && info.approved && (info.manifest.command ?? info.id) == word
    }
    return found.map { ($0.id, input) }
  }

  /// Führt einen eingeschalteten, freigegebenen Skill aus. Ergebnis landet im Chat.
  public func runSkill(_ id: String, input: String) async throws -> [ChatMessage] {
    try await runSkill(id, input: input, onPartial: nil)
  }

  func runSkill(_ id: String, input: String, onPartial: (@MainActor (String) -> Void)?, awaitCards: Bool = false) async throws -> [ChatMessage] {
    guard (try? mods.isRunnable(id)) == true, let m = try? mods.manifest(id), m.kind == .skill else {
      throw LlmError(.unknown, "Dieser Skill ist aus oder noch nicht freigegeben.")
    }
    messenger.noteIslandUse()
    // Ein installierter Skill ist Fremdtext: eigener Abschnitt im Prompt (nie unter „Eigene Anweisungen“) und gefärbter Turn.
    let installed = m.origin == .installed
    let note = Self.skillNote(m)
    let summary = "Skill ausgeführt: /\(m.command ?? m.id)" + (installed ? " (installiert)" : "")
    do {
      let msgs = try await chatTurn(Self.skillUserText(m, input: input), systemNote: installed ? nil : note,
                                    toolFilter: Self.skillToolFilter(m), awaitCards: awaitCards,
                                    foreignSkillNote: installed ? note : "", skillLoaded: installed ? .installed : .own,
                                    onPartial: onPartial)
      audit(actor: AuditActor.skill, tool: id, confirmed: false, ok: true, summary: summary)
      return msgs
    } catch {
      audit(actor: AuditActor.skill, tool: id, confirmed: false, ok: false, summary: summary)
      throw error
    }
  }

  /// Legt einen Skill an – ausgeschaltet, ohne Code; die Freigabe prüft der Nutzer im Reiter „Mods“.
  public func addSkillMod(name: String, command: String, prompt: String, tools: [String]) -> ToolResult<ModInfo> {
    let cmd = command.trimmedText.lowercased()
    guard cmd.range(of: "^[a-z0-9-]{2,30}$", options: .regularExpression) != nil else {
      return .failure(code: "INVALID_MOD", error: "Der Befehl darf nur Kleinbuchstaben, Ziffern und „-“ enthalten (2 bis 30 Zeichen).")
    }
    let installed = ((try? mods.all()) ?? []).filter { $0.manifest.kind == .skill }
    guard !installed.contains(where: { ($0.manifest.command ?? $0.id) == cmd }) else {
      return .failure(code: "INVALID_MOD", error: "Der Befehl /\(cmd) ist schon belegt.")
    }
    let existing = Set(((try? mods.all()) ?? []).map(\.id))
    let base = "skill-" + cmd
    var id = base
    var n = 2
    while existing.contains(id) { id = String("\(base)-\(n)".prefix(40)); n += 1 }
    let m = ModManifest(id: id, name: name.trimmedText, description: "Skill „\(name.trimmedText)“ (/\(cmd))",
                        kind: .skill, prompt: prompt.trimmedText, tools: tools, command: cmd, origin: .own)
    let problems = ModValidation.validate(m)
    guard problems.isEmpty else {
      return .failure(code: "INVALID_MOD", error: problems.joined(separator: " "))
    }
    do {
      let info = try mods.install(m, code: nil)
      emit(.stateChanged)
      return .ok(info)
    } catch {
      return .failure(code: "INVALID_MOD", error: (error as? LocalizedError)?.errorDescription ?? "Skill ungültig.")
    }
  }
}

public extension TabyServices {
  /// Skill aus der Oberfläche anlegen. Nur der Lumi-Kern kann das; andere Dienste melden es.
  func createSkillMod(name: String, command: String, prompt: String, tools: [String]) async -> ToolResult<ModInfo> {
    guard let core = self as? CoreServices else {
      return .failure(code: "UNAVAILABLE", error: "Skills sind hier nicht verfügbar.")
    }
    return core.addSkillMod(name: name, command: command, prompt: prompt, tools: tools)
  }
}

// MARK: - create_skill (Modell legt Skills an, immer aus)

enum SkillCreation {
  /// Marker im Auftrags-Prompt: "skill:<mod-id>".
  static let jobPrefix = "skill:"

  /// Erlaubnisliste für Skill-Werkzeuge: nur lesende, keine Schreib-/Löschwerkzeuge.
  static var allowedTools: Set<String> { ToolRegistry.readOnlyAllowed.subtracting(ToolRegistry.mutatingTools) }

  static let tool = ToolDef(
    name: "create_skill",
    description: """
      Legt einen Skill an (wiederkehrende Aufgabe als Anleitung, Chat-Befehl /command). Er ist danach AUS und \
      ungeprüft; der Nutzer gibt ihn im Reiter „Mods“ frei. Optional mit Zeitplan. Frage vorher kurz nach, ob der Nutzer einen Skill möchte.
      """,
    parameters: ToolSchema.object([
      "name": ToolSchema.string(),
      "command": ToolSchema.string("nur a-z, 0-9, -; 2 bis 30 Zeichen"),
      "prompt": ToolSchema.string("Anleitung, was der Skill tut"),
      "tools": ["type": "array", "items": ["type": "string"],
                "description": .string("nur lesende Werkzeuge: " + allowedTools.sorted().joined(separator: ", "))],
      "schedule": ToolSchema.string("daily(HH:mm) | weekly(Mo,Di;HH:mm) | once(JJJJ-MM-TTTHH:mm)"),
    ], required: ["name", "command", "prompt", "tools"]))

  static func parseSchedule(_ text: String) -> JobRule? {
    let t = text.trimmedText
    func match(_ pattern: String) -> [String]? {
      guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
            let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return nil }
      return (1..<m.numberOfRanges).map { String(t[Range(m.range(at: $0), in: t)!]) }
    }
    let time = "((?:[01]\\d|2[0-3]):[0-5]\\d)"
    if let g = match("^daily\\(\\s*\(time)\\s*\\)$") { return .daily(time: g[0]) }
    if let g = match("^weekly\\(\\s*([A-Za-z, ]+?)\\s*;\\s*\(time)\\s*\\)$") {
      let names = ["mo": 1, "di": 2, "mi": 3, "do": 4, "fr": 5, "sa": 6, "so": 7]
      let days = g[0].split(separator: ",").map { names[$0.trimmingCharacters(in: .whitespaces).lowercased()] }
      guard !days.isEmpty, !days.contains(nil) else { return nil }
      return .weekly(days: Array(Set(days.compactMap { $0 })).sorted(), time: g[1])
    }
    if let g = match("^once\\(\\s*(\\d{4}-\\d{2}-\\d{2}T(?:[01]\\d|2[0-3]):[0-5]\\d)\\s*\\)$") {
      return .once(at: g[0])
    }
    return nil
  }
}

extension CoreServices {
  func createSkillFromChat(_ argsJson: String) -> JSONValue {
    let a = JSONValue.parse(argsJson.isEmpty ? "{}" : argsJson) ?? .object([:])
    guard let name = a["name"]?.stringValue, let command = a["command"]?.stringValue,
          let prompt = a["prompt"]?.stringValue else {
      return ["ok": false, "code": "INVALID_ARGS", "error": "name, command und prompt sind nötig."]
    }
    let tools = a["tools"]?.arrayValue?.compactMap(\.stringValue) ?? []
    // Vom Modell angelegte Skills brauchen mindestens ein erlaubtes Werkzeug (leer wäre „alles Lesende“).
    guard !tools.isEmpty else {
      return ["ok": false, "code": "INVALID_ARGS",
              "error": .string("tools: mindestens ein Werkzeug nötig. Erlaubt: \(SkillCreation.allowedTools.sorted().joined(separator: ", "))")]
    }
    let bad = tools.filter { !SkillCreation.allowedTools.contains($0) }
    guard bad.isEmpty else {
      return ["ok": false, "code": "TOOL_NOT_ALLOWED",
              "error": .string("Nicht erlaubt: \(bad.joined(separator: ", ")). Erlaubt sind nur lesende Werkzeuge: \(SkillCreation.allowedTools.sorted().joined(separator: ", "))")]
    }
    var rule: JobRule?
    if let sched = a["schedule"]?.stringValue, !sched.trimmedText.isEmpty {
      guard let r = SkillCreation.parseSchedule(sched) else {
        return ["ok": false, "code": "INVALID_ARGS", "error": "schedule: daily(HH:mm), weekly(Mo,Di;HH:mm) oder once(JJJJ-MM-TTTHH:mm)."]
      }
      rule = r
    }
    switch addSkillMod(name: name, command: command, prompt: prompt, tools: tools) {
    case .failure(let code, let error): return ["ok": false, "code": .string(code), "error": .string(error)]
    case .ok(let info):
      var when = ""
      if let rule {
        _ = try? store.jobs.add(name: "Skill /\(info.manifest.command ?? command)",
                                prompt: SkillCreation.jobPrefix + info.id, rule: rule, mode: .readOnly)
        when = " Zeitplan: \(a["schedule"]?.stringValue ?? "")."
      }
      let cmd = info.manifest.command ?? command
      emit(.flash(TabyNotification(title: "Neuer Skill: /\(cmd)", body: "Im Reiter „Mods“ ansehen und freigeben.")))
      emit(.stateChanged)
      return ["ok": true, "skill": .string(info.id), "command": .string(cmd),
              "message": .string("Skill /\(cmd) angelegt, aber AUS und nicht freigegeben. Erlaubte Werkzeuge: \(tools.isEmpty ? "nur lesende" : tools.joined(separator: ", ")).\(when) Sage dem Nutzer: Im Reiter „Mods“ den Skill ansehen und freigeben; erst danach läuft er (auch der Zeitplan).")]
    }
  }
}

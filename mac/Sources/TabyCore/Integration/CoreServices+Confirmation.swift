import EventKit
import Foundation
import UserNotifications

/// Server und Werkzeug eines MCP-Aufrufs zur Zeit der Anfrage. Beim Bestätigen muss der Name noch
/// dorthin zeigen; sonst hat sich die Werkzeugliste geändert.
struct MCPPin: Equatable {
  let serverId: String
  let toolName: String

  init(_ route: MCPRoute) {
    serverId = route.server.id
    toolName = route.tool.name
  }
}

extension CoreServices {
  /// Merkt sich die Aktion und meldet dem Modell, dass der Nutzer bestätigen muss.
  /// `interactive`: Die Schleife wartet auf die Karte (Chat in der Insel); nur dann gilt „für dieses Gespräch erlauben“.
  func requestConfirmation(name: String, argumentsJSON: String, interactive: Bool = false, thread: String? = nil) async -> JSONValue {
    // Die Karte gehört dem Chat des Zugs (sonst dem übergebenen, sonst `main`): dort landet später ihr Ergebnis.
    let thread = thread ?? turnThread
    var args = JSONValue.parse(argumentsJSON.isEmpty ? "{}" : argumentsJSON) ?? .object([:])
    // Personennamen werden vor der Karte zu Adresse bzw. Unterhaltung, damit die Karte zeigt, was gesendet wird.
    if name == "send_mail" || name == "send_message" {
      do {
        args = try await ContactTools.resolve(name, args, services: self)
      } catch let failure as ContactLookupFailure {
        return failure.json
      } catch {
        return ToolJSON.failure(code: "ERROR", error: error.localizedDescription)
      }
    }
    // Gibt es das Ziel nicht (mehr), entsteht keine Karte: Wiederholt das Modell ein erlaubtes Löschen, sähe der Nutzer sonst dieselbe Frage immer wieder.
    if let gone = missingTarget(name: name, args: args) { return gone }
    let summary: String
    var mcpPin: MCPPin?
    if ConnectorTools.confirmationRequired.contains(name) {
      summary = ConnectorTools.summary(name, args)
    } else if MailTools.confirmationRequired.contains(name) {
      do {
        summary = try await MailTools.confirmationSummary(name: name, argumentsJSON: args.jsonString(), backend: mailBackend)
      } catch {
        return MailTools.failureJSON(error)
      }
    } else if name.hasPrefix(MCPToolPolicy.prefix), let route = MCPManager.shared.route(named: name) {
      summary = mcpConfirmationSummary(route, argumentsJSON: args)
      mcpPin = MCPPin(route)
    } else if name == "team_decide" {
      let pre = teamDecideConfirmation(args)
      guard let text = pre.summary else { return pre.failure ?? ToolJSON.failure(code: "ERROR", error: "Nicht möglich.") }
      summary = text
      if case .object(var o) = args { o["confirmed_url"] = .string(settings.connections.agentTeamURL.trimmedText); args = .object(o) }
    } else if name == "team_mail_send" {
      let pre = teamMailConfirmation(args)
      guard let text = pre.summary else { return pre.failure ?? ToolJSON.failure(code: "ERROR", error: "Nicht möglich.") }
      summary = text
    } else if ConnectionTools.names.contains(name) {
      let pre = connectionConfirmation(name: name, args: args)
      guard let text = pre.summary else { return pre.failure ?? ToolJSON.failure(code: "ERROR", error: "Nicht möglich.") }
      summary = text
      // Die bestätigte Adresse merken; beim Ausführen muss sie noch stimmen.
      if name == "call_webhook", case .object(var o) = args, let id = args["id"]?.stringValue, let hook = webhookConfig(id) {
        o["confirmed_url"] = .string(hook.url.trimmedText)
        args = .object(o)
      }
      if name == "ask_hermes", case .object(var o) = args {
        o["confirmed_url"] = .string(settings.connections.hermesApiURL.trimmedText)
        args = .object(o)
      }
      if name == "team_send", case .object(var o) = args {
        o["confirmed_url"] = .string(settings.connections.agentTeamURL.trimmedText)
        args = .object(o)
      }
    } else if name == HandToAgent.name {
      summary = handToAgentSummary(args)
    } else if name == "delete_event" || name == "move_event" {
      summary = await describeEventChange(name: name, args: args)
    } else if name == "send_message" {
      // Der Nutzer muss Empfänger und Text sehen, sonst wird nichts gesendet.
      guard let text = await AssistantTools.confirmationSummary(args, services: self) else {
        return .object(["ok": false, "code": "NOT_FOUND", "error": "Unterhaltung nicht gefunden oder Text fehlt."])
      }
      summary = text
    } else {
      summary = describeDestructive(name: name, args: args)
    }
    // Nach dem await, damit zwei gleiche Anfragen nicht beide eingetragen werden.
    if let existing = pending.first(where: { $0.name == name && $0.args == args && $0.mcp == mcpPin }) {
      return Self.needsConfirmation(existing.confirmation.summary, id: existing.confirmation.id)
    }
    let c = PendingConfirmation(id: UUID().uuidString, tool: name, summary: summary,
                                createdAt: LocalTime.format(clock.now()), detail: Self.confirmationDetail(name, args),
                                expiresAt: LocalTime.format(clock.now().addingTimeInterval(Self.confirmationTTL)),
                                canRemember: Self.canRemember(name),
                                threadId: thread == ChatThreadRepository.mainId ? nil : thread)
    pending.append((c, name, args, mcpPin))
    confirmations.cardThread[c.id] = thread
    if interactive, c.canRemember, confirmations.remembered[thread]?.contains(name) == true {
      // Für dieses Gespräch erlaubt: keine Karte, die Schleife führt es gleich aus.
      confirmations.auto.insert(c.id)
      return Self.needsConfirmation(summary, id: c.id)
    }
    emit(.confirmationRequested(c))
    emit(.stateChanged)
    return Self.needsConfirmation(summary, id: c.id)
  }

  /// Vollständige, geschwärzte Werte für „Alles anzeigen“: nur bei MCP-Werkzeugen und Mod-Läufen.
  static func confirmationDetail(_ name: String, _ args: JSONValue) -> String? {
    if name == "save_vault_note" {
      return String(MarkdownVault.defuse(args["content"]?.stringValue ?? "").prefix(300))
    }
    if name == HandToAgent.name { return String((args["task"]?.stringValue ?? "").prefix(HarnessRules.maxPromptChars)) }
    if name == "call_webhook" { return args["payload"].map { String($0.jsonString().prefix(2000)) } }
    guard name.hasPrefix(MCPToolPolicy.prefix) || ModRuntime.modId(fromTool: name) != nil else { return nil }
    guard args != .object([:]) else { return nil }
    return MCPToolPolicy.fullArgumentsText(args)
  }

  static func needsConfirmation(_ summary: String, id: String? = nil) -> JSONValue {
    .object([
      "ok": false,
      "code": "NEEDS_CONFIRMATION",
      "confirmation_id": id.map { .string($0) } ?? .null,
      "summary": .string(summary),
      "error": .string("Noch nicht ausgeführt – wartet auf Bestätigung durch den Nutzer in der Notch: \(summary). Sag dem Nutzer kurz, dass er bestätigen muss."),
    ])
  }

  /// Text für delete_event/move_event mit dem Titel aus der Quelle (Suche ±1 Jahr um heute bzw. das Ziel).
  private func describeEventChange(name: String, args: JSONValue) async -> String {
    let id = args["id"]?.stringValue ?? ""
    let start = args["start"]?.stringValue ?? ""
    let around = start.isEmpty ? LocalTime.formatDate(clock.now()) : LocalTime.datePart(start)
    var title: String?
    if let source = calendarAccess.activeProviders().first(where: { $0.id == args["source_id"]?.stringValue }),
       let events = try? await source.listEvents(from: StoreDates.shiftDateOnly(around, -366),
                                                 to: StoreDates.shiftDateOnly(around, 367)) {
      title = events.first(where: { $0.id == id })?.title
    }
    let what = title.map { "Termin „\($0)“" } ?? "Termin"
    if name == "delete_event" { return "\(what) löschen" }
    let when = start.isEmpty ? "" : " auf \(start.replacingOccurrences(of: "T", with: " "))"
    return "\(what) verschieben\(when)"
  }

  private func missingTarget(name: String, args: JSONValue) -> JSONValue? {
    let id = args["id"]?.stringValue ?? ""
    let exists: Bool
    switch name {
    case "delete_task": exists = ((try? store.tasks.get(id)) ?? nil) != nil
    case "delete_note": exists = ((try? store.notes.get(id)) ?? nil) != nil
    default: return nil
    }
    if exists { return nil }
    return ToolJSON.failure(code: "NOT_FOUND", error: "Das gibt es nicht mehr (vielleicht schon gelöscht). Nichts zu tun, sag dem Nutzer, dass es erledigt ist.")
  }

  private func describeDestructive(name: String, args: JSONValue) -> String {
    let id = args["id"]?.stringValue ?? ""
    switch name {
    case "delete_task":
      let t = (try? store.tasks.get(id))??.title
      return t.map { "Aufgabe „\($0)“ löschen" } ?? "Aufgabe löschen"
    case "delete_note":
      let t = (try? store.notes.get(id))??.title
      return t.map { "Notiz „\($0)“ löschen" } ?? "Notiz löschen"
    case "cancel_job":
      let t = (try? store.jobs.get(id))??.name
      return t.map { "Auftrag „\($0)“ stoppen" } ?? "Auftrag stoppen"
    case "add_trigger":
      let rule = args.objectValue.flatMap { try? ToolArgs($0).jobRule() }
      let prompt = (args["prompt"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      return "Auslöser anlegen: \(rule.map(EventTriggers.ruleText) ?? "Ereignis") · \(prompt.isEmpty ? "nur melden" : "„\(prompt.prefix(120))“")"
    case "save_vault_note":
      // Der Name und der Ordner sind die, die tatsächlich geschrieben werden.
      let file = MarkdownVault.safeFileName(args["title"]?.stringValue ?? "")
      let typed = args["folder"]?.stringValue
      let folder = CoreServices.vaultTargetFolder(configured: settings.vaultWriteFolder, typed: typed)
        ?? (typed ?? settings.vaultWriteFolder)
      let append = args["append"]?.boolValue == true
      return "Notiz „\(file).md“ in Obsidian unter \(folder)" + (append ? " (anhängen)" : "")
    case "find_secret":
      return Self.secretSearchSummary(query: args["query"]?.stringValue ?? "", shares: settings.networkShares)
    case "forget_fact":
      let t = ((try? store.memories.list()) ?? []).first(where: { $0.id == id })?.text
      return t.map { "Gemerkten Fakt „\($0)“ vergessen" } ?? "Gemerkten Fakt vergessen"
    case "remember_fact":
      let text = args["text"]?.stringValue ?? ""
      return text.isEmpty ? "Fakt merken" : "Fakt „\(text)“ merken"
    case _ where ModRuntime.modId(fromTool: name) != nil:
      return describeModRun(name: name, args: args)
    default:
      return SkillUse.cardSummary(name, args) ?? name
    }
  }

  public func confirmAction(_ id: String) async -> ToolResult<Empty> {
    guard let i = pending.firstIndex(where: { $0.confirmation.id == id }) else {
      return .failure(code: "NOT_FOUND", error: "Diese Anfrage ist nicht mehr offen.")
    }
    if isExpired(pending[i].confirmation) {
      expireConfirmations()
      return .failure(code: "EXPIRED", error: Self.expiredText)
    }
    let p = pending.remove(at: i)
    // Das Ergebnis gehört in den Chat der Karte (Wechseln danach ändert das nicht).
    var thread = confirmations.cardThread.removeValue(forKey: p.confirmation.id) ?? ChatThreadRepository.mainId
    if !store.chatThreads.exists(thread) { thread = ChatThreadRepository.mainId }
    // Wartet die Schleife auf diese Karte, antwortet das Modell selbst; eine „Erledigt“-Zeile mitten im Zug wäre doppelt.
    let waited = confirmations.waiters[p.confirmation.id] != nil
    if waited { confirmations.holdMessages = true }
    let (result, raw) = await ChatTurnContext.$threadId.withValue(thread) { await runConfirmed(p, silent: waited) }
    changed()
    confirmations.waiters.removeValue(forKey: p.confirmation.id)?.resume(returning: result.isOk
      ? Self.decisionSuccess(summary: p.confirmation.summary, raw: raw)
      : Self.decisionFailure(code: "FAILED", error: result.errorMessage ?? "Nicht möglich."))
    return result
  }

  private func runConfirmed(_ p: (confirmation: PendingConfirmation, name: String, args: JSONValue, mcp: MCPPin?),
                            silent: Bool) async -> (ToolResult<Empty>, JSONValue?) {
    if isEmergencyStopped { return (.failure(code: "LOCKED", error: ToolRegistry.lockedMessage), nil) }
    var raw: JSONValue?
    if p.name == "telegram_read" {
      // Gelesen wird erst jetzt, auf Bestätigung am Mac; das Ergebnis bleibt am Mac und geht nicht an Telegram.
      let run = telegramReadRuns.removeValue(forKey: p.confirmation.id)
      let out = (try? await run?(p.args["tool"]?.stringValue ?? "", p.args["arguments"]?.stringValue ?? "{}")) ?? nil
      appendMessages([ChatMessage(role: .assistant, content: "\(p.confirmation.summary):\n" + String((out ?? "Nicht mehr möglich.").prefix(2000)))], thread: turnThread)
      changed()
      return (out == nil ? .failure(code: "ERROR", error: "Nicht mehr möglich.") : .ok(Empty()), nil)
    }
    // Das Ergebnis der Suche sieht nur der Nutzer; das Modell erfährt nur, dass sie lief.
    if p.name == "find_secret" { return (await confirmedSecretLookup(p.args), nil) }
    let result: ToolResult<Empty>
    if p.name == HandToAgent.name {
      let handed = await confirmedHandToAgent(p.args)
      result = handed.0
      raw = handed.1
    } else if ConnectorTools.confirmationRequired.contains(p.name) {
      result = await confirmedConnector(p.name, p.args)
    } else if MailTools.confirmationRequired.contains(p.name) {
      let out = await MailTools.executeConfirmed(name: p.name, argumentsJSON: p.args.jsonString(), backend: mailBackend)
      result = out["ok"]?.boolValue == true
        ? .ok(Empty()) : .failure(code: "MAIL", error: out["error"]?.stringValue ?? "Mail-Aktion fehlgeschlagen.")
      audit(actor: AuditActor.model, tool: p.name, confirmed: true, ok: result.isOk)
      mailFetchedAt = nil  // Posteingang hat sich geändert
    } else if p.name.hasPrefix(MCPToolPolicy.prefix) {
      // Der Name muss noch auf denselben Server und dasselbe Werkzeug zeigen wie bei der Anfrage.
      if let route = MCPManager.shared.route(named: p.name), p.mcp == MCPPin(route) {
        let out = await mcpCall(route, argumentsJSON: p.args.jsonString())
        result = out["ok"]?.boolValue == true
          ? .ok(Empty()) : .failure(code: "MCP", error: out["error"]?.stringValue ?? "MCP-Aufruf fehlgeschlagen.")
      } else {
        result = .failure(code: "MCP_CHANGED", error: "Werkzeug hat sich geändert – bitte erneut anfordern")
      }
    } else if p.name == "team_decide" {
      result = await confirmedTeamDecide(p.args)
    } else if p.name == "team_mail_send" {
      result = await confirmedTeamMailSend(p.args)
    } else if ConnectionTools.names.contains(p.name) {
      result = await confirmedConnectionTool(p.name, p.args)
    } else if let modId = ModRuntime.modId(fromTool: p.name) {
      switch await executeMod(modId, input: p.args, confirmed: true) {
      case .ok: result = .ok(Empty())
      case .failure(let code, let e): result = .failure(code: code, error: e)
      }
    } else if p.name == "save_vault_note" {
      result = await confirmedVaultNote(p.args)
    } else if SkillUse.changeTools.contains(p.name) {
      // Karte nach dem Laden eines Skills: Anlegen läuft jetzt genau wie sonst, nur eben auf Bestätigung.
      let out = p.name == SkillCreation.tool.name ? createSkillFromChat(p.args.jsonString()) : createModFromChat(p.args.jsonString())
      raw = out
      result = out["ok"]?.boolValue == true ? .ok(Empty())
        : .failure(code: out["code"]?.stringValue ?? "ERROR", error: out["error"]?.stringValue ?? "Nicht möglich.")
      audit(actor: AuditActor.model, tool: p.name, confirmed: true, ok: result.isOk,
            summary: p.name == SkillCreation.tool.name ? "Skill angelegt" : "Mod angelegt")
    } else {
      // Anfrage kam vom Modell; der Nutzer hat sie bestätigt.
      let out = await runUndoable(p.name, p.args, ctx: toolContext(actor: .user),
                                  auditActor: AuditActor.model, confirmed: true)
      raw = out
      result = ToolRegistry.empty(out)
    }
    // Hermes: die Antwort steht schon im Chat, eine „Erledigt“-Zeile davor wäre verwirrend. Fehler bleiben sichtbar.
    let hermesDone = p.name == "ask_hermes" && result.isOk
    // Wartet die Schleife darauf, endet der Zug hier: das Modell wiederholt die Antwort nicht und erfindet keine Erklärung dazu.
    if hermesDone { raw = .object(["ok": true, "end_turn": true, "summary": "Hermes hat geantwortet. Die Antwort steht dem Nutzer schon im Chat."]) }
    if !hermesDone && !silent {
      let done = p.name == "team_send" ? "Auftrag ans Agententeam gesendet."
        : p.name == "team_decide" ? (teamJobList().contains { $0.draft?.sent == false } ? "Entscheidung ans Agententeam gesendet. Der Mail-Entwurf liegt zur Prüfung bereit." : "Entscheidung ans Agententeam gesendet.")
        : p.name == "team_mail_send" ? "Mail gesendet." : "Erledigt: \(p.confirmation.summary)."
      let text = result.isOk ? done : "Nicht möglich: \(result.errorMessage ?? p.confirmation.summary)"
      appendMessages([ChatMessage(role: .assistant, content: text)], thread: turnThread)
    }
    return (result, raw)
  }

  public func rejectAction(_ id: String) async {
    guard let i = pending.firstIndex(where: { $0.confirmation.id == id }) else { return }
    let p = pending.remove(at: i)
    var thread = confirmations.cardThread.removeValue(forKey: p.confirmation.id) ?? ChatThreadRepository.mainId
    if !store.chatThreads.exists(thread) { thread = ChatThreadRepository.mainId }
    telegramReadRuns[p.confirmation.id] = nil
    confirmations.auto.remove(p.confirmation.id)
    if let c = confirmations.waiters.removeValue(forKey: p.confirmation.id) {
      // Die Schleife läuft weiter; das Modell erfährt, dass abgelehnt wurde.
      c.resume(returning: Self.decisionFailure(code: "REJECTED", error: "Der Nutzer hat abgelehnt: \(p.confirmation.summary). Nichts wurde ausgeführt."))
    } else {
      // Im Hermes-Chat steht die Karte selbst da: nur „Nicht gesendet“, kein Satz von Lumi.
      let text = p.name == "ask_hermes" && isHermesChat(thread) ? "Nicht gesendet."
        : p.name == "team_send" ? "Der Auftrag ans Agententeam wurde nicht gesendet."
        : p.name == "team_decide" ? "Die Entscheidung wurde nicht gesendet."
        : p.name == "team_mail_send" ? "Die Mail wurde nicht gesendet." : "Abgelehnt: \(p.confirmation.summary)."
      appendMessages([ChatMessage(role: .assistant, content: text)], thread: thread)
    }
    emit(.stateChanged)
  }
}

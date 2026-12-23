import EventKit
import Foundation
import UserNotifications

extension CoreServices {
  func toolContext(actor: ActionActor, mode: JobMode = .standard) -> ToolContext {
    ToolContext(store: store, calendar: calendarAccess, mode: mode, actor: actor, clock: clock, services: self,
                isLocked: { [agentBook] in agentBook.isLocked })
  }

  func tool(_ name: String, _ args: [String: JSONValue]) async -> JSONValue {
    await runUndoable(name, .object(args), ctx: toolContext(actor: .user))
  }

  func mutate<T: Decodable>(_ name: String, _ args: [String: JSONValue], key: String) async -> ToolResult<T> {
    let result: ToolResult<T> = ToolRegistry.typed(await tool(name, args), key: key)
    if result.isOk { changed() }
    return result
  }

  func mutateEmpty(_ name: String, _ args: [String: JSONValue]) async -> ToolResult<Empty> {
    let result = ToolRegistry.empty(await tool(name, args))
    if result.isOk { changed() }
    return result
  }

  public func chatSend(_ text: String) async throws -> [ChatMessage] {
    try requireNotStopped()
    if let msgs = await hermesCommand(text, onPartial: nil) { return msgs }
    if let msgs = await teamCommand(text) { return msgs }
    if let call = skillCall(text) { return try await runSkill(call.id, input: call.input, onPartial: nil) }
    messenger.noteIslandUse()
    return try await chatTurn(text, systemNote: lumiNote(text))
  }

  /// Ein Skill, der von Anfang an im Turn geladen ist („/befehl“).
  enum SkillLoad: Equatable { case own, installed }

  /// Chat-Turn mit Bildern aus „Datei in die Notch“ (nie über globalen Zustand; keine Skills).
  func chatSend(_ text: String, images: [EncodedImage]) async throws -> [ChatMessage] {
    try requireNotStopped()
    messenger.noteIslandUse()
    return try await chatTurn(text, systemNote: nil, images: images)
  }

  public func chatSendStreaming(_ text: String, onPartial: @escaping @MainActor (String) -> Void) async throws -> [ChatMessage] {
    try await chatSendStreaming(text, onPartial: onPartial, onStep: { _ in })
  }

  public func chatSendStreaming(_ text: String, onPartial: @escaping @MainActor (String) -> Void,
                                onStep: @escaping @MainActor (String) -> Void) async throws -> [ChatMessage] {
    try requireNotStopped()
    if let msgs = await hermesCommand(text, onPartial: onPartial) { return msgs }
    if let msgs = await teamCommand(text) { return msgs }
    if let call = skillCall(text) { return try await runSkill(call.id, input: call.input, onPartial: onPartial, awaitCards: true) }
    messenger.noteIslandUse()
    return try await chatTurn(text, systemNote: lumiNote(text), awaitCards: true, onPartial: onPartial, onStep: onStep)
  }

  /// „/lumi <Text>“ im Hermes-Chat: einmal Lumi, mit dem bisherigen Verlauf des Chats; der Chat bleibt ein Hermes-Chat.
  private func lumiNote(_ text: String) -> String? {
    HermesChatRules.lumiText(text) != nil && isHermesChat(chatRuntime.activeThread) ? HermesChatRules.lumiNote : nil
  }

  /// Ein Nutzer-Turn. `systemNote` geht nur in den Systemprompt, nicht in den Verlauf.
  /// `toolFilter` schränkt die Werkzeuge ein (Skills); nil = alle.
  func chatTurn(_ text: String, systemNote: String?, toolFilter: ((String) -> Bool)? = nil,
                images: [EncodedImage] = [], fromTelegram: Bool = false, telegramUnlocked: Bool = false,
                awaitCards: Bool = false, thread threadOverride: String? = nil, queue: Bool = true,
                foreignSkillNote: String = "", skillLoaded: SkillLoad? = nil,
                onPartial: (@MainActor (String) -> Void)? = nil,
                onStep: (@MainActor (String) -> Void)? = nil) async throws -> [ChatMessage] {
    try requireNotStopped()
    // Der Turn merkt sich beim Start seinen Chat: Wechseln danach ändert nichts, die Antwort landet nie im falschen Chat.
    let thread = threadOverride ?? chatRuntime.activeThread
    // Schnelle Erfassung wartet nicht: sie sichert den Gedanken sonst gleich als Aufgabe.
    if !queue && chatInFlight { throw LlmError(.unknown, "Es läuft noch eine Anfrage. Bitte kurz warten oder abbrechen.") }
    let createdRow = ensureThreadRow(thread, firstText: text)
    do {
      try await acquireChatSlot(thread: thread)
    } catch {
      dropEmptyNewThread(thread, created: createdRow)
      throw error is ChatQueueCleared ? LlmError(.unknown, ToolRegistry.lockedMessage) : LlmError(.cancelled, "Abgebrochen.")
    }
    defer { flushHeldMessages(); dropEmptyNewThread(thread, created: createdRow); releaseChatSlot() }
    chatRuntime.stopped.remove(thread)
    try requireNotStopped()
    let user = ChatMessage(role: .user, content: text)
    if limitReached { throw LlmError(.quota, Self.limitMessage) }
    guard let baseLlm = llmClient() else {
      // Ohne Einwilligung kommt nichts an den Chat-Verlauf: die Nachricht wird erst nach „Einverstanden“ gesendet.
      if PrivacyGate.needsConsent(settings, model: settings.llmModel) {
        throw LlmError(.unknown, PrivacyGate.consentCode)
      }
      let hint = settings.localOnly
        ? "Nur-lokal-Modus – kein Modell verfügbar. Mit Apple Intelligence geht es auch ohne Internet."
        : "Kein Modell konfiguriert. Du kannst Aufgaben, Notizen und Termine auch direkt in den Reitern bearbeiten, oder in den Einstellungen einen Modell-Zugang eintragen."
      let reply = ChatMessage(role: .assistant, content: await offlineAnswer(text) ?? hint + "\n\n" + OfflineAnswers.unknownHint)
      appendMessages([user, reply], thread: thread)
      emit(.stateChanged)
      return [user, reply]
    }
    if let http = baseLlm as? HttpLlmClient { http.attachedImages = images }
    // Bei 429/5xx zweimal mit Pause wiederholen, dann das günstige Modell (gleicher Anbieter, gleiche
    // Einwilligung; cheapLlmClient achtet auf Nur-lokal und PrivacyGate). Apple Intelligence bleibt für sich.
    var fallbackLlm: LlmClient?
    if baseLlm is HttpLlmClient, !settings.briefingModel.isEmpty, settings.briefingModel != settings.llmModel {
      fallbackLlm = cheapLlmClient()
    }
    let llm: LlmClient = baseLlm is HttpLlmClient
      ? RetryingLlmClient(primary: baseLlm, fallback: fallbackLlm, pauses: options.llmRetryPauses, sleep: options.llmSleep)
      : baseLlm
    // Das automatische Vault-Nachschlagen startet sofort und läuft neben Verlauf, Werkzeugliste und Überblick her.
    // Fremder Text in einem Werkzeug-Ergebnis dieses Turns sperrt Skills, Erinnerungen und Ablage ohne Nachfrage.
    let taint = TurnTaint()
    // Ein Skill per „/befehl“ ist von Anfang an geladen: sein Text ist Fremdtext und färbt den Turn.
    if let skillLoaded, skillLoaded == .installed { taint.markSkill(installed: true) }
    let vaultLookup = Task { @MainActor [weak self] in await self?.vaultAutoContextWithin(for: text, taint: taint) ?? "" }
    // Verlauf mit Dateinamen (find_files) geht nur an Apple Intelligence, nie an ein Cloud-Modell.
    let stored = (try? store.messages.list(limit: Self.contextLoadLimit, thread: thread)) ?? []
    let cloudModel = !(baseLlm is AppleIntelligenceClient)
    let history = baseLlm is AppleIntelligenceClient ? stored : FileSearch.cloudHistory(stored)
    let s = settings
    let ctx = toolContext(actor: .assistant)
    let mcpRoutes = await mcpRoutesForTurn(s.mcpServers)
    let offered = chatToolDefs(fromTelegram: fromTelegram, mcpRoutes: mcpRoutes)
    // Die Schleife wartet nur im Chat der Insel auf Karten; Telegram bekommt wie bisher sofort „wartet auf Bestätigung“.
    let interactive = awaitCards && !fromTelegram
    let defsByName = Dictionary(offered.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
    let access = s.connections.telegramAccess
    let run: AgentToolExecutor = { [weak self] name, argsJson in
        // Lumi wählt einen Skill selbst; danach gelten die Regeln des Skill-Turns (Karte für Skill-Änderungen, bei installierten Skills nur Lesen).
        if name == SkillUse.toolName, let self { return self.useSkillTool(argsJson, taint: taint).jsonString() }
        if let self, let gated = await self.skillTurnGate(name, argsJson, taint: taint, def: defsByName[name], interactive: interactive) { return gated }
        if name.hasPrefix(MCPToolPolicy.prefix), let self, let route = MCPManager.shared.route(named: name) {
          // Schreibende MCP-Werkzeuge nur nach Bestätigung in der Insel.
          if route.isWrite { return await self.confirmCard(name, argsJson, def: defsByName[name], interactive: interactive) }
          return await self.mcpCall(route, argumentsJSON: argsJson).jsonString()
        }
        if name == HandToAgent.name {
          // Mächtig: nie über Telegram, nie ohne Karte; fremder Text im Zug steht als Warnung in der Karte.
          if fromTelegram { return ToolJSON.failure(code: "TELEGRAM_BLOCKED", error: HandToAgent.telegramRefusal).jsonString() }
          guard let self else { return "{}" }
          return await self.handToAgentCard(argsJson, def: defsByName[name], interactive: interactive, foreign: taint.foreign)
        }
        if let self, let out = await self.privateListTool(name, argsJson) { return out.jsonString() }
        if let self, let out = await self.showItemTool(name, argsJson, allowOpen: !fromTelegram) { return out.jsonString() }
        if let self, let out = await self.timerSearchTool(name, argsJson) { return out.jsonString() }
        if let self, let out = self.createDocumentTool(name, argsJson, foreign: taint.foreign, thread: thread) { return out.jsonString() }
        if let self, let out = await self.conversationSearchTool(name, argsJson, cloud: cloudModel) { return out.jsonString() }
        if let self, let out = await self.vaultMemoryTool(name, argsJson, foreign: taint.foreign) { return out.jsonString() }
        if let self, let out = await self.vaultIndexTool(name, argsJson) { return out.jsonString() }
        if let self, let out = await self.vaultAutoSaveTool(name, argsJson, foreign: taint.foreign) { return out.jsonString() }
        if let self, let out = self.vaultTool(name, argsJson) { return out.jsonString() }
        if let self, let out = await self.filesTool(name, argsJson) { return out.jsonString() }
        if let self, let out = await self.connectorTool(name, argsJson) { return out.jsonString() }
        if name.hasPrefix("team_"), fromTelegram {
          return ToolJSON.failure(code: "NOT_ALLOWED", error: "Das Agententeam ist über Telegram nicht erreichbar.").jsonString()
        }
        if let self, let out = self.teamTool(name) { return out }
        if let self, MailTools.definitions.contains(where: { $0.name == name }) {
          guard self.mailToolsAllowed else {
            return JSONValue.object(["ok": false, "code": "MAIL_OFF",
                                     "error": "Mail ist aus oder nur lokal erlaubt."]).jsonString()
          }
          if MailTools.confirmationRequired.contains(name) {
            return await self.confirmCard(name, argsJson, def: defsByName[name], interactive: interactive)
          }
          let out = await MailTools.execute(name: name, argumentsJSON: argsJson, backend: self.mailBackend)
          self.audit(actor: AuditActor.model, tool: name, confirmed: false, ok: out["ok"]?.boolValue == true)
          return out.jsonString()
        }
        // „direct“ gehört dem /hermes-Befehl; das Modell kann es nicht setzen.
        let argsJson = name == "ask_hermes" ? HermesAPI.withoutDirect(argsJson) : argsJson
        if name == "ask_hermes", !fromTelegram, let self, self.settings.connections.hermesConfirm == .always {
          return await self.hermesToolWithoutAsking(argsJson).jsonString()
        }
        if ConnectionTools.names.contains(name), let self {
          // Webhook und Telegram laufen nie ohne Bestätigung in der Insel.
          return await self.confirmCard(name, argsJson, def: defsByName[name], interactive: interactive)
        }
        // Auslöser entstehen nur aus den eigenen Worten des Nutzers, nie aus Mail, Web oder fremden Notizen.
        if name == "add_trigger", taint.foreign { return ToolJSON.failure(code: "FOREIGN_SOURCE", error: CoreServices.triggerForeignRefusal).jsonString() }
        if ToolRegistry.confirmationRequired.contains(name), let self {
          return await self.confirmCard(name, argsJson, def: defsByName[name], interactive: interactive)
        }
        if name == ModRuntime.createModTool.name, let self {
          return await self.createModFromChat(argsJson).jsonString()
        }
        if name == SkillCreation.tool.name, let self {
          return self.createSkillFromChat(argsJson).jsonString()
        }
        if ModRuntime.modId(fromTool: name) != nil, let self {
          // Jeder Mod, den das Modell aufruft, braucht die Bestätigung des Nutzers
          // (Kurzbefehle haben keine Rechte und bekommen trotzdem die Eingabe).
          return await self.confirmCard(name, argsJson, def: defsByName[name], interactive: interactive)
        }
        if let self, let args = JSONValue.parse(argsJson.isEmpty ? "{}" : argsJson) {
          return await self.runUndoable(name, args, ctx: ctx).jsonString()
        }
        return await ToolRegistry.execute(name: name, argumentsJSON: argsJson, ctx: ctx).jsonString()
      }
    var deps = AgentDeps(
      llm: llm, tools: offered.filter { (toolFilter?($0.name) ?? true) && !(fromTelegram && access == .captureOnly && !TelegramRules.captureTools.contains($0.name)) },
      executeTool: { [weak self] name, argsJson in
        // Mit PIN (nur dieser Turn, nie bei „Nur notieren“): Senden/Anlegen und Lesen ohne Bestätigung am Mac.
        if fromTelegram, telegramUnlocked, access != .captureOnly, let self {
          if TelegramPin.pinUnlockable.contains(name) { return await self.runPinUnlocked(name, argsJson).jsonString() }
          if !TelegramRules.captureTools.contains(name), !TelegramRules.isAlreadyGated(name) { return try await run(name, argsJson) }
        }
        // Telegram: Lesen je nach Einstellung sperren oder erst am Mac bestätigen lassen (nie über Telegram).
        if fromTelegram, !TelegramRules.captureTools.contains(name), !TelegramRules.isAlreadyGated(name) {
          switch access {
          case .captureOnly: return JSONValue.object(["ok": false, "code": "TELEGRAM_READ_OFF", "error": .string(TelegramRules.readOff)]).jsonString()
          case .confirmOnMac:
            if let self { return await self.requestTelegramRead(name: name, argumentsJSON: argsJson, run: run).jsonString() }
          case .readAllowed: break
          }
        }
        return try await run(name, argsJson)
      },
      personality: s.personality,
      customInstructions: [s.customInstructions, systemNote ?? "", voiceStyleNote(s), fromTelegram ? "" : listRowsNote()].filter { !$0.isEmpty }.joined(separator: "\n\n"),
      getOverview: { [weak self] in await self?.overview() ?? .empty }, clock: clock,
      // Jede Nachricht sofort speichern: bricht die Schleife später ab (Fehler,
      // Abbruch), bleiben bereits ausgeführte Werkzeuge im Verlauf sichtbar –
      // sonst würde der Nutzer es nochmal versuchen und Duplikate erzeugen.
      onMessage: { [store] m in
        _ = try? store.messages.add(m, thread: thread)
        if let onStep, let tool = m.toolCalls?.first?.function.name {
          let line = ChatStep.sentence(tool: tool)
          Task { @MainActor in onStep(line) }
        }
      },
      getMemories: { [store] in (try? store.memories.list()) ?? [] }, workSettings: s)
    if interactive { deps.awaitConfirmation = { [weak self] id in await self?.awaitConfirmation(id) ?? "" } }
    deps.conversationNotes = conversationNotesForPrompt()
    deps.skillIndex = skillIndexForPrompt()
    // Die Skill-Liste gibt es nur, wo `use_skill` auch angeboten wird (nicht bei Telegram, nicht in eingeschränkten Skill-Läufen).
    if !fromTelegram, toolFilter == nil { deps.modSkillIndex = modSkillIndexForPrompt() }
    deps.foreignSkillNote = foreignSkillNote
    deps.vaultContext = await vaultLookup.value
    let inner = deps.executeTool
    deps.executeTool = { [weak self] name, argsJson in
      // Notaus mitten im Zug: kein Werkzeug (auch kein MCP, Mod, Mail, Ablage) läuft mehr; das Modell erfährt es.
      if await self?.isEmergencyStopped == true {
        return ToolJSON.failure(code: "LOCKED", error: ToolRegistry.lockedMessage).jsonString()
      }
      let out = try await inner(name, argsJson)
      await self?.noteForeignContent(taint, name: name, argsJson: argsJson, result: out)
      return out
    }
    // Werkzeuge können gelaufen sein – in jedem Fall neu abgleichen.
    defer { changed() }
    do {
      // Teiltexte springen vom Hintergrund zum Hauptakteur; die Schleife bündelt sie schon.
      let partial: (@Sendable (String) -> Void)? = onPartial.map { cb in
        { @Sendable (s: String) in Task { @MainActor in cb(s) } }
      }
      let loopDeps = deps
      let result = try await ChatTurnContext.$threadId.withValue(thread) {
        try await stoppable(thread: thread) { try await AgentLoop.run(loopDeps, history: history, userText: text, onPartial: partial) }
      }
      scheduleModelTitle(thread: thread, text: text, reply: result.last(where: { $0.role == .assistant && ($0.content ?? "").isEmpty == false })?.content)
      return result
    } catch let e as LlmError {
      // Modell scheitert: Standardfragen trotzdem aus Code beantworten (der Nutzer-Turn ist schon gespeichert).
      if e.code != .cancelled, let answer = await offlineAnswer(text) {
        let reply = ChatMessage(role: .assistant, content: answer)
        appendMessages([reply], thread: thread)
        emit(.stateChanged)
        return [user, reply]
      }
      throw e
    } catch {
      throw LlmError(.unknown, "Unbekannter Fehler beim Aufruf des Modells.")
    }
  }

  /// Leert den Hauptchat (wie bisher, mit Rückgängig); andere Chats löscht Paket 3 („für immer“).
  public func chatClear() async {
    confirmations.remembered[ChatThreadRepository.mainId] = nil
    await archiveConversation((try? store.messages.list(limit: Self.historyLimit)) ?? [])
    let rows = ((try? store.db.query("SELECT id, json, created_at FROM messages WHERE thread_id = 'main' ORDER BY created_at, rowid")) ?? [])
      .map { (id: $0.text("id"), json: $0.text("json"), createdAt: $0.text("created_at")) }
    do {
      try store.messages.clear(thread: ChatThreadRepository.mainId)
      if !rows.isEmpty { pushUndo(.clearedChat(rows), "Verlauf geleert") }
    } catch {
      TabyLog.info(.core, "chat: Verlauf leeren fehlgeschlagen")
    }
    emit(.stateChanged)
  }
}

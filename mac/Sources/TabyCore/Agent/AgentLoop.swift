// Agent-Schleife (BAUPLAN.md Abschnitt 8), Port von src/main/agent/
// agent-loop.ts: bis zu 8 Schritte, Systemprompt pro Modell-Anfrage neu
// gebaut, Verlauf nach Größe begrenzt (ContextBudget). Werkzeugfehler
// (unbekannt, abgelehnte Argumente, Ausnahme) brechen die Schleife nicht ab,
// sondern gehen als ToolResult-JSON zurück ans Modell. Abbruch über
// Swift-Task-Cancellation (→ LlmError .cancelled).
import Foundation

/// Führt ein Werkzeug aus. `argumentsJson` ist die rohe Argument-Zeichenkette
/// des Modells; Rückgabe ist das ToolResult als JSON-String
/// (`{"ok":true,...}` bzw. `{"ok":false,"code":...,"error":...}`).
public typealias AgentToolExecutor = (_ name: String, _ argumentsJson: String) async throws -> String

public struct AgentDeps {
  public var llm: LlmClient
  public var tools: [ToolDef]
  public var executeTool: AgentToolExecutor
  public var personality: Personality
  public var customInstructions: String
  public var getOverview: () async -> Overview
  public var clock: Clock
  public var maxSteps: Int
  /// Called for every new message (user, assistant, tool) in order, as soon as it exists –
  /// also when the loop later throws. Lets the caller persist partial progress.
  public var onMessage: ((ChatMessage) -> Void)?
  /// Gemerkte Fakten für den Systemprompt; wird pro Schritt abgefragt.
  public var getMemories: () async -> [Memory]
  /// Arbeitszeiten für den Systemprompt (nil = nicht genannt).
  public var workSettings: TabySettings?
  /// Titel und erste Zeilen der letzten Gesprächs-Zusammenfassungen (Obsidian-Gedächtnis); leer = keine.
  public var conversationNotes: String = ""
  /// Eine Zeile je Skill und Erinnerung aus dem Lumi-Ordner (gedeckelt); leer = keine.
  public var skillIndex: String = ""
  /// Installierte und eigene Skills, die Lumi selbst laden darf (eine Zeile je Skill); leer = keine.
  public var modSkillIndex: String = ""
  /// Anleitung eines fremden Skills, der per „/befehl“ läuft (fertig verpackt mit Kopf); leer = keine.
  public var foreignSkillNote: String = ""
  /// Automatisch nachgeschlagene Vault-Treffer zur Nutzerfrage (fertig verpackt, höchstens `ContextBudget.vaultContextChars`); leer = keine.
  public var vaultContext: String = ""
  /// Größe des Verlaufs je Anfrage in Zeichen (siehe `ContextBudget`); 0 = unbegrenzt.
  public var historyBudget: Int = ContextBudget.defaultChars
  /// Obergrenze je Werkzeug-Ergebnis in Zeichen.
  public var maxToolResultChars: Int = AgentLoop.toolResultLimit
  /// Zeitlimit je Werkzeug (Sekunden) und Ausnahmen je Name; 0 = kein Limit.
  public var toolTimeout: TimeInterval = AgentLoop.toolTimeout
  public var toolTimeouts: [String: TimeInterval] = AgentLoop.longToolTimeouts
  /// Bestätigung als Schritt: bekommt die Karten-Id aus `NEEDS_CONFIRMATION` und liefert das Ergebnis nach der
  /// Entscheidung (erlaubt, abgelehnt, abgelaufen, abgebrochen). nil = Karte wird nicht abgewartet (Telegram).
  public var awaitConfirmation: (@Sendable (String) async -> String)?
  /// Wartet Sekunden (injizierbar, damit Prüfungen nicht wirklich warten).
  public var sleep: @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }

  public init(llm: LlmClient, tools: [ToolDef], executeTool: @escaping AgentToolExecutor,
              personality: Personality, customInstructions: String,
              getOverview: @escaping () async -> Overview = { .empty }, clock: Clock,
              maxSteps: Int = AgentLoop.maxSteps,
              onMessage: ((ChatMessage) -> Void)? = nil,
              getMemories: @escaping () async -> [Memory] = { [] }, workSettings: TabySettings? = nil) {
    self.workSettings = workSettings
    self.llm = llm; self.tools = tools; self.executeTool = executeTool
    self.personality = personality; self.customInstructions = customInstructions
    self.getOverview = getOverview; self.clock = clock; self.maxSteps = maxSteps
    self.onMessage = onMessage; self.getMemories = getMemories
  }
}

public enum AgentLoop {
  public static let maxSteps = 8
  public static let historyLimit = 40

  /// Letzte `limit` Nachrichten; schneidet weiter ab, solange die älteste
  /// verbleibende eine verwaiste Tool-Antwort wäre.
  public static func trimHistory(_ messages: [ChatMessage], limit: Int) -> [ChatMessage] {
    var start = max(0, messages.count - limit)
    while start < messages.count && messages[start].role == .tool { start += 1 }
    return Array(messages[start...])
  }

  /// Werkzeuge, die nichts am Stand von Aufgaben, Terminen oder Erinnerungen ändern: nach ihnen bleibt der Überblick im Systemprompt gültig.
  /// Alles andere (auch jedes unbekannte oder fremde Werkzeug) lässt die nächste Runde den Überblick neu holen.
  static let pureReadTools: Set<String> = [
    "get_overview", "list_tasks", "list_notes", "search_notes", "list_events", "list_calendars", "find_free_time", "list_jobs",
    "list_memories", "list_messages", "list_habits", "show_plan", "list_weekly_goals", "search_vault", "read_vault_note",
    "search_conversations",
  ]

  static func failureJSON(code: String, error: String) -> String {
    JSONValue.object(["ok": .bool(false), "code": .string(code), "error": .string(error)]).jsonString()
  }

  static func runTool(_ deps: AgentDeps, known: Set<String>, call: ToolCall) async -> String {
    guard known.contains(call.function.name) else {
      return failureJSON(code: "UNKNOWN_TOOL", error: "Unbekanntes Werkzeug: \(call.function.name)")
    }
    do {
      return try await deps.executeTool(call.function.name, call.function.arguments)
    } catch is CancellationError {
      return failureJSON(code: "CANCELLED", error: "Werkzeug-Ausführung abgebrochen.")
    } catch {
      let msg = (error as? LocalizedError)?.errorDescription ?? "Werkzeug-Ausführung fehlgeschlagen."
      return failureJSON(code: "TOOL_ERROR", error: msg)
    }
  }

  /// Karten-Id einer `NEEDS_CONFIRMATION`-Antwort.
  static func confirmationId(in result: String) -> String? {
    guard let json = JSONValue.parse(result), json["code"]?.stringValue == "NEEDS_CONFIRMATION" else { return nil }
    return json["confirmation_id"]?.stringValue
  }

  private static func checkCancelled() throws {
    if Task.isCancelled { throw LlmError(.cancelled, LlmMessages.cancelled) }
  }

  /// Führt einen Nutzer-Turn aus. `history` ist der bisherige Verlauf ohne
  /// Systemprompt. Gibt die neu entstandenen Nachrichten zurück (User-
  /// Eingabe, Assistant- und Tool-Antworten). Wirft `LlmError` des Clients
  /// unverändert weiter, bei Abbruch `.cancelled`.
  /// Mit `onPartial` läuft jede Modell-Anfrage als Strom: `onPartial` bekommt den
  /// gesamten bisherigen Text dieses Modellschritts (gebündelt). Werkzeuge bleiben gleich.
  public static func run(_ deps: AgentDeps, history: [ChatMessage], userText: String,
                         onPartial: (@Sendable (String) -> Void)? = nil) async throws -> [ChatMessage]
  {
    let known = Set(deps.tools.map(\.name))
    let userMessage = ChatMessage(role: .user, content: userText)
    var conversation = history + [userMessage]
    var newMessages: [ChatMessage] = []
    func record(_ message: ChatMessage) {
      newMessages.append(message)
      deps.onMessage?(message)
    }
    record(userMessage)

    // Der Überblick gilt für den ganzen Zug, solange nur lesende Werkzeuge liefen (spart je Runde die Abfrage und den Neuaufbau).
    var overviewCache: Overview?
    func systemMessage(extra: String? = nil) async -> ChatMessage {
      let overview: Overview
      if let cached = overviewCache { overview = cached } else { overview = await deps.getOverview(); overviewCache = overview }
      let memories = await deps.getMemories()
      let prompt = SystemPrompt.build(
        clock: deps.clock, personality: deps.personality,
        customInstructions: deps.customInstructions, overview: overview, memories: memories,
        settings: deps.workSettings, conversationNotes: deps.conversationNotes,
        skillIndex: deps.skillIndex, vaultContext: deps.vaultContext,
        modSkillIndex: deps.modSkillIndex, foreignSkillNote: deps.foreignSkillNote)
      return ChatMessage(role: .system, content: extra.map { prompt + "\n\n" + $0 } ?? prompt)
    }
    func ask(_ request: [ChatMessage], tools: [ToolDef]?) async throws -> ChatMessage {
      do {
        if let onPartial {
          let throttle = PartialThrottle(emit: onPartial)
          defer { throttle.finish() }
          return try await deps.llm.chatStream(messages: request, tools: tools, onDelta: { throttle.append($0) })
        }
        return try await deps.llm.chat(messages: request, tools: tools)
      } catch {
        throw mapTransportError(error)
      }
    }

    var finished = false
    var steps = 0
    for _ in 0..<max(0, deps.maxSteps) {
      try checkCancelled()
      steps += 1
      let request = [await systemMessage()] + repairHistory(ContextBudget.compact(conversation, budget: deps.historyBudget))
      let message = try await ask(request, tools: deps.tools)
      conversation.append(message)
      record(message)

      let calls = message.toolCalls ?? []
      if calls.isEmpty { finished = true; break }

      var endTurn = false
      for call in calls {
        try checkCancelled()
        var (result, cancelledDuring) = await runToolBounded(deps, known: known, call: call)
        // Karte offen: die Schleife wartet (außerhalb des Werkzeug-Zeitlimits) und macht mit dem echten Ergebnis weiter.
        if !cancelledDuring, let wait = deps.awaitConfirmation, let id = confirmationId(in: result) {
          result = await wait(id)
          cancelledDuring = Task.isCancelled
        }
        // Das Werkzeug hat dem Nutzer schon alles gezeigt (z. B. Hermes-Antwort im Chat): das Modell wiederholt oder erfindet nichts mehr.
        if JSONValue.parse(result)?["end_turn"]?.boolValue == true { endTurn = true }
        // Fremdes Material ist nie Anweisung: zentral verpacken. Lumis eigene Fehler bleiben draußen.
        if !AgentLoop.pureReadTools.contains(call.function.name) { overviewCache = nil }
        let capped = capResult(result, limit: deps.maxToolResultChars)
        let packed = ForeignContent.isWrapped(capped) || isOwnFailure(capped) ? capped : ForeignContent.wrap(capped)
        let toolMessage = ChatMessage(role: .tool, content: packed, name: call.function.name, toolCallId: call.id)
        conversation.append(toolMessage)
        record(toolMessage)
        if cancelledDuring { throw LlmError(.cancelled, LlmMessages.cancelled) }
      }
      if endTurn { finished = true; break }
    }
    if !finished && steps > 0 {
      // Schritte aufgebraucht: eine letzte Anfrage ohne Werkzeuge, sonst ein fester Satz aus Code.
      try checkCancelled()
      let request = [await systemMessage(extra: finalRequestNote)] + repairHistory(ContextBudget.compact(conversation, budget: deps.historyBudget))
      var text = ""
      do {
        text = (try await ask(request, tools: nil).content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      } catch let e as LlmError where e.code == .cancelled {
        throw e
      } catch {}
      record(ChatMessage(role: .assistant, content: text.isEmpty ? limitSentence : text))
    }
    return newMessages
  }
}

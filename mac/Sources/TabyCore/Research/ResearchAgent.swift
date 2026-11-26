// Der Recherche-Agent: eine Schleife, die das Modell Werkzeuge nutzen lässt, bis es fertig meldet – mit Leitplanken.
//
//   Modell bekommt Prompt + Werkzeuge → fordert Werkzeug an → Lumi führt es aus → Ergebnis zurück ans Modell
//   → … bis save_note aufgerufen wurde (fertig) oder eine Grenze greift.
//
// Leitplanken (alle hart, im Code, nicht im Modell):
// - höchstens `maxRounds` Modell-Runden;
// - Kostenbudget je Anfrage: vor jeder Runde wird geprüft, ob es erreicht ist (eine einzelne Runde kann es
//   daher um die Kosten dieser einen Runde überschreiten);
// - Werkzeug-Ausgaben werden auf `toolOutputMaxChars` gekürzt, Netz-Inhalte als „fremder Inhalt“ markiert;
// - Rückfragen höchstens `maxAskCalls`-mal, je höchstens 3 Fragen;
// - Abbruch jederzeit (Task-Abbruch), auch während des Wartens auf eine Antwort.
// Bei Budget- oder Rundenlimit wird ein Zwischenstand als Notiz gespeichert, damit die Arbeit nicht verloren ist.
import Foundation

public enum ResearchStatus: Equatable, Sendable {
  case done, cancelled, budget, maxRounds
  case error(String)
}

public struct ResearchOutcome: Equatable, Sendable {
  public var status: ResearchStatus
  public var rounds: Int
  public var costUsd: Double
  /// Anzahl Antworten ohne Kostenangabe (Anbieter meldet keine): dann zählt nur das Rundenlimit sicher.
  public var unknownCostResponses: Int
  public var noteId: String?
  public var noteTitle: String?
  public var runId: String
  /// Verständliche Meldung für den Nutzer (deutsch).
  public var message: String

  public init(status: ResearchStatus, rounds: Int, costUsd: Double, unknownCostResponses: Int, noteId: String?,
              noteTitle: String?, runId: String, message: String) {
    self.status = status; self.rounds = rounds; self.costUsd = costUsd; self.unknownCostResponses = unknownCostResponses
    self.noteId = noteId; self.noteTitle = noteTitle; self.runId = runId; self.message = message
  }
}

public enum ResearchEvent: Sendable {
  case started(runId: String)
  case round(Int, of: Int)
  case cost(usd: Double)
  case step(String)
  case question([String])
  case note(id: String, title: String)
  case finished(ResearchOutcome)
}

/// Summe der Kosten einer Anfrage (threadsicher; der Modell-Client meldet von der Netzwerk-Queue aus).
public final class ResearchCostMeter: @unchecked Sendable {
  private let lock = NSLock()
  private var sum = 0.0
  private var unknown = 0
  public init() {}
  public func add(_ usd: Double?) {
    lock.lock(); defer { lock.unlock() }
    if let usd { sum += max(usd, 0) } else { unknown += 1 }
  }
  public var total: Double { lock.lock(); defer { lock.unlock() }; return sum }
  public var unknownResponses: Int { lock.lock(); defer { lock.unlock() }; return unknown }
}

public struct ResearchDeps: @unchecked Sendable {
  public var llm: LlmClient
  public var search: @Sendable (String) async throws -> WebSearchOutcome
  public var fetch: @Sendable (String, Int) async -> FetchOutcome
  /// Stellt die Fragen und liefert die (vom Nutzer bestätigte) Antwort; nil = Nutzer hat abgebrochen.
  public var ask: @Sendable ([String]) async -> String?
  public var saveNote: @Sendable (_ title: String, _ content: String) throws -> (id: String, title: String)
  public var meter: ResearchCostMeter
  public var clock: Clock
  public var config: ResearchConfig
  public var systemPrompt: String
  public var log: ResearchRunLog
  public var onEvent: @Sendable (ResearchEvent) -> Void
  /// Übergreifendes Kostenlimit (Tag/Monat der App); wird vor jeder Runde geprüft.
  public var globalLimitReached: @Sendable () -> Bool

  public init(llm: LlmClient, search: @escaping @Sendable (String) async throws -> WebSearchOutcome,
              fetch: @escaping @Sendable (String, Int) async -> FetchOutcome,
              ask: @escaping @Sendable ([String]) async -> String?,
              saveNote: @escaping @Sendable (String, String) throws -> (id: String, title: String),
              meter: ResearchCostMeter, clock: Clock, config: ResearchConfig, systemPrompt: String,
              log: ResearchRunLog, onEvent: @escaping @Sendable (ResearchEvent) -> Void = { _ in },
              globalLimitReached: @escaping @Sendable () -> Bool = { false }) {
    self.llm = llm; self.search = search; self.fetch = fetch; self.ask = ask; self.saveNote = saveNote
    self.meter = meter; self.clock = clock; self.config = config; self.systemPrompt = systemPrompt
    self.log = log; self.onEvent = onEvent; self.globalLimitReached = globalLimitReached
  }
}

public enum ResearchAgent {
  /// Laufzustand einer Anfrage (nur innerhalb von `run`, ein Task).
  private final class State {
    var askCalls = 0
    var noteId: String?
    var noteTitle: String?
    var cancelled = false
    var sources: [String] = []
    /// Hosts der Suchtreffer dieser Recherche: nur diese darf `web_fetch` lesen.
    var allowedHosts: Set<String> = []
    func addHost(_ url: String) { if let h = ResearchAgent.hostKey(url) { allowedHosts.insert(h) } }
    var lastAssistantText = ""
    func addSource(_ url: String) { if !url.isEmpty, !sources.contains(url) { sources.append(url) } }
  }

  fileprivate static func hostKey(_ url: String) -> String? {
    guard var h = URL(string: url)?.host?.lowercased() else { return nil }
    while h.hasSuffix(".") { h.removeLast() }
    return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
  }

  static let maxCallsPerReply = 4
  static let maxUrlLength = 500

  public static func run(query: String, deps: ResearchDeps) async -> ResearchOutcome {
    let cfg = deps.config
    let state = State()
    let log = deps.log
    deps.onEvent(.started(runId: log.id))
    log.append("start", ["query": .string(PIIFilter.redact(query)), "budgetUsd": .number(cfg.budgetUsd), "maxRounds": .number(Double(cfg.maxRounds))])

    let today = LocalTime.datePart(LocalTime.format(deps.clock.now()))
    var messages: [ChatMessage] = [
      ChatMessage(role: .system, content: deps.systemPrompt + "\n\nHeute ist der \(today)."),
      ChatMessage(role: .user, content: "Anfrage:\n\(query)"),
    ]
    var rounds = 0
    var nudged = false

    func finish(_ status: ResearchStatus, message: String) -> ResearchOutcome {
      let outcome = ResearchOutcome(status: status, rounds: rounds, costUsd: deps.meter.total,
                                    unknownCostResponses: deps.meter.unknownResponses, noteId: state.noteId,
                                    noteTitle: state.noteTitle, runId: log.id, message: message)
      log.append("end", ["status": .string(statusName(status)), "rounds": .number(Double(rounds)),
                          "costUsd": .number(deps.meter.total), "noteId": state.noteId.map { .string($0) } ?? .null,
                          "message": .string(message)])
      deps.onEvent(.finished(outcome))
      return outcome
    }

    /// Grenze erreicht: Zwischenstand sichern und verständlich melden.
    func limit(_ status: ResearchStatus, reason: String) -> ResearchOutcome {
      let saved = savePartial(query: query, reason: reason, state: state, deps: deps)
      let tail = saved ? " Ich habe einen Zwischenstand als Notiz gespeichert." : ""
      return finish(status, message: "Abgebrochen: \(reason).\(tail)")
    }

    func budgetStop() -> ResearchOutcome {
      let spent = ResearchCost.format(usd: deps.meter.total, eurPerUsd: cfg.eurPerUsd)
      let budget = ResearchCost.format(usd: cfg.budgetUsd, eurPerUsd: cfg.eurPerUsd)
      return limit(.budget, reason: "das Budget von \(budget) ist erreicht (ausgegeben \(spent))")
    }

    for _ in 0..<cfg.maxRounds {
      if Task.isCancelled || state.cancelled { return finish(.cancelled, message: "Recherche abgebrochen.") }
      if deps.meter.total >= cfg.budgetUsd { return budgetStop() }
      if deps.globalLimitReached() { return limit(.budget, reason: "das Kostenlimit der App ist erreicht") }
      rounds += 1
      deps.onEvent(.round(rounds, of: cfg.maxRounds))
      log.append("round", ["n": .number(Double(rounds))])

      let reply: ChatMessage
      do {
        reply = try await deps.llm.chat(messages: messages, tools: ResearchTools.definitions)
      } catch let e as LlmError {
        if e.code == .cancelled { return finish(.cancelled, message: "Recherche abgebrochen.") }
        log.append("error", ["message": .string(e.message)])
        return finish(.error(e.message), message: "Fehler beim Modell: \(e.message)")
      } catch {
        log.append("error", ["message": .string("unbekannt")])
        return finish(.error("Unbekannter Fehler"), message: "Fehler beim Modell.")
      }
      deps.onEvent(.cost(usd: deps.meter.total))
      messages.append(reply)
      if let text = reply.content, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        state.lastAssistantText = text
      }
      let calls = reply.toolCalls ?? []
      log.append("assistant", ["text": .string(reply.content ?? ""),
                               "tools": .array(calls.map { .string($0.function.name) }),
                               "costUsd": .number(deps.meter.total)])

      if calls.isEmpty {
        if state.noteId != nil { return finish(.done, message: doneMessage(state)) }
        if !nudged {
          nudged = true
          messages.append(ChatMessage(role: .user, content: "Du hast noch keine Notiz gespeichert. Speichere das Ergebnis jetzt mit save_note."))
          continue
        }
        // Das Modell liefert Text, aber kein save_note: seine Antwort wird als Notiz gesichert.
        let text = (reply.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, let saved = try? deps.saveNote("Recherche: \(String(query.prefix(60)))", text) {
          state.noteId = saved.id; state.noteTitle = saved.title
          deps.onEvent(.note(id: saved.id, title: saved.title))
          return finish(.done, message: "Das Modell hat die Notiz nicht selbst gespeichert. Ich habe seine Antwort als Notiz gesichert.")
        }
        return finish(.error("Keine Antwort"), message: "Das Modell hat kein Ergebnis geliefert.")
      }

      var savedThisReply = false
      for (index, call) in calls.enumerated() {
        if Task.isCancelled || state.cancelled { return finish(.cancelled, message: "Recherche abgebrochen.") }
        if deps.meter.total >= cfg.budgetUsd { return budgetStop() }
        let raw: String
        if index >= maxCallsPerReply {
          raw = ResearchTools.fail("LIMIT", "Höchstens \(maxCallsPerReply) Werkzeugaufrufe je Antwort. Dieser wurde nicht ausgeführt.")
        } else if savedThisReply {
          raw = ResearchTools.fail("LIMIT", "Die Notiz ist bereits gespeichert. Dieser Aufruf wurde nicht ausgeführt.")
        } else {
          raw = await execute(call, deps: deps, state: state)
          if call.function.name == "save_note", state.noteId != nil { savedThisReply = true }
        }
        let wrapsAsForeign = call.function.name == "web_search" || call.function.name == "web_fetch"
        let out = ResearchTools.truncate(raw, max: cfg.toolOutputMaxChars)
        log.append("tool", ["name": .string(call.function.name), "args": .string(String(call.function.arguments.prefix(500))),
                             "result": .string(String(out.prefix(1500))), "costUsd": .number(deps.meter.total)])
        messages.append(ChatMessage(role: .tool, content: wrapsAsForeign ? ForeignContent.wrap(out) : out,
                                    name: call.function.name, toolCallId: call.id))
      }
      deps.onEvent(.cost(usd: deps.meter.total))
      if state.cancelled { return finish(.cancelled, message: "Recherche abgebrochen.") }
      if state.noteId != nil { return finish(.done, message: doneMessage(state)) }
    }
    return limit(.maxRounds, reason: "nach \(cfg.maxRounds) Runden war noch kein Ergebnis fertig")
  }

  // MARK: Werkzeuge ausführen

  private static func execute(_ call: ToolCall, deps: ResearchDeps, state: State) async -> String {
    let rawArgs = call.function.arguments.trimmingCharacters(in: .whitespacesAndNewlines)
    let args: JSONValue
    if rawArgs.isEmpty {
      args = .object([:])
    } else if let parsed = JSONValue.parse(rawArgs) {
      args = parsed
    } else {
      return ResearchTools.fail("VALIDATION", "Die Argumente sind kein gültiges JSON – bitte kürzer und vollständig senden.")
    }
    let cfg = deps.config
    switch call.function.name {
    case "web_search":
      guard let query = args["query"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty else {
        return ResearchTools.fail("VALIDATION", "„query“ fehlt.")
      }
      deps.onEvent(.step("Suche: \(String(query.prefix(70)))"))
      do {
        let r = try await deps.search(query)
        deps.meter.add(r.costUsd ?? OpenRouterSearch.assumedFeeUsd)
        for h in r.hits { state.addSource(h.url); state.addHost(h.url) }
        return ResearchTools.ok([
          "summary": .string(String(r.summary.prefix(2500))),
          "hits": .array(r.hits.prefix(cfg.maxSearchResults).map {
            .object(["title": .string($0.title), "url": .string($0.url), "snippet": .string($0.snippet)])
          }),
        ])
      } catch let e as LlmError {
        return ResearchTools.fail("SEARCH", e.message)
      } catch {
        return ResearchTools.fail("SEARCH", "Die Suche ist fehlgeschlagen.")
      }

    case "web_fetch":
      guard let url = args["url"]?.stringValue, !url.isEmpty else { return ResearchTools.fail("VALIDATION", "„url“ fehlt.") }
      // Datenabfluss: Die Adresse kann Daten aus der Anfrage tragen. Nur Hosts aus den Suchtreffern sind erlaubt.
      guard url.count <= maxUrlLength else { return ResearchTools.fail("VALIDATION", "Die Adresse ist zu lang.") }
      guard let host = hostKey(url), state.allowedHosts.contains(host) else {
        return ResearchTools.fail("FETCH", "Nur Seiten aus den Suchtreffern dürfen gelesen werden.")
      }
      deps.onEvent(.step("Lese: \(ResearchTools.hostLabel(url))"))
      let r = await deps.fetch(url, cfg.fetchMaxChars)
      if r.ok { state.addSource(r.url) }
      guard r.ok else { return ResearchTools.fail("FETCH", r.error ?? "Die Seite ließ sich nicht lesen.") }
      return ResearchTools.ok(["url": .string(r.url), "title": .string(r.title), "text": .string(r.text),
                               "truncated": .bool(r.truncated)])

    case "ask_user":
      guard state.askCalls < cfg.maxAskCalls else {
        return ResearchTools.fail("LIMIT", "Keine weiteren Rückfragen erlaubt. Arbeite mit begründeten Annahmen und nenne sie in der Notiz.")
      }
      var questions = (args["questions"]?.arrayValue ?? []).compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
      if questions.isEmpty, let one = args["question"]?.stringValue { questions = [one] }
      guard !questions.isEmpty else { return ResearchTools.fail("VALIDATION", "„questions“ fehlt.") }
      questions = questions.prefix(3).map { String($0.prefix(240)) }
      state.askCalls += 1
      deps.log.append("question", ["questions": .array(questions.map { .string($0) })])
      deps.onEvent(.question(questions))
      guard let answer = await deps.ask(questions) else {
        state.cancelled = true
        return ResearchTools.fail("CANCELLED", "Der Nutzer hat abgebrochen.")
      }
      // Sicherheitsnetz: Die Oberfläche warnt vorher; was trotzdem durchrutscht, wird hier geschwärzt.
      let findings = PIIFilter.scan(answer)
      let safe = PIIFilter.redact(answer, findings: findings)
      deps.log.append("answer", ["text": .string(safe), "redacted": .bool(!findings.isEmpty)])
      return ResearchTools.ok(["answer": .string(String(safe.prefix(2000)))])

    case "save_note":
      let title = args["title"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let content = args["content"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      guard !title.isEmpty, content.count >= 20 else {
        return ResearchTools.fail("VALIDATION", "„title“ und „content“ (mindestens 20 Zeichen) sind nötig.")
      }
      do {
        let saved = try deps.saveNote(String(title.prefix(120)), content)
        state.noteId = saved.id; state.noteTitle = saved.title
        deps.onEvent(.note(id: saved.id, title: saved.title))
        return ResearchTools.ok(["id": .string(saved.id), "title": .string(saved.title)])
      } catch {
        return ResearchTools.fail("STORE", "Die Notiz konnte nicht gespeichert werden.")
      }

    default:
      return ResearchTools.fail("UNKNOWN_TOOL", "Unbekanntes Werkzeug: \(call.function.name)")
    }
  }

  // MARK: Hilfen

  private static func statusName(_ s: ResearchStatus) -> String {
    switch s {
    case .done: "done"
    case .cancelled: "cancelled"
    case .budget: "budget"
    case .maxRounds: "maxRounds"
    case .error: "error"
    }
  }

  private static func doneMessage(_ state: State) -> String {
    "Fertig. Die Notiz „\(state.noteTitle ?? "Recherche")“ ist gespeichert."
  }

  /// Zwischenstand als Notiz: Grund, letzter Text des Modells, gesammelte Quellen.
  private static func savePartial(query: String, reason: String, state: State, deps: ResearchDeps) -> Bool {
    var text = "# Zwischenstand: \(String(query.prefix(80)))\n\n**Die Recherche wurde vorzeitig beendet:** \(reason).\n"
    if !state.lastAssistantText.isEmpty { text += "\n## Letzter Stand des Modells\n\(state.lastAssistantText)\n" }
    if !state.sources.isEmpty {
      text += "\n## Gefundene Quellen\n" + state.sources.prefix(15).map { "- \($0)" }.joined(separator: "\n") + "\n"
    }
    guard let saved = try? deps.saveNote("Zwischenstand: \(String(query.prefix(60)))", text) else { return false }
    state.noteId = saved.id; state.noteTitle = saved.title
    deps.onEvent(.note(id: saved.id, title: saved.title))
    return true
  }
}

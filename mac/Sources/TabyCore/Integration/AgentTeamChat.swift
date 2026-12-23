// Agententeam (Plan Z2, Stufe 4 und 5): Team-Chat und Call. Lesen holt Fremdtext nur für die Anzeige; er geht nie ans Modell.
// Schreiben (`team_chat`, `call_sprechen`) ist eine Nutzeraktion in der Ansicht, kein Modellwerkzeug, mit Grenzen im Code.
import Foundation

enum AgentTeamChatRules {
  static let minGap: TimeInterval = 10
  static let perHour = 30
  static let callGap: TimeInterval = 2
  static let keepChat = 50
  static let keepCall = 30
  static let notConnected = "Das Agententeam ist nicht verbunden. Adresse und Schlüssel trägst du unter Einstellungen > Verbindungen > Agententeam ein."
  static let tooFast = "Bitte warte einen Moment, bevor du die nächste Nachricht schickst."
  static let tooMany = "Das waren 30 Nachrichten in einer Stunde. Bitte warte etwas."
  static let empty = "Schreib zuerst etwas."
  static let chatTooLong = "Die Nachricht ist zu lang (höchstens 2000 Zeichen)."
  static let callTooLong = "Die Zeile ist zu lang (höchstens 500 Zeichen)."
  static let noCall = "Gerade läuft kein Call."
  static let refused = "Das Agententeam hat die Nachricht nicht angenommen. Genaueres steht im Dashboard."

  /// Feste Sätze je Fehlercode des Dashboards; dessen eigener Text wird nie gezeigt.
  static func sentence(_ code: String?, call: Bool) -> String {
    switch code {
    case "zu_schnell": tooFast
    case "zu_lang": call ? callTooLong : chatTooLong
    case "nicht_verbunden": notConnected
    case "kein_call", "call_beendet": noCall
    case "not_aus": "Im Dashboard ist alles angehalten. Schreiben geht dort erst nach dem Aufheben."
    default: refused
    }
  }
}

extension AgentTeamParse {
  private static func flag(_ v: JSONValue?) -> Bool? {
    switch v {
    case .bool(let b)?: b
    case .number(let n)?: n != 0
    case .string(let s)?:
      switch s.trimmedText.lowercased() {
      case "true", "ja", "1", "yes", "läuft", "laeuft", "aktiv", "running", "active": true
      case "false", "nein", "0", "no", "beendet", "inaktiv", "idle", "aus", "none": false
      default: nil
      }
    default: nil
    }
  }

  /// Nachrichten oder Call-Zeilen: Liste oder Objekt mit Liste unter einem der `keys`; nil = kein lesbares JSON.
  /// Fehlende Felder sind leer, Einträge ohne Text fallen weg, Steuerzeichen und Länge werden bereinigt.
  static func messages(_ text: String, keys: [String]) -> [TeamChatMessage]? {
    guard let v = JSONValue.parse(text) else { return nil }
    let list = v.arrayValue ?? keys.lazy.compactMap { v[$0]?.arrayValue }.first ?? []
    var out: [TeamChatMessage] = []
    for (i, item) in list.enumerated() {
      guard case .object = item else { continue }
      let body = AgentTeamRules.clean(item["text"]?.stringValue ?? item["nachricht"]?.stringValue ?? "", max: AgentTeamRules.maxAnswer)
      guard !body.isEmpty else { continue }
      func s(_ ks: [String], _ n: Int) -> String { AgentTeamRules.clean(ks.lazy.compactMap { item[$0]?.stringValue }.first ?? "", max: n) }
      out.append(TeamChatMessage(id: idString(item["id"]) ?? "n\(i)", from: s(["von", "from", "agent", "absender"], 60), text: body,
                                 time: s(["zeit", "time", "ts", "zeitpunkt"], 40)))
    }
    return out
  }

  static let chatKeys = ["nachrichten", "messages", "chat", "items", "result", "eintraege"]
  static let callKeys = ["zeilen", "lines", "nachrichten", "messages", "items", "result", "eintraege"]

  /// Stand aus `call_status`: Objekt mit „läuft“-Angabe (mehrere Schreibweisen) oder ein einzelner Wahrheitswert.
  static func callState(_ text: String) -> TeamCallState? {
    guard let v = JSONValue.parse(text) else { return nil }
    if let b = flag(v) { return TeamCallState(running: b) }
    guard case .object = v else { return nil }
    let running = ["laeuft", "läuft", "aktiv", "running", "active", "status"].lazy.compactMap { flag(v[$0]) }.first ?? false
    let title = AgentTeamRules.clean(["titel", "title", "name", "thema"].lazy.compactMap { v[$0]?.stringValue }.first ?? "", max: 100)
    return TeamCallState(running: running, title: title)
  }
}

extension CoreServices {
  // MARK: Lesen

  /// Team-Chat holen und für die Oberfläche merken (die letzten 50, älteste zuerst).
  public func teamChatRefresh() async -> ToolResult<[TeamChatMessage]> {
    guard teamConfigured else { return .failure(code: "NOT_ALLOWED", error: AgentTeamChatRules.notConnected) }
    let client: AgentTeamClient
    switch teamClient() {
    case .ok(let c): client = c
    case .failure(let code, let error): return .failure(code: code, error: error)
    }
    do {
      guard let all = AgentTeamParse.messages(try await client.tool("chat_lesen", .object([:])), keys: AgentTeamParse.chatKeys) else {
        return .failure(code: "TEAM", error: AgentTeamError.badResponse.message)
      }
      let list = Array(all.suffix(AgentTeamChatRules.keepChat))
      if list != teamChatCache { teamChatCache = list; emit(.stateChanged) }
      return .ok(list)
    } catch let e as AgentTeamError {
      return .failure(code: "TEAM", error: e.message)
    } catch {
      return .failure(code: "TEAM", error: AgentTeamError.unreachable.message)
    }
  }

  /// Stand des Calls holen; nur wenn er läuft, auch die letzten Zeilen.
  public func teamCallRefresh() async -> ToolResult<TeamCallState> {
    guard teamConfigured else { return .failure(code: "NOT_ALLOWED", error: AgentTeamChatRules.notConnected) }
    let client: AgentTeamClient
    switch teamClient() {
    case .ok(let c): client = c
    case .failure(let code, let error): return .failure(code: code, error: error)
    }
    do {
      guard var state = AgentTeamParse.callState(try await client.tool("call_status", .object([:]))) else {
        return .failure(code: "TEAM", error: AgentTeamError.badResponse.message)
      }
      if state.running {
        let lines = AgentTeamParse.messages(try await client.tool("call_lesen", .object([:])), keys: AgentTeamParse.callKeys) ?? []
        state.lines = Array(lines.suffix(AgentTeamChatRules.keepCall))
      }
      if state != teamCallCache { teamCallCache = state; emit(.stateChanged) }
      return .ok(state)
    } catch let e as AgentTeamError {
      return .failure(code: "TEAM", error: e.message)
    } catch {
      return .failure(code: "TEAM", error: AgentTeamError.unreachable.message)
    }
  }

  // MARK: Schreiben (Nutzeraktion)

  /// Höchstens 1 Nachricht je 10 s und 30 je Stunde; nil = erlaubt, sonst der feste Satz.
  private func teamChatRateProblem() -> String? {
    let now = clock.now()
    teamChatSent.removeAll { now.timeIntervalSince($0) >= 3600 }
    if let last = teamChatSent.last, now.timeIntervalSince(last) < AgentTeamChatRules.minGap { return AgentTeamChatRules.tooFast }
    return teamChatSent.count >= AgentTeamChatRules.perHour ? AgentTeamChatRules.tooMany : nil
  }

  /// Ruft `tool` mit dem Text auf; Fehler des Dashboards werden zu festen Sätzen.
  private func teamPostLine(_ tool: String, _ text: String, call: Bool) async -> ToolResult<Empty> {
    let client: AgentTeamClient
    switch teamClient() {
    case .ok(let c): client = c
    case .failure(let code, let error): return .failure(code: code, error: error)
    }
    do {
      let answer = try await client.tool(tool, .object(["text": .string(text)]))
      if let code = AgentTeamParse.errorCode(answer) { return .failure(code: "TEAM", error: AgentTeamChatRules.sentence(code, call: call)) }
      return .ok(Empty())
    } catch AgentTeamError.rpc(let answer) {
      return .failure(code: "TEAM", error: AgentTeamChatRules.sentence(AgentTeamParse.errorCode(answer), call: call))
    } catch let e as AgentTeamError {
      return .failure(code: "TEAM", error: e.message)
    } catch {
      return .failure(code: "TEAM", error: AgentTeamError.unreachable.message)
    }
  }

  /// Eine Nachricht ins Team-Chat. Nur aus der Ansicht; Notaus sperrt.
  public func teamChatSend(text: String) async -> ToolResult<Empty> {
    if isEmergencyStopped { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    guard teamConfigured else { return .failure(code: "NOT_ALLOWED", error: AgentTeamChatRules.notConnected) }
    let body = text.trimmedText
    guard !body.isEmpty else { return .failure(code: "INVALID_ARGS", error: AgentTeamChatRules.empty) }
    guard body.count <= TeamChatLimits.maxChat else { return .failure(code: "INVALID_ARGS", error: AgentTeamChatRules.chatTooLong) }
    if let why = teamChatRateProblem() { return .failure(code: "RATE_LIMIT", error: why) }
    teamChatSent.append(clock.now())
    let out = await teamPostLine("team_chat", body, call: false)
    // Protokoll ohne Text und Schlüssel.
    audit(actor: AuditActor.user, tool: "team_chat", confirmed: true, ok: out.isOk, summary: "Nachricht ins Team-Chat" + (out.isOk ? "" : " (fehlgeschlagen)"))
    if out.isOk { _ = await teamChatRefresh() }
    return out
  }

  /// Eine Zeile (Text, kein Audio) in den Call. Nur nach „Senden“ in der Ansicht; Notaus sperrt.
  public func teamCallSpeak(text: String) async -> ToolResult<Empty> {
    if isEmergencyStopped { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    guard teamConfigured else { return .failure(code: "NOT_ALLOWED", error: AgentTeamChatRules.notConnected) }
    // Eine Zeile je Zug: Zeilenumbrüche werden zu Leerzeichen.
    let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    guard !line.isEmpty else { return .failure(code: "INVALID_ARGS", error: AgentTeamChatRules.empty) }
    guard line.count <= TeamChatLimits.maxCall else { return .failure(code: "INVALID_ARGS", error: AgentTeamChatRules.callTooLong) }
    let now = clock.now()
    if let last = teamCallSent, now.timeIntervalSince(last) < AgentTeamChatRules.callGap {
      return .failure(code: "RATE_LIMIT", error: AgentTeamChatRules.tooFast)
    }
    teamCallSent = now
    let out = await teamPostLine("call_sprechen", line, call: true)
    audit(actor: AuditActor.user, tool: "call_sprechen", confirmed: true, ok: out.isOk, summary: "Zeile in den Call gesprochen" + (out.isOk ? "" : " (fehlgeschlagen)"))
    if out.isOk { _ = await teamCallRefresh() }
    return out
  }
}

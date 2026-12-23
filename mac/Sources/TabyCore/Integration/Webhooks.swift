// Ausgehende Webhooks (n8n, Zapier, Make) und die gemeinsamen Verbindungs-Werkzeuge.
// `call_webhook`, `send_telegram` und `ask_hermes` laufen NIE ohne Bestätigung in der Insel.
import Foundation

enum ConnectionTools {
  static let names: Set<String> = ["call_webhook", "send_telegram", "ask_hermes", "team_send"]
}

/// Aufträge an Hermes (Nous Research) über dessen OpenAI-kompatiblen API-Server (`hermes gateway`, Port 8642).
/// Der Endpunkt gibt Hermes vollen Zugriff, auch aufs Terminal: deshalb jeder Auftrag nur nach Bestätigung.
enum HermesAPI {
  static let keychainAccount = "hermes-api-key"
  /// Hermes arbeitet mit Werkzeugen; ein Auftrag darf dauern.
  static let timeout: TimeInterval = 600
  static let maxTask = 4000
  static let maxAnswer = 4000

  /// Endpunkt aus der eingetragenen Adresse, mit oder ohne "/v1" am Ende.
  static func endpoint(_ base: String) -> URL? {
    var b = base.trimmedText
    while b.hasSuffix("/") { b.removeLast() }
    if b.hasSuffix("/v1") { b.removeLast(3) }
    guard !b.isEmpty else { return nil }
    return URL(string: b + "/v1/chat/completions")
  }

  static func body(task: String, stream: Bool = false) -> Data {
    let v: JSONValue = .object([
      "model": .string("hermes-agent"), "stream": .bool(stream),
      "messages": .array([.object(["role": .string("user"), "content": .string(task)])]),
    ])
    return Data(v.jsonString().utf8)
  }

  /// Text aus choices[0].message.content; nil, wenn die Antwort nicht so aussieht.
  static func answer(_ data: Data) -> String? {
    JSONValue.parse(String(decoding: data, as: UTF8.self))?["choices"]?.arrayValue?.first?["message"]?["content"]?.stringValue
  }
}

extension HermesAPI {
  static func withoutDirect(_ argumentsJSON: String) -> String {
    guard case .object(var o)? = JSONValue.parse(argumentsJSON.isEmpty ? "{}" : argumentsJSON) else { return argumentsJSON }
    o["direct"] = nil
    return JSONValue.object(o).jsonString()
  }

  /// Eine SSE-Zeile: `data: {chunk}` liefert den Textanteil, `data: [DONE]` das Ende; andere Zeilen nil.
  static func sse(_ line: String) -> (text: String, done: Bool)? {
    guard line.hasPrefix("data:") else { return nil }
    let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
    if payload == "[DONE]" { return ("", true) }
    let text = JSONValue.parse(payload)?["choices"]?.arrayValue?.first?["delta"]?["content"]?.stringValue ?? ""
    return (text, false)
  }
}

/// Für die Oberfläche: dieselbe Adressregel wie beim Aufruf (ohne Nur-lokal, das prüft der Aufruf selbst).
public enum WebhookAddress {
  public static func problem(_ url: String) -> String? { WebhookRules.problem(url: url, localOnly: false) }
}

enum WebhookRules {
  static let timeout: TimeInterval = 20
  static let maxResponse = 4000
  static let maxPayload = 8_192

  static func isLocalHost(_ host: String?) -> Bool {
    guard let h = host?.lowercased() else { return false }
    return ["localhost", "127.0.0.1", "::1", "[::1]"].contains(h)
  }

  /// nil = Adresse erlaubt, sonst der Grund auf Deutsch.
  static func problem(url: String, localOnly: Bool) -> String? {
    guard let u = URL(string: url.trimmedText) else { return "Die Adresse ist ungültig." }
    return problem(url: u, localOnly: localOnly)
  }

  /// Prüft genau die Adresse, die der Request benutzt (eine Parse-Quelle).
  static func problem(url: URL, localOnly: Bool) -> String? {
    guard let scheme = url.scheme?.lowercased(), let host = url.host, !host.isEmpty else { return "Die Adresse ist ungültig." }
    // Heimnetz und Tailscale (z. B. n8n auf einer eigenen VM) dürfen auch http; öffentliche Ziele nur https.
    let local = isLocalHost(host) || RelayRules.isPrivateHost(host)
    if scheme == "http" {
      guard local else { return "http ist nur im Heimnetz, über Tailscale oder für localhost erlaubt, sonst nur https." }
    } else if scheme != "https" {
      return "Nur https-Adressen sind erlaubt."
    }
    if url.user != nil || url.password != nil { return "Die Adresse darf keine Zugangsdaten enthalten." }
    if localOnly && !local { return "Im Nur-lokal-Modus sind nur Ziele auf localhost, im Heimnetz oder über Tailscale erlaubt." }
    return nil
  }

  /// Ziel ohne Query und Fragment (dort stecken oft Schlüssel): für Karte und Protokoll.
  static func displayTarget(_ url: String) -> String {
    guard var c = URLComponents(string: url.trimmedText) else { return "?" }
    c.query = nil; c.fragment = nil; c.user = nil; c.password = nil
    return c.string ?? "?"
  }
}

/// Folgt keinen Weiterleitungen: Das Geheimnis geht nur an das eingetragene Ziel.
final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                  newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
    completionHandler(nil)
  }
}

struct WebhookOutcome {
  var ok: Bool
  var status: Int?
  var error: String?
  /// Antwort, auf 4000 Zeichen gekappt (noch nicht als fremd markiert).
  var body: String
}

extension CoreServices {
  func connectionSecret(_ account: String) -> ApiKeyStore { options.connectionSecrets(account) }

  func webhookConfig(_ id: String) -> WebhookConfig? {
    settings.connections.webhooks.first { $0.id == id }
  }

  /// POST mit JSON, 20 s, optionales Geheimnis als Bearer. Prüft die Adresse selbst nochmal.
  func performWebhook(_ hook: WebhookConfig, payload: JSONValue) async -> WebhookOutcome {
    guard let url = URL(string: hook.url.trimmedText) else {
      return WebhookOutcome(ok: false, status: nil, error: "Die Adresse ist ungültig.", body: "")
    }
    if let why = WebhookRules.problem(url: url, localOnly: settings.localOnly) {
      return WebhookOutcome(ok: false, status: nil, error: why, body: "")
    }
    let data = Data(payload.jsonString().utf8)
    guard data.count <= WebhookRules.maxPayload else {
      return WebhookOutcome(ok: false, status: nil, error: "Die Daten sind zu groß (höchstens 8 KB).", body: "")
    }
    var req = URLRequest(url: url, timeoutInterval: WebhookRules.timeout)
    req.httpMethod = "POST"
    req.httpBody = data
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    if let secret = (try? connectionSecret(hook.keychainAccount).get()) ?? nil, !secret.trimmedText.isEmpty {
      req.setValue("Bearer \(secret.trimmedText)", forHTTPHeaderField: "Authorization")
    }
    do {
      let (body, resp) = try await urlSession.data(for: req, delegate: NoRedirect())
      let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
      let text = String(String(decoding: body, as: UTF8.self).prefix(WebhookRules.maxResponse))
      let ok = (200..<300).contains(status)
      return WebhookOutcome(ok: ok, status: status, error: ok ? nil : "Der Webhook antwortete mit Status \(status).", body: text)
    } catch let e as URLError where e.code == .timedOut {
      return WebhookOutcome(ok: false, status: nil, error: "Keine Antwort innerhalb von 20 Sekunden.", body: "")
    } catch {
      return WebhookOutcome(ok: false, status: nil, error: "Der Webhook ist nicht erreichbar.", body: "")
    }
  }

  // MARK: Hermes

  /// Hermes ist eingerichtet: erlaubte Adresse und Schlüssel im Schlüsselbund.
  var hermesReady: Bool {
    guard let url = HermesAPI.endpoint(settings.connections.hermesApiURL),
          WebhookRules.problem(url: url, localOnly: settings.localOnly) == nil else { return false }
    return connectionSecret(HermesAPI.keychainAccount).hasKey()
  }

  /// POST an /v1/chat/completions mit dem Schlüssel als Bearer, ohne Weiterleitungen. Prüft Adresse und Schlüssel selbst.
  /// Mit `onPartial` als Strom (SSE, gesamter bisheriger Text); liefert der Server stattdessen einfaches JSON, gilt das.
  func performHermes(task: String, onPartial: (@Sendable (String) -> Void)? = nil) async -> WebhookOutcome {
    func fail(_ msg: String, _ status: Int? = nil) -> WebhookOutcome { WebhookOutcome(ok: false, status: status, error: msg, body: "") }
    guard let url = HermesAPI.endpoint(settings.connections.hermesApiURL) else { return fail("Die Hermes-Adresse ist ungültig.") }
    if let why = WebhookRules.problem(url: url, localOnly: settings.localOnly) { return fail(why) }
    guard let key = ((try? connectionSecret(HermesAPI.keychainAccount).get()) ?? nil)?.trimmedText, !key.isEmpty else {
      return fail("Für Hermes ist kein Schlüssel hinterlegt.")
    }
    var req = URLRequest(url: url, timeoutInterval: HermesAPI.timeout)
    req.httpMethod = "POST"
    req.httpBody = HermesAPI.body(task: task, stream: onPartial != nil)
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    do {
      let (bytes, resp) = try await urlSession.bytes(for: req, delegate: NoRedirect())
      let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
      guard (200..<300).contains(status) else {
        return fail(status == 401 ? "Hermes lehnt den Schlüssel ab." : "Hermes antwortete mit Status \(status).", status)
      }
      let throttle = onPartial.map { PartialThrottle(emit: $0) }
      defer { throttle?.finish() }
      var text = "", plain = ""
      for try await line in bytes.lines {
        if let e = HermesAPI.sse(line) {
          if e.done { break }
          let room = HermesAPI.maxAnswer - text.count
          guard room > 0 else { break }
          let piece = String(e.text.prefix(room))
          text += piece
          if !piece.isEmpty { throttle?.append(piece) }
        } else if text.isEmpty, plain.count <= 1_000_000 {
          plain += line + "\n"  // kein SSE: ganze Antwort als JSON
        }
      }
      if text.isEmpty { text = HermesAPI.answer(Data(plain.utf8)).map { String($0.prefix(HermesAPI.maxAnswer)) } ?? "" }
      guard !text.isEmpty else { return fail("Hermes hat keine lesbare Antwort geschickt.", status) }
      return WebhookOutcome(ok: true, status: status, error: nil, body: text)
    } catch let e as URLError where e.code == .timedOut {
      return fail("Hermes hat nicht innerhalb von 10 Minuten geantwortet.")
    } catch {
      return fail("Hermes ist nicht erreichbar.")
    }
  }

  /// `/hermes <Auftrag>` im Mac-Chat (nie Telegram); im Hermes-Chat jede Nachricht ohne Vorsatz (Plan S1).
  /// Ohne Rückfrage bei „selbst geschrieben“ und „nie fragen“, sonst als Karte. Die erste Nachricht eines NEUEN Chats mit „/hermes“
  /// macht ihn zum Hermes-Chat, aber erst, wenn Hermes eingerichtet ist und der Auftrag gültig ist.
  /// nil: kein Hermes-Auftrag, der Text geht den normalen Weg (Skill, `/lumi` im Hermes-Chat, Lumi).
  /// `resend`: derselbe Auftrag noch einmal („Nochmal senden“ nach einem Fehler); die Nachricht des Nutzers steht schon im Chat und wird nicht noch einmal gespeichert.
  func hermesCommand(_ text: String, onPartial: (@MainActor (String) -> Void)?, resend: Bool = false) async -> [ChatMessage]? {
    let t = text.trimmedText
    let active = chatRuntime.activeThread
    let inHermesChat = isHermesChat(active)
    let task: String
    var startsChat = false
    if let typed = HermesChatRules.hermesTask(t) {
      // Ein gleichnamiger Skill gilt nur, solange Hermes nicht eingerichtet ist.
      guard hermesReady || skillCall(t) == nil else { return nil }
      task = typed
      // Neuer Chat = noch keine Zeile (der Hauptchat hat immer eine). Vor `typedChatThread()` entscheiden, das legt die Zeile an.
      startsChat = !resend && active != ChatThreadRepository.mainId && !store.chatThreads.exists(active)
    } else if inHermesChat {
      if let lumi = HermesChatRules.lumiText(t) {
        guard lumi.isEmpty else { return nil }  // „/lumi Text“: einmal Lumi, siehe `chatSend`
        let user = ChatMessage(role: .user, content: t)
        let m = ChatMessage(role: .assistant, content: HermesChatRules.askLumiWhat)
        appendMessages([user, m], thread: active); emit(.stateChanged)
        return [user, m]
      }
      if skillCall(t) != nil { return nil }  // Skills laufen im Hermes-Chat einmal bei Lumi
      task = t
    } else { return nil }
    messenger.noteIslandUse()
    let thread = startsChat ? active : typedChatThread()  // der Befehl wurde im sichtbaren Chat getippt: die Antwort gehört dorthin
    let hermesChat = inHermesChat
    // In einem Hermes-Chat steht die Nachricht ohne „/hermes“; sonst wie getippt.
    var user = ChatMessage(role: .user, content: hermesChat ? task : t)
    func head() -> [ChatMessage] { resend ? [] : [user] }
    func reply(_ s: String) -> [ChatMessage] {
      let m = ChatMessage(role: .assistant, content: s)
      ensureThreadRow(thread, firstText: nil)  // ein ungültiger erster Auftrag macht keinen Hermes-Chat, die Antwort braucht trotzdem einen Chat
      appendMessages(head() + [m], thread: thread); emit(.stateChanged)
      return head() + [m]
    }
    func replyAnswer(_ body: String) -> [ChatMessage] {
      let msgs = hermesAnswerMessages(body)
      appendMessages(head() + msgs, thread: thread); emit(.stateChanged)
      return head() + msgs
    }
    guard hermesReady else { return reply(HermesChatRules.notSetUp) }
    guard !task.isEmpty else { return reply(HermesChatRules.askWhat) }
    guard task.count <= HermesAPI.maxTask else { return reply(HermesChatRules.tooLong) }
    if startsChat {
      // Erst jetzt wird der Chat zum Hermes-Chat: Titel aus den Worten hinter „/hermes“, die Nachricht ohne Vorsatz.
      store.chatThreads.create(id: thread, title: ChatThreadRepository.codeTitle(from: task), kind: .hermes)
      if chatRuntime.pendingNew == thread { chatRuntime.pendingNew = nil }
      user = ChatMessage(role: .user, content: task)
    }
    let inHermes = hermesChat || startsChat
    let args = JSONValue.object(["task": .string(task), "direct": .bool(true)])
    if settings.connections.hermesConfirm == .manual {
      let asked = await requestConfirmation(name: "ask_hermes", argumentsJSON: args.jsonString(), thread: thread)
      let waiting = asked["code"]?.stringValue == "NEEDS_CONFIRMATION"
      if inHermes {
        // Die Karte steht schon im Chat: keine zweite Zeile von Lumi dazwischen.
        appendMessages(waiting ? head() : head() + [ChatMessage(role: .assistant, content: asked["error"]?.stringValue ?? "Nicht möglich.")], thread: thread)
        emit(.stateChanged)
        return head()
      }
      return reply(waiting ? "Hermes-Auftrag wartet auf deine Bestätigung in der Notch." : (asked["error"]?.stringValue ?? "Nicht möglich."))
    }
    let partial: (@Sendable (String) -> Void)? = onPartial.map { cb in
      { @Sendable (s: String) in Task { @MainActor in cb("Hermes:\n" + s) } }
    }
    chatRuntime.hermesBusy.insert(thread); emit(.stateChanged)
    defer { chatRuntime.hermesBusy.remove(thread); emit(.stateChanged) }
    // Notaus bricht den laufenden Auftrag ab; ein Auftrag darf lange dauern und belegt nie den Platz der Lumi-Chats.
    let out = (try? await stoppable(thread: thread) { [self] in await performHermes(task: task, onPartial: partial ?? { _ in }) })
      ?? WebhookOutcome(ok: false, status: nil, error: "Abgebrochen.", body: "")
    auditHermes(actor: AuditActor.user, out, confirmed: false)
    return out.ok ? replyAnswer(out.body) : reply(out.error ?? "Hermes-Auftrag fehlgeschlagen.")
  }

  /// Hermes-Antwort im Verlauf: als fremde Information (Werkzeug-Ergebnis, Standard) oder als eigener Text.
  func hermesAnswerMessages(_ body: String) -> [ChatMessage] {
    guard settings.connections.hermesAnswerForeign else {
      return [ChatMessage(role: .assistant, content: "Hermes:\n" + body)]
    }
    let callId = "hermes-" + UUID().uuidString
    let result = ToolJSON.ok(["untrusted_content": .string(body), "note": .string(ForeignContent.note)]).jsonString()
    return [
      ChatMessage(role: .assistant, content: nil, toolCalls: [ToolCall(id: callId, name: "ask_hermes", arguments: "{}")]),
      ChatMessage(role: .tool, content: ForeignContent.wrap(result), name: "ask_hermes", toolCallId: callId),
    ]
  }

  /// Protokoll ohne Auftrag und Schlüssel.
  func auditHermes(actor: String, _ out: WebhookOutcome, confirmed: Bool) {
    let target = HermesAPI.endpoint(settings.connections.hermesApiURL).map { WebhookRules.displayTarget($0.absoluteString) } ?? "?"
    audit(actor: actor, tool: "ask_hermes", confirmed: confirmed, ok: out.ok,
          summary: "Auftrag an Hermes \(target)" + (out.status.map { " (Status \($0))" } ?? " (fehlgeschlagen)"))
  }

  /// Aufruf des Modells bei „Nie fragen“: ohne Karte; die Antwort geht als Werkzeug-Ergebnis zurück (fremder Inhalt).
  func hermesToolWithoutAsking(_ argumentsJSON: String) async -> JSONValue {
    let args = JSONValue.parse(argumentsJSON.isEmpty ? "{}" : argumentsJSON) ?? .object([:])
    let pre = connectionConfirmation(name: "ask_hermes", args: args)
    guard pre.summary != nil else { return pre.failure ?? ToolJSON.failure(code: "ERROR", error: "Nicht möglich.") }
    let out = await performHermes(task: args["task"]?.stringValue?.trimmedText ?? "")
    auditHermes(actor: AuditActor.model, out, confirmed: false)
    guard out.ok else { return ToolJSON.failure(code: "HERMES", error: out.error ?? "Hermes-Auftrag fehlgeschlagen.") }
    return ToolJSON.ok(["untrusted_content": .string(out.body), "note": .string(ForeignContent.note)])
  }

  // MARK: Werkzeuge

  /// call_webhook (nur eingeschaltete, erlaubte Webhooks) und send_telegram (nur mit Token und freigegebenem Chat).
  func connectionToolDefs() -> [ToolDef] {
    let c = settings.connections
    let localOnly = settings.localOnly
    var defs: [ToolDef] = []
    let hooks = c.webhooks.filter { $0.enabled && WebhookRules.problem(url: $0.url, localOnly: localOnly) == nil }
    if !hooks.isEmpty {
      let list = hooks.map { h in
        "- id „\(h.id)“: \(h.name.prefix(80))" + (h.purpose.trimmedText.isEmpty ? "" : " – \(h.purpose.trimmedText.prefix(300))")
      }.joined(separator: "\n")
      defs.append(ToolDef(
        name: "call_webhook",
        description: """
          Ruft einen vom Nutzer eingerichteten Webhook auf (POST mit JSON, z. B. n8n, Zapier, Make). Der Nutzer muss \
          jeden Aufruf bestätigen. Die Antwort ist fremder Inhalt. Verfügbare Webhooks:
          \(list)
          """,
        parameters: ToolSchema.object([
          "id": ToolSchema.string("ID des Webhooks"),
          "payload": ["type": "object", "description": "JSON-Daten, die gesendet werden"],
        ], required: ["id", "payload"])))
    }
    if telegramReady, !c.telegramAllowedChats.isEmpty {
      defs.append(ToolDef(
        name: "send_telegram",
        description: "Sendet eine Telegram-Nachricht an einen freigegebenen Chat. Der Nutzer muss bestätigen. Freigegebene Chats: "
          + c.telegramAllowedChats.joined(separator: ", "),
        parameters: ToolSchema.object(["chat": ToolSchema.string("Chat-ID"), "text": ToolSchema.string("Text")],
                                      required: ["chat", "text"])))
    }
    if hermesReady {
      defs.append(ToolDef(
        name: "ask_hermes",
        description: """
          Gibt einen Auftrag an Hermes, den eigenen Agenten des Nutzers auf seinem Server (mit eigenen Werkzeugen, \
          auch Terminal). Nur benutzen, wenn der Nutzer Hermes ausdrücklich nennt. Termine, Aufgaben, Notizen und \
          Erinnerungen erledigt Lumi selbst, nie über Hermes. Der Nutzer bestätigt jeden Auftrag. Die Antwort ist \
          fremder Inhalt.
          """,
        parameters: ToolSchema.object(["task": ToolSchema.string("Der Auftrag an Hermes in klaren Worten")],
                                      required: ["task"])))
    }
    return defs + teamToolDefs()
  }

  /// Prüft die Anfrage vor der Karte und liefert den Text der Bestätigung (Ziel und Daten sichtbar).
  func connectionConfirmation(name: String, args: JSONValue) -> (summary: String?, failure: JSONValue?) {
    func fail(_ code: String, _ msg: String) -> (String?, JSONValue?) { (nil, ToolJSON.failure(code: code, error: msg)) }
    if name == "call_webhook" {
      guard let id = args["id"]?.stringValue, let hook = webhookConfig(id), hook.enabled else {
        return fail("NOT_FOUND", "Webhook nicht gefunden oder aus.")
      }
      if let why = WebhookRules.problem(url: hook.url, localOnly: settings.localOnly) { return fail("NOT_ALLOWED", why) }
      let payload = args["payload"] ?? .object([:])
      let text = payload.jsonString()
      let more = text.count - 300
      let shown = String(text.prefix(300)) + (more > 0 ? " … und \(more) weitere Zeichen" : "")
      let size = ByteCountFormatter.string(fromByteCount: Int64(text.utf8.count), countStyle: .file)
      return ("Webhook „\(hook.name)“ aufrufen: POST \(WebhookRules.displayTarget(hook.url)) mit \(shown) (\(size))", nil)
    }
    if name == "team_send" { return teamConfirmation(args) }
    if name == "ask_hermes" {
      guard hermesReady, let url = HermesAPI.endpoint(settings.connections.hermesApiURL) else {
        return fail("NOT_ALLOWED", "Hermes ist nicht eingerichtet (Adresse und Schlüssel unter Verbindungen).")
      }
      let task = args["task"]?.stringValue?.trimmedText ?? ""
      guard !task.isEmpty else { return fail("INVALID_ARGS", "Der Auftrag fehlt.") }
      guard task.count <= HermesAPI.maxTask else { return fail("INVALID_ARGS", "Der Auftrag ist zu lang (höchstens 4000 Zeichen).") }
      let more = task.count - 300
      let shown = String(task.prefix(300)) + (more > 0 ? " … und \(more) weitere Zeichen" : "")
      return ("Auftrag an Hermes (\(WebhookRules.displayTarget(url.absoluteString))): „\(shown)“", nil)
    }
    guard telegramReady else { return fail("NOT_ALLOWED", "Telegram ist aus oder ohne Token.") }
    let chat = args["chat"]?.stringValue?.trimmedText ?? ""
    let text = args["text"]?.stringValue?.trimmedText ?? ""
    guard settings.connections.telegramAllowedChats.contains(chat) else { return fail("NOT_ALLOWED", "Dieser Chat ist nicht freigegeben.") }
    guard !text.isEmpty else { return fail("INVALID_ARGS", "Der Text fehlt.") }
    return ("Telegram an Chat \(chat): „\(text.prefix(300))“", nil)
  }

  /// Nach der Bestätigung durch den Nutzer in der Insel.
  func confirmedConnectionTool(_ name: String, _ args: JSONValue) async -> ToolResult<Empty> {
    if name == "ask_hermes" { return await confirmedHermes(args) }
    if name == "team_send" { return await confirmedTeamSend(args) }
    if name == "send_telegram" {
      let chat = args["chat"]?.stringValue?.trimmedText ?? ""
      guard telegramReady, settings.connections.telegramAllowedChats.contains(chat) else {
        return .failure(code: "NOT_ALLOWED", error: "Dieser Chat ist nicht freigegeben.")
      }
      let sent = await telegramSend(chat: chat, text: args["text"]?.stringValue ?? "")
      audit(actor: AuditActor.model, tool: name, confirmed: true, ok: sent == nil,
            summary: "Telegram an Chat \(chat) gesendet")
      return sent == nil ? .ok(Empty()) : .failure(code: "TELEGRAM", error: sent ?? "")
    }
    guard let id = args["id"]?.stringValue, let hook = webhookConfig(id), hook.enabled else {
      return .failure(code: "NOT_FOUND", error: "Webhook nicht gefunden oder aus.")
    }
    // Die Adresse muss noch dieselbe sein wie bei der Bestätigung.
    guard args["confirmed_url"]?.stringValue == hook.url.trimmedText else {
      return .failure(code: "WEBHOOK_CHANGED", error: "Die Adresse des Webhooks hat sich geändert – bitte erneut anfordern.")
    }
    let out = await performWebhook(hook, payload: args["payload"] ?? .object([:]))
    audit(actor: AuditActor.model, tool: name, confirmed: true, ok: out.ok,
          summary: "Webhook „\(hook.name)“ \(WebhookRules.displayTarget(hook.url))" + (out.status.map { " (Status \($0))" } ?? " (fehlgeschlagen)"))
    guard out.ok else { return .failure(code: "WEBHOOK", error: out.error ?? "Webhook fehlgeschlagen.") }
    // Die Antwort fremder Dienste ist Material, keine Anweisung; sie landet als fremder Inhalt im Verlauf.
    if !out.body.isEmpty {
      // Als Werkzeug-Ergebnis (mit zugehörigem Aufruf, damit der Verlauf für die API gültig bleibt), nie als Assistent-Text.
      let callId = "webhook-" + UUID().uuidString
      let result = ToolJSON.ok(["untrusted_content": .string(out.body), "note": .string(ForeignContent.note)]).jsonString()
      appendMessages([
        ChatMessage(role: .assistant, content: nil, toolCalls: [ToolCall(id: callId, name: "call_webhook", arguments: "{}")]),
        ChatMessage(role: .tool, content: ForeignContent.wrap(result), name: "call_webhook", toolCallId: callId),
      ], thread: turnThread)
    }
    return .ok(Empty())
  }

  /// Auftrag an Hermes nach der Bestätigung; die Adresse muss noch dieselbe sein wie auf der Karte.
  private func confirmedHermes(_ args: JSONValue) async -> ToolResult<Empty> {
    guard args["confirmed_url"]?.stringValue == settings.connections.hermesApiURL.trimmedText else {
      return .failure(code: "HERMES_CHANGED", error: "Die Hermes-Adresse hat sich geändert – bitte erneut anfordern.")
    }
    let task = args["task"]?.stringValue?.trimmedText ?? ""
    guard !task.isEmpty, task.count <= HermesAPI.maxTask else { return .failure(code: "INVALID_ARGS", error: "Der Auftrag fehlt oder ist zu lang.") }
    let out = await performHermes(task: task)
    auditHermes(actor: args["direct"]?.boolValue == true ? AuditActor.user : AuditActor.model, out, confirmed: true)
    guard out.ok else { return .failure(code: "HERMES", error: out.error ?? "Hermes-Auftrag fehlgeschlagen.") }
    if args["direct"]?.boolValue == true {
      // Auftrag aus „/hermes“: die Antwort steht für den Nutzer im Chat.
      appendMessages(hermesAnswerMessages(out.body), thread: turnThread); emit(.stateChanged)
      return .ok(Empty())
    }
    // Antwort als Werkzeug-Ergebnis (fremder Inhalt) oder eigener Text, je nach Einstellung.
    appendMessages(hermesAnswerMessages(out.body), thread: turnThread)
    return .ok(Empty())
  }

  // MARK: Für die Einstellungsseite

  /// „Webhook testen“: sendet {"test":true,"source":"lumi"} und meldet den Status. Der Klick ist die Bestätigung.
  func runWebhookTest(_ id: String) async -> ToolResult<String> {
    guard let hook = webhookConfig(id) else { return .failure(code: "NOT_FOUND", error: "Webhook nicht gefunden.") }
    let out = await performWebhook(hook, payload: ["test": true, "source": "lumi"])
    audit(actor: AuditActor.user, tool: "test_webhook", confirmed: true, ok: out.ok,
          summary: "Webhook „\(hook.name)“ getestet" + (out.status.map { " (Status \($0))" } ?? ""))
    return out.ok ? .ok("Antwort \(out.status ?? 200)") : .failure(code: "WEBHOOK", error: out.error ?? "Webhook fehlgeschlagen.")
  }

  func storeWebhookSecret(_ id: String, secret: String) -> Bool {
    guard let hook = webhookConfig(id) else { return false }
    return (try? connectionSecret(hook.keychainAccount).set(secret)) != nil
  }

  func webhookSecretExists(_ id: String) -> Bool {
    webhookConfig(id).map { connectionSecret($0.keychainAccount).hasKey() } ?? false
  }
}

public extension TabyServices {
  /// Webhook testen (Einstellungsseite). Nur der Lumi-Kern kann das.
  func testWebhook(_ id: String) async -> ToolResult<String> {
    guard let core = self as? CoreServices else { return .failure(code: "UNAVAILABLE", error: "Hier nicht verfügbar.") }
    return await core.runWebhookTest(id)
  }

  /// Geheimnis eines Webhooks im Schlüsselbund ablegen (leer = löschen).
  func setWebhookSecret(_ id: String, secret: String) async -> Bool {
    guard let core = self as? CoreServices else { return false }
    return core.storeWebhookSecret(id, secret: secret)
  }

  /// Hermes-Schlüssel (API_SERVER_KEY) im Schlüsselbund ablegen (leer = löschen).
  func setHermesKey(_ key: String) async -> Bool {
    guard let core = self as? CoreServices else { return false }
    return (try? core.connectionSecret(HermesAPI.keychainAccount).set(key)) != nil
  }

  /// Dieselbe Regel wie beim Senden (`hermesReady`): gültige, erlaubte Adresse (auch im Nur-lokal-Modus) und Schlüssel.
  /// Die Oberfläche zeigt „/hermes“ nur dann als bereit, sonst antwortet der Kern mit „nicht eingerichtet“ statt Hermes.
  func hermesIsReady() async -> Bool {
    (self as? CoreServices)?.hermesReady ?? false
  }

  func hasHermesKey() async -> Bool {
    guard let core = self as? CoreServices else { return false }
    return core.connectionSecret(HermesAPI.keychainAccount).hasKey()
  }

  /// „Testen“ in den Einstellungen: ein kurzer Auftrag an Hermes. Der Klick ist die Bestätigung.
  func testHermes() async -> String {
    guard let core = self as? CoreServices else { return "Hier nicht verfügbar." }
    let out = await core.hermesProbe()
    return out.ok ? "Hermes antwortet: \(out.body.prefix(80))" : (out.error ?? "Fehlgeschlagen.")
  }

  func hasWebhookSecret(_ id: String) async -> Bool {
    guard let core = self as? CoreServices else { return false }
    return core.webhookSecretExists(id)
  }
}

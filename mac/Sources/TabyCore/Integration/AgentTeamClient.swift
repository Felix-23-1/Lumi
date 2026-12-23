// Agententeam-Dashboard (Plan Z2, Stufe 1): kleiner MCP-Client über HTTP (JSON-RPC 2.0, einfaches JSON, keine Sitzung).
// Nur Ziele im eigenen Netz; der Schlüssel liegt im Schlüsselbund und steht in keinem Text, Protokoll oder Fehler.
import Foundation

enum AgentTeamRules {
  static let keychainAccount = "agentteam-key"
  static let timeout: TimeInterval = 15
  static let maxResponse = 1_048_576
  static let maxText = 4000
  static let maxAnswer = 4000
  static let maxJobs = 50
  static let notAllowed = "Diese Adresse ist nicht erlaubt. Erlaubt sind nur localhost, dein Heimnetz und Tailscale (z. B. http://100.x.y.z:8788/mcp)."
  static let notSetUp = "Das Agententeam ist nicht eingerichtet. Adresse und Schlüssel trägst du unter Einstellungen > Verbindungen > Agententeam ein."

  /// Eigenes Netz: localhost, 127.0.0.1, ::1, 100.64.0.0/10, *.ts.net, 10/8, 172.16/12, 192.168/16, *.local.
  static func isOwnNetworkHost(_ raw: String) -> Bool {
    let h = raw.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased()
    if ["localhost", "127.0.0.1", "::1"].contains(h) { return true }
    if h.hasSuffix(".ts.net") || h.hasSuffix(".local") { return h.count > 6 }
    let parts = h.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 4 else { return false }
    let o = parts.compactMap { $0.allSatisfy(\.isASCII) ? UInt8($0) : nil }
    guard o.count == 4 else { return false }
    switch (o[0], o[1]) {
    case (10, _), (192, 168): return true
    case (172, 16...31): return true
    case (100, 64...127): return true
    default: return false
    }
  }

  /// nil = Adresse erlaubt, sonst der Grund auf Deutsch (Code BAD_ADDRESS).
  static func problem(_ raw: String) -> String? {
    guard let u = URL(string: raw.trimmedText), let scheme = u.scheme?.lowercased(), let host = u.host, !host.isEmpty else {
      return "Die Adresse ist ungültig."
    }
    guard scheme == "http" || scheme == "https" else { return "Nur http- oder https-Adressen sind erlaubt." }
    if u.user != nil || u.password != nil { return "Die Adresse darf keine Zugangsdaten enthalten." }
    return isOwnNetworkHost(host) ? nil : notAllowed
  }

  /// Ohne Steuerzeichen (außer Zeilenumbruch), gekürzt: Text der Agenten ist Fremdtext.
  static func clean(_ s: String, max: Int) -> String {
    let kept = s.filter { $0.isNewline || !$0.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) } }
    return String(kept.prefix(max)).trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

/// Für die Oberfläche: dieselbe Adressregel wie beim Aufruf (nil = erlaubt).
public enum AgentTeamAddress {
  public static func problem(_ url: String) -> String? { AgentTeamRules.problem(url) }
}

enum AgentTeamError: Error, Equatable {
  case timeout, unreachable, unauthorized, tooLarge
  case status(Int)
  case badResponse
  /// Der Text des Dashboards wird nie angezeigt (Fremdtext), nur ein fester Satz.
  case rpc(String)

  var message: String {
    switch self {
    case .timeout: "Das Agententeam hat nicht innerhalb von 15 Sekunden geantwortet."
    case .unreachable: "Das Agententeam ist nicht erreichbar."
    case .unauthorized: "Das Agententeam lehnt den Schlüssel ab."
    case .tooLarge: "Die Antwort des Agententeams ist zu groß."
    case .status(let s): "Das Agententeam antwortete mit Status \(s)."
    case .badResponse: "Das Agententeam hat keine lesbare Antwort geschickt."
    case .rpc(let text):
      AgentTeamApprovalRules.knownSentence(AgentTeamParse.errorCode(text)) ?? "Das Agententeam meldet einen Fehler. Genaueres steht im Dashboard."
    }
  }
}

/// Eine Anfrage nach der anderen; folgt keiner Weiterleitung (der Schlüssel geht nur an die eingetragene Adresse).
struct AgentTeamClient {
  let url: URL
  let key: String
  let session: URLSession

  /// Ergebnis (`result`) einer JSON-RPC-Methode.
  func call(_ method: String, params: JSONValue = .object([:]), id: Int = 1) async throws -> JSONValue {
    var req = URLRequest(url: url, timeoutInterval: AgentTeamRules.timeout)
    req.httpMethod = "POST"
    req.httpBody = Data(JSONValue.object(["jsonrpc": "2.0", "id": .number(Double(id)), "method": .string(method), "params": params]).jsonString().utf8)
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue("application/json", forHTTPHeaderField: "Accept")
    req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    do {
      let (bytes, resp) = try await session.bytes(for: req, delegate: NoRedirect())
      let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
      guard (200..<300).contains(status) else { throw status == 401 || status == 403 ? AgentTeamError.unauthorized : .status(status) }
      var data = Data()
      for try await b in bytes {
        data.append(b)
        if data.count > AgentTeamRules.maxResponse { throw AgentTeamError.tooLarge }
      }
      guard let json = JSONValue.parse(String(decoding: data, as: UTF8.self)) else { throw AgentTeamError.badResponse }
      if let e = json["error"], e != .null { throw AgentTeamError.rpc(e["message"]?.stringValue ?? "unbekannt") }
      guard let result = json["result"] else { throw AgentTeamError.badResponse }
      return result
    } catch let e as AgentTeamError {
      throw e
    } catch let e as URLError where e.code == .timedOut {
      throw AgentTeamError.timeout
    } catch is CancellationError {
      throw AgentTeamError.unreachable
    } catch {
      throw AgentTeamError.unreachable
    }
  }

  /// `tools/call`: der Text des Ergebnisses (alle `content[].text`); `isError` wird zum Fehler.
  func tool(_ name: String, _ arguments: JSONValue) async throws -> String {
    let result = try await call("tools/call", params: .object(["name": .string(name), "arguments": arguments]))
    let text = (result["content"]?.arrayValue ?? []).compactMap { $0["text"]?.stringValue }.joined(separator: "\n")
    if result["isError"]?.boolValue == true { throw AgentTeamError.rpc(text) }
    return text
  }
}

/// Eine Rückmeldung des Dashboards, defensiv gelesen (fehlende Felder sind leer, unbekannter Status = .sent).
struct AgentTeamFeedback: Equatable {
  var id: String
  var job: String?
  var status: TeamJobStatus
  var agent: String
  var text: String
  var question: String
  /// Entwurf bei Status „freigegeben“ (nil, wenn keiner oder nicht lesbar).
  var draft: TeamMailDraft?
}

enum AgentTeamParse {
  /// Zahl oder Text als Text; sonst nil.
  static func idString(_ v: JSONValue?) -> String? {
    switch v {
    case .string(let s)?: let t = String(s.trimmedText.prefix(80)); return t.isEmpty ? nil : t
    case .number(let n)?: return n == n.rounded() && abs(n) < 1e15 ? String(Int64(n)) : String(n)
    default: return nil
    }
  }

  static func status(_ raw: String?) -> TeamJobStatus {
    switch raw?.trimmedText.lowercased() {
    case "erledigt": .done
    case "abgelehnt": .rejected
    case "wartet": .waiting
    case "freigegeben": .approved
    case "fehler": .failed
    default: .sent
    }
  }

  /// Dashboard-ID aus der Antwort von `aufgabe_anlegen` (JSON mit id/aufgabe_id/aufgabe, auch verschachtelt oder als Zahl).
  static func createdId(_ text: String) -> String? {
    guard let v = JSONValue.parse(text) else { return nil }
    func pick(_ o: JSONValue) -> String? {
      for k in ["id", "aufgabe_id", "aufgabe"] {
        if let s = idString(o[k]) { return s }
        if let inner = o[k], inner["id"] != nil, let s = idString(inner["id"]) { return s }
      }
      return nil
    }
    if let s = pick(v) { return s }
    if let s = idString(v) { return s }
    return v["aufgabe"].flatMap(pick) ?? v["result"].flatMap(pick)
  }

  /// Rückmeldungen aus dem Text von `rueckmeldungen`: Liste oder Objekt mit Liste (`rueckmeldungen`, `items`, `result`).
  static func feedback(_ text: String) -> [AgentTeamFeedback] {
    guard let v = JSONValue.parse(text) else { return [] }
    let list: [JSONValue]
    if let a = v.arrayValue { list = a } else {
      list = ["rueckmeldungen", "items", "result", "eintraege"].lazy.compactMap { v[$0]?.arrayValue }.first ?? []
    }
    return list.compactMap { item in
      guard case .object = item else { return nil }
      let id = idString(item["id"]) ?? ""
      let job = idString(item["aufgabe"]) ?? idString(item["aufgabe_id"])
      guard !id.isEmpty || job != nil else { return nil }
      var question = ""
      if let f = item["frage"], case .object = f {
        question = f["text"]?.stringValue ?? ""
        let opts = (f["optionen"]?.arrayValue ?? []).compactMap { $0["label"]?.stringValue ?? $0.stringValue }
        if !opts.isEmpty { question += (question.isEmpty ? "" : "\n") + "Optionen: " + opts.joined(separator: " / ") }
        if let h = f["hinweis"]?.stringValue, !h.trimmedText.isEmpty { question += (question.isEmpty ? "" : "\n") + h }
      } else if let q = item["frage"]?.stringValue { question = q }
      return AgentTeamFeedback(
        id: id, job: job, status: status(item["status"]?.stringValue),
        agent: AgentTeamRules.clean(item["agent"]?.stringValue ?? "", max: 60),
        text: AgentTeamRules.clean(item["text"]?.stringValue ?? "", max: AgentTeamRules.maxAnswer),
        question: AgentTeamRules.clean(question, max: 1500), draft: draft(item["entwurf"]))
    }
  }

  /// Gültige Adresse (eine, ohne Leerzeichen und Steuerzeichen); „Name <a@b.de>“ liefert `a@b.de`.
  static func mailAddress(_ raw: String) -> String? {
    var a = raw.trimmedText
    if let l = a.lastIndex(of: "<"), let r = a.lastIndex(of: ">"), l < r { a = String(a[a.index(after: l)..<r]).trimmedText }
    let parts = a.split(separator: "@", omittingEmptySubsequences: false)
    guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), !a.contains(where: { $0.isWhitespace || $0.isNewline || "<>\",;".contains($0) }),
          !a.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
    return a
  }

  /// `entwurf` {an, betreff, text, antwort_auf|null}; nil, wenn Empfänger oder Text fehlen oder eine Adresse ungültig ist.
  static func draft(_ v: JSONValue?) -> TeamMailDraft? {
    guard let v, case .object = v else { return nil }
    let rawTo: [String]
    if let arr = v["an"]?.arrayValue { rawTo = arr.compactMap(\.stringValue) } else {
      rawTo = (v["an"]?.stringValue ?? "").split(whereSeparator: { ",;".contains($0) }).map(String.init)
    }
    let to = rawTo.map(mailAddress)
    guard !to.isEmpty, !to.contains(where: { $0 == nil }) else { return nil }
    let body = AgentTeamRules.clean(v["text"]?.stringValue ?? "", max: AgentTeamApprovalRules.maxText)
    guard !body.isEmpty else { return nil }
    let subject = AgentTeamRules.clean((v["betreff"]?.stringValue ?? "").replacingOccurrences(of: "\n", with: " "), max: 300)
    let ref = idString(v["antwort_auf"])
    let lower = subject.lowercased()
    let shown = ref != nil && !subject.isEmpty && !lower.hasPrefix("re:") && !lower.hasPrefix("aw:") ? "Re: " + subject : subject
    return TeamMailDraft(to: to.compactMap { $0 }, subject: shown, body: body, inReplyTo: ref)
  }

  /// Werkzeugnamen aus `tools/list`.
  static func toolNames(_ result: JSONValue) -> [String] {
    (result["tools"]?.arrayValue ?? []).compactMap { $0["name"]?.stringValue }
  }
}

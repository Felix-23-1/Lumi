// Agententeam (Plan Z2, Stufe 2 und 3): offene Freigaben und Rückfragen lesen, Entscheidung nur über die Bestätigungskarte,
// Token und Hinweis-Webhook (Beschleuniger für das 60-s-Abfragen). Text und Agent der Freigaben sind Fremdtext.
// Das Modell entscheidet nie: es gibt kein Modell-Werkzeug dafür, `team_status` zeigt Freigaben nur lesend.
import Foundation
import Security

/// Was Lumi mit einer Freigabe tun darf. Alles andere entscheidet der Nutzer im Dashboard.
/// Standard (`decideAll` aus): Freigaben ohne Inhalte Dritter freigeben, ablehnen oder (mit Auswahl) beantworten; alles andere nur ablehnen.
/// Mit `decideAll`: auch Inhalte Dritter und Rückfragen mit Auswahl. Jede Entscheidung läuft über die Karte, nie über das Modell.
public enum TeamApprovalPolicy {
  /// Anfang der Kartenzeile; die Oberfläche leitet daraus Titel und Knopf ab.
  public static let rejectPrefix = "Ablehnen"
  public static let approvePrefix = "Freigeben und versenden"
  public static let choosePrefix = "Antworten"
  public static let dashboardHint = "Im Dashboard entscheiden"

  /// Ablehnen („nein“) geht immer, solange die Prüfsumme da ist.
  public static func canReject(_ a: TeamApproval) -> Bool { !a.checksum.isEmpty }

  /// Freigeben („ja“): nur Versand, ohne Inhalte Dritter (außer `decideAll`); eine Rückfrage nie.
  public static func canApprove(_ a: TeamApproval, decideAll: Bool = false) -> Bool {
    !a.isQuestion && !a.checksum.isEmpty && !a.dashboardOnly && (decideAll || !a.thirdParty)
  }

  /// Auswahl-Optionen, die Lumi setzen darf (nur ohne Inhalte Dritter, außer `decideAll`).
  public static func choices(_ a: TeamApproval, decideAll: Bool = false) -> [TeamApprovalOption] {
    guard !a.checksum.isEmpty, !a.dashboardOnly, decideAll || !a.thirdParty else { return [] }
    return a.options.filter { !["ja", "nein", "geändert"].contains($0.id) }
  }

  /// Lumi bietet überhaupt eine Entscheidung an, die nicht „Ablehnen“ ist.
  public static func canDecideMore(_ a: TeamApproval, decideAll: Bool = false) -> Bool {
    canApprove(a, decideAll: decideAll) || !choices(a, decideAll: decideAll).isEmpty
  }

  static func allowed(_ a: TeamApproval, _ decision: String, decideAll: Bool) -> Bool {
    switch decision {
    case "nein": canReject(a)
    case "ja": canApprove(a, decideAll: decideAll)
    case "", "geändert": false  // „geändert“ (mit Text) gibt es nur im Dashboard
    default: choices(a, decideAll: decideAll).contains { $0.id == decision }
    }
  }
}

enum AgentTeamHook {
  static let account = "agentteam-hook-token"
  static let path = "/lumi/agentteam"
  static let maxBody = 4096
  /// Höchstens ein Hinweis in so vielen Sekunden.
  static let minGap: TimeInterval = 5
  static let events: Set<String> = ["rueckmeldung", "chat", "call"]

  /// 32 Zufallsbytes, base64url ohne Auffüllung.
  static func randomToken() -> String {
    var bytes = [UInt8](repeating: 0, count: 32)
    if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
      bytes = Array((UUID().uuidString + UUID().uuidString).utf8.prefix(32))
    }
    return Data(bytes).base64EncodedString()
      .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }

  /// Nur „ereignis“ und „art“ zählen; alles andere im Körper wird ignoriert.
  static func valid(_ body: Data) -> Bool {
    guard let v = JSONValue.parse(String(decoding: body, as: UTF8.self)), v.objectValue != nil,
          v["ereignis"]?.stringValue == "neu", let art = v["art"]?.stringValue else { return false }
    return events.contains(art)
  }
}

extension AgentTeamParse {
  private static func truthy(_ v: JSONValue?) -> Bool {
    switch v {
    case .bool(let b)?: b
    case .number(let n)?: n != 0
    case .string(let s)?: ["true", "ja", "1", "yes"].contains(s.trimmedText.lowercased())
    default: false
    }
  }

  /// Freigaben aus dem Text von `offene_freigaben` (Liste oder Objekt mit Liste); nil = kein lesbares JSON.
  static func approvals(_ text: String) -> [TeamApproval]? {
    guard let v = JSONValue.parse(text) else { return nil }
    let list: [JSONValue]
    if let a = v.arrayValue { list = a } else {
      list = ["freigaben", "offene_freigaben", "items", "result", "eintraege"].lazy.compactMap { v[$0]?.arrayValue }.first ?? []
    }
    var out: [TeamApproval] = []
    for item in list {
      guard case .object = item, let id = idString(item["id"]) else { continue }
      let kind = item["art"]?.stringValue?.trimmedText.lowercased() ?? ""
      let question = ["frage", "budget"].contains(kind)
      var parts: [String] = []
      if let to = item["an"]?.stringValue, !to.trimmedText.isEmpty { parts.append("An: " + to) }
      if let s = item["betreff"]?.stringValue, !s.trimmedText.isEmpty { parts.append("Betreff: " + s) }
      let body = item["text"]?.stringValue ?? ""
      let head = parts.joined(separator: "\n")
      let full = head.isEmpty ? body : (body.isEmpty ? head : head + "\n\n" + body)
      let cleaned = AgentTeamRules.clean(full, max: AgentTeamApprovalRules.maxText)
      let options = (item["optionen"]?.arrayValue ?? []).compactMap { o -> TeamApprovalOption? in
        guard let oid = idString(o["id"]) else { return nil }
        return TeamApprovalOption(id: oid, label: AgentTeamRules.clean(o["label"]?.stringValue ?? oid, max: 200))
      }
      // Zu langer Text wird nie als „voller Text“ zur Freigabe gezeigt: dann nur im Dashboard.
      let cut = full.count > AgentTeamApprovalRules.maxText
      let third = ["inhalte_dritter", "inhalteDritter", "inhalte-dritter", "drittinhalte", "dritte"].contains { truthy(item[$0]) }
        || truthy(item["nur_im_dashboard"]) || truthy(item["nurImDashboard"]) || question || cut
      out.append(TeamApproval(
        id: id, checksum: idString(item["pruefsumme"]) ?? idString(item["checksum"]) ?? "",
        text: cleaned, agent: AgentTeamRules.clean(item["agent"]?.stringValue ?? "", max: 60),
        isQuestion: question, thirdParty: third, options: options,
        dashboardOnly: truthy(item["nur_im_dashboard"]) || truthy(item["nurImDashboard"]),
        job: idString(item["aufgabe"]) ?? idString(item["aufgabe_id"])))
      if out.count >= AgentTeamApprovalRules.maxItems { break }
    }
    return out
  }

  /// Fehlercode des Dashboards aus {"fehler":"<code>",…}; nil, wenn der Text anders aufgebaut ist.
  static func errorCode(_ text: String) -> String? { JSONValue.parse(text)?["fehler"]?.stringValue }
}

enum AgentTeamApprovalRules {
  static let maxText = 8000
  static let maxItems = 30
  static let changed = "Die Freigabe hat sich geändert. Bitte prüfe sie noch einmal."
  static let gone = "Diese Freigabe gibt es nicht mehr."
  static let dashboardOnly = "Das entscheidest du im Dashboard."
  static let stillOpen = "Die Freigabe ist im Dashboard noch offen. Bitte prüfe sie noch einmal."
  static let waiting = "Die Entscheidung wartet auf deine Bestätigung in der Notch."

  /// Feste Sätze je Fehlercode des Dashboards; dessen eigener Text wird nie gezeigt.
  static func sentence(_ code: String?) -> String {
    knownSentence(code) ?? "Das Dashboard hat die Entscheidung nicht angenommen. Genaueres steht dort."
  }

  /// Satz für einen bekannten Fehlercode; nil bei unbekanntem oder fehlendem Code.
  static func knownSentence(_ code: String?) -> String? {
    switch code {
    case "lumi_darf_nicht", "nur_dashboard": "Das Dashboard erlaubt das nicht. Entscheide dort oder schalte es dort frei."
    case "fehlt": gone
    case "bereits_entschieden": "Das ist schon entschieden worden."
    case "pruefsumme": changed
    case "not_aus": "Im Dashboard ist alles angehalten. Freigeben geht dort erst nach dem Aufheben."
    case "zu_schnell": "Bitte warte einen Moment und versuche es noch einmal."
    default: nil
    }
  }
}

extension CoreServices {
  // MARK: Freigaben lesen

  /// Offene Freigaben und Rückfragen holen und für die Oberfläche merken.
  public func teamApprovals() async -> ToolResult<[TeamApproval]> {
    guard teamConfigured else { return .failure(code: "NOT_ALLOWED", error: AgentTeamRules.notSetUp) }
    let client: AgentTeamClient
    switch teamClient() {
    case .ok(let c): client = c
    case .failure(let code, let error): return .failure(code: code, error: error)
    }
    do {
      let text = try await client.tool("offene_freigaben", .object([:]))
      guard let list = AgentTeamParse.approvals(text) else {
        return .failure(code: "TEAM", error: AgentTeamError.badResponse.message)
      }
      if list != teamApprovalCache { teamApprovalCache = list; emit(.stateChanged) }
      return .ok(list)
    } catch let e as AgentTeamError {
      return .failure(code: "TEAM", error: e.message)
    } catch {
      return .failure(code: "TEAM", error: AgentTeamError.unreachable.message)
    }
  }

  /// Eintrag aus dem Zwischenspeicher (nur zum Prüfen vor Karte und Entscheidung).
  func teamApproval(_ id: String) -> TeamApproval? { teamApprovalCache.first { $0.id == id } }

  // MARK: Entscheiden (nur über die Karte)

  /// Legt die Bestätigungskarte an; entschieden wird erst nach „Bestätigen“ in der Notch. Nie ohne Karte, nie bei Notaus.
  public func teamDecide(id: String, checksum: String, decision: String) async -> ToolResult<Empty> {
    let args = JSONValue.object(["id": .string(id), "pruefsumme": .string(checksum), "entscheidung": .string(decision)])
    let asked = await requestConfirmation(name: "team_decide", argumentsJSON: args.jsonString(), thread: ChatThreadRepository.mainId)
    if asked["code"]?.stringValue == "NEEDS_CONFIRMATION" {
      return .failure(code: "NEEDS_CONFIRMATION", error: AgentTeamApprovalRules.waiting)
    }
    return .failure(code: asked["code"]?.stringValue ?? "ERROR", error: asked["error"]?.stringValue ?? "Nicht möglich.")
  }

  /// Text der Karte (voller Text der Freigabe) oder der Grund, warum keine Karte entsteht.
  func teamDecideConfirmation(_ args: JSONValue) -> (summary: String?, failure: JSONValue?) {
    func fail(_ code: String, _ msg: String) -> (String?, JSONValue?) { (nil, ToolJSON.failure(code: code, error: msg)) }
    if isEmergencyStopped { return fail("LOCKED", ToolRegistry.lockedMessage) }
    guard teamReady else { return fail("NOT_ALLOWED", AgentTeamRules.notSetUp) }
    let id = args["id"]?.stringValue ?? "", sum = args["pruefsumme"]?.stringValue ?? "", decision = args["entscheidung"]?.stringValue ?? ""
    guard let a = teamApproval(id) else { return fail("NOT_FOUND", AgentTeamApprovalRules.gone) }
    guard a.checksum == sum else { return fail("CHANGED", AgentTeamApprovalRules.changed) }
    // „Nur im Dashboard“ (a.dashboardOnly) gilt auch mit dem Schalter; nur Ablehnen geht.
    guard TeamApprovalPolicy.allowed(a, decision, decideAll: settings.connections.agentTeamDecideAll) else {
      return fail("NOT_ALLOWED", AgentTeamApprovalRules.dashboardOnly)
    }
    let who = a.agent.isEmpty ? "" : " (\(a.agent))"
    if decision != "nein", decision != "ja" {
      let label = a.options.first { $0.id == decision }?.label ?? decision
      return ("\(TeamApprovalPolicy.choosePrefix)\(who): „\(label)“ auf „\(a.text)“", nil)
    }
    let verb = decision == "nein" ? TeamApprovalPolicy.rejectPrefix : TeamApprovalPolicy.approvePrefix
    return ("\(verb)\(who): „\(a.text)“", nil)
  }

  /// Nach „Bestätigen“: Eintrag und Prüfsumme müssen noch dieselben sein wie auf der Karte.
  func confirmedTeamDecide(_ args: JSONValue) async -> ToolResult<Empty> {
    guard args["confirmed_url"]?.stringValue == settings.connections.agentTeamURL.trimmedText else {
      return .failure(code: "TEAM_CHANGED", error: "Die Adresse des Agententeams hat sich geändert – bitte erneut anfordern.")
    }
    let pre = teamDecideConfirmation(args)
    guard pre.summary != nil else {
      return .failure(code: pre.failure?["code"]?.stringValue ?? "ERROR", error: pre.failure?["error"]?.stringValue ?? "Nicht möglich.")
    }
    let id = args["id"]?.stringValue ?? "", sum = args["pruefsumme"]?.stringValue ?? "", decision = args["entscheidung"]?.stringValue ?? ""
    let client: AgentTeamClient
    switch teamClient() {
    case .ok(let c): client = c
    case .failure(let code, let error): return .failure(code: code, error: error)
    }
    guard let approval = teamApproval(id) else { return .failure(code: "NOT_FOUND", error: AgentTeamApprovalRules.gone) }
    var out: ToolResult<Empty> = .ok(Empty())
    do {
      let text = try await client.tool("freigabe_entscheiden", .object([
        "id": .string(id), "pruefsumme": .string(sum), "entscheidung": .string(decision)]))
      let reply = JSONValue.parse(text)
      let status = reply?["status"]?.stringValue
      if status == "fehler" || AgentTeamParse.errorCode(text) != nil {
        out = .failure(code: "TEAM", error: AgentTeamApprovalRules.sentence(AgentTeamParse.errorCode(text)))
      } else if status == "offen" {
        // Nicht entschieden: mit neuer Prüfsumme hat sich der Eintrag geändert; nie automatisch erneut entscheiden.
        out = .failure(code: "CHANGED", error: reply?["neue_pruefsumme"] != nil ? AgentTeamApprovalRules.changed : AgentTeamApprovalRules.stillOpen)
        _ = await teamApprovals()
      } else if status == "gesendet", let draft = AgentTeamParse.draft(reply?["entwurf"]) {
        // „gesendet“ heißt hier nur freigegeben: den Entwurf zeigt Lumi zur Prüfung, gesendet wird nur über die Karte.
        attachTeamDraft(job: approval.job, draft: draft, agent: approval.agent)
      }
    } catch AgentTeamError.rpc(let text) {
      let code = AgentTeamParse.errorCode(text)
      out = .failure(code: code == "pruefsumme" ? "CHANGED" : "TEAM", error: AgentTeamApprovalRules.sentence(code))
      // Geänderte Fassung: einmal neu holen, die Karte zeigt sie dann neu; nie automatisch erneut entscheiden.
      if code == "pruefsumme" || code == "fehlt" || code == "bereits_entschieden" { _ = await teamApprovals() }
    } catch let e as AgentTeamError {
      out = .failure(code: "TEAM", error: e.message)
    } catch {
      out = .failure(code: "TEAM", error: AgentTeamError.unreachable.message)
    }
    if out.isOk {
      teamApprovalCache.removeAll { $0.id == id }
      emit(.stateChanged)
    }
    // Protokoll ohne Text und Schlüssel.
    audit(actor: AuditActor.user, tool: "team_decide", confirmed: true, ok: out.isOk,
          summary: (decision == "nein" ? "Freigabe im Agententeam abgelehnt" : "Freigabe im Agententeam erteilt") + (out.isOk ? "" : " (fehlgeschlagen)"))
    return out
  }

  // MARK: Hinweis-Webhook

  /// Ein Hinweis vom Dashboard (Beschleuniger; das 60-s-Abfragen bleibt). „chat“ und „call“ holen nur ihren Teil,
  /// alles andere Rückmeldungen und Freigaben. Nie bei Notaus.
  func teamHookEvent(_ art: String = "rueckmeldung") {
    guard !isEmergencyStopped, teamConfigured, teamHookTask == nil else { return }
    teamHookTask = Task { @MainActor [weak self] in
      guard let self else { return }
      switch art {
      case "chat": _ = await self.teamChatRefresh()
      case "call": _ = await self.teamCallRefresh()
      default:
        _ = await self.teamRefresh()
        _ = await self.teamApprovals()
      }
      self.teamHookTask = nil
    }
  }

  /// Token des Hinweis-Pfads (Schlüsselbund, Konto „agentteam-hook-token“); erneuern macht das alte ungültig.
  public func teamHookToken(renew: Bool) async -> ToolResult<String> {
    let store = connectionSecret(AgentTeamHook.account)
    if !renew, let t = (try? store.get()) ?? nil, !t.isEmpty { return .ok(t) }
    let t = AgentTeamHook.randomToken()
    do { try store.set(t) } catch { return .failure(code: "KEYCHAIN", error: "Der Token konnte nicht gespeichert werden.") }
    if renew { audit(actor: AuditActor.user, tool: "team_hook_token", confirmed: true, ok: true, summary: "Agententeam: Hinweis-Token erneuert") }
    return .ok(t)
  }
}

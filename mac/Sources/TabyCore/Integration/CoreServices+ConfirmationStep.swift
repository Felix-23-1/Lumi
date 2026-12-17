// Bestätigung als Schritt der Schleife: Die Schleife wartet auf die Karte, das echte Ergebnis geht ans Modell.
// Karten laufen nach 10 Minuten ab (Clock injiziert), „für dieses Gespräch erlauben“ gilt nur für harmlose
// Schreib-Werkzeuge und nur bis zum Leeren des Verlaufs. Der Telegram-Weg wartet nie (kein `interactive`).
import Foundation

/// Zustand über die Wartezeit (nur Hauptakteur).
@MainActor
final class ConfirmationState {
  var waiters: [String: CheckedContinuation<String, Never>] = [:]
  /// Werkzeuge, die der Nutzer für diesen Chat erlaubt hat (je Chat).
  var remembered: [String: Set<String>] = [:]
  /// Zu welchem Chat eine Karte gehört (Karten-Id → Chat); Ergebnisse landen dort.
  var cardThread: [String: String] = [:]
  /// Karten, die wegen „für dieses Gespräch erlauben“ ohne Frage laufen.
  var auto: Set<String> = []
  /// Solange eine wartende Karte ausgeführt wird, werden Chat-Zeilen gesammelt statt gespeichert.
  var holdMessages = false
  var held: [(messages: [ChatMessage], thread: String)] = []
  var watcher: Task<Void, Never>?
}

extension CoreServices {
  /// Wie lange eine Karte gilt.
  static let confirmationTTL: TimeInterval = 600
  static let expiredText = "Nicht mehr gültig: Die Frage ist abgelaufen. Es wurde nichts ausgeführt."

  /// Nur harmlose Schreib-Werkzeuge; Löschen, Senden, Agent, Vault, Gedächtnis und alles Unbekannte fragen immer.
  static let rememberableTools: Set<String> = ["add_task", "add_note", "add_habit", "create_apple_note"]

  static func canRemember(_ tool: String) -> Bool { rememberableTools.contains(tool) }

  /// Ergebnis an das Modell, wenn der Nutzer nicht entscheidet oder die Karte nicht mehr gilt.
  static func decisionFailure(code: String, error: String) -> String {
    JSONValue.object(["ok": false, "code": .string(code), "error": .string(error)]).jsonString()
  }

  /// Ergebnis an das Modell nach „Erlauben“. Echte Nutzlast nur, wo sie aus Lumis eigenem Kern kommt.
  static func decisionSuccess(summary: String, raw: JSONValue?) -> String {
    if case .object(var o)? = raw, o["ok"]?.boolValue == true {
      o["confirmed"] = true
      return JSONValue.object(o).jsonString()
    }
    return JSONValue.object(["ok": true, "confirmed": true,
                             "summary": .string("Vom Nutzer erlaubt und ausgeführt: \(summary)")]).jsonString()
  }

  /// Prüft die Argumente gegen das Schema, bevor eine Karte entsteht; danach die Karte (nie mit kaputten Argumenten).
  func confirmCard(_ name: String, _ argsJson: String, def: ToolDef?, interactive: Bool) async -> String {
    if let def, !name.hasPrefix(MCPToolPolicy.prefix) {
      // shortcut: MCP-Schemata stammen von außen und nutzen mehr, als SchemaCheck kennt; dort prüft der Server.
      guard let args = JSONValue.parse(argsJson.trimmedText.isEmpty ? "{}" : argsJson) else {
        return JSONValue.object(["ok": false, "code": "INVALID_ARGS",
                                 "error": "Argumente sind kein gültiges JSON. Es gibt keine Karte."]).jsonString()
      }
      if let problem = SchemaCheck.validate(args, schema: def.parameters) {
        return JSONValue.object(["ok": false, "code": "INVALID_ARGS", "error": .string(problem)]).jsonString()
      }
    }
    return await requestConfirmation(name: name, argumentsJSON: argsJson, interactive: interactive).jsonString()
  }

  /// Wartet auf Erlauben, Ablehnen, Ablauf oder Abbruch und liefert das Ergebnis für das Modell.
  func awaitConfirmation(_ id: String) async -> String {
    expireConfirmations()
    let auto = confirmations.auto.remove(id) != nil
    guard let card = pending.first(where: { $0.confirmation.id == id }) else {
      return Self.decisionFailure(code: "EXPIRED", error: Self.expiredText)
    }
    // Der Nutzer ist schon in einem anderen Chat: nicht warten, die Karte bleibt in ihrem Chat gültig.
    if let thread = confirmations.cardThread[id], thread != chatRuntime.activeThread {
      return Self.needsConfirmation(card.confirmation.summary, id: id).jsonString()
    }
    return await withTaskCancellationHandler {
      await withCheckedContinuation { (c: CheckedContinuation<String, Never>) in
        confirmations.waiters[id] = c
        if Task.isCancelled { cancelWait(id); return }
        if auto { Task { _ = await self.confirmAction(id) } } else { startExpiryWatch() }
      }
    } onCancel: {
      Task { @MainActor [weak self] in self?.cancelWait(id) }
    }
  }

  /// Abbruch während des Wartens: Karte weg, nichts wird ausgeführt.
  func cancelWait(_ id: String) {
    guard let c = confirmations.waiters.removeValue(forKey: id) else { return }
    pending.removeAll { $0.confirmation.id == id }
    confirmations.auto.remove(id)
    confirmations.cardThread[id] = nil
    c.resume(returning: Self.decisionFailure(code: "CANCELLED", error: "Abgebrochen, bevor der Nutzer entschieden hat. Nichts wurde ausgeführt."))
    emit(.stateChanged)
  }

  func isExpired(_ c: PendingConfirmation) -> Bool {
    guard let at = c.expiresAt, let limit = LocalTime.parse(at) else { return false }
    return clock.now() >= limit
  }

  /// Entfernt abgelaufene Karten; eine wartende Schleife bekommt „nicht mehr gültig“, ausgeführt wird nichts.
  func expireConfirmations() {
    let gone = pending.filter { isExpired($0.confirmation) }
    guard !gone.isEmpty else { return }
    let ids = Set(gone.map(\.confirmation.id))
    pending.removeAll { ids.contains($0.confirmation.id) }
    for id in ids {
      telegramReadRuns[id] = nil
      confirmations.auto.remove(id)
      confirmations.cardThread[id] = nil
      confirmations.waiters.removeValue(forKey: id)?
        .resume(returning: Self.decisionFailure(code: "EXPIRED", error: Self.expiredText))
    }
    emit(.stateChanged)
  }

  /// Prüft alle 15 Sekunden auf Ablauf, solange eine Schleife wartet.
  private func startExpiryWatch() {
    guard confirmations.watcher == nil else { return }
    confirmations.watcher = Task { @MainActor [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 15_000_000_000)
        guard let self else { return }
        self.expireConfirmations()
        if self.confirmations.waiters.isEmpty { self.confirmations.watcher = nil; return }
      }
    }
  }

  public func confirmAction(_ id: String, rememberForChat: Bool) async -> ToolResult<Empty> {
    if rememberForChat, let c = pending.first(where: { $0.confirmation.id == id })?.confirmation,
       c.canRemember, !isExpired(c) {
      confirmations.remembered[confirmations.cardThread[c.id] ?? ChatThreadRepository.mainId, default: []].insert(c.tool)
    }
    return await confirmAction(id)
  }

  /// Nach dem Zug: Zeilen, die während einer wartenden Karte entstanden, jetzt speichern.
  func flushHeldMessages() {
    confirmations.holdMessages = false
    let held = confirmations.held
    confirmations.held = []
    for h in held { appendMessages(h.messages, thread: h.thread) }
  }
}

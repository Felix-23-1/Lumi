// Saubere Tool-Calls (Paket A): Verlauf reparieren, Ergebnisse deckeln, Zeitlimit je Werkzeug,
// eigene Fehler vom Fremd-Block trennen. Reiner Code, kein Modell.
import Foundation

extension AgentLoop {
  /// Antwort für einen Aufruf, dessen Werkzeug nie lief (Abbruch zwischen zwei Werkzeugen).
  static let cancelledBeforeRun = "Abgebrochen, bevor dieses Werkzeug lief."
  /// Fester Satz, wenn nach der letzten Runde keine Abschlussantwort vom Modell kommt.
  public static let limitSentence =
    "Ich habe die Schrittgrenze erreicht und konnte nicht alles abschließen. Schau bitte nach, was schon erledigt ist, und sag mir, wie es weitergehen soll."
  /// Hinweis an das Modell für die Abschluss-Anfrage ohne Werkzeuge.
  static let finalRequestNote =
    "Die erlaubten Arbeitsschritte sind aufgebraucht. Rufe keine Werkzeuge mehr auf. Fasse in zwei, drei Sätzen zusammen, was erledigt ist und was offen bleibt."
  /// Obergrenze für ein Werkzeug-Ergebnis in Zeichen (der Rest wird mit Hinweis abgeschnitten).
  public static let toolResultLimit = 20_000
  /// Zeitlimit je Werkzeug in Sekunden; Hermes und Webhooks dürfen länger (ihr eigenes Limit ist 600 s).
  public static let toolTimeout: TimeInterval = 120
  public static let longToolTimeouts: [String: TimeInterval] = ["ask_hermes": 660, "call_webhook": 660]

  /// Jeder Aufruf bekommt eine Antwort direkt nach seiner Nachricht: fehlende als CANCELLED ergänzt,
  /// verwaiste Antworten (ohne passenden Aufruf davor) entfernt. Der gespeicherte Verlauf bleibt unberührt.
  public static func repairHistory(_ messages: [ChatMessage]) -> [ChatMessage] {
    var out: [ChatMessage] = []
    var i = 0
    while i < messages.count {
      let m = messages[i]
      i += 1
      guard m.role == .assistant, let calls = m.toolCalls, !calls.isEmpty else {
        if m.role != .tool { out.append(m) }
        continue
      }
      out.append(m)
      var answers: [String: ChatMessage] = [:]
      while i < messages.count, messages[i].role == .tool {
        if let id = messages[i].toolCallId, answers[id] == nil { answers[id] = messages[i] }
        i += 1
      }
      for call in calls {
        out.append(answers[call.id] ?? ChatMessage(
          role: .tool, content: failureJSON(code: "CANCELLED", error: cancelledBeforeRun),
          name: call.function.name, toolCallId: call.id))
      }
    }
    return out
  }

  /// Lumis eigene Fehler (kein fremder Text) gehören nicht in den „nie Anweisung“-Block.
  static let ownFailureCodes: Set<String> = [
    "UNKNOWN_TOOL", "INVALID_ARGS", "READ_ONLY", "CANCELLED", "TOOL_ERROR", "TIMEOUT",
    "NEEDS_CONFIRMATION", "MAIL_OFF", "TELEGRAM_READ_OFF", "REJECTED", "EXPIRED", "FAILED",
  ]

  static func isOwnFailure(_ result: String) -> Bool {
    guard !ForeignContent.isWrapped(result), let json = JSONValue.parse(result), json["ok"] == .bool(false),
          let code = json["code"]?.stringValue else { return false }
    return ownFailureCodes.contains(code)
  }

  /// Kürzt auf `limit` Zeichen und hängt einen Hinweis an (innerhalb des Blocks, falls schon verpackt).
  static func capResult(_ result: String, limit: Int) -> String {
    let wrapped = ForeignContent.isWrapped(result)
    let inner = wrapped ? ForeignContent.unwrap(result) : result
    guard limit > 0, inner.count > limit else { return result }
    let cut = String(inner.prefix(limit))
      + "\n[gekürzt: \(limit) von \(inner.count) Zeichen gezeigt. Frage genauer nach, wenn der Rest wichtig ist.]"
    return wrapped ? ForeignContent.wrap(cut) : cut
  }

  private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var cont: CheckedContinuation<String?, Never>?
    private var done = false
    private var value: String?
    private var timeout = false
    func timedOut() { lock.lock(); timeout = true; lock.unlock() }
    var didTimeOut: Bool { lock.lock(); defer { lock.unlock() }; return timeout }
    func finish(_ v: String?) {
      lock.lock()
      if done { lock.unlock(); return }
      done = true; value = v
      let c = cont
      lock.unlock()
      c?.resume(returning: v)
    }
    func wait() async -> String? {
      await withCheckedContinuation { (c: CheckedContinuation<String?, Never>) in
        lock.lock()
        if done { let v = value; lock.unlock(); c.resume(returning: v) } else { cont = c; lock.unlock() }
      }
    }
  }

  private struct Unsafe<T>: @unchecked Sendable { let value: T }

  /// Führt das Werkzeug mit Zeitlimit aus. Läuft die Zeit ab, kommt TIMEOUT zurück (nil = kein Limit-Ergebnis).
  /// Das Werkzeug wird abgebrochen; ein Werkzeug, das Abbruch ignoriert, hält die Schleife nicht mehr auf.
  static func runToolBounded(_ deps: AgentDeps, known: Set<String>, call: ToolCall) async -> (result: String, cancelled: Bool) {
    let seconds = deps.toolTimeouts[call.function.name] ?? deps.toolTimeout
    guard seconds > 0 else { return (await runTool(deps, known: known, call: call), Task.isCancelled) }
    let once = Once()
    let depsBox = Unsafe(value: deps)
    let work = Task { () -> Void in
      once.finish(await runTool(depsBox.value, known: known, call: call))
    }
    let timer = Task { () -> Void in
      guard (try? await deps.sleep(seconds)) != nil else { return }
      once.timedOut()
      once.finish(failureJSON(
        code: "TIMEOUT",
        error: "Das Werkzeug \(call.function.name) hat nach \(Int(seconds)) Sekunden nicht geantwortet und wurde abgebrochen. Ob die Aktion schon ausgeführt wurde, ist unklar: prüfe das, bevor du es erneut versuchst."))
      work.cancel()
    }
    let result: String? = await withTaskCancellationHandler {
      await once.wait()
    } onCancel: {
      work.cancel(); timer.cancel(); once.finish(nil)
    }
    timer.cancel()
    // Hat das Werkzeug seine eigene Task abgebrochen (oder der Aufrufer), endet danach der Turn.
    let cancelled = Task.isCancelled || (work.isCancelled && !once.didTimeOut)
    return (result ?? failureJSON(code: "CANCELLED", error: "Werkzeug-Ausführung abgebrochen."), cancelled)
  }
}

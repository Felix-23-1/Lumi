// Fehlerzeile im Hermes-Chat: welche Zeilen Hermes-Fehler sind, „Nochmal senden“ (derselbe Auftrag über denselben Weg, ohne die
// Nachricht des Nutzers noch einmal zu speichern) und „Verbindung prüfen“. Nichts aus Hermes-Antworten wird ausgeführt.
import Foundation

extension HermesChatRules {
  /// Die Sätze, die ein fehlgeschlagener Hermes-Auftrag als Zeile im Chat hinterlässt (siehe `performHermes`, Ablehnen, Notaus).
  static let failureTexts: Set<String> = [
    "Hermes ist nicht erreichbar.", "Hermes lehnt den Schlüssel ab.", "Hermes hat nicht innerhalb von 10 Minuten geantwortet.",
    "Hermes hat keine lesbare Antwort geschickt.", "Hermes-Auftrag fehlgeschlagen.", "Die Hermes-Adresse ist ungültig.",
    "Für Hermes ist kein Schlüssel hinterlegt.", "Nicht gesendet.", "Abgebrochen.",
    // Adressregeln (WebhookRules.problem)
    "Die Adresse ist ungültig.", "Nur https-Adressen sind erlaubt.", "Die Adresse darf keine Zugangsdaten enthalten.",
    "http ist nur im Heimnetz, über Tailscale oder für localhost erlaubt, sonst nur https.",
    "Im Nur-lokal-Modus sind nur Ziele auf localhost, im Heimnetz oder über Tailscale erlaubt.",
  ]

  /// Text der Fehlerzeile, wenn `text` ein Hermes-Fehler ist (auch mit „Nicht möglich: “ davor, wie nach einer bestätigten Karte); sonst nil.
  public static func failureLine(_ text: String) -> String? {
    var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.hasPrefix("Nicht möglich: ") { t = String(t.dropFirst("Nicht möglich: ".count)) }
    if failureTexts.contains(t) || (t.hasPrefix("Hermes antwortete mit Status ") && t.hasSuffix(".")) { return t }
    return nil
  }
}

/// Ergebnis von „Verbindung prüfen“.
public enum HermesCheckResult: Equatable, Sendable {
  case ok
  case failed(String)
  case notSetUp
}

extension CoreServices {
  /// Kurzer Auftrag an Hermes als Verbindungsprobe (Einstellungen › Testen und „Verbindung prüfen“ im Chat). Protokoll bleibt.
  func hermesProbe() async -> WebhookOutcome {
    let out = await performHermes(task: "Antworte nur mit: OK")
    audit(actor: AuditActor.user, tool: "test_hermes", confirmed: true, ok: out.ok, summary: "Hermes getestet")
    return out
  }

  /// Der letzte Auftrag des Chats darf noch einmal gesendet werden: zuletzt steht ein Hermes-Fehler, nichts läuft, keine Karte wartet.
  func canResendHermes(_ thread: String) -> (task: String, ok: Bool) {
    let msgs = (try? store.messages.list(limit: 20, thread: thread)) ?? []
    guard let last = msgs.last, last.role == .assistant, let c = last.content, HermesChatRules.failureLine(c) != nil,
          let user = msgs.last(where: { $0.role == .user })?.content?.trimmedText, !user.isEmpty else { return ("", false) }
    let waiting = pending.contains { confirmations.cardThread[$0.confirmation.id] == thread }
    let isTask = isHermesChat(thread) ? HermesChatRules.lumiText(user) == nil : HermesChatRules.hermesTask(user) != nil
    return (user, isTask && !waiting && !chatRuntime.hermesBusy.contains(thread))
  }

  /// „Nochmal senden“: derselbe Auftrag noch einmal, über denselben Weg (Rückfrage, Limit, Notaus, Protokoll). Leer = nichts zu senden.
  func hermesResend(onPartial: (@MainActor (String) -> Void)?) async throws -> [ChatMessage] {
    try requireNotStopped()
    let (task, ok) = canResendHermes(chatRuntime.activeThread)
    guard ok else { return [] }
    return await hermesCommand(task, onPartial: onPartial, resend: true) ?? []
  }
}

public extension TabyServices {
  /// „Nochmal senden“ im Chat. Ohne Kern (Vorschau) passiert nichts.
  func hermesResend(onPartial: @escaping @MainActor (String) -> Void) async throws -> [ChatMessage] {
    guard let core = self as? CoreServices else { return [] }
    return try await core.hermesResend(onPartial: onPartial)
  }

  /// „Verbindung prüfen“ im Chat: nicht eingerichtet (keine Adresse oder kein Schlüssel), sonst ein kurzer Auftrag wie „Testen“ in den Einstellungen.
  func checkHermes() async -> HermesCheckResult {
    guard let core = self as? CoreServices else { return .failed("Hier nicht verfügbar.") }
    if (try? core.requireNotStopped()) == nil { return .failed(ToolRegistry.lockedMessage) }
    guard !core.settings.connections.hermesApiURL.trimmedText.isEmpty, core.connectionSecret(HermesAPI.keychainAccount).hasKey() else { return .notSetUp }
    let out = await core.hermesProbe()
    return out.ok ? .ok : .failed(out.error ?? "Fehlgeschlagen.")
  }
}

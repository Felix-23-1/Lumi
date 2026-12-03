// Sicherheits-PIN für Telegram. Mit der PIN in der Nachricht darf Lumi in genau diesem einen Turn auch senden und
// anlegen, ohne Bestätigung am Mac. Die PIN liegt nur als gesalzener Hash im Schlüsselbund (`telegram-pin`), steht nie
// in Einstellungen, Protokoll, Verlauf oder beim Modell und wird mit der Nachricht aus dem Chat gelöscht.
import CryptoKit
import Foundation

enum TelegramPin {
  static let account = "telegram-pin"
  /// Genau diese Werkzeuge dürfen mit PIN ohne Bestätigung am Mac laufen (Senden und Anlegen). Löschen, Verschieben,
  /// Kurzbefehle, Webhooks, Mods, MCP-Schreibzugriffe und die Geheimnis-Suche bleiben immer beim Mac.
  static let pinUnlockable: Set<String> = ["send_message", "send_mail", "save_vault_note", "remember_fact", "create_apple_note", "ask_hermes"]
  static let maxFails = 3
  static let window: TimeInterval = 15 * 60
  static let lockFor: TimeInterval = 15 * 60
  static let rounds = 10_000

  static func isValid(_ pin: String) -> Bool { (4...8).contains(pin.count) && pin.allSatisfy { $0.isASCII && $0.isNumber } }

  private static func digest(_ pin: String, salt: [UInt8]) -> [UInt8] {
    var h = Array(SHA256.hash(data: salt + Array(pin.utf8)))
    for _ in 1..<rounds { h = Array(SHA256.hash(data: salt + h)) }
    return h
  }

  private static func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined() }

  /// "v1$<Salz>$<Hash>", mit frischem Salz je Aufruf.
  static func make(_ pin: String) -> String {
    let salt = (0..<16).map { _ in UInt8.random(in: 0...255) }
    return "v1$\(hex(salt))$\(hex(digest(pin, salt: salt)))"
  }

  static func verify(_ pin: String, stored: String) -> Bool {
    let p = stored.split(separator: "$", omittingEmptySubsequences: false).map(String.init)
    guard p.count == 3, p[0] == "v1", p[1].count % 2 == 0 else { return false }
    let salt = stride(from: 0, to: p[1].count, by: 2).compactMap { i -> UInt8? in
      let s = p[1].index(p[1].startIndex, offsetBy: i)
      return UInt8(p[1][s..<p[1].index(s, offsetBy: 2)], radix: 16)
    }
    return !salt.isEmpty && hex(digest(pin, salt: salt)) == p[2]
  }

  struct Parsed: Equatable {
    var pin: String
    var rest: String
    /// „PIN 1234 …“ (eindeutig) statt nur „1234 …“.
    var keyword: Bool
  }

  private static let keywordForm = try! NSRegularExpression(pattern: #"^\s*pin\s*[:=]?\s*(\d{4,8})(?!\d)[\s,:;.\-]*(.*)$"#,
                                                            options: [.caseInsensitive, .dotMatchesLineSeparators])
  private static let bareForm = try! NSRegularExpression(pattern: #"^\s*(\d{4,8})(?=[\s,:;.\-]|$)[\s,:;.\-]*(.*)$"#,
                                                         options: [.dotMatchesLineSeparators])

  /// Die PIN steht ganz vorn: „PIN 1234 …“ oder „1234 …“.
  static func extract(_ text: String) -> Parsed? {
    let ns = text as NSString
    let full = NSRange(location: 0, length: ns.length)
    for (re, keyword) in [(keywordForm, true), (bareForm, false)] {
      if let m = re.firstMatch(in: text, range: full) {
        return Parsed(pin: ns.substring(with: m.range(at: 1)), rest: ns.substring(with: m.range(at: 2)).trimmedText, keyword: keyword)
      }
    }
    return nil
  }
}

struct TelegramPinGate {
  var text: String
  var unlocked: Bool
  /// Die Nachricht trug eine PIN (gültig oder nicht) und wurde bereinigt.
  var stripped: Bool
}

extension CoreServices {
  private var telegramPinHash: String? {
    let h = ((try? connectionSecret(TelegramPin.account).get()) ?? nil)?.trimmedText
    return (h?.isEmpty ?? true) ? nil : h
  }

  var telegramPinActive: Bool { settings.connections.telegramPinEnabled && telegramPinHash != nil }

  /// Prüft die PIN am Anfang einer Nachricht, entfernt sie, löscht die Nachricht im Chat und zählt Fehlversuche.
  /// Eine falsche „nackte“ Zahl (z. B. „1500 Euro Miete“) bleibt im Text und wird nicht gelöscht, zählt aber als Versuch.
  func telegramPinGate(chat: String, text: String, messageId: Int?) async -> TelegramPinGate {
    guard let stored = telegramPinHash, settings.connections.telegramPinEnabled, let p = TelegramPin.extract(text) else {
      return TelegramPinGate(text: text, unlocked: false, stripped: false)
    }
    let now = clock.now()
    let locked = telegramPinLockedUntil.map { $0 > now } ?? false
    let matches = TelegramPin.verify(p.pin, stored: stored)
    if !locked {
      if matches {
        telegramPinFails = []
      } else {
        telegramPinFails = telegramPinFails.filter { now.timeIntervalSince($0) < TelegramPin.window } + [now]
        if telegramPinFails.count >= TelegramPin.maxFails {
          telegramPinFails = []
          telegramPinLockedUntil = now.addingTimeInterval(TelegramPin.lockFor)
          audit(actor: AuditActor.telegram, tool: "telegram_pin_locked", confirmed: false, ok: false,
                summary: "Telegram-PIN nach 3 falschen Eingaben für 15 Minuten gesperrt")
          emit(.flash(TabyNotification(title: "Telegram-PIN gesperrt",
                                       body: "Dreimal falsche PIN in 15 Minuten. Die PIN ist für 15 Minuten aus.")))
        }
      }
    }
    guard p.keyword || matches else { return TelegramPinGate(text: text, unlocked: false, stripped: false) }
    if let id = messageId { await deleteTelegramMessage(chat: chat, messageId: id) }
    let unlocked = matches && !locked && settings.connections.telegramAccess != .captureOnly
    return TelegramPinGate(text: p.rest, unlocked: unlocked, stripped: true)
  }

  /// Löscht die Nachricht mit der PIN im Chat; scheitert das, gibt es einmal einen Hinweis in der Insel.
  private func deleteTelegramMessage(chat: String, messageId: Int) async {
    let id: JSONValue = Int(chat).map { .int($0) } ?? .string(chat)
    let r = await telegramCall("deleteMessage", ["chat_id": id, "message_id": .int(messageId)])
    guard !r.ok, !telegramPinDeleteWarned else { return }
    telegramPinDeleteWarned = true
    emit(.flash(TabyNotification(title: "Telegram-Nachricht nicht gelöscht",
                                 body: "Die Nachricht mit der PIN konnte nicht gelöscht werden. Lösche sie bitte selbst in Telegram.")))
  }

  /// Ein PIN-freigegebenes Werkzeug läuft über denselben Weg wie eine Bestätigung (gleiche Prüfungen, gleiche Ausführung),
  /// nur ohne auf den Klick am Mac zu warten. Im Protokoll steht, dass die PIN es freigegeben hat (nie die PIN).
  func runPinUnlocked(_ name: String, _ argumentsJSON: String) async -> JSONValue {
    let before = Set(pending.map(\.confirmation.id))
    let asked = await requestConfirmation(name: name, argumentsJSON: argumentsJSON)
    guard let card = pending.first(where: { !before.contains($0.confirmation.id) }) else { return asked }
    let r = await confirmAction(card.confirmation.id)
    audit(actor: AuditActor.telegram, tool: "telegram_pin_action", confirmed: true, ok: r.isOk,
          summary: "Mit PIN ohne Bestätigung am Mac: \(card.confirmation.summary)")
    if r.isOk { return .object(["ok": true, "summary": .string("Erledigt: \(card.confirmation.summary)")]) }
    return ToolJSON.failure(code: "ERROR", error: r.errorMessage ?? "Nicht möglich.")
  }

  // MARK: Für die Einstellungsseite

  func storeTelegramPin(_ pin: String) -> ToolResult<Empty> {
    guard TelegramPin.isValid(pin) else { return .failure(code: "INVALID", error: "Die PIN braucht 4 bis 8 Ziffern.") }
    do { try connectionSecret(TelegramPin.account).set(TelegramPin.make(pin)) } catch {
      return .failure(code: "KEYCHAIN", error: "Die PIN konnte nicht im Schlüsselbund gespeichert werden.")
    }
    telegramPinFails = []; telegramPinLockedUntil = nil
    return .ok(Empty())
  }

  func deleteTelegramPin() -> Bool {
    telegramPinFails = []; telegramPinLockedUntil = nil
    return (try? connectionSecret(TelegramPin.account).delete()) != nil
  }
}

public extension TabyServices {
  /// Sicherheits-PIN setzen oder ändern (4 bis 8 Ziffern). Nur der gesalzene Hash kommt in den Schlüsselbund.
  func setTelegramPin(_ pin: String) async -> ToolResult<Empty> {
    guard let core = self as? CoreServices else { return .failure(code: "UNAVAILABLE", error: "Hier nicht verfügbar.") }
    return core.storeTelegramPin(pin)
  }
  func removeTelegramPin() async -> Bool {
    guard let core = self as? CoreServices else { return false }
    return core.deleteTelegramPin()
  }
  func hasTelegramPin() async -> Bool {
    guard let core = self as? CoreServices else { return false }
    return core.connectionSecret(TelegramPin.account).hasKey()
  }
}

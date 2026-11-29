// Termin-Erinnerungen per Telegram: `lead` Minuten vor Beginn eines Termins mit Uhrzeit geht eine kurze Nachricht an die
// freigegebenen Chats. Das ist Code, kein Modell. Gesendete Termine (Kennung + Beginn) stehen in app_settings, damit ein
// Neustart nichts doppelt schickt. Läuft im 30-s-Takt (packageFourTick) und nur, solange der Mac wach ist.
import Foundation

enum TelegramReminderRules {
  static let sentKey = "telegramReminderSent"
  static let snoozeKey = "telegramReminderSnooze"
  static let lastKey = "telegramReminderLast"
  /// Ein Termin, der schon länger als 2 Minuten läuft (z. B. nach dem Aufwachen), bekommt keine Erinnerung mehr.
  static let grace: TimeInterval = 120
  /// Gesendete Schlüssel werden einen Tag nach dem Beginn vergessen.
  static let keep: TimeInterval = 86_400
  /// „Nochmal in 10 Min“ gilt für die letzte Erinnerung der letzten 3 Stunden.
  static let snoozeWindow: TimeInterval = 3 * 3600

  static func eventKey(_ e: CalendarEvent) -> String { "\(e.sourceId)|\(e.id)|\(e.start)" }

  static func linkLabel(_ url: URL) -> String {
    let h = url.host?.lowercased() ?? ""
    if h.contains("teams") { return "Teams-Link" }
    if h.contains("zoom") { return "Zoom-Link" }
    if h.contains("google") { return "Meet-Link" }
    if h.contains("webex") { return "Webex-Link" }
    return "Link"
  }

  /// „Kundentermin Müller · 11:45–12:30 · Teams-Link: https://…“ (ohne „In 15 Min:“).
  static func line(_ e: CalendarEvent) -> String {
    var parts = [e.title, e.end.map { "\(e.start.suffix(5))–\($0.suffix(5))" } ?? String(e.start.suffix(5))]
    if let url = MeetingLinks.find(in: [e.title, e.notes ?? ""].joined(separator: "\n")) {
      parts.append("\(linkLabel(url)): \(url.absoluteString)")
    }
    return parts.joined(separator: " · ")
  }

  static func message(line: String, minutes: Int) -> String { minutes <= 0 ? "Jetzt: \(line)" : "In \(minutes) Min: \(line)" }

  private static let filler: Set<String> = ["nochmal", "noch", "mal", "erinner", "erinnere", "erinnern", "mich", "mir", "uns", "bitte",
                                            "in", "ok", "okay", "snooze", "min", "minuten", "m", "später", "spaeter", "wieder", "gerne"]
  private static let trigger: Set<String> = ["nochmal", "erinner", "erinnere", "erinnern", "snooze"]
  private static let number = try! NSRegularExpression(pattern: #"(\d{1,3})\s*(?:minuten|min|m)?(?![\p{L}\d])"#)

  /// „nochmal in 10 Min“, „in 10 min erinnern“ … als ganze Nachricht. Alles andere (z. B. „erinner mich in 10 Min an Peter“) ist
  /// eine normale Chat-Nachricht. 1…180 Minuten.
  static func snoozeMinutes(_ text: String) -> Int? {
    let t = text.lowercased()
    guard t.count <= 60 else { return nil }
    let ns = t as NSString
    let hits = number.matches(in: t, range: NSRange(location: 0, length: ns.length))
    guard hits.count == 1, let n = Int(ns.substring(with: hits[0].range(at: 1))), (1...180).contains(n) else { return nil }
    let rest = ns.replacingCharacters(in: hits[0].range, with: " ")
    let words = rest.split { !$0.isLetter }.map(String.init)
    guard words.contains("in"), words.contains(where: trigger.contains), words.allSatisfy(filler.contains) else { return nil }
    return n
  }
}

private struct SnoozeEntry: Codable, Equatable { var chat: String; var line: String; var due: String }
private struct LastReminder: Codable, Equatable { var line: String; var at: String }

extension CoreServices {
  private func loadSetting<T: Decodable>(_ key: String, _ fallback: T) -> T {
    let rows = (try? store.db.query("SELECT value FROM app_settings WHERE key = ?", [.text(key)])) ?? []
    return rows.first.flatMap { try? JSONDecoder().decode(T.self, from: Data($0.text("value").utf8)) } ?? fallback
  }

  private func saveSetting<T: Encodable>(_ key: String, _ value: T) {
    guard let data = try? JSONEncoder().encode(value) else { return }
    _ = try? store.db.run("INSERT OR REPLACE INTO app_settings (key, value) VALUES (?, ?)",
                          [.text(key), .text(String(decoding: data, as: UTF8.self))])
  }

  private var telegramReminderChats: [String] {
    settings.connections.telegramAllowedChats.map(\.trimmedText).filter { !$0.isEmpty }
  }

  /// Im 30-s-Takt. `events` sind die Termine von heute aus dem Takt (kein eigener Abruf, kein eigener Timer).
  func telegramReminderTick(_ events: [CalendarEvent], _ s: TabySettings) async {
    guard telegramReady, s.connections.telegramReminders else { return }
    let chats = telegramReminderChats
    guard !chats.isEmpty else { return }
    let now = clock.now()
    let nowText = LocalTime.format(now)
    let lead = TimeInterval(min(max(s.connections.telegramReminderLead, 5), 120) * 60)

    var sent: [String: String] = loadSetting(TelegramReminderRules.sentKey, [:])
    let before = sent.count
    sent = sent.filter { _, start in
      LocalTime.parse(start).map { now.timeIntervalSince($0) < TelegramReminderRules.keep } ?? false
    }
    // Wie die Termin-Karte der Insel: an freien Tagen und Feiertagen still, wenn „ruhiger Arbeitskalender“ gilt.
    let quiet = s.freeDays.quietWorkCalendar && FreeDayRules.isFreeDay(settings: s, date: nowText)
    var due: [(line: String, minutes: Int)] = []
    for e in events.sorted(by: { $0.start < $1.start }) where !quiet && !e.allDay {
      guard let start = LocalTime.parse(e.start) else { continue }
      let until = start.timeIntervalSince(now)
      let key = TelegramReminderRules.eventKey(e)
      guard until <= lead, until >= -TelegramReminderRules.grace, sent[key] == nil else { continue }
      sent[key] = e.start
      due.append((TelegramReminderRules.line(e), max(0, Int((until / 60).rounded(.up)))))
    }
    // Vor dem Senden speichern: ein zweiter Takt oder ein Neustart mitten im Senden schickt nichts doppelt.
    if sent.count != before || !due.isEmpty { saveSetting(TelegramReminderRules.sentKey, sent) }
    for d in due { await broadcastReminder(TelegramReminderRules.message(line: d.line, minutes: d.minutes), line: d.line, to: chats) }

    var snoozed: [SnoozeEntry] = loadSetting(TelegramReminderRules.snoozeKey, [])
    let ready = snoozed.filter { $0.due <= nowText && chats.contains($0.chat) }
    guard !ready.isEmpty else { return }
    snoozed.removeAll { e in ready.contains(e) || e.due <= nowText }
    saveSetting(TelegramReminderRules.snoozeKey, snoozed)
    for e in ready { await broadcastReminder("Nochmal zur Erinnerung: \(e.line)", line: e.line, to: [e.chat]) }
  }

  private func broadcastReminder(_ text: String, line: String, to chats: [String]) async {
    var last: [String: LastReminder] = loadSetting(TelegramReminderRules.lastKey, [:])
    for c in chats { last[c] = LastReminder(line: line, at: LocalTime.format(clock.now())) }
    saveSetting(TelegramReminderRules.lastKey, last)
    audit(actor: AuditActor.telegram, tool: "telegram_reminder", confirmed: false, ok: true, summary: "Termin-Erinnerung gesendet")
    for c in chats { if let err = await telegramSend(chat: c, text: text) { telegramError = err } }
  }

  /// „Nochmal in N Min“ als Antwort auf eine Erinnerung: im Code erledigt, ohne Modell. nil = keine Erinnerung zum Verschieben.
  func telegramSnooze(chat: String, text: String) -> String? {
    guard settings.connections.telegramReminders, let n = TelegramReminderRules.snoozeMinutes(text) else { return nil }
    let last: [String: LastReminder] = loadSetting(TelegramReminderRules.lastKey, [:])
    let now = clock.now()
    guard let r = last[chat], let at = LocalTime.parse(r.at), now.timeIntervalSince(at) <= TelegramReminderRules.snoozeWindow else { return nil }
    var snoozed: [SnoozeEntry] = loadSetting(TelegramReminderRules.snoozeKey, [])
    snoozed.removeAll { $0.chat == chat && $0.line == r.line }
    snoozed.append(SnoozeEntry(chat: chat, line: r.line, due: LocalTime.format(now.addingTimeInterval(TimeInterval(n * 60)))))
    saveSetting(TelegramReminderRules.snoozeKey, snoozed)
    return "Okay, ich erinnere dich in \(n) Min nochmal."
  }
}

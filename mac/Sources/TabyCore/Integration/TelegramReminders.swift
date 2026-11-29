// Termin-Erinnerungen per Telegram: `lead` Minuten vor Beginn eines Termins mit Uhrzeit geht eine kurze Nachricht an die
// freigegebenen Chats. Das ist Code, kein Modell. Gesendete Termine (Kennung + Beginn) stehen in app_settings, damit ein
// Neustart nichts doppelt schickt. Läuft im 30-s-Takt (packageFourTick), solange der Mac wach ist; mit eigenem Relay-Server
// (RelayClient.swift) sendet stattdessen das Relay, auch wenn der Mac schläft. Gescheitertes Senden: bis zu 3 Versuche.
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

  static let attemptsKey = "telegramReminderAttempts"
  /// Senden gescheitert: nach 30 s, 2 Min und 5 Min nochmal, höchstens 3 Versuche (solange der Termin nicht begonnen hat).
  static let retryDelays: [TimeInterval] = [30, 120, 300]
  static let maxTries = 3

  static func eventKey(_ e: CalendarEvent) -> String { "\(e.sourceId)|\(e.id)|\(e.start)" }

  /// Lokale Zeit mit Sekunden ("yyyy-MM-ddTHH:mm:ss"), für die Wartezeit zwischen Versuchen.
  static func secondsText(_ d: Date) -> String { LocalTime.format(d) + String(format: ":%02d", Calendar.current.component(.second, from: d)) }

  static func lead(_ s: TabySettings) -> TimeInterval { TimeInterval(min(max(s.connections.telegramReminderLead, 5), 120) * 60) }

  /// Ganztägig, abgelehnt, oder (bei „ruhiger Arbeitskalender“) an einem freien Tag: keine Erinnerung.
  static func skips(_ e: CalendarEvent, _ s: TabySettings) -> Bool {
    e.allDay || e.declined == true || (s.freeDays.quietWorkCalendar && FreeDayRules.isFreeDay(settings: s, date: e.start))
  }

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

struct ReminderAttempt: Codable, Equatable { var tries: Int; var next: String; var start: String; var chats: [String] }
private struct SnoozeEntry: Codable, Equatable { var chat: String; var line: String; var due: String }
private struct LastReminder: Codable, Equatable { var line: String; var at: String }

extension CoreServices {
  func loadSetting<T: Decodable>(_ key: String, _ fallback: T) -> T {
    let rows = (try? store.db.query("SELECT value FROM app_settings WHERE key = ?", [.text(key)])) ?? []
    return rows.first.flatMap { try? JSONDecoder().decode(T.self, from: Data($0.text("value").utf8)) } ?? fallback
  }

  func saveSetting<T: Encodable>(_ key: String, _ value: T) {
    guard let data = try? JSONEncoder().encode(value) else { return }
    _ = try? store.db.run("INSERT OR REPLACE INTO app_settings (key, value) VALUES (?, ?)",
                          [.text(key), .text(String(decoding: data, as: UTF8.self))])
  }

  var telegramReminderChats: [String] {
    settings.connections.telegramAllowedChats.map(\.trimmedText).filter { !$0.isEmpty }
  }

  /// Im 30-s-Takt. `events` sind die Termine der nächsten Tage aus dem Takt (`reminderWindowEvents`), damit auch ein
  /// Termin kurz nach Mitternacht rechtzeitig kommt. Mit gesundem Relay sendet der Server, Lumi nicht.
  func telegramReminderTick(_ events: [CalendarEvent], _ s: TabySettings) async {
    guard telegramReady else { return }
    if relayConfigured(s) {
      await relaySync(events, s)
      if relayHealthy { return }
    }
    guard s.connections.telegramReminders else { return }
    let chats = telegramReminderChats
    guard !chats.isEmpty else { return }
    let now = clock.now()
    let nowText = LocalTime.format(now)
    let lead = TelegramReminderRules.lead(s)

    var sent = prunedSent(now)
    var attempts: [String: ReminderAttempt] = loadSetting(TelegramReminderRules.attemptsKey, [:])
    // Versuche bleiben bis nach der Kulanzzeit: ein begonnener Termin zählt sonst wieder als „noch nie versucht“.
    attempts = attempts.filter { sent[$0.key] == nil && LocalTime.parse($0.value.start).map { now.timeIntervalSince($0) <= TelegramReminderRules.grace } ?? false }
    var due: [(key: String, start: String, line: String, chats: [String])] = []
    for e in events.sorted(by: { $0.start < $1.start }) where !TelegramReminderRules.skips(e, s) {
      guard let start = LocalTime.parse(e.start) else { continue }
      let until = start.timeIntervalSince(now)
      let key = TelegramReminderRules.eventKey(e)
      guard until <= lead, sent[key] == nil else { continue }
      let tried = attempts[key]
      if let tried {
        // Nochmal versuchen nur, solange der Termin noch nicht begonnen hat, und erst nach der Wartezeit.
        guard until > 0, LocalTime.parse(tried.next).map({ $0 <= now }) ?? true else { continue }
      } else {
        guard until >= -TelegramReminderRules.grace else { continue }
      }
      let tries = (tried?.tries ?? 0) + 1
      let wait = TelegramReminderRules.retryDelays[min(tries - 1, TelegramReminderRules.retryDelays.count - 1)]
      let to = tried?.chats ?? chats
      attempts[key] = ReminderAttempt(tries: tries, next: TelegramReminderRules.secondsText(now.addingTimeInterval(wait)),
                                      start: e.start, chats: to)
      due.append((key, e.start, TelegramReminderRules.line(e), to))
    }
    // Den Versuch vor dem Senden speichern: ein zweiter Takt oder ein Neustart mitten im Senden schickt nichts doppelt.
    saveSetting(TelegramReminderRules.sentKey, sent)
    saveSetting(TelegramReminderRules.attemptsKey, attempts)
    for d in due {
      let minutes = LocalTime.parse(d.start).map { max(0, Int(($0.timeIntervalSince(clock.now()) / 60).rounded(.up))) } ?? 0
      let failed = await broadcastReminder(TelegramReminderRules.message(line: d.line, minutes: minutes), line: d.line, to: d.chats)
      sent = loadSetting(TelegramReminderRules.sentKey, sent)
      attempts = loadSetting(TelegramReminderRules.attemptsKey, attempts)
      // Erst nach Erfolg (oder nach dem letzten Versuch) gilt die Erinnerung als gesendet.
      if failed.isEmpty || (attempts[d.key]?.tries ?? TelegramReminderRules.maxTries) >= TelegramReminderRules.maxTries {
        sent[d.key] = d.start
        attempts[d.key] = nil
      } else {
        attempts[d.key]?.chats = failed
      }
      saveSetting(TelegramReminderRules.sentKey, sent)
      saveSetting(TelegramReminderRules.attemptsKey, attempts)
    }

    var snoozed: [SnoozeEntry] = loadSetting(TelegramReminderRules.snoozeKey, [])
    let ready = snoozed.filter { $0.due <= nowText && chats.contains($0.chat) }
    guard !ready.isEmpty else { return }
    snoozed.removeAll { e in ready.contains(e) || e.due <= nowText }
    saveSetting(TelegramReminderRules.snoozeKey, snoozed)
    for e in ready { _ = await broadcastReminder("Nochmal zur Erinnerung: \(e.line)", line: e.line, to: [e.chat]) }
  }

  /// Gesendete Schlüssel ohne die abgelaufenen (ein Tag nach Beginn).
  func prunedSent(_ now: Date) -> [String: String] {
    let sent: [String: String] = loadSetting(TelegramReminderRules.sentKey, [:])
    return sent.filter { _, start in LocalTime.parse(start).map { now.timeIntervalSince($0) < TelegramReminderRules.keep } ?? false }
  }

  /// Vom Relay schon gesendete Schlüssel übernehmen: fällt Lumi auf eigenes Senden zurück, kommt nichts doppelt.
  func mergeSentReminders(_ keys: [String]) {
    guard !keys.isEmpty else { return }
    var sent: [String: String] = loadSetting(TelegramReminderRules.sentKey, [:])
    let before = sent
    for k in keys where !k.contains("#") {
      if let start = k.split(separator: "|").last.map(String.init), LocalTime.parse(start) != nil { sent[k] = start }
    }
    if sent != before { saveSetting(TelegramReminderRules.sentKey, sent) }
  }

  /// Rückgabe: die Chats, an die das Senden scheiterte.
  private func broadcastReminder(_ text: String, line: String, to chats: [String]) async -> [String] {
    var last: [String: LastReminder] = loadSetting(TelegramReminderRules.lastKey, [:])
    for c in chats { last[c] = LastReminder(line: line, at: LocalTime.format(clock.now())) }
    saveSetting(TelegramReminderRules.lastKey, last)
    var failed: [String] = []
    for c in chats {
      if let err = await telegramSend(chat: c, text: text) { telegramError = err; failed.append(c) }
    }
    audit(actor: AuditActor.telegram, tool: "telegram_reminder", confirmed: false, ok: failed.isEmpty,
          summary: failed.isEmpty ? "Termin-Erinnerung gesendet" : "Termin-Erinnerung nicht gesendet (\(failed.count) Chat(s))")
    return failed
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

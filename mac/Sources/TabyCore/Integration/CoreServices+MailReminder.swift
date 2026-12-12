// Erinnerung an ungelesene Mails: Lumi meldet sich alle 2 Stunden, solange Mails offen sind.
// Die Notch bietet dazu „Mails ansehen“, „Mit Lumi durchgehen“ und „Später“ an.
import Foundation

extension CoreServices {
  /// Prompt für „Mit Lumi durchgehen“ (Chat).
  public static let mailReviewPrompt =
    "Ich habe ungelesene Mails. Geh sie mit mir durch: nenne die wichtigsten zuerst, sag kurz worum es geht "
    + "und frag mich bei jeder, ob ich antworten, eine Aufgabe daraus machen oder sie archivieren will."

  /// Wird im 30-s-Takt aufgerufen. Die erste Sichtung ungelesener Mails startet nur die Uhr
  /// (das Briefing nennt sie ohnehin); danach kommt alle 2 Stunden eine Erinnerung, solange Mails offen sind.
  func mailReminderTick(flush: Bool = true) {
    let s = settings
    guard s.mailEnabled, s.mailReminder, let overview = mailCache else {
      mailReminderLastAt = nil  // Mail oder Erinnerung aus: beim nächsten Mal wieder bei null anfangen
      return
    }
    // Abruffehler sagen nichts über die Mails aus: Uhr nicht zurücksetzen.
    guard overview.error == nil else { return }
    // Außerhalb der Arbeit zählen Arbeitsmails nicht (markierte nur, wenn `letUrgentThrough` aus ist).
    var unread = overview.unread
    if s.freeDays.muteWorkMail, FreeDayRules.isOffWork(settings: s, now: LocalTime.format(clock.now())) {
      unread -= overview.messages.filter {
        !$0.read && FreeDayRules.isWorkMail($0, free: s.freeDays) && !($0.flagged && s.freeDays.letUrgentThrough)
      }.count
    }
    guard unread > 0 else {
      mailReminderLastAt = nil  // nichts offen: beim nächsten Mal wieder bei null anfangen
      return
    }
    let now = clock.now()
    // Während Fokus oder Termin still: keine Karte, und die Uhr zählt nicht weiter (sie kommt im nächsten freien Takt).
    let focusRunning = ((try? store.focus.current()) ?? nil) != nil
    guard !SpeechGate.silenced(focusRunning: focusRunning, events: p4.todayEvents, now: LocalTime.format(now)) else { return }
    guard !suggestionBlocked(key: "", muteKey: "mail") else { return }
    guard let last = mailReminderLastAt else { mailReminderLastAt = now; return }
    guard now.timeIntervalSince(last) >= TimeInterval(s.mailReminderHours) * 3600 else { return }
    mailReminderLastAt = now
    let count = unread == 1 ? "1 ungelesene Mail" : "\(unread) ungelesene Mails"
    let line = MailTriage.briefingLine(overview) ?? count
    let note = TabyNotification(title: "Du hast \(count) offen", body: "\(line). Sollen wir sie durchgehen?", mailReminder: true)
    // Die Erinnerung wiederholt sich absichtlich (kein „schon gefragt“), lässt sich aber stumm schalten.
    suggest(Suggestion(kind: .importantMail, key: "mail:\(LocalTime.format(now))", muteKey: "mail",
                       createdAt: now, validUntil: now.addingTimeInterval(TimeInterval(s.mailReminderHours) * 3600)) { [weak self] in
      self?.emit(.flash(note))
    }, flush: flush)
  }
}

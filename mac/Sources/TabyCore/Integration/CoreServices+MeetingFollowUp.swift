// Erinnerung an offene Meeting-Notizen: Wurde „Meeting zusammenfassen“ begonnen, aber nicht abgeschlossen
// (Liste nicht entschieden, Zusammenfassung nicht übernommen oder verworfen), erinnert Lumi nach
// `meetingFollowUpMinutes` ohne Aktivität, höchstens zweimal. Reiner Code im Takt, kein Modell, kein eigener Timer.
// Weg ist sie, sobald das Meeting erledigt ist (`dismissMeeting`). Notaus sperrt sie.
import Foundation

struct MeetingNotesReminder: Equatable {
  /// Letzte Aktivität in der Sitzung (Beginn, Klick, Freitext) oder letzte Erinnerung.
  var since: Date
  var sent = 0
  /// Titel des Meetings (für den Text der Erinnerung, auch wenn die Karte inzwischen ein anderes Meeting zeigt).
  var title: String?
}

enum MeetingNotesReminderRules {
  static let maxReminders = 2

  static func due(_ f: MeetingNotesReminder, minutes: Int, now: Date) -> Bool {
    minutes > 0 && f.sent < maxReminders && now.timeIntervalSince(f.since) >= TimeInterval(minutes * 60)
  }
}

extension CoreServices {
  /// Die Sitzung läuft: Zeit seit der letzten Aktivität zählt neu (bereits gesendete Erinnerungen bleiben gezählt).
  public func meetingChatTouch(_ id: String) {
    var f = p4.meetingFollowUps[id] ?? MeetingNotesReminder(since: clock.now())
    f.since = clock.now()
    if p4.meeting?.id == id { f.title = p4.meeting?.title }
    p4.meetingFollowUps[id] = f
  }

  /// Jede offene Sitzung erinnert für sich; weg ist ein Eintrag nur, wenn sein eigenes Meeting erledigt ist
  /// (`dismissMeeting`, Notizen abgegeben, Chat gelöscht), nie weil eine andere Karte dazukam.
  func meetingFollowUpTick() {
    guard !p4.meetingFollowUps.isEmpty, (try? requireNotStopped()) != nil else { return }
    let s = settings
    let now = clock.now()
    let focusRunning = ((try? store.focus.current()) ?? nil) != nil
    guard !SpeechGate.silenced(focusRunning: focusRunning, events: p4.todayEvents, now: LocalTime.format(now)) else { return }
    for id in p4.meetingFollowUps.keys.sorted() {
      guard var f = p4.meetingFollowUps[id], MeetingNotesReminderRules.due(f, minutes: s.meetingFollowUpMinutes, now: now) else { continue }
      f.sent += 1
      f.since = now
      p4.meetingFollowUps[id] = f
      let title = f.title ?? store.chatThreads.meetingThread(key: id).flatMap { store.chatThreads.get($0)?.title.replacingOccurrences(of: "Meeting: ", with: "") }
      emit(.flash(TabyNotification(title: "Meeting-Notizen sind noch offen",
                                   body: "„\(title ?? "Termin")“: Aufgaben oder Zusammenfassung warten noch auf dich – du findest sie im Chat.",
                                   meetingNotesId: id)))
    }
  }
}

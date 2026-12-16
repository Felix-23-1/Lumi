// Erinnerung an offene Meeting-Notizen: Wurde „Meeting zusammenfassen“ begonnen, aber nicht abgeschlossen
// (Liste nicht entschieden, Zusammenfassung nicht übernommen oder verworfen), erinnert Lumi nach
// `meetingFollowUpMinutes` ohne Aktivität, höchstens zweimal. Reiner Code im Takt, kein Modell, kein eigener Timer.
// Weg ist sie, sobald das Meeting erledigt ist (`dismissMeeting`). Notaus sperrt sie.
import Foundation

struct MeetingNotesReminder: Equatable {
  /// Letzte Aktivität in der Sitzung (Beginn, Klick, Freitext) oder letzte Erinnerung.
  var since: Date
  var sent = 0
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
    p4.meetingFollowUps[id] = f
  }

  func meetingFollowUpTick() {
    guard !p4.meetingFollowUps.isEmpty else { return }
    // Karte weg (erledigt oder ersetzt): nichts mehr zu erinnern.
    guard let meeting = p4.meeting, p4.meetingFollowUps[meeting.id] != nil else { p4.meetingFollowUps = [:]; return }
    guard (try? requireNotStopped()) != nil else { return }
    let s = settings
    let now = clock.now()
    guard var f = p4.meetingFollowUps[meeting.id], MeetingNotesReminderRules.due(f, minutes: s.meetingFollowUpMinutes, now: now) else { return }
    let focusRunning = ((try? store.focus.current()) ?? nil) != nil
    guard !SpeechGate.silenced(focusRunning: focusRunning, events: p4.todayEvents, now: LocalTime.format(now)) else { return }
    f.sent += 1
    f.since = now
    p4.meetingFollowUps[meeting.id] = f
    emit(.flash(TabyNotification(title: "Meeting-Notizen sind noch offen",
                                 body: "„\(meeting.title)“: Aufgaben oder Zusammenfassung warten noch auf dich – du findest sie im Chat.")))
  }
}

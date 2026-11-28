// Lumi fragt von selbst nach: Ist eine Aufgabe überfällig, kommt in der Arbeitszeit eine Karte
// („Ich arbeite daran“ / „Erledigt“ / „In 10 Min“) – die älteste zuerst, nie dieselbe zweimal am Tag.
import Foundation

extension CoreServices {
  func overdueAskTick() {
    let s = settings
    guard s.overdueAsk else { return }
    let now = clock.now()
    let stamp = LocalTime.format(now)
    let today = LocalTime.formatDate(now)
    let window = AutoPlanner.window(s, date: today)
    if s.freeDays.noOverdueAsk, FreeDayRules.isOffWork(settings: s, now: stamp) { return }
    let hhmm = String(stamp.suffix(5))
    guard hhmm >= window.start, hhmm < window.end else { return }
    if let last = overdueAskLastAt, now.timeIntervalSince(last) < TimeInterval(s.overdueAskHours) * 3600 { return }
    let focusRunning = ((try? store.focus.current()) ?? nil) != nil
    guard !SpeechGate.silenced(focusRunning: focusRunning, events: p4.todayEvents, now: stamp) else { return }
    // shortcut: Merkliste nur im Speicher, nach einem Neustart kann dieselbe Aufgabe am selben Tag nochmal kommen.
    let candidates = ((try? store.tasks.list()) ?? [])
      .filter { !$0.done && overdueAskedOn[$0.id] != today }
      .compactMap { t -> (TabyTask, Int)? in
        guard let due = t.due, LocalTime.datePart(due) < today,
              let a = LocalTime.parse(LocalTime.datePart(due) + "T00:00"), let b = LocalTime.parse(today + "T00:00")
        else { return nil }
        return (t, Int(b.timeIntervalSince(a) / 86400 + 0.5))
      }
    guard let (task, days) = candidates.max(by: { $0.1 < $1.1 }) else { return }
    overdueAskLastAt = now
    overdueAskedOn[task.id] = today
    let since = days == 1 ? "seit gestern" : "seit \(days) Tagen"
    emit(.flash(TabyNotification(title: "„\(task.title)“ ist \(since) überfällig",
                                 body: "Machst du sie heute noch, oder ist sie erledigt?", taskId: task.id)))
  }
}

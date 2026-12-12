// H7 „Lumi lernt aus dem Verhalten“: ab 3× verschoben fragt eine Karte über den Vorschlags-Kanal
// (Rangfolge, Drosselung, Ruhe im Fokus, „nicht mehr fragen“): kleiner schneiden, fest einplanen oder streichen.
// Je Aufgabe nur einmal. Zähler und Gelerntes sind Code, das Modell kommt nicht vor.
import Foundation

extension CoreServices {
  func postponeNudgeTick(flush: Bool = true) {
    let now = clock.now()
    let data = PostponeData.load(store.db)
    let open = ((try? store.tasks.list()) ?? []).filter { !$0.done }
    let candidates = open.compactMap { t -> (TabyTask, Int)? in
      let n = data.counts[t.id] ?? 0
      let key = "postponed:\(t.id)"
      guard n >= PostponeNudge.threshold, !data.nudged.contains(t.id), !suggestionBlocked(key: key, muteKey: key) else { return nil }
      return (t, n)
    }
    guard let (task, n) = candidates.max(by: { $0.1 < $1.1 }) else { return }
    let note = PostponeNudge.note(task: task, count: n)
    let key = "postponed:\(task.id)"
    suggest(Suggestion(kind: .other, key: key, muteKey: key, rememberAsked: true, createdAt: now,
                       validUntil: now.addingTimeInterval(24 * 3600)) { [weak self] in
      self?.store.markPostponeNudged(task.id)
      self?.emit(.flash(note))
    }, flush: flush)
  }

  /// „Fest einplanen“: legt die Aufgabe in die nächste freie Lücke (Fälligkeit mit Uhrzeit; der Tagesplan setzt sie fest).
  public func schedulePostponedTask(_ id: String) async -> ToolResult<FreeSlot> {
    guard let task = (try? store.tasks.get(id)) ?? nil, !task.done else {
      return .failure(code: "NOT_FOUND", error: "Aufgabe nicht gefunden.")
    }
    let s = settings
    let today = LocalTime.formatDate(clock.now())
    let minutes = task.minutes ?? AutoPlanner.estimateMinutes(task.title, default: s.planBlockMinutes, learned: store.durationModel())
    let events = await calendarAccess.listAllEvents(from: today, to: StoreDates.shiftDateOnly(today, 8)).events
       + breakBusyEvents()
    guard let slot = PostponeNudge.nextSlot(events: events, minutes: minutes, now: LocalTime.format(clock.now()),
                                            bufferMinutes: s.bufferMinutes, window: { AutoPlanner.window(s, date: $0) }) else {
      return .failure(code: "NO_SLOT", error: "In den nächsten Tagen ist keine passende Lücke frei.")
    }
    let r = await updateTask(id, TaskPatch(due: slot.start))
    guard r.isOk else { return .failure(code: "ERROR", error: r.errorMessage ?? "Die Aufgabe ließ sich nicht einplanen.") }
    store.resetPostpone(id)  // das Einplanen selbst ist kein Verschieben
    return .ok(slot)
  }

  /// Wochenrückblick-Satz: „‚Angebot‘ dauert bei dir meist 40 statt 25 Min.“
  public func learnedDurationSentence() -> String? {
    store.durationModel().sentence(planned: settings.planBlockMinutes)
  }
}

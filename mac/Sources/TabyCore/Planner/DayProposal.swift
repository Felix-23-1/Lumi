// H5: Vorschläge am Tagesstart und Feierabend. Reiner Code, kein Modell, kein Netz:
// legt AutoPlanner und FreeTime nur neu zusammen. Angewendet wird über die vorhandenen Wege
// (planTasks, updateTask), also mit denselben Prüfungen.
import Foundation

public enum DayProposal {
  /// Höchstens so viele Blöcke im Tagesvorschlag.
  public static let maxBlocks = 4
  /// Höchstens so viele Blöcke im Morgen-Vorschlag.
  public static let maxMorning = 3

  static func minutes(_ s: String) -> Int? {
    StoreDates.wallClock(s).map { Int(($0.timeIntervalSince1970 / 60).rounded(.down)) }
  }

  private static func duration(_ b: PlannedBlock) -> Int {
    guard let s = minutes(b.start), let e = minutes(b.end) else { return 30 }
    return max(5, e - s)
  }

  private static func items(_ blocks: [PlannedBlock]) -> [PlanItem] {
    blocks.map { PlanItem(taskId: $0.taskId, start: nil, minutes: duration($0)) }
  }

  // MARK: Tagesstart

  /// „So würde ich den Tag legen“: bis zu 4 Blöcke offener Aufgaben in den freien Lücken ab `now`.
  /// Steht schon ein Plan, gibt es nichts vorzuschlagen. `items` legt dieselben Blöcke an.
  public struct Today: Equatable, Sendable {
    public var blocks: [PlannedBlock]
    public var items: [PlanItem]
  }

  public static func today(tasks: [TabyTask], events: [CalendarEvent], plan: DayPlan?, settings: TabySettings,
                           priority: [String] = [], now: String) -> Today? {
    if plan?.blocks.isEmpty == false { return nil }
    let w = AutoPlanner.window(settings, date: LocalTime.datePart(now))
    let full = AutoPlanner.plan(tasks: tasks.filter { !$0.done }, events: events.filter { !$0.declinedByMe }, now: now,
                                dayStart: w.start, dayEnd: w.end, blockMinutes: settings.planBlockMinutes,
                                bufferMinutes: settings.bufferMinutes, priority: priority)
    // Fest gesetzte Aufgaben kann der Planer über Termine legen; vorgeschlagen wird nur, was frei ist.
    let timed = events.filter { !$0.allDay && !LocalTime.isDateOnly($0.start) && !$0.declinedByMe }
    let free = full.blocks.filter { b in !timed.contains { $0.start < b.end && b.start < ($0.end ?? $0.start) } }
    let blocks = Array(free.prefix(maxBlocks))
    return blocks.isEmpty ? nil : Today(blocks: blocks, items: items(blocks))
  }

  // MARK: Konflikt lösen

  /// Ein eigener Block (Aufgabe im Tagesplan) liegt über einem Termin; `items` legen ihn in die nächste
  /// freie Lücke. Fremde Termine werden nie angefasst.
  public struct Fix: Equatable, Sendable {
    public var block: PlannedBlock
    public var withTitle: String
    /// "HH:mm"
    public var newStart: String
    public var items: [PlanItem]
  }

  public static func fixes(plan: DayPlan?, events: [CalendarEvent], settings: TabySettings, now: String) -> [Fix] {
    guard let plan, let nowMin = minutes(now) else { return [] }
    let timed = events.filter { !$0.allDay && !LocalTime.isDateOnly($0.start) && !$0.declinedByMe }
    let buffer = max(0, settings.bufferMinutes)
    let w = AutoPlanner.window(settings, date: plan.date)
    var out: [Fix] = []
    for b in plan.blocks {
      guard let bs = minutes(b.start), let be = minutes(b.end), be > nowMin, bs > nowMin else { continue }
      guard let hit = timed.first(where: { ev in
        guard let s = minutes(ev.start) else { return false }
        let e = max(s, ev.end.flatMap(minutes) ?? (s + 60))
        return s - buffer < be && e + buffer > bs
      }) else { continue }
      let others = plan.blocks.filter { $0.id != b.id }
      let busy = timed + others.map {
        CalendarEvent(id: $0.id, sourceId: "plan", title: $0.title, start: $0.start, end: $0.end)
      }
      let len = be - bs
      let next = StoreDates.shiftDateOnly(plan.date, 1)
      guard let slot = FreeTime.slots(events: busy, from: plan.date, to: next, durationMinutes: len, dayStart: w.start,
                                      dayEnd: w.end, bufferMinutes: buffer, now: now).first else { continue }
      let hhmm = String(slot.start.suffix(5))
      let all = plan.blocks.map { o -> PlanItem in
        if o.id == b.id { return PlanItem(taskId: o.taskId, start: hhmm, minutes: len) }
        let pinned = o.isPinned || (minutes(o.start) ?? 0) <= nowMin
        return PlanItem(taskId: o.taskId, start: pinned ? String(o.start.suffix(5)) : nil, minutes: duration(o))
      }
      out.append(Fix(block: b, withTitle: hit.title, newStart: hhmm, items: all))
    }
    return out
  }

  // MARK: Feierabend

  /// Liegengebliebenes in Morgens freie Lücken; `due` ist die neue Fälligkeit mit Uhrzeit je Aufgabe.
  public struct Morning: Equatable, Sendable {
    public var blocks: [PlannedBlock]
    public var due: [String: String]
  }

  /// `events`: Termine von morgen. `now` ist heute; geplant wird ab Beginn des morgigen Arbeitstags.
  public static func tomorrow(leftovers: [TabyTask], events: [CalendarEvent], settings: TabySettings,
                              now: String) -> Morning? {
    let date = StoreDates.shiftDateOnly(LocalTime.datePart(now), 1)
    let w = AutoPlanner.window(settings, date: date)
    let plan = AutoPlanner.plan(tasks: leftovers.filter { !$0.done }, events: events.filter { !$0.declinedByMe },
                                now: "\(date)T00:00", dayStart: w.start, dayEnd: w.end,
                                blockMinutes: settings.planBlockMinutes, bufferMinutes: settings.bufferMinutes)
    let blocks = Array(plan.blocks.filter { LocalTime.datePart($0.start) == date }.prefix(maxMorning))
    guard !blocks.isEmpty else { return nil }
    return Morning(blocks: blocks, due: Dictionary(uniqueKeysWithValues: blocks.map { ($0.taskId, $0.start) }))
  }
}

private extension CalendarEvent {
  var declinedByMe: Bool { declined == true }
}

// Standardfragen ohne Modell: Erkennung per Schlüsselwort und Antwort aus vorhandener Logik
// (Überblick, Konfliktprüfung, „Was jetzt?“, freie Zeit). Reiner Code, keine Uhr, kein Netz.
import Foundation

enum OfflineAnswers {
  enum Kind: CaseIterable { case today, week, conflicts, whatNow, freeTime }

  static let footer = "Ohne KI beantwortet."
  static let supported = ["Was steht heute an?", "Was steht diese Woche an?", "Gibt es Konflikte?",
                          "Was jetzt?", "Wann habe ich Zeit?"]
  static let unknownHint = "Ohne Modell beantworte ich diese Fragen:\n" + supported.map { "• \($0)" }.joined(separator: "\n")

  // MARK: Erkennung

  /// Umlaute und Satzzeichen glätten, in Wörter teilen.
  static func words(_ text: String) -> [String] {
    let folded = text.lowercased().replacingOccurrences(of: "ä", with: "ae").replacingOccurrences(of: "ö", with: "oe")
      .replacingOccurrences(of: "ü", with: "ue").replacingOccurrences(of: "ß", with: "ss")
    return folded.split { !$0.isLetter && !$0.isNumber }.map(String.init)
  }

  /// Editierabstand mit vertauschten Nachbarbuchstaben als ein Schritt (Tippfehler wie „konfilkt“).
  private static func distance(_ a: String, _ b: String) -> Int {
    let a = Array(a), b = Array(b)
    guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
    var d = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
    for i in 0...a.count { d[i][0] = i }
    for j in 0...b.count { d[0][j] = j }
    for i in 1...a.count {
      for j in 1...b.count {
        d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
        if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1) }
      }
    }
    return d[a.count][b.count]
  }

  /// Wort beginnt mit dem Stamm oder liegt (ab 5 Buchstaben) einen Tippfehler daneben.
  private static func has(_ ws: [String], _ stems: String...) -> Bool {
    ws.contains { w in
      stems.contains { s in
        w.hasPrefix(s) || (s.count >= 5 && w.count >= s.count - 1 && distance(String(w.prefix(s.count)), s) <= 1)
      }
    }
  }

  /// Befehle („Leg eine Aufgabe für heute an“) sind keine Fragen und gehen nie in die Offline-Antwort.
  static func kind(of text: String) -> Kind? {
    let ws = words(text)
    guard !ws.isEmpty, ws.count <= 8, !has(ws, "leg", "erstell", "trag", "anleg", "notier", "erinner", "loesch",
                                           "verschieb", "schreib", "fueg") else { return nil }
    if has(ws, "konflikt", "ueberschneid", "kollision", "doppelt") { return .conflicts }
    if (has(ws, "frei") && !has(ws, "freitag")) || has(ws, "luecke") || (has(ws, "wann") && has(ws, "zeit")) { return .freeTime }
    if has(ws, "jetzt", "anfangen", "beginnen") || (has(ws, "naechst") && !has(ws, "termin", "woche"))
      || (has(ws, "soll") && has(ws, "tun", "machen")) { return .whatNow }
    if has(ws, "woche") { return .week }
    if has(ws, "heute", "ueberblick", "agenda", "tagesplan") || (has(ws, "steht") && has(ws, "an")) { return .today }
    return nil
  }

  // MARK: Antwort

  private static func hhmm(_ s: String) -> String { String(s.dropFirst(11).prefix(5)) }

  private static func dayLabel(_ s: String) -> String {
    let day = LocalTime.datePart(s)
    let p = day.split(separator: "-")
    guard p.count == 3, let d = Int(p[2]), let m = Int(p[1]) else { return day }
    return "\(WhatNowLogic.weekday(day)) \(d).\(m)."
  }

  private static func eventLine(_ e: CalendarEvent) -> String {
    e.allDay || LocalTime.isDateOnly(e.start) ? "\(dayLabel(e.start)) \(e.title)" : "\(dayLabel(e.start)) \(hhmm(e.start)) \(e.title)"
  }

  /// `today` = "YYYY-MM-DD", `now` = "YYYY-MM-DDTHH:mm" (beide aus der injizierten Uhr).
  static func reply(_ kind: Kind, overview o: Overview, tasks: [TabyTask], priority: [String], defaultMinutes: Int,
                    slots: [FreeSlot], now: String) -> String {
    let today = LocalTime.datePart(now)
    let body: String
    switch kind {
    case .today:
      body = BriefingBuilder.fallbackText(o)
    case .week:
      let end = StoreDates.shiftDateOnly(today, 7)
      let events = (o.eventsToday + o.eventsUpcoming).filter { LocalTime.datePart($0.start) < end }
      let due = (o.overdueTasks + o.todayTasks + o.upcomingTasks).filter { LocalTime.datePart($0.due ?? today) < end }
      var lines = [events.isEmpty ? "Diese Woche keine Termine." : "Termine bis \(dayLabel(StoreDates.shiftDateOnly(today, 6))):"]
      lines += events.map { "• " + eventLine($0) }
      if !due.isEmpty {
        lines.append("Aufgaben:")
        lines += due.map { "• \($0.title)" + ($0.due.map { " (\(dayLabel($0)))" } ?? "") }
      }
      body = lines.joined(separator: "\n")
    case .conflicts:
      let pairs = overlappingPairs(o.eventsToday + o.eventsUpcoming)
      body = pairs.isEmpty ? "Keine Terminkonflikte in den nächsten Tagen."
        : (["\(pairs.count) Terminkonflikt(e):"] + pairs.map { "• \(eventLine($0.0)) überschneidet sich mit \($0.1.title)" }).joined(separator: "\n")
    case .whatNow:
      body = WhatNowLogic.pick(tasks: tasks, now: now, priority: priority, defaultMinutes: defaultMinutes)
        .map { "Als Nächstes: \($0.task.title) – \($0.reason)." } ?? "Keine offenen Aufgaben."
    case .freeTime:
      body = slots.isEmpty ? "Heute ist keine freie Zeit mehr."
        : "Heute frei: " + slots.map { "\(hhmm($0.start))–\(hhmm($0.end))" }.joined(separator: ", ") + "."
    }
    return body + "\n" + footer
  }
}

extension CoreServices {
  /// Antwort auf eine Standardfrage aus Code; nil, wenn der Text keine erkannte Frage ist.
  func offlineAnswer(_ text: String) async -> String? {
    guard let kind = OfflineAnswers.kind(of: text) else { return nil }
    let now = StoreDates.now(clock)
    let today = LocalTime.datePart(now)
    var slots: [FreeSlot] = []
    if kind == .freeTime {
      let events = await calendarAccess.listAllEvents(from: today, to: StoreDates.shiftDateOnly(today, 1)).events
      slots = FreeTime.slots(events: events, from: today, to: StoreDates.shiftDateOnly(today, 1), durationMinutes: 30,
                             bufferMinutes: settings.bufferMinutes, now: now)
    }
    return OfflineAnswers.reply(kind, overview: await overview(), tasks: (try? store.tasks.list()) ?? [],
                                priority: (try? store.taskPriority.list()) ?? [], defaultMinutes: settings.planBlockMinutes,
                                slots: slots, now: now)
  }
}

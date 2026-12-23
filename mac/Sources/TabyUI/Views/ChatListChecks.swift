// Prüfungen zu Plan T Stufe 2 „Termine und Aufgaben im Chat“ (Mockup chat-listen-termine.html): Zeilen aus Daten,
// Doppelungs-Erkennung, Klartext-Kopie. Die Uhr kommt immer als Text von außen.
import Foundation
import SwiftUI
import TabyCore

enum ChatListChecks {
  static let now = "2026-05-14T09:50"  // Donnerstag

  // MARK: Fixtures

  static func ev(_ id: String, _ title: String, _ start: String, _ end: String? = nil, allDay: Bool = false, location: String? = nil,
                 source: String = "apple", declined: Bool? = nil) -> CalendarEvent {
    CalendarEvent(id: id, sourceId: source, title: title, start: start, end: end, allDay: allDay, readOnly: false, declined: declined, location: location)
  }

  /// Die Woche aus dem Mockup: Donnerstag mit Konflikt (Roadmap-Review/Zahnarzt), Freitag ganztägig und Termin.
  static var week: [CalendarEvent] {
    [
      ev("e1", "Team-Standup", "2026-05-14T09:00", "2026-05-14T09:30", location: "Büro"),
      ev("e2", "Roadmap-Review", "2026-05-14T10:00", "2026-05-14T11:00"),
      ev("e3", "Zahnarzt", "2026-05-14T10:30", "2026-05-14T11:15", location: "Praxis Dr. Weber"),
      ev("e4", "Kundengespräch", "2026-05-14T16:00", "2026-05-14T17:00"),
      ev("e5", "Konferenz Hamburg", "2026-05-15", allDay: true),
      ev("e6", "Kundengespräch", "2026-05-15T14:00", "2026-05-15T15:00"),
    ]
  }

  static func task(_ id: String, _ title: String, due: String? = nil, done: Bool = false, doneAt: String? = nil,
                   priority: TaskPriority = .none, status: TaskStatus = .open) -> TabyTask {
    TabyTask(id: id, title: title, due: due, done: done, doneAt: doneAt, createdAt: "2026-05-01T08:00", status: status, priority: priority)
  }

  static var openTasks: [TabyTask] {
    [
      task("t1", "Steuerunterlagen abgeben", due: "2026-05-11", priority: .high),
      task("t2", "Angebot für Müller schreiben", due: "2026-05-14T17:00", priority: .high),
      task("t3", "Blumen gießen", due: "2026-05-14"),
      task("t4", "Zahnarzt-Rechnung bezahlen", due: "2026-05-14", done: true, doneAt: "2026-05-14T08:12"),
      task("t5", "Reisepass verlängern", due: "2026-05-20", priority: .medium),
      task("t6", "Alt erledigt", done: true, doneAt: "2026-05-10T12:00"),
    ]
  }

  static func eventsJSON(_ events: [CalendarEvent]) -> String { toolJSON(["ok": true, "events": ToolJSON.encode(events)]) }
  static func tasksJSON(_ tasks: [TabyTask]) -> String { toolJSON(["ok": true, "tasks": ToolJSON.encode(tasks), "total": .number(Double(tasks.count)), "more": .number(0)]) }
  /// Bereiche wie im Werkzeugergebnis (`category`/`categoryName`); id "" = ohne Bereich.
  static let areaDefs = TaskCategoryDef.builtIn + [TaskCategoryDef(id: "homelab", name: "Homelab", symbol: "tag.fill", colorSlot: 2)]
  static func withAreas(_ items: JSONValue, _ area: [String: String]) -> JSONValue {
    guard case .array(let list) = items else { return items }
    return .array(list.map { item in
      guard case .object(var o) = item, let id = o["id"]?.stringValue, let cat = area[id] else { return item }
      o["category"] = .string(cat)
      o["categoryName"] = .string(areaDefs.first { $0.id == cat }?.name ?? "")
      return .object(o)
    })
  }
  static func eventsAreaJSON(_ events: [CalendarEvent], _ area: [String: String]) -> String {
    toolJSON(["ok": true, "events": withAreas(ToolJSON.encode(events), area)])
  }
  static func tasksAreaJSON(_ tasks: [TabyTask], _ area: [String: String]) -> String {
    toolJSON(["ok": true, "tasks": withAreas(ToolJSON.encode(tasks), area), "total": .number(Double(tasks.count)), "more": .number(0)])
  }
  static let weekAreas = ["e1": "arbeit", "e2": "arbeit", "e3": "privat", "e4": "arbeit", "e5": "arbeit", "e6": "homelab"]
  static let taskAreas = ["t1": "privat", "t2": "arbeit", "t3": "", "t5": "homelab"]

  static func toolJSON(_ o: [String: JSONValue]) -> String { ChatMarkdownChecks.toolJSON(o) }

  static func call(_ id: String, _ name: String) -> ToolCall { ToolRowChecks.call(id, name) }
  static func answer(_ id: String, _ name: String, _ json: String) -> ChatMessage { ToolRowChecks.answer(id, name, json) }
  static func asks(_ calls: ToolCall...) -> ChatMessage { ChatMessage(role: .assistant, content: nil, toolCalls: calls) }

  /// Eine Runde: Frage, Aufruf, Ergebnis (in der Hülle wie im echten Verlauf), Antwort.
  static func round(_ json: String, tool: String = "list_events", reply: String?) -> [ChatMessage] {
    var out = [ChatMessage(role: .user, content: "Was steht diese Woche an?"), asks(call("c1", tool)),
               answer("c1", tool, ForeignContent.wrap(json))]
    if let reply { out.append(ChatMessage(role: .assistant, content: reply)) }
    return out
  }

  static var weekRows: ChatLists.Rows { ChatLists.Rows(days: ChatLists.days(week, now: now)) }

  static let listText = """
    Hier sind deine Termine für diese Woche:

    **Do 14. Mai**
    - 09:00–09:30 Team-Standup (Büro)
    - 10:00–11:00 **Roadmap-Review** ⚠️ Konflikt mit Zahnarzt
    - 10:30 Zahnarzt, Praxis Dr. Weber
    - 16:00 Kundengespräch

    **Fr 15. Mai**
    - ganztägig: Konferenz Hamburg
    - 14:00 Kundengespräch

    Soll ich den Zahnarzt verschieben?
    """

  // MARK: Prüfungen

  @MainActor static var cases: [CheckCase] { eventCases + taskCases + dedupeCases + copyCases + areaCases }

  @MainActor static var areaCases: [CheckCase] {
    [
      CheckCase("Chat-Zeilen: Bereich nur bei mindestens zwei Bereichen im Ergebnis, aus dem Werkzeugergebnis, Chat-Filter gibt es nicht") {
        let r = ChatLists.collect(round(eventsAreaJSON(week, weekAreas), reply: "Text"), now: now).byMessage[3]
        let events = r?.days.flatMap(\.events) ?? []
        try expectEqual(events.map { $0.area?.name ?? "-" }, ["Arbeit", "Arbeit", "Privat", "Arbeit", "Arbeit", "Homelab"], "alle Bereiche sichtbar, kein Heute-Filter")
        try expect(events[0].spoken.hasPrefix("Arbeit: "), "Screenreader nennt den Bereich")
        // Ein einziger Bereich: kein Label.
        let one = ChatLists.collect(round(eventsAreaJSON(week, ["e1": "arbeit", "e2": "arbeit"]), reply: "Text"), now: now).byMessage[3]
        try expect(one?.days.flatMap(\.events).allSatisfy { $0.area == nil } == true, "ein Bereich = kein Label")
        // „Ohne Bereich“ zählt als zweiter Wert; Termine und Aufgaben der Runde zusammen gezählt.
        let none = ChatLists.collect(round(eventsAreaJSON(week, ["e1": "arbeit", "e2": ""]), reply: "Text"), now: now).byMessage[3]
        try expectEqual(none?.days.flatMap(\.events).prefix(2).map { $0.area?.name ?? "-" }, ["Arbeit", "Ohne Bereich"])
        // Ältere Ergebnisse ohne `category`: keine Marke, nichts bricht.
        try expect(ChatLists.collect(round(eventsJSON(week), reply: "Text"), now: now).byMessage[3]?.days.flatMap(\.events).allSatisfy { $0.area == nil } == true)
        let t = ChatLists.collect(round(tasksAreaJSON(openTasks, taskAreas), tool: "list_tasks", reply: "Text"), now: now).byMessage[3]
        let names = Dictionary(uniqueKeysWithValues: (t?.groups.flatMap(\.tasks) ?? []).map { ($0.id, $0.area?.name ?? "-") })
        try expectEqual(names["t1"], "Privat"); try expectEqual(names["t3"], "Ohne Bereich"); try expectEqual(names["t5"], "Homelab")
      },
    ]
  }

  @MainActor static var eventCases: [CheckCase] {
    [
      CheckCase("Terminzeilen: Tag-Köpfe heute/morgen, Uhrzeit, Ort, ganztägig vorn, Vergangenes, Konflikt aus der Prüfung im Kern") {
        let days = ChatLists.days(week.shuffled(), now: now)
        try expectEqual(days.map(\.label), ["Heute", "Morgen"])
        try expectEqual(days.map(\.sub), ["Do 14. Mai", "Fr 15. Mai"])
        try expectEqual(days.map(\.isToday), [true, false])
        let d0 = days[0].events, d1 = days[1].events
        try expectEqual(d0.map(\.time), ["09:00", "10:00", "10:30", "16:00"])
        try expectEqual(d0.map(\.past), [true, false, false, false], "Team-Standup endete 09:30")
        try expectEqual(d0.map(\.conflict), [false, true, true, false])
        try expectEqual(d0[1].conflictNote, "Überschneidet sich mit Zahnarzt 10:30")
        try expectEqual(d0[2].conflictNote, "Überschneidet sich mit Roadmap-Review 10:00")
        try expectEqual(d0[0].meta, "bis 09:30 · Büro")
        try expectEqual(d0[2].meta, "bis 11:15 · Praxis Dr. Weber")
        try expectEqual(d1.map(\.allDay), [true, false], "ganztägig steht vor den Terminen mit Uhrzeit")
        try expectEqual(d1[0].time, "")
        try expectEqual(d1[0].title, "Konferenz Hamburg")
        try expectEqual(d0[1].spoken, "Donnerstag, 14. Mai, heute. 10:00 bis 11:00 Uhr. Roadmap-Review. Achtung: Überschneidung mit Zahnarzt 10:30.")
        try expectEqual(d1[0].spoken, "Freitag, 15. Mai, morgen. Ganztägig. Konferenz Hamburg.")
      },
      CheckCase("Terminzeilen: nur Zeitüberschneidung zählt (ganztägig, direkt aneinander, abgelehnt nie); drei Termine nennen zwei und „weiteren“") {
        let evs = [ev("a", "A", "2026-05-14T10:00", "2026-05-14T11:00"), ev("b", "B", "2026-05-14T11:00", "2026-05-14T12:00"),
                   ev("c", "Ganztag", "2026-05-14", allDay: true), ev("d", "Abgelehnt", "2026-05-14T10:15", "2026-05-14T10:45", declined: true)]
        try expect(ChatLists.days(evs, now: now)[0].events.allSatisfy { !$0.conflict })
        let three = [ev("a", "A", "2026-05-14T10:00", "2026-05-14T11:00"), ev("b", "B", "2026-05-14T10:10", "2026-05-14T10:20"),
                     ev("c", "C", "2026-05-14T10:20", "2026-05-14T10:40"), ev("d", "D", "2026-05-14T10:30", "2026-05-14T10:50")]
        let notes = ChatLists.days(three, now: now)[0].events.first { $0.title == "A" }?.conflictNote
        try expectEqual(notes, "Überschneidet sich mit B 10:10 und C 10:20 und 1 weiteren")
      },
      CheckCase("Terminzeilen: Uhr kommt von außen – Gestern/Heute/Morgen und Vergangenes folgen `now`, zonenlose Zeit mit Sekunden/Zone, Doppelte, kaputtes Datum") {
        let later = ChatLists.days(week, now: "2026-05-15T08:00")
        try expectEqual(later.map(\.label), ["Gestern", "Heute"])
        try expectEqual(later[0].events.map(\.past), [true, true, true, true], "gestern ist vorbei")
        try expectEqual(later[1].events.map(\.past), [false, false])
        let evening = ChatLists.days(week, now: "2026-05-14T12:00")
        try expectEqual(evening[0].events.map(\.past), [true, true, true, false])
        let clock = ControllableClock("2026-05-14T09:50")
        try expectEqual(LocalTime.format(clock.now()), now, "Prüfuhr")
        clock.advance(seconds: 3 * 3600)
        try expectEqual(ChatLists.days(week, now: LocalTime.format(clock.now()))[0].events.map(\.past), [true, true, true, false])
        let odd = [ev("z1", "Mit Sekunden", "2026-05-14T10:00:00", "2026-05-14T11:00:00"), ev("z2", "Mit Zone", "2026-05-14T12:00:00Z"),
                   ev("z3", "Nur Datum", "2026-05-14"), ev("z4", "Kaputt", "kein Datum"), ev("z1", "Mit Sekunden", "2026-05-14T10:00:00"),
                   ev("z1", "Andere Quelle", "2026-05-14T10:00", source: "ics")]
        let out = ChatLists.days(odd, now: now)[0].events
        try expectEqual(out.map(\.title), ["Nur Datum", "Andere Quelle", "Mit Sekunden", "Mit Zone"], "Doppelte (gleiche Quelle+ID) und Kaputtes fallen weg, andere Quelle bleibt")
        try expectEqual(out.map(\.time), ["", "10:00", "10:00", "12:00"])
        try expect(out[0].allDay, "Datum ohne Uhrzeit ist ganztägig")
        try expectEqual(out[2].meta, "bis 11:00")
      },
      CheckCase("Termine aus dem Verlauf: Zeilen hängen an der Antwort der Runde, nicht an alten; Schreib-Runden, gekürzte und fehlgeschlagene Ergebnisse zeigen keine") {
        let json = eventsJSON(week)
        let ok = round(json, reply: "Diese Woche hast du 6 Termine.")
        let c = ChatLists.collect(ok, now: now)
        try expectEqual(c.byMessage.keys.sorted(), [3])
        try expectEqual(c.byMessage[3]?.eventCount, 6)
        try expectEqual(c.byMessage[3]?.conflictCount, 2)
        try expect(c.trailing == nil)
        let open = ChatLists.collect(round(json, reply: nil), now: now)
        try expect(open.byMessage.isEmpty && open.trailing?.eventCount == 6, "Ergebnis da, Antwort noch nicht: Zeilen warten auf die Antwort")
        // Neue Frage ohne Werkzeug: keine alten Zeilen.
        let next = ok + [ChatMessage(role: .user, content: "Danke"), ChatMessage(role: .assistant, content: "Gern.")]
        try expectEqual(ChatLists.collect(next, now: now).byMessage.keys.sorted(), [3])
        // Zwei Aufrufe in einer Runde werden zusammengelegt (gleiche Termine nur einmal).
        let two = [ChatMessage(role: .user, content: "Woche und Montag"), asks(call("a", "list_events"), call("b", "list_events")),
                   answer("a", "list_events", eventsJSON(Array(week.prefix(3)))), answer("b", "list_events", eventsJSON(Array(week.suffix(4)))),
                   ChatMessage(role: .assistant, content: "Hier.")]
        try expectEqual(ChatLists.collect(two, now: now).byMessage[4]?.eventCount, 6)
        // Zwischentext mit Aufruf bekommt keine Zeilen; erst die Antwort ohne Aufruf.
        var mid = round(json, reply: nil)
        mid.append(ChatMessage(role: .assistant, content: "Ich prüfe noch die Aufgaben.", toolCalls: [call("d", "list_tasks")]))
        try expect(ChatLists.collect(mid, now: now).byMessage.isEmpty)
        // Suche nach der ID vor dem Löschen: keine Liste.
        let del = [ChatMessage(role: .user, content: "Lösch den Zahnarzt"), asks(call("a", "list_events"), call("b", "delete_event")),
                   answer("a", "list_events", json), answer("b", "delete_event", #"{"ok":true}"#), ChatMessage(role: .assistant, content: "Gelöscht.")]
        try expect(ChatLists.collect(del, now: now).byMessage.isEmpty && ChatLists.collect(del, now: now).trailing == nil, "Schreib-Runde")
        // Gekürztes Ergebnis (kaputtes JSON), Fehler, leere Liste, fremde Hülle.
        let cut = String(json.prefix(200)) + "\n[gekürzt: 200 von 900 Zeichen gezeigt.]"
        try expect(ChatLists.collect(round(cut, reply: "Text"), now: now).byMessage.isEmpty, "gekürzt: keine Zeilen, Antworttext bleibt")
        try expect(ChatLists.collect(round(#"{"ok":false,"code":"CALENDAR_ERROR","error":"x"}"#, reply: "Text"), now: now).byMessage.isEmpty)
        try expect(ChatLists.collect(round(eventsJSON([]), reply: "Nichts."), now: now).byMessage.isEmpty)
        let shown = ChatLogic.display(ok, rows: true, now: now)
        try expectEqual(shown.last?.lists?.eventCount, 6)
        try expectEqual(shown.last?.text, "Diese Woche hast du 6 Termine.", "gespeicherter Text unverändert")
        try expect(ChatLogic.display(ok, rows: true).last?.lists == nil, "ohne Uhr keine Zeilen")
      },
    ]
  }

  @MainActor static var taskCases: [CheckCase] {
    [
      CheckCase("Aufgabenzeilen: Überfällig/Heute/Später/Ohne Datum, Fälligkeit, Priorität, heute Erledigtes durchgestrichen, Altes weg") {
        let g = ChatLists.groups(openTasks + [task("t7", "Ohne Termin")], now: now)
        try expectEqual(g.map(\.title), ["Überfällig", "Heute", "Später", "Ohne Datum"])
        try expectEqual(g[0].tasks.map(\.title), ["Steuerunterlagen abgeben"])
        try expectEqual(g[0].tasks[0].meta, "Fällig Mo 11. Mai · vor 3 Tagen")
        try expectEqual(g[0].tasks[0].priority, "Hoch")
        try expect(g[0].tasks[0].high && g[0].tasks[0].overdue)
        try expectEqual(g[1].tasks.map(\.title), ["Blumen gießen", "Angebot für Müller schreiben", "Zahnarzt-Rechnung bezahlen"])
        try expectEqual(g[1].tasks.map(\.meta), ["Fällig heute", "Fällig heute 17:00", "Erledigt 08:12"])
        try expectEqual(g[1].tasks.map(\.done), [false, false, true])
        try expectEqual(g[2].tasks[0].meta, "Fällig Mi 20. Mai")
        try expectEqual(g[2].tasks[0].priority, "Mittel")
        try expect(!g.flatMap(\.tasks).contains { $0.title == "Alt erledigt" }, "Altes Erledigtes nicht im Chat")
        let early = ChatLists.groups([task("x", "Heute früh", due: "2026-05-14T08:00"), task("y", "Gestern", due: "2026-05-13")], now: now)
        try expectEqual(early[0].tasks.map(\.meta), ["Fällig Mi 13. Mai · seit gestern", "Fällig heute 08:00"])
        try expectEqual(early.count, 1, "08:00 heute ist schon überfällig")
        let status = ChatLists.groups([task("s", "Offen", due: "2026-05-20", status: .inProgress), task("n", "Info", due: "2026-05-21", status: .needsInfo)], now: now)
        try expectEqual(status[0].tasks.map(\.meta), ["Fällig Mi 20. Mai · In Bearbeitung", "Fällig Do 21. Mai · Info fehlt"])
        try expectEqual(ChatLists.groups(openTasks + openTasks, now: now).flatMap(\.tasks).count, 5, "Doppelte fallen weg")
        try expectEqual(ChatLists.groups([task("only", "Nur Altes", done: true, doneAt: "2026-05-01T08:00")], now: now), [])
        try expect(g[1].tasks[2].spoken.hasPrefix("Erledigt."))
      },
      CheckCase("Aufgaben aus dem Verlauf: list_tasks-Ergebnis in der Runde ergibt Zeilen; Löschen/Abhaken in der Runde nicht") {
        let json = tasksJSON(openTasks)
        let c = ChatLists.collect(round(json, tool: "list_tasks", reply: "4 offen."), now: now)
        try expectEqual(c.byMessage[3]?.taskCount, 5)
        let both = [ChatMessage(role: .user, content: "Alles?"), asks(call("a", "list_events"), call("b", "list_tasks")),
                    answer("a", "list_events", eventsJSON(week)), answer("b", "list_tasks", json), ChatMessage(role: .assistant, content: "Hier.")]
        let r = ChatLists.collect(both, now: now).byMessage[4]
        try expect(r?.eventCount == 6 && r?.taskCount == 5, "Termine und Aufgaben in einer Runde")
        let done = [ChatMessage(role: .user, content: "Hak Blumen ab"), asks(call("a", "list_tasks"), call("b", "complete_task")), answer("a", "list_tasks", json),
                    answer("b", "complete_task", #"{"ok":true}"#), ChatMessage(role: .assistant, content: "Erledigt.")]
        try expect(ChatLists.collect(done, now: now).byMessage.isEmpty)
      },
    ]
  }

  @MainActor static var dedupeCases: [CheckCase] {
    [
      CheckCase("Doppelung: wiederholt die Antwort alle gezeigten Termine als Liste, fällt die Liste samt Tag-Köpfen und Einleitung weg, der Rest bleibt") {
        try expectEqual(ChatLists.stripDuplicates(listText, rows: weekRows), "Soll ich den Zahnarzt verschieben?")
        let table = "Kurz:\n\n| Zeit | Titel |\n|---|---|\n| 10:00 | Roadmap-Review |\n| 10:30 | Zahnarzt |\n\nWelchen verschiebe ich?"
        try expectEqual(ChatLists.stripDuplicates(table, rows: weekRows), "Welchen verschiebe ich?")
        try expectEqual(ChatLists.stripDuplicates("1. 09:00 Team-Standup\n2. 10 Uhr Roadmap-Review\n3. 16.00 Kundengespräch", rows: weekRows), "", "Nummerierung, „10 Uhr“, „16.00“")
        try expectEqual(ChatLists.stripDuplicates("Donnerstag:\n• 10:30 Zahnarzt\n• 16:00 Kundengespräch\nAlles klar?", rows: weekRows), "Alles klar?")
        try expectEqual(ChatLists.stripDuplicates("- 10:00 Review Roadmap", rows: weekRows), "", "ähnlicher Titel (gleiche Wörter)")
      },
      CheckCase("Doppelung: keine klare Übereinstimmung – nichts wird ausgeblendet") {
        let rows = weekRows
        try expectEqual(ChatLists.stripDuplicates(listText.replacingOccurrences(of: "- 16:00 Kundengespräch\n", with: "- 16:00 Kundengespräch\n- 12:00 Mittagessen mit Lena\n"), rows: rows),
                        listText.replacingOccurrences(of: "- 16:00 Kundengespräch\n", with: "- 16:00 Kundengespräch\n- 12:00 Mittagessen mit Lena\n"), "eine Zeile ohne Gegenstück rettet die ganze Liste")
        for text in ["Um 10:00 hast du den Roadmap-Review und um 10:30 den Zahnarzt.", "- 11:00 Zahnarzt", "- 10:00 Review", "- Roadmap-Review ohne Uhrzeit",
                     "- ganztägig: Zahnarzt", "Hier sind sie:", "Diese Woche 6 Termine.\n\nSoll ich den Zahnarzt verschieben?", ""] {
          try expectEqual(ChatLists.stripDuplicates(text, rows: rows), text, "unverändert: \(text)")
        }
        try expectEqual(ChatLists.stripDuplicates(listText, rows: ChatLists.Rows()), listText, "ohne Zeilen nichts ausblenden")
        let tableWithExtra = "| Zeit | Titel | Notiz |\n|---|---|---|\n| 10:00 | Roadmap-Review | |\n| 11:30 | Sport | |"
        try expectEqual(ChatLists.stripDuplicates(tableWithExtra, rows: rows), tableWithExtra)
      },
      CheckCase("Doppelung bei Aufgaben: gleicher Titel je Zeile; Teiltreffer und fremde Titel bleiben") {
        let rows = ChatLists.Rows(groups: ChatLists.groups(openTasks, now: now))
        try expectEqual(ChatLists.stripDuplicates("Offen:\n- Steuerunterlagen abgeben\n- **Angebot für Müller schreiben**\nViel Erfolg!", rows: rows), "Viel Erfolg!")
        try expectEqual(ChatLists.stripDuplicates("- Steuerunterlagen abgeben (dringend)\n- Blumen kaufen", rows: rows), "- Steuerunterlagen abgeben (dringend)\n- Blumen kaufen")
        try expectEqual(ChatLists.stripDuplicates("- Steuer\n- Angebot", rows: rows), "- Steuer\n- Angebot", "Teilwörter genügen nicht")
        let mixed = ChatLists.Rows(days: ChatLists.days(week, now: now), groups: ChatLists.groups(openTasks, now: now))
        try expectEqual(ChatLists.stripDuplicates("- 10:30 Zahnarzt\n- Blumen gießen", rows: mixed), "", "Termine und Aufgaben gemischt")
      },
      CheckCase("Doppelung: gleiche Wörter reichen nicht ohne Uhrzeit; normalisiert Akzente, Satzzeichen, Auszeichnung") {
        try expectEqual(ChatLists.normalizeText("**Kundengespräch** – Büro!"), "kundengesprach buro")
        let rows = weekRows
        try expectEqual(ChatLists.stripDuplicates("- 16:00 Kundengesprach", rows: rows), "", "Akzent egal")
        try expectEqual(ChatLists.stripDuplicates("- 16:30 Kundengespräch", rows: rows), "- 16:30 Kundengespräch", "andere Uhrzeit")
      },
    ]
  }

  @MainActor static var copyCases: [CheckCase] {
    [
      CheckCase("Kopieren: Klartext der Antwort (Quelltext, nie die Darstellung); mit Zeilen kommen sie lesbar dazu, bei Wiederholung bleibt der volle Antworttext") {
        let md = "## Plan\n**Wichtig:** zuerst kündigen.\n- a"
        try expectEqual(ChatLists.copyText(md, rows: nil), md)
        let plain = ChatLists.plainText(weekRows)
        try expectEqual(plain, """
          Do 14. Mai (heute)
          09:00 Team-Standup, bis 09:30, Büro
          10:00 Roadmap-Review, bis 11:00 – Konflikt mit Zahnarzt 10:30
          10:30 Zahnarzt, bis 11:15, Praxis Dr. Weber – Konflikt mit Roadmap-Review 10:00
          16:00 Kundengespräch, bis 17:00

          Fr 15. Mai (morgen)
          ganztägig Konferenz Hamburg
          14:00 Kundengespräch, bis 15:00
          """)
        try expect(!plain.contains("*"))
        let sentence = "Diese Woche hast du 6 Termine."
        try expectEqual(ChatLists.copyText(sentence, rows: weekRows), sentence + "\n\n" + plain)
        try expectEqual(ChatLists.copyText(listText, rows: weekRows), listText, "Wiederholung ausgeblendet: voller Antworttext")
        try expectEqual(ChatLists.copyText("", rows: weekRows), plain)
        let tasks = ChatLists.plainText(ChatLists.Rows(groups: ChatLists.groups(openTasks, now: now)))
        try expect(tasks.contains("[ ] Steuerunterlagen abgeben, Fällig Mo 11. Mai, vor 3 Tagen, Hoch") && tasks.contains("[x] Zahnarzt-Rechnung bezahlen, Erledigt 08:12"))
      },
      CheckCase("Anordnung: Zeilen stehen dort, wo die Antwort die Liste wiederholt hat; sonst nach dem ersten Absatz") {
        let l = ChatLists.layout(listText, rows: weekRows)
        try expectEqual(l.lead, "")
        try expectEqual(l.rest, "Soll ich den Zahnarzt verschieben?")
        let mid = ChatLists.layout("Kurz: 6 Termine.\n\n- 09:00 Team-Standup\n- 10:30 Zahnarzt\n\nFrage?", rows: weekRows)
        try expectEqual(mid.lead, "Kurz: 6 Termine.")
        try expectEqual(mid.rest, "Frage?")
        let none = ChatLists.layout("Satz davor.\n\nSatz danach.", rows: weekRows)
        try expectEqual(none.lead, "Satz davor.")
        try expectEqual(none.rest, "Satz danach.")
        try expectEqual(ChatLists.layout("Nur Satz.", rows: weekRows).rest, "")
      },
      CheckCase("Antwort teilen: Satz davor, Zeilen, Satz danach (erster Absatz davor); Leerzeile im Codezaun trennt nicht") {
        try expectEqual(ChatLists.splitLead("Satz.\n\nFrage?").lead, "Satz.")
        try expectEqual(ChatLists.splitLead("Satz.\n\nFrage?").rest, "Frage?")
        try expectEqual(ChatLists.splitLead("Nur ein Absatz\nzweite Zeile").rest, "")
        try expectEqual(ChatLists.splitLead("\n\nErst\n\nDann").lead, "Erst")
        let fenced = "```\na\n\nb\n```\n\nNach"
        try expectEqual(ChatLists.splitLead(fenced).lead, "```\na\n\nb\n```")
        try expectEqual(ChatLists.splitLead("").lead, "")
      },
    ]
  }

  // MARK: Bilder (Mockup chat-listen-termine.html, Bilder 2, 3, 4, 7, 8, 9)

  static let weekReply = "Diese Woche hast du 6 Termine. Donnerstag überschneiden sich zwei davon.\n\nSoll ich den Zahnarzt auf Freitag 09:00 verschieben?"

  @MainActor static func weekChat(_ reply: String = weekReply, width: CGFloat = 680, light: Bool = false, preview: ChatAnswerPreview = ChatAnswerPreview(),
                       events: [CalendarEvent] = week, question: String = "Was steht diese Woche an?") -> AnyView {
    ChatMarkdownChecks.chat(round(eventsJSON(events), reply: reply).enumerated().map { $0.offset == 0 ? ChatMessage(role: .user, content: question) : $0.element },
                            width: width, preview: preview, light: light)
  }

  @MainActor static func areaChat(light: Bool, width: CGFloat = 680) -> AnyView {
    AnyView(ChatMarkdownChecks.chat(round(eventsAreaJSON(week, weekAreas), reply: "Diese Woche 6 Termine aus drei Bereichen.")
      .enumerated().map { $0.offset == 0 ? ChatMessage(role: .user, content: "Was steht an?") : $0.element }, width: width, light: light)
      .environment(\.chatAreaDefs, areaDefs).environment(\.tabyPageWidth, width))
  }

  static var month: [CalendarEvent] {
    week.prefix(3) + [
      ev("m4", "Retro", "2026-05-14T11:30", "2026-05-14T12:00"), ev("m5", "Mittagessen mit Lena", "2026-05-14T13:00", "2026-05-14T14:00", location: "Café Nord"),
      ev("m6", "Design-Sync", "2026-05-14T14:30", "2026-05-14T15:00"), ev("m7", "Postamt", "2026-05-14T15:30", "2026-05-14T15:50"),
      ev("m8", "Kundengespräch", "2026-05-14T16:00", "2026-05-14T17:00"), ev("m9", "Sport", "2026-05-14T18:30", "2026-05-14T19:30"),
      ev("m10", "Eltern anrufen", "2026-05-14T20:00", "2026-05-14T20:30"), ev("m11", "Konferenz Hamburg", "2026-05-15", allDay: true),
      ev("m12", "Zahnreinigung", "2026-05-15T08:00", "2026-05-15T08:45"), ev("m13", "Wochenreview", "2026-05-15T16:00", "2026-05-15T17:00"),
    ]
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    return [
      SnapshotSpec("chat-list-2-termine-dunkel", size: CGSize(width: 680, height: 560)) { weekChat() },
      SnapshotSpec("chat-list-2z-im-chat-termine", size: CGSize(width: 680, height: 760)) {
        ChatMarkdownChecks.inChatView(round(eventsJSON(week), reply: weekReply).enumerated().map { $0.offset == 0 ? ChatMessage(role: .user, content: "Was steht diese Woche an?") : $0.element })
      },
      SnapshotSpec("chat-list-12a-bereiche-dunkel", size: CGSize(width: 680, height: 560)) {
        areaChat(light: false)
      },
      SnapshotSpec("chat-list-12b-bereiche-hell", size: CGSize(width: 680, height: 560)) {
        areaChat(light: true)
      },
      SnapshotSpec("chat-list-12c-bereiche-schmal", size: CGSize(width: 360, height: 640)) {
        areaChat(light: false, width: 360)
      },
      SnapshotSpec("chat-list-12d-bereiche-aufgaben", size: CGSize(width: 680, height: 460)) {
        AnyView(ChatMarkdownChecks.chat(round(tasksAreaJSON(openTasks, taskAreas), tool: "list_tasks", reply: "Fünf offene Aufgaben aus drei Bereichen.")
          .enumerated().map { $0.offset == 0 ? ChatMessage(role: .user, content: "Was ist offen?") : $0.element }).environment(\.chatAreaDefs, areaDefs))
      },
      SnapshotSpec("chat-list-3-termine-hell", size: CGSize(width: 680, height: 560)) {
        weekChat("Heute 4 Termine, 1 Konflikt. Morgen 2, einer ganztägig.", light: true, question: "Termine heute und morgen?")
      },
      SnapshotSpec("chat-list-4-aufgaben", size: CGSize(width: 680, height: 460)) {
        ChatMarkdownChecks.chat(round(tasksJSON(openTasks + [task("t7", "Ohne Termin: Garage aufräumen")]), tool: "list_tasks", reply: "Du hast 5 offene Aufgaben, 1 ist überfällig.")
          .enumerated().map { $0.offset == 0 ? ChatMessage(role: .user, content: "Was ist offen?") : $0.element })
      },
      SnapshotSpec("chat-list-7a-viele-termine", size: CGSize(width: 680, height: 600)) {
        weekChat("Im Mai hast du 13 Termine. Hier die nächsten:", events: month, question: "Zeig mir den ganzen Monat")
      },
      SnapshotSpec("chat-list-7b-viele-termine-offen", size: CGSize(width: 680, height: 900)) {
        weekChat("Im Mai hast du 13 Termine. Hier die nächsten:", preview: ChatAnswerPreview(expanded: true), events: month, question: "Zeig mir den ganzen Monat")
      },
      SnapshotSpec("chat-list-8a-schmal-termine", size: CGSize(width: 360, height: 560)) {
        weekChat("Heute 4 Termine, 1 Konflikt.", width: 360, events: Array(week.prefix(4)), question: "Termine heute?")
      },
      SnapshotSpec("chat-list-8b-schmal-aufgaben", size: CGSize(width: 360, height: 420)) {
        ChatMarkdownChecks.chat(round(tasksJSON([openTasks[0], openTasks[1]]), tool: "list_tasks", reply: "Zwei Aufgaben sind wichtig.")
          .enumerated().map { $0.offset == 0 ? ChatMessage(role: .user, content: "Offene Aufgaben?") : $0.element }, width: 360)
      },
      SnapshotSpec("chat-list-9b-kopieren-termine", size: CGSize(width: 680, height: 500)) {
        weekChat(preview: ChatAnswerPreview(hover: true))
      },
      SnapshotSpec("chat-list-10-doppelung-ausgeblendet", size: CGSize(width: 680, height: 460)) {
        weekChat(listText, events: Array(week.prefix(4)) + Array(week.suffix(2)))
      },
      SnapshotSpec("chat-list-11-streaming-mit-zeilen", size: CGSize(width: 680, height: 560)) {
        ChatMarkdownChecks.chat(Array(round(eventsJSON(week), reply: nil).enumerated().map { $0.offset == 0 ? ChatMessage(role: .user, content: "Was steht diese Woche an?") : $0.element }),
                                partial: "Diese Woche hast du 6 Termine. Donnerstag überschneiden sich zwei davon.\n\nSoll ich den Zahnarzt auf Frei")
      },
    ]
  }
}

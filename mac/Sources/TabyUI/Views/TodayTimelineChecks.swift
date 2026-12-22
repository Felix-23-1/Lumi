// Prüfungen und Vorschauen der Heute-Seite (Konzept 3c): Reihenfolge, Vorbei, Überfällig, Jetzt-Linie,
// Feierabend, freier Tag, leerer Tag, Briefing nur morgens.
import SwiftUI
import TabyCore

enum TodayTimelineChecks {
  static let monday = "2026-11-30"
  static let noon = "2026-11-30T11:20"

  static var settings: TabySettings {
    TabySettings(workHours: Array(repeating: "09:00-17:30", count: 5) + ["", ""])
  }

  static func ev(_ id: String, _ title: String, _ from: String, _ to: String, notes: String? = nil) -> CalendarEvent {
    CalendarEvent(id: id, sourceId: "apple", title: title, start: "\(monday)T\(from)", end: "\(monday)T\(to)", notes: notes)
  }

  /// Der volle Arbeitstag aus dem Mockup: 6 Termine und ein ganztägiger, 2 überfällige, 3 Aufgaben mit Zeit, 2 ohne.
  static var fullDay: Overview {
    Overview(
      overdueTasks: [
        TabyTask(id: "t1", title: "Steuererklärung abschicken", due: "2026-11-27", createdAt: "2026-11-20T08:00"),
        TabyTask(id: "t2", title: "Rechnung Nr. 4711 bezahlen", due: "2026-11-26", createdAt: "2026-11-20T08:00"),
      ],
      todayTasks: [
        TabyTask(id: "t4", title: "Agenda an Müller schicken", due: "\(monday)T11:40", createdAt: "2026-11-20T08:00", minutes: 5),
        TabyTask(id: "t5", title: "Angebot Müller nachbereiten", due: "\(monday)T13:30", createdAt: "2026-11-20T08:00", minutes: 30),
        TabyTask(id: "t6", title: "Sprint-Folien fertig machen", due: "\(monday)T14:15", createdAt: "2026-11-20T08:00", minutes: 30),
        TabyTask(id: "t7", title: "Bericht Q4 schreiben", due: monday, createdAt: "2026-11-20T08:00", minutes: 45),
        TabyTask(id: "t8", title: "Pflanzen gießen", due: monday, createdAt: "2026-11-20T08:00"),
      ],
      eventsToday: [
        ev("e1", "Daily Standup", "09:00", "09:15"),
        ev("e2", "1:1 mit Jonas", "11:00", "11:45"),
        ev("e3", "Kundentermin Müller", "11:45", "12:30", notes: "https://teams.microsoft.com/l/meetup-join/abc"),
        ev("e4", "Mittagessen mit Sara", "12:30", "13:15"),
        ev("e5", "Sprint-Planung", "15:00", "16:00"),
        ev("e6", "Zahnarzt Dr. Weber", "16:30", "17:00"),
        CalendarEvent(id: "a1", sourceId: "apple", title: "Geburtstag Lena", start: monday, allDay: true),
      ])
  }

  static func build(_ o: Overview, now: String = noon, done: String = "", settings: TabySettings = settings) -> TodayTimeline.Model {
    TodayTimeline.build(overview: o, settings: settings, now: now, briefingDoneOn: done)
  }

  @MainActor static var cases: [CheckCase] { baseCases + nextUpCases + TodayAreaChecks.cases }

  @MainActor private static var baseCases: [CheckCase] {
    [
      CheckCase("Heute 3c: Termine und Aufgaben mit Uhrzeit stehen nach Zeit gemischt, die Jetzt-Linie dazwischen") {
        let m = build(fullDay)
        try expectEqual(m.entries.map(\.id), ["e-e2", "now", "t-t4", "e-e3", "e-e4", "t-t5", "t-t6", "e-e5", "e-e6", "work-end"])
        try expectEqual(m.entries.map(\.time), ["11:00", "11:20", "11:40", "11:45", "12:30", "13:30", "14:15", "15:00", "16:30", "17:30"])
        // Gleiche Minute: die Jetzt-Linie steht vor dem Termin, der genau jetzt beginnt.
        var o = fullDay
        o.eventsToday.append(ev("e7", "Genau jetzt", "11:20", "11:50"))
        try expectEqual(Array(build(o).entries.map(\.id).prefix(3)), ["e-e2", "now", "e-e7"])
      },
      CheckCase("Heute 3c: Abgelehnte Termine stehen nicht im Ablauf und zählen nicht mit") {
        var o = fullDay
        o.eventsToday.append(CalendarEvent(id: "d1", sourceId: "apple", title: "Abgelehnt", start: "\(monday)T14:00",
                                           end: "\(monday)T14:30", declined: true))
        o.eventsToday.append(CalendarEvent(id: "d2", sourceId: "apple", title: "Abgelehnt ganztägig", start: monday,
                                           allDay: true, declined: true))
        let m = build(o)
        try expect(!m.entries.contains { $0.id == "e-d1" }, "abgelehnt nicht im Ablauf")
        try expectEqual(m.allDay.map(\.id), ["a1"])
        try expectEqual(m.summary, build(fullDay).summary, "Zusammenfassung unverändert")
      },
      CheckCase("Heute 3c: Ganztägiges steht zuerst und nicht im Ablauf; Aufgaben ohne Uhrzeit am Ende") {
        let m = build(fullDay)
        try expectEqual(m.allDay.map(\.id), ["a1"])
        try expect(!m.entries.contains { $0.id == "e-a1" }, "ganztägig nicht im Ablauf")
        try expectEqual(m.loose.map(\.id), ["t7", "t8"])
      },
      CheckCase("Heute 3c: Vergangenes ist unter „Vorbei“ gefaltet (Arbeitsbeginn und Standup), nicht im Ablauf") {
        let m = build(fullDay)
        try expectEqual(m.past.map(\.id), ["work-start", "e-e1"])
        try expectEqual(m.pastEvents, 1)
        try expect(!m.entries.contains { $0.id == "e-e1" || $0.id == "work-start" }, "Vergangenes nicht im Ablauf")
        // Ohne vergangenen Termin gibt es keine Vorbei-Zeile.
        let early = build(fullDay, now: "\(monday)T08:00")
        try expectEqual(early.pastEvents, 0)
        try expect(early.past.isEmpty, "nichts gefaltet")
        try expectEqual(early.entries.first?.id, "now")
      },
      CheckCase("Heute 3c: Überfälliges steht getrennt und zählt in den Aufgaben mit") {
        let m = build(fullDay)
        try expectEqual(m.overdue.map(\.id), ["t1", "t2"])
        try expect(!m.loose.contains { $0.id == "t1" }, "überfällig nicht doppelt")
        try expect(m.summary.hasPrefix("Noch 5 Termine und 7 Aufgaben"), m.summary)
      },
      CheckCase("Heute 3c: Zusammenfassung mit Restzeit bis Feierabend (Arbeitszeit der Einstellungen)") {
        try expectEqual(build(fullDay).summary, "Noch 5 Termine und 7 Aufgaben · 6 Std. 10 Min bis Feierabend")
        try expectEqual(build(fullDay, now: "\(monday)T16:45").summary, "Noch 1 Termin und 7 Aufgaben · 45 Min bis Feierabend")
        // Nach Feierabend: keine Restzeit, die Feierabend-Linie ist Vergangenes.
        let late = build(fullDay, now: "\(monday)T18:00")
        try expectEqual(late.summary, "Noch 7 Aufgaben")
        try expect(!late.entries.contains { $0.id == "work-end" }, "Feierabend vorbei")
        var s = settings
        s.workHours[0] = "08:00-12:00"
        try expectEqual(build(.empty, settings: s).entries.last?.id, "work-end")
        try expectEqual(build(.empty, settings: s).entries.last?.time, "12:00")
      },
      CheckCase("Heute 3c: Dauer wie im Mockup (45 Min, 1 Std., 6 Std. 10 Min)") {
        try expectEqual(TodayTimeline.duration(45), "45 Min")
        try expectEqual(TodayTimeline.duration(60), "1 Std.")
        try expectEqual(TodayTimeline.duration(370), "6 Std. 10 Min")
      },
      CheckCase("Heute 3c: Ort und Countdown nur beim laufenden und nächsten Termin") {
        let e = fullDay.eventsToday
        try expectEqual(TodayTimeline.eventMeta(e[1], rel: .current, now: noon), "bis 11:45")
        try expectEqual(TodayTimeline.eventMeta(e[2], rel: .next, now: noon), "in 25 Min · Teams-Link")
        try expectEqual(TodayTimeline.eventMeta(e[3], rel: .later, now: noon), nil)
        try expectEqual(TodayTimeline.eventMeta(e[0], rel: .past, now: noon), nil)
        let rels = build(fullDay).entries.compactMap { entry -> TodayTimeline.Rel? in
          if case .event(_, let r) = entry { r } else { nil }
        }
        try expectEqual(rels, [.current, .next, .later, .later, .later])
      },
      CheckCase("Heute 3c: freier Tag zeigt den Freie-Tage-Hinweis statt der Zusammenfassung, ohne Arbeitsbeginn und Feierabend") {
        let saturday = "2026-11-28T10:00"
        let m = build(.empty, now: saturday)
        try expectEqual(m.summary, "Wochenende · Arbeit hat frei bis Montag, 9:00")
        try expect(m.isFreeDay, "freier Tag")
        try expectEqual(m.entries.map(\.id), ["now"])
      },
      CheckCase("Heute 3c: leerer Tag – Jetzt-Linie und Feierabend, dazu der ruhige Leerzustand") {
        let m = build(.empty)
        try expect(m.isEmpty, "leer")
        try expectEqual(m.summary, "Nichts geplant · 6 Std. 10 Min bis Feierabend")
        try expectEqual(m.entries.map(\.id), ["now", "work-end"])
        try expect(m.overdue.isEmpty && m.loose.isEmpty && m.allDay.isEmpty, "keine Listen")
        try expect(!build(fullDay).isEmpty, "voller Tag nicht leer")
      },
      CheckCase("Heute 3c: Briefing nur morgens und nur bis es gehört oder gelesen wurde") {
        let morning = "\(monday)T08:30"
        try expect(TodayTimeline.showsBriefing(now: morning, doneOn: ""), "morgens, nicht erledigt")
        try expect(TodayTimeline.showsBriefing(now: morning, doneOn: "2026-11-29"), "gestern erledigt zählt nicht")
        try expect(!TodayTimeline.showsBriefing(now: morning, doneOn: monday), "heute erledigt")
        try expect(TodayTimeline.showsBriefing(now: "\(monday)T11:59", doneOn: ""), "bis kurz vor 12:00")
        try expect(!TodayTimeline.showsBriefing(now: "\(monday)T12:00", doneOn: ""), "ab 12:00 nicht mehr")
        try expect(build(fullDay, now: morning).showsBriefing, "Modell vor dem Hören")
        try expect(!build(fullDay, now: morning, done: TodayTimeline.doneDay(now: morning)).showsBriefing, "Modell danach")
      },
    ]
  }

  @MainActor static var nextUpCases: [CheckCase] {
    let tasks = fullDay.overdueTasks + fullDay.todayTasks
    return [
      CheckCase("Als Nächstes: Vorschlag aus den Aufgaben, keiner bei laufendem Fokus oder ohne offene Aufgabe") {
        var s = AppState(); s.tasks = tasks; s.settings = settings
        let pick = NextUpLogic.pick(s, now: noon)
        try expectEqual(pick?.task.id, "t2", "älteste Überfälligkeit zuerst")
        let n = NextUpLogic.note(pick!)
        try expect(NextUpLogic.isNextUp(n), "Karte erkennbar")
        try expectEqual(n.taskId, "t2")
        try expect(!n.overrun, "keine Zeit-um-Karte")
        s.focus = FocusSession(id: "f", taskId: "t4", title: "x", startedAt: "\(monday)T11:20:00",
                               endsAt: "\(monday)T11:45:00", minutes: 25)
        try expect(NextUpLogic.pick(s, now: noon) == nil, "Fokus läuft")
        s.focus = nil; s.tasks = tasks.map { var t = $0; t.done = true; return t }
        try expect(NextUpLogic.pick(s, now: noon) == nil, "nichts offen")
      },
      CheckCase("Als Nächstes: „Fertig“ nach dem Fokus zeigt sofort den nächsten Vorschlag") {
        let (store, model, fake, _) = await MainActor.run { ShellChecks.makeStore() }
        let ids = await MainActor.run { () -> [String] in
          let open = fake.current.tasks.filter { !$0.done }.map(\.id)
          fake.emit(.flash(TabyNotification(title: "Zeit um: x", body: "y", taskId: open[0], overrun: true)))
          store.completeFlashTask()
          return open
        }
        try await Task.sleep(nanoseconds: 400_000_000)
        let note = await MainActor.run { model.flash }
        try expect(NextUpLogic.isNextUp(note), "Vorschlag statt Stille")
        try expect(note?.taskId != nil && note?.taskId != ids[0], "nicht die gerade erledigte Aufgabe")
      },
    ]
  }

  // MARK: Vorschauen

  @MainActor private static func page(_ name: String, height: CGFloat, now: String = noon, overdueOpen: Bool = false,
                                      pastOpen: Bool = false, briefingDoneOn: String? = nil, capped: Bool = false,
                                      prepare: @escaping @MainActor (FakeServices) -> Void) -> SnapshotSpec {
    SnapshotSpec(name, size: CGSize(width: TabLayout.contentWidth, height: height)) {
      let fake = FakeServices(sample: false, today: LocalTime.datePart(now))
      fake.current.settings = settings
      let model = AppModel(services: fake)
      prepare(fake)
      let view = TodayView(state: fake.current, briefingDoneOn: briefingDoneOn ?? monday, overdueOpen: overdueOpen,
                           pastOpen: pastOpen).tabyPage()
      // Voller Tag ohne Inselhöhe (cap), damit die ganze Liste im Bild steht.
      return AnyView(view.frame(maxHeight: .infinity, alignment: .top).environmentObject(model).tabyNow(now)
        .tabyContentCap(capped ? TabLayout.maxContentHeight : 4000).environment(\.tabySnapshot, true))
    }
  }

  /// Heute mit Vorschlag „Als Nächstes“ in einem Thema (jedes Bild beginnt wieder in Ruhig, siehe ViewSnapshots.all).
  @MainActor private static func themedPage(_ name: String, _ palette: ThemePalette) -> SnapshotSpec {
    let inner = page(name, height: 1000) { $0.current.overview = fullDay; $0.current.tasks = fullDay.overdueTasks + fullDay.todayTasks }
    return SnapshotSpec(name, size: inner.size) { Theme.palette = palette; return AnyView(inner.make().background(Theme.palette.island)) }
  }

  /// H5: Tagesstart mit „So würde ich den Tag legen“ und Feierabend mit „Morgen einplanen“, je in zwei Themen.
  @MainActor private static func proposalSnapshots(_ palette: ThemePalette) -> [SnapshotSpec] {
    let morning = page("view-today-plan-proposal-\(palette.id)", height: 1100, now: "\(monday)T08:30", briefingDoneOn: "") { fake in
      fake.current.overview = fullDay
      fake.current.tasks = fullDay.overdueTasks + fullDay.todayTasks
    }
    let tuesday = "2026-12-01"
    let end = SnapshotSpec("view-dayend-morning-\(palette.id)", size: CGSize(width: TabLayout.contentWidth, height: 460)) {
      Theme.palette = palette
      let fake = FakeServices(sample: false, today: monday)
      fake.current.settings = settings
      let model = AppModel(services: fake)
      let open = fullDay.overdueTasks + fullDay.todayTasks.filter { $0.due == monday }
      let tomorrow = [CalendarEvent(id: "m1", sourceId: "apple", title: "Wochenstart", start: "\(tuesday)T09:00", end: "\(tuesday)T10:00")]
      let view = DayEndView(preview: Overview(overdueTasks: open), tomorrowEvents: tomorrow)
      return AnyView(view.environmentObject(model).tabyNow("\(monday)T17:40").environment(\.tabySnapshot, true)
        .frame(maxHeight: .infinity, alignment: .top).background(Theme.palette.island))
    }
    return [SnapshotSpec(morning.name, size: morning.size) { Theme.palette = palette; return AnyView(morning.make().background(Theme.palette.island)) }, end]
  }

  @MainActor static var snapshots: [SnapshotSpec] {
    TodayAreaChecks.snapshots + proposalSnapshots(.pfirsich) + proposalSnapshots(.ruhig) + [
      page("view-today-3c-fullday", height: 1000) { $0.current.overview = fullDay },
      page("view-today-3c-open", height: 1100, overdueOpen: true, pastOpen: true) { $0.current.overview = fullDay },
      page("view-today-3c-focus", height: 1000) {
        $0.current.overview = fullDay
        $0.current.focus = FocusSession(id: "f", taskId: "t4", title: "Agenda an Müller schicken", startedAt: "\(monday)T11:20:00",
                                        endsAt: "\(monday)T11:45:00", minutes: 25)
      },
      page("view-today-3c-morning", height: 1000, now: "\(monday)T08:30", briefingDoneOn: "") { fake in
        fake.current.overview = fullDay
        fake.emit(.briefingReady(Briefing(overview: fullDay,
                                          text: "Guten Morgen. Sechs Termine, um 11:45 der Kundentermin Müller. Zwei Aufgaben sind überfällig.",
                                          generatedByModel: true)))
      },
      // So hoch wie die Insel (380): Kopf fest, der Ablauf scrollt darunter.
      page("view-today-3c-island", height: 380, capped: true) { $0.current.overview = fullDay },
      themedPage("view-today-nextup-pfirsich", .pfirsich),
      themedPage("view-today-nextup-mitternacht", .mitternacht),
      page("view-today-3c-empty", height: 460) { _ in },
      page("view-today-3c-freeday", height: 460, now: "2026-11-28T10:00") { _ in },
    ]
  }
}
